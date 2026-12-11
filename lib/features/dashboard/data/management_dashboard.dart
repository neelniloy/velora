import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/saved.dart';
import '../../../core/format/money_math.dart';
import '../../../core/providers.dart';

/// `GET /dashboard/management` (docs/api/dashboard-reports.md). Money stays
/// as the API's decimal strings; the app never adds figures up.
class ManagementDashboard {
  const ManagementDashboard({
    required this.today,
    required this.yesterday,
    required this.month,
    required this.primarySales,
    required this.secondarySales,
    required this.collection,
    required this.pctPrimary,
    required this.pctSecondary,
    required this.pctCollection,
    required this.previous,
    required this.topSOs,
    required this.topZones,
    required this.bottomSOs,
    required this.topProducts,
    required this.bottomProducts,
    required this.unsoldProducts,
    required this.field,
    required this.pendingApprovals,
  });

  final DayFigures today;
  final DayFigures? yesterday;
  final String month;
  final String primarySales;
  final String secondarySales;
  final String collection;

  /// Summed achieved ÷ summed target; null when no target is set.
  final String? pctPrimary;
  final String? pctSecondary;
  final String? pctCollection;
  final PeriodTotals? previous;
  final List<RankedSo> topSOs;
  final List<RankedZone> topZones;
  final List<LaggingSo> bottomSOs;
  final List<ProductSales> topProducts;
  final List<ProductSales> bottomProducts;
  final int unsoldProducts;
  final FieldCounts field;
  final int pendingApprovals;

  factory ManagementDashboard.fromJson(Map<String, dynamic> j) {
    final m = j['month'] as Map<String, dynamic>;
    final pct = (m['targetAchievementPct'] as Map?)?.cast<String, dynamic>();
    final y = j['yesterday'], p = j['previous'], f = j['field'];
    List<T> list<T>(String k, T Function(Map<String, dynamic>) one) => [
      for (final e in (j[k] as List? ?? const []))
        one((e as Map).cast<String, dynamic>()),
    ];
    return ManagementDashboard(
      today: DayFigures.fromJson(j['today'] as Map<String, dynamic>),
      yesterday: y is Map ? DayFigures.fromJson(y.cast()) : null,
      month: m['month'] as String,
      primarySales: m['primarySales'] as String,
      secondarySales: m['secondarySales'] as String,
      collection: m['collection'] as String,
      pctPrimary: pct?['primary'] as String?,
      pctSecondary: pct?['secondary'] as String?,
      pctCollection: pct?['collection'] as String?,
      previous: p is Map ? PeriodTotals.fromJson(p.cast()) : null,
      topSOs: list('topSOs', RankedSo.fromJson),
      topZones: list('topZones', RankedZone.fromJson),
      bottomSOs: list('bottomSOs', LaggingSo.fromJson),
      topProducts: list('topProducts', ProductSales.fromJson),
      bottomProducts: list('bottomProducts', ProductSales.fromJson),
      unsoldProducts: (j['unsoldProducts'] as num?)?.toInt() ?? 0,
      field: f is Map
          ? FieldCounts.fromJson(f.cast())
          : const FieldCounts(0, 0, 0, 0),
      pendingApprovals: (j['pendingApprovals'] as num?)?.toInt() ?? 0,
    );
  }
}

class DayFigures {
  const DayFigures(
    this.date,
    this.invoiceCount,
    this.invoiceValue,
    this.activeSOs,
  );
  final String date;
  final int invoiceCount;
  final String invoiceValue;
  final int activeSOs;

  factory DayFigures.fromJson(Map<String, dynamic> j) => DayFigures(
    j['date'] as String,
    (j['invoiceCount'] as num).toInt(),
    j['invoiceValue'] as String,
    (j['activeSOs'] as num?)?.toInt() ?? 0,
  );
}

/// The month totals over the comparison period (BR-6.6).
class PeriodTotals {
  const PeriodTotals(
    this.from,
    this.to,
    this.primary,
    this.secondary,
    this.collection,
  );
  final String from;
  final String to;
  final String primary;
  final String secondary;
  final String collection;

  factory PeriodTotals.fromJson(Map<String, dynamic> j) => PeriodTotals(
    j['from'] as String,
    j['to'] as String,
    j['primarySales'] as String,
    j['secondarySales'] as String,
    j['collection'] as String,
  );
}

class RankedSo {
  const RankedSo(this.id, this.name, this.secondarySales, this.invoiceCount);
  final String id;
  final String name;
  final String secondarySales;
  final int invoiceCount;

  factory RankedSo.fromJson(Map<String, dynamic> j) => RankedSo(
    j['id'] as String,
    j['name'] as String,
    j['secondarySales'] as String,
    (j['invoiceCount'] as num?)?.toInt() ?? 0,
  );
}

class RankedZone {
  const RankedZone(this.id, this.name, this.secondarySales);
  final String id;
  final String name;
  final String secondarySales;

  factory RankedZone.fromJson(Map<String, dynamic> j) => RankedZone(
    j['id'] as String,
    j['name'] as String,
    j['secondarySales'] as String,
  );
}

class LaggingSo {
  const LaggingSo(this.id, this.name, this.secondaryPct);
  final String id;
  final String name;
  final String? secondaryPct;

  factory LaggingSo.fromJson(Map<String, dynamic> j) => LaggingSo(
    j['id'] as String,
    j['name'] as String,
    j['secondaryPct'] as String?,
  );
}

class ProductSales {
  const ProductSales(
    this.id,
    this.name,
    this.unit,
    this.category,
    this.unitsSold,
    this.salesValue,
  );
  final String id;
  final String name;
  final String unit;
  final String? category;
  final int unitsSold;
  final String salesValue;

  factory ProductSales.fromJson(Map<String, dynamic> j) => ProductSales(
    j['id'] as String,
    j['name'] as String,
    j['unit'] as String? ?? '',
    (j['category'] as Map?)?['name'] as String?,
    (j['unitsSold'] as num?)?.toInt() ?? 0,
    j['salesValue'] as String? ?? '0.00',
  );
}

class FieldCounts {
  const FieldCounts(
    this.openAlerts,
    this.inactiveNow,
    this.signalLost,
    this.zoneExit,
  );
  final int openAlerts;
  final int inactiveNow;
  final int signalLost;
  final int zoneExit;

  factory FieldCounts.fromJson(Map<String, dynamic> j) => FieldCounts(
    (j['openAlerts'] as num?)?.toInt() ?? 0,
    (j['inactiveNow'] as num?)?.toInt() ?? 0,
    (j['signalLost'] as num?)?.toInt() ?? 0,
    (j['zoneExit'] as num?)?.toInt() ?? 0,
  );
}

/// Up, down or level against the comparison figure: a comparison only,
/// in whole paisa (never floats); the app shows no computed difference.
enum Trend { up, down, level }

Trend trendOf(String now, String before) {
  final a = toPaisa(now), b = toPaisa(before);
  return a > b ? Trend.up : (a < b ? Trend.down : Trend.level);
}

/// One day's bars from `GET /dashboard/management/trend`.
class TrendDay {
  const TrendDay(this.date, this.secondary, this.primary, this.collection);
  final String date; // YYYY-MM-DD
  final String secondary;
  final String primary;
  final String collection;

  factory TrendDay.fromJson(Map<String, dynamic> j) => TrendDay(
    j['date'] as String,
    j['secondary'] as String,
    j['primary'] as String,
    j['collection'] as String,
  );
}

/// Every day of [month] (`YYYY-MM`) in order, with the days the server
/// left out (nothing sold) as zero, so the bars line up with the calendar.
List<TrendDay> daysOfMonth(String month, List<TrendDay> days) {
  final y = int.parse(month.substring(0, 4));
  final m = int.parse(month.substring(5, 7));
  final count = DateTime.utc(y, m + 1, 0).day;
  final byDate = {for (final d in days) d.date: d};
  return [
    for (var i = 1; i <= count; i++)
      byDate['$month-${i.toString().padLeft(2, '0')}'] ??
          TrendDay(
            '$month-${i.toString().padLeft(2, '0')}',
            '0.00',
            '0.00',
            '0.00',
          ),
  ];
}

/// The dashboard's filters: a month (`YYYY-MM`) and an optional zone.
typedef DashQuery = ({String month, String? zoneId});

class ManagementRepository {
  ManagementRepository(this._ref);
  final Ref _ref;

  Future<Saved<ManagementDashboard>> dashboard(DashQuery q) {
    final api = _ref.read(apiClientProvider);
    return cachedFetch(
      _ref.read(databaseProvider),
      'dashboard.management.${q.month}.${q.zoneId ?? 'all'}',
      () async => (await api.get<Map<String, dynamic>>(
        '/dashboard/management',
        query: {'month': q.month, 'zoneId': ?q.zoneId},
      )).data,
      (j) => ManagementDashboard.fromJson((j as Map).cast()),
    );
  }

  /// The month's days, from the year's trend.
  Future<Saved<List<TrendDay>>> trend(DashQuery q) {
    final api = _ref.read(apiClientProvider);
    final year = q.month.substring(0, 4);
    return cachedFetch(
      _ref.read(databaseProvider),
      'dashboard.trend.$year.${q.zoneId ?? 'all'}',
      () async => (await api.get<Map<String, dynamic>>(
        '/dashboard/management/trend',
        query: {'year': year, 'zoneId': ?q.zoneId},
      )).data,
      (j) => [
        for (final d in ((j as Map)['days'] as List? ?? const []))
          TrendDay.fromJson((d as Map).cast()),
      ],
    ).then(
      (s) => Saved(
        daysOfMonth(
          q.month,
          s.data.where((d) => d.date.startsWith(q.month)).toList(),
        ),
        savedAt: s.savedAt,
      ),
    );
  }
}

final managementRepositoryProvider = Provider(ManagementRepository.new);

final managementDashboardProvider = FutureProvider.autoDispose
    .family<Saved<ManagementDashboard>, DashQuery>(
      (ref, q) => ref.read(managementRepositoryProvider).dashboard(q),
    );

final managementTrendProvider = FutureProvider.autoDispose
    .family<Saved<List<TrendDay>>, DashQuery>(
      (ref, q) => ref.read(managementRepositoryProvider).trend(q),
    );
