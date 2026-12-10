import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/providers.dart';

/// `GET /dashboard/so` (docs/api/dashboard-reports.md). Money stays as the
/// API's decimal strings; the app never adds figures up itself.
class SoDashboard {
  const SoDashboard({
    required this.distributors,
    required this.todayDate,
    required this.todayCount,
    required this.todayValue,
    required this.month,
    required this.primarySales,
    required this.secondarySales,
    required this.collection,
    required this.targets,
    required this.openAlerts,
  });

  final List<DashDistributor> distributors;
  final String todayDate;
  final int todayCount;
  final String todayValue;
  final String month;
  final String primarySales;
  final String secondarySales;
  final String collection;
  final SoTargets? targets;
  final int openAlerts;

  factory SoDashboard.fromJson(Map<String, dynamic> j) {
    final today = j['today'] as Map<String, dynamic>;
    final month = j['month'] as Map<String, dynamic>;
    final t = j['targets'];
    return SoDashboard(
      distributors: [
        for (final d in (j['distributors'] as List? ?? const []))
          DashDistributor.fromJson(d as Map<String, dynamic>),
      ],
      todayDate: today['date'] as String,
      todayCount: (today['invoiceCount'] as num).toInt(),
      todayValue: today['invoiceValue'] as String,
      month: month['month'] as String,
      primarySales: month['primarySales'] as String,
      secondarySales: month['secondarySales'] as String,
      collection: month['collection'] as String,
      targets: t is Map<String, dynamic> ? SoTargets.fromJson(t) : null,
      openAlerts: (j['openAlerts'] as num?)?.toInt() ?? 0,
    );
  }
}

class DashDistributor {
  const DashDistributor(this.id, this.name, this.code, this.zoneName);
  final String id;
  final String name;
  final String code;
  final String zoneName;

  factory DashDistributor.fromJson(Map<String, dynamic> j) => DashDistributor(
    j['id'] as String,
    j['name'] as String,
    j['code'] as String? ?? '',
    (j['zone'] as Map<String, dynamic>?)?['name'] as String? ?? '',
  );
}

class SoTargets {
  const SoTargets({
    required this.isSet,
    required this.primary,
    required this.secondary,
    required this.collection,
  });

  final bool isSet;
  final TargetLine primary;
  final TargetLine secondary;
  final TargetLine collection;

  factory SoTargets.fromJson(Map<String, dynamic> j) => SoTargets(
    isSet: j['isSet'] as bool? ?? false,
    primary: TargetLine.fromJson(j['primary'] as Map<String, dynamic>),
    secondary: TargetLine.fromJson(j['secondary'] as Map<String, dynamic>),
    collection: TargetLine.fromJson(j['collection'] as Map<String, dynamic>),
  );
}

class TargetLine {
  const TargetLine(this.target, this.achieved, this.remaining, this.pct);
  final String target;
  final String achieved;
  final String remaining;
  final String? pct; // null when the target is 0

  /// 0–1 for the progress bar only (display, never maths).
  double get fraction => (double.tryParse(pct ?? '') ?? 0) / 100;

  factory TargetLine.fromJson(Map<String, dynamic> j) => TargetLine(
    j['target'] as String,
    j['achieved'] as String,
    j['remaining'] as String,
    j['pct'] as String?,
  );
}

/// The dashboard plus where it came from: live, or the copy saved at
/// [savedAt] when the network failed.
class SoDashboardResult {
  const SoDashboardResult(this.data, {this.savedAt});
  final SoDashboard data;
  final DateTime? savedAt;
  bool get isCached => savedAt != null;
}

const _cacheKey = 'dashboard.so';

final soDashboardProvider = FutureProvider.autoDispose<SoDashboardResult>((
  ref,
) async {
  final api = ref.watch(apiClientProvider);
  final db = ref.watch(databaseProvider);
  try {
    final res = await api.get<Map<String, dynamic>>('/dashboard/so');
    final json = res.data;
    await db.writeMeta(
      _cacheKey,
      jsonEncode({
        'at': DateTime.now().toUtc().toIso8601String(),
        'data': json,
      }),
    );
    return SoDashboardResult(SoDashboard.fromJson(json));
  } on ApiException catch (e) {
    // Offline or server down: show the last good copy, marked as such.
    if (!e.isRetryable) rethrow;
    final saved = await db.readMeta(_cacheKey);
    if (saved == null) rethrow;
    final m = jsonDecode(saved) as Map<String, dynamic>;
    return SoDashboardResult(
      SoDashboard.fromJson(m['data'] as Map<String, dynamic>),
      savedAt: DateTime.parse(m['at'] as String),
    );
  }
});

/// Outbox totals for the sync chip: pending (incl. sending) and failed.
final outboxSummaryProvider =
    StreamProvider.autoDispose<({int pending, int failed})>((ref) {
      final db = ref.watch(databaseProvider);
      final count = db.outbox.id.count();
      final q = db.selectOnly(db.outbox)
        ..addColumns([db.outbox.status, count])
        ..groupBy([db.outbox.status]);
      return q.watch().map((rows) {
        var pending = 0, failed = 0;
        for (final r in rows) {
          final n = r.read(count) ?? 0;
          if (r.read(db.outbox.status) == 'failed') {
            failed += n;
          } else {
            pending += n;
          }
        }
        return (pending: pending, failed: failed);
      });
    });
