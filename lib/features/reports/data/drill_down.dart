import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/format/money_math.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../invoices/data/invoice_models.dart';
import '../../ledger/data/ledger.dart';

/// What the figures are: invoices, or the two ledgers.
enum Metric {
  secondary('Secondary'),
  primary('Primary'),
  collection('Collection');

  const Metric(this.label);
  final String label;

  static Metric parse(String? s) =>
      values.firstWhere((m) => m.name == s, orElse: () => secondary);

  /// The record list at the last level (primary / collection).
  LedgerKind? get ledger => switch (this) {
    secondary => null,
    primary => LedgerKind.primary,
    collection => LedgerKind.collection,
  };
}

/// The levels, in the order the user taps down (docs/api/dashboard-reports.md
/// "The drill-down path"). After the SO come the records themselves.
enum Level { zone, distributor, so, records }

/// One tapped row: what it narrows to.
class Crumb {
  const Crumb(this.level, this.id, this.name);

  /// The level the row was on (zone, distributor or so).
  final Level level;
  final String id;
  final String name;
}

/// Inclusive business dates `YYYY-MM-DD`.
typedef Period = ({String from, String to});

/// A month's range: the 1st to its last day, or to today for this month.
Period monthPeriod(String month, {DateTime? now}) {
  final today = fmt.apiDate(now ?? DateTime.now());
  final y = int.parse(month.substring(0, 4));
  final m = int.parse(month.substring(5, 7));
  final last =
      '$month-${DateTime.utc(y, m + 1, 0).day.toString().padLeft(2, '0')}';
  return (
    from: '$month-01',
    to: today.compareTo(last) < 0 && today.startsWith(month) ? today : last,
  );
}

/// The level shown after [crumbs] were tapped.
Level levelAfter(List<Crumb> crumbs) =>
    crumbs.isEmpty ? Level.zone : Level.values[crumbs.last.level.index + 1];

/// The `/reports/sales` query for [crumbs] (the parents keep narrowing).
Map<String, dynamic> salesQuery(Metric metric, Period p, List<Crumb> crumbs) {
  final level = levelAfter(crumbs);
  String? idOf(Level l) {
    for (final c in crumbs) {
      if (c.level == l) return c.id;
    }
    return null;
  }

  return {
    'metric': metric.name,
    'groupBy': level.name,
    'from': p.from,
    'to': p.to,
    'zoneId': ?idOf(Level.zone),
    'distributorId': ?idOf(Level.distributor),
    'soId': ?idOf(Level.so),
  };
}

class DrillRow {
  const DrillRow(this.id, this.name, this.count, this.amount);

  /// Null for "credited to nobody" (primary / collection by SO): not tappable.
  final String? id;
  final String? name;
  final int count;
  final String amount;

  factory DrillRow.fromJson(Map<String, dynamic> j) {
    final k = (j['key'] as Map?)?.cast<String, dynamic>();
    return DrillRow(
      k?['id'] as String?,
      k?['name'] as String?,
      (j['count'] as num?)?.toInt() ?? 0,
      j['amount'] as String,
    );
  }
}

class DrillResult {
  const DrillResult(this.rows, this.totalCount, this.totalAmount);
  final List<DrillRow> rows;
  final int totalCount;
  final String totalAmount;

  factory DrillResult.fromJson(Map<String, dynamic> j) => DrillResult(
    [
      for (final r in (j['rows'] as List? ?? const []))
        DrillRow.fromJson((r as Map).cast()),
    ],
    (j['totalCount'] as num?)?.toInt() ?? 0,
    j['totalAmount'] as String? ?? '0.00',
  );
}

/// A row's share of the total, for its small bar and label: whole paisa,
/// two decimals, display only. Null when the total is zero.
({double fraction, String pct})? shareOf(String amount, String total) {
  final t = toPaisa(total);
  if (t <= 0) return null;
  final basisPoints = (toPaisa(amount) * 10000) ~/ t; // 74.05% → 7405
  final s = basisPoints.toString().padLeft(3, '0');
  return (
    fraction: basisPoints / 10000,
    pct: '${s.substring(0, s.length - 2)}.${s.substring(s.length - 2)}',
  );
}

/// A query the providers can key on.
class DrillKey {
  const DrillKey(this.metric, this.period, this.crumbs);
  final Metric metric;
  final Period period;
  final List<Crumb> crumbs;

  Map<String, dynamic> get query => salesQuery(metric, period, crumbs);

  @override
  bool operator ==(Object other) =>
      other is DrillKey && '$query' == '${other.query}';

  @override
  int get hashCode => '$query'.hashCode;
}

final drillRowsProvider = FutureProvider.autoDispose
    .family<DrillResult, DrillKey>((ref, k) async {
      final res = await ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>('/reports/sales', query: k.query);
      return DrillResult.fromJson(res.data);
    });

/// The last level: one page of an SO's invoices or ledger entries.
class RecordsPage {
  const RecordsPage({
    this.invoices = const [],
    this.entries = const [],
    required this.total,
  });
  final List<Invoice> invoices;
  final List<LedgerEntry> entries;
  final int total;
  int get length => invoices.length + entries.length;
}

const recordsPageSize = 50;

Future<RecordsPage> fetchRecords(ApiClient api, DrillKey k, int page) async {
  final q = k.query;
  final params = {
    'from': q['from'],
    'to': q['to'],
    'soId': ?q['soId'],
    'distributorId': ?q['distributorId'],
    'zoneId': ?q['zoneId'],
    'status': 'active',
    'page': page,
    'limit': recordsPageSize,
  };
  final kind = k.metric.ledger;
  final res = await api.get<List<dynamic>>(
    kind == null ? '/invoices' : kind.path,
    query: params,
  );
  final total = (res.meta?['total'] as num?)?.toInt() ?? res.data.length;
  return kind == null
      ? RecordsPage(
          invoices: [
            for (final j in res.data) Invoice.fromJson((j as Map).cast()),
          ],
          total: total,
        )
      : RecordsPage(
          entries: [
            for (final j in res.data)
              LedgerEntry.fromJson((j as Map).cast(), kind),
          ],
          total: total,
        );
}
