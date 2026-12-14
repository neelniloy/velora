import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/network/api_client.dart';
import '../../../core/db/saved.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart' show StatusTone;
import '../../home/so_dashboard.dart' show TargetLine;

export '../../../core/db/saved.dart' show Saved;

/// A target-with-achievement object (docs/api/targets.md). Every figure is
/// the server's; the app only displays it.
class Targets {
  const Targets({
    required this.soId,
    required this.soName,
    required this.month,
    required this.isSet,
    required this.primary,
    required this.secondary,
    required this.collection,
    required this.updatedAt,
  });

  final String soId;
  final String soName;
  final String month;
  final bool isSet;
  final TargetLine primary;
  final TargetLine secondary;
  final TargetLine collection;
  final DateTime? updatedAt;

  factory Targets.fromJson(Map<String, dynamic> j) {
    final so = (j['so'] as Map?) ?? const {};
    return Targets(
      soId: so['id'] as String? ?? '',
      soName: so['name'] as String? ?? '',
      month: j['month'] as String? ?? '',
      isSet: j['isSet'] as bool? ?? false,
      primary: TargetLine.fromJson(j['primary'] as Map<String, dynamic>),
      secondary: TargetLine.fromJson(j['secondary'] as Map<String, dynamic>),
      collection: TargetLine.fromJson(j['collection'] as Map<String, dynamic>),
      updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
    );
  }
}

/// Target progress colour (design guide §12): < 50 % danger, 50–89 %
/// warning, ≥ 90 % success; no target → neutral.
StatusTone targetTone(String? pct) {
  final p = double.tryParse(pct ?? '');
  if (p == null) return StatusTone.neutral;
  if (p >= 90) return StatusTone.success;
  if (p >= 50) return StatusTone.warning;
  return StatusTone.danger;
}

/// The team list as the manager screen wants it: lowest secondary % first;
/// SOs without a secondary target (pct null) last, by name.
List<Targets> sortTeam(List<Targets> rows) {
  double? pct(Targets t) => double.tryParse(t.secondary.pct ?? '');
  return [...rows]..sort((a, b) {
    final pa = pct(a), pb = pct(b);
    if (pa == null && pb == null) return a.soName.compareTo(b.soName);
    if (pa == null) return 1;
    if (pb == null) return -1;
    final c = pa.compareTo(pb);
    return c != 0 ? c : a.soName.compareTo(b.soName);
  });
}

/// The three figures of one SO's month, as `PUT /targets` takes them.
class TargetAmounts {
  const TargetAmounts(this.primary, this.secondary, this.collection);
  final String primary;
  final String secondary;
  final String collection;

  static TargetAmounts? fromJson(Object? j) => j is Map
      ? TargetAmounts(
          '${j['primaryTarget'] ?? ''}',
          '${j['secondaryTarget'] ?? ''}',
          '${j['collectionTarget'] ?? ''}',
        )
      : null;
}

/// One change from `GET /targets/:soId/:month` → `history`.
class TargetChange {
  const TargetChange({
    required this.action,
    required this.actorName,
    required this.at,
    required this.before,
    required this.after,
  });

  final String action; // target.set | target.revise
  final String actorName;
  final DateTime? at;
  final TargetAmounts? before; // null on the first set
  final TargetAmounts? after;

  factory TargetChange.fromJson(Map<String, dynamic> j) => TargetChange(
    action: j['action'] as String? ?? '',
    actorName: ((j['actor'] as Map?)?['name'] as String?) ?? 'Someone',
    at: DateTime.tryParse(j['at'] as String? ?? ''),
    before: TargetAmounts.fromJson(j['before']),
    after: TargetAmounts.fromJson(j['after']),
  );
}

/// Who the SO is and every change to one month's targets, for whoever sets
/// them (`targets.manage`).
class TargetDetail {
  const TargetDetail({
    required this.chain,
    required this.distributors,
    required this.history,
  });

  /// "Rakibul Islam (ASM)", nearest manager first.
  final List<String> chain;
  final List<String> distributors;
  final List<TargetChange> history;

  factory TargetDetail.fromJson(Map<String, dynamic> j) => TargetDetail(
    chain: [
      for (final c in (j['chain'] as List? ?? const []))
        if (c is Map) '${c['name']} (${c['role']})',
    ],
    distributors: [
      for (final d in (j['distributors'] as List? ?? const []))
        if (d is Map) '${d['name']}',
    ],
    history: [
      for (final h in (j['history'] as List? ?? const []))
        if (h is Map<String, dynamic>) TargetChange.fromJson(h),
    ],
  );
}

/// A typed target amount in the API's form (`"500000.00"`), or null when
/// it isn't one: digits with at most 2 decimals, nothing else. Empty is
/// null too. Pure string work: money is never a float here.
String? normalizeAmount(String input) {
  final m = RegExp(r'^(\d*)(?:\.(\d{0,2}))?$').firstMatch(input.trim());
  if (m == null) return null;
  var whole = m.group(1)!;
  final frac = (m.group(2) ?? '').padRight(2, '0');
  if (whole.isEmpty && (m.group(2) ?? '').isEmpty) return null;
  whole = whole.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  if (whole.isEmpty) whole = '0';
  return '$whole.$frac';
}

/// A server amount as the field shows it: `500000.00` → `500000`,
/// `1250.50` → `1250.50`.
String amountForField(String apiAmount) {
  final n = normalizeAmount(apiAmount);
  if (n == null) return '';
  return n.endsWith('.00') ? n.substring(0, n.length - 3) : n;
}

class TargetsRepository {
  TargetsRepository(this._api, this._db);
  final ApiClient _api;
  final AppDatabase _db;

  /// `GET /targets/:soId/:month` (`targets.manage`). Online only.
  Future<TargetDetail> detail(String soId, String month) async =>
      TargetDetail.fromJson(
        (await _api.get<Map<String, dynamic>>('/targets/$soId/$month')).data,
      );

  /// `PUT /targets/bulk`: all or nothing. Amounts as [normalizeAmount]
  /// gives them.
  Future<void> setMany(String month, Map<String, TargetAmounts> bySo) =>
      _api.put<Object?>(
        '/targets/bulk',
        body: {
          'month': month,
          'items': [
            for (final e in bySo.entries)
              {
                'soId': e.key,
                'primaryTarget': e.value.primary,
                'secondaryTarget': e.value.secondary,
                'collectionTarget': e.value.collection,
              },
          ],
        },
      );

  /// `/targets/me`: an SO's own, a manager's summed over their SOs.
  Future<Saved<Targets>> mine(String month) => _cached(
    'targets.me.$month',
    () async => (await _api.get<Map<String, dynamic>>(
      '/targets/me',
      query: {'month': month},
    )).data,
    (j) => Targets.fromJson(j as Map<String, dynamic>),
  );

  /// `/targets`: every SO in scope (an SO gets only their own row).
  Future<Saved<List<Targets>>> team(String month) => _cached(
    'targets.team.$month',
    () async => (await _api.get<List<dynamic>>(
      '/targets',
      query: {'month': month},
    )).data,
    (j) => [
      for (final r in j as List) Targets.fromJson(r as Map<String, dynamic>),
    ],
  );

  Future<Saved<T>> _cached<T>(
    String key,
    Future<Object?> Function() fetch,
    T Function(Object? json) parse,
  ) => cachedFetch(_db, key, fetch, parse);
}

final targetsRepositoryProvider = Provider<TargetsRepository>(
  (ref) => TargetsRepository(
    ref.watch(apiClientProvider),
    ref.watch(databaseProvider),
  ),
);

final myTargetsProvider = FutureProvider.autoDispose
    .family<Saved<Targets>, String>(
      (ref, month) => ref.watch(targetsRepositoryProvider).mine(month),
    );

final targetDetailProvider = FutureProvider.autoDispose
    .family<TargetDetail, (String, String)>(
      (ref, key) => ref.watch(targetsRepositoryProvider).detail(key.$1, key.$2),
    );

final teamTargetsProvider = FutureProvider.autoDispose
    .family<Saved<List<Targets>>, String>(
      (ref, month) => ref.watch(targetsRepositoryProvider).team(month),
    );
