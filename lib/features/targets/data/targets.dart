import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart' show StatusTone;
import '../../home/so_dashboard.dart' show TargetLine;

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

/// A result and, when it came from the phone's saved copy, when that was.
class Saved<T> {
  const Saved(this.data, {this.savedAt});
  final T data;
  final DateTime? savedAt;
}

class TargetsRepository {
  TargetsRepository(this._api, this._db);
  final ApiClient _api;
  final AppDatabase _db;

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

  /// Live when it can; offline, the last copy saved for this month.
  Future<Saved<T>> _cached<T>(
    String key,
    Future<Object?> Function() fetch,
    T Function(Object? json) parse,
  ) async {
    try {
      final json = await fetch();
      await _db.writeMeta(
        key,
        jsonEncode({
          'at': DateTime.now().toUtc().toIso8601String(),
          'data': json,
        }),
      );
      return Saved(parse(json));
    } on ApiException catch (e) {
      if (!e.isRetryable) rethrow;
      final saved = await _db.readMeta(key);
      if (saved == null) rethrow;
      final m = jsonDecode(saved) as Map<String, dynamic>;
      return Saved(
        parse(m['data']),
        savedAt: DateTime.parse(m['at'] as String),
      );
    }
  }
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

final teamTargetsProvider = FutureProvider.autoDispose
    .family<Saved<List<Targets>>, String>(
      (ref, month) => ref.watch(targetsRepositoryProvider).team(month),
    );
