import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/saved.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

export '../../../core/db/saved.dart' show Saved;

/// Primary sales and collections (docs/api/primary-sales-collections.md).
/// Two lists with one shape; every amount and balance is the server's.
enum LedgerKind {
  primary(
    path: '/primary-sales',
    dateField: 'saleDate',
    title: 'Primary Sales',
    noun: 'primary sale',
    voidPermission: 'primary_sales.void',
    createPermission: 'primary_sales.create',
  ),
  collection(
    path: '/collections',
    dateField: 'collectionDate',
    title: 'Collections',
    noun: 'collection',
    voidPermission: 'collections.void',
    createPermission: 'collections.create',
  );

  const LedgerKind({
    required this.path,
    required this.dateField,
    required this.title,
    required this.noun,
    required this.voidPermission,
    required this.createPermission,
  });

  final String path;
  final String dateField;
  final String title;
  final String noun;
  final String voidPermission;
  final String createPermission;
}

/// Collection `method` → what the user reads.
const paymentMethods = {
  'cash': 'Cash',
  'bank': 'Bank',
  'mobile_banking': 'Mobile banking',
  'cheque': 'Cheque',
  'other': 'Other',
};

/// One product of a primary sale, priced by the server when recorded.
class LedgerItem {
  const LedgerItem({
    required this.productName,
    required this.unitPrice,
    required this.qty,
    required this.lineTotal,
  });

  final String productName;
  final String unitPrice;
  final int qty;
  final String lineTotal;

  factory LedgerItem.fromJson(Map<String, dynamic> j) => LedgerItem(
    productName: j['productName'] as String? ?? '',
    unitPrice: j['unitPrice'] as String? ?? '0.00',
    qty: (j['qty'] as num?)?.toInt() ?? 0,
    lineTotal: j['lineTotal'] as String? ?? '0.00',
  );
}

class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.distributorId,
    required this.distributorName,
    required this.soName,
    required this.date,
    required this.amount,
    required this.reference,
    required this.note,
    required this.method,
    required this.isVoid,
    required this.voidReason,
    required this.recordedBy,
    required this.createdAt,
    this.items = const [],
  });

  final String id;
  final String distributorId;
  final String distributorName;

  /// Whose target got the credit; null when nobody served the distributor.
  final String? soName;

  /// Business date, `YYYY-MM-DD`.
  final String date;
  final String amount;
  final String? reference;
  final String? note;

  /// Collections only.
  final String? method;
  final bool isVoid;
  final String? voidReason;
  final String? recordedBy;
  final DateTime? createdAt;

  /// Primary sales only; empty on one recorded before stock existed.
  final List<LedgerItem> items;

  String? get methodLabel => method == null
      ? null
      : paymentMethods[method] ?? method!.replaceAll('_', ' ');

  factory LedgerEntry.fromJson(Map<String, dynamic> j, LedgerKind kind) {
    final d = (j['distributor'] as Map?) ?? const {};
    String? blank(Object? v) {
      final s = (v as String?)?.trim();
      return s == null || s.isEmpty ? null : s;
    }

    return LedgerEntry(
      id: j['id'] as String,
      distributorId: d['id'] as String? ?? '',
      distributorName: d['name'] as String? ?? '',
      soName: (j['so'] as Map?)?['name'] as String?,
      date: j[kind.dateField] as String? ?? '',
      amount: j['amount'] as String? ?? '0.00',
      reference: blank(j['reference']),
      note: blank(j['note']),
      method: j['method'] as String?,
      isVoid: j['status'] == 'void',
      voidReason: blank(j['voidReason']),
      recordedBy: (j['recordedBy'] as Map?)?['name'] as String?,
      createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
      items: [
        for (final i in (j['items'] as List?) ?? const [])
          if (i is Map) LedgerItem.fromJson(i.cast()),
      ],
    );
  }
}

/// `/…/stats` for one month: active total and counts.
class LedgerStats {
  const LedgerStats({
    required this.count,
    required this.active,
    required this.voided,
    required this.amount,
  });

  final int count;
  final int active;
  final int voided;
  final String amount;

  factory LedgerStats.fromJson(Map<String, dynamic> j) => LedgerStats(
    count: (j['count'] as num?)?.toInt() ?? 0,
    active: (j['active'] as num?)?.toInt() ?? 0,
    voided: (j['voided'] as num?)?.toInt() ?? 0,
    amount: j['amount'] as String? ?? '0.00',
  );
}

/// A Sales Officer serving a distributor now, since [startsOn].
class ServingSo {
  const ServingSo(this.id, this.name, this.startsOn);
  final String id;
  final String name;

  /// `YYYY-MM-DD`; empty when the server didn't say.
  final String startsOn;

  /// Served on [date] (`YYYY-MM-DD`), as far as the current assignment
  /// tells: one that started later didn't.
  bool servedOn(String date) =>
      startsOn.isEmpty || startsOn.compareTo(date) <= 0;
}

/// A distributor in the caller's scope with its all-time balance.
class LedgerDistributor {
  const LedgerDistributor(
    this.id,
    this.name,
    this.code,
    this.outstanding, {
    this.isActive = true,
    this.salesOfficers = const [],
  });
  final String id;
  final String name;
  final String code;

  /// Σ active primary − Σ active collections; negative is an advance.
  final String outstanding;
  final bool isActive;

  /// Who serves it now.
  final List<ServingSo> salesOfficers;

  factory LedgerDistributor.fromJson(Map<String, dynamic> j) =>
      LedgerDistributor(
        j['id'] as String,
        j['name'] as String? ?? '',
        j['code'] as String? ?? '',
        j['outstanding'] as String? ?? '0.00',
        isActive: j['isActive'] as bool? ?? true,
        salesOfficers: [
          for (final s in (j['salesOfficers'] as List?) ?? const [])
            if (s is Map<String, dynamic>)
              ServingSo(
                s['id'] as String,
                s['name'] as String? ?? '',
                s['startsOn'] as String? ?? '',
              ),
        ],
      );
}

/// A primary sale or collection to record: a sale has [items] and the
/// server works out its amount (sending one is refused); a collection has
/// its [amount] as the API wants it (`"250000.00"`). [soId] null lets the
/// server credit whoever served.
class NewLedgerEntry {
  const NewLedgerEntry({
    required this.distributorId,
    required this.date,
    this.amount,
    this.items = const {},
    this.soId,
    this.method,
    this.reference,
    this.note,
  });

  final String distributorId;
  final String? soId;

  /// `YYYY-MM-DD`, not after today.
  final String date;

  /// Collections only.
  final String? amount;

  /// Primary sales only: product id → quantity.
  final Map<String, int> items;

  /// Collections only: a key of [paymentMethods].
  final String? method;
  final String? reference;
  final String? note;

  Map<String, dynamic> toJson(LedgerKind kind) => {
    'distributorId': distributorId,
    'soId': ?soId,
    kind.dateField: date,
    if (kind == LedgerKind.primary)
      'items': [
        for (final e in items.entries) {'productId': e.key, 'qty': e.value},
      ]
    else ...{
      'amount': amount,
      'method': method,
    },
    'reference': ?reference,
    'note': ?note,
  };
}

/// How a balance reads: "Outstanding ৳ 1,40,000.00", or an advance when the
/// distributor has paid more than it was supplied. Sign only, no maths.
({String label, String amount, bool advance}) balance(String outstanding) {
  final s = outstanding.trim();
  final advance = s.startsWith('-') && s.replaceAll(RegExp(r'[-0.]'), '') != '';
  return (
    label: advance ? 'Advance' : 'Outstanding',
    amount: fmt.money(advance ? s.substring(1) : s.replaceFirst('-', '')),
    advance: advance,
  );
}

/// What the screen asks for: a month, and one distributor or all in scope.
class LedgerQuery {
  const LedgerQuery(this.kind, this.month, this.distributorId);
  final LedgerKind kind;
  final String month;
  final String? distributorId;

  /// `from`/`to` for the month: the 1st to the last day, or to today in the
  /// current month (dates after today can't hold records).
  ({String from, String to}) range(DateTime now) {
    final y = int.parse(month.substring(0, 4));
    final m = int.parse(month.substring(5, 7));
    final from = '$month-01';
    final today = fmt.apiDate(now);
    final lastDay = DateTime.utc(y, m + 1, 0).day.toString().padLeft(2, '0');
    final end = '$month-$lastDay';
    return (from: from, to: end.compareTo(today) > 0 ? today : end);
  }

  Map<String, dynamic> params(DateTime now) {
    final r = range(now);
    return {'from': r.from, 'to': r.to, 'distributorId': ?distributorId};
  }

  String get key => '${kind.name}.$month.${distributorId ?? 'all'}';

  @override
  bool operator ==(Object other) =>
      other is LedgerQuery &&
      other.kind == kind &&
      other.month == month &&
      other.distributorId == distributorId;

  @override
  int get hashCode => Object.hash(kind, month, distributorId);
}

class LedgerPage {
  const LedgerPage(this.rows, this.total);
  final List<LedgerEntry> rows;
  final int total;
}

class LedgerRepository {
  LedgerRepository(this._api, this._db);
  final ApiClient _api;
  final AppDatabase _db;

  static const pageSize = 50;

  /// One page of the list, newest first as the server gives it. Page 1 is
  /// kept for offline; later pages need the server.
  Future<Saved<LedgerPage>> page(LedgerQuery q, int page) async {
    Future<Map<String, dynamic>> fetch() async {
      final res = await _api.get<List<dynamic>>(
        q.kind.path,
        query: {...q.params(DateTime.now()), 'page': page, 'limit': pageSize},
      );
      return {'rows': res.data, 'total': res.meta?['total']};
    }

    LedgerPage parse(Object? j) {
      final m = j as Map<String, dynamic>;
      final rows = [
        for (final r in m['rows'] as List)
          LedgerEntry.fromJson(r as Map<String, dynamic>, q.kind),
      ];
      return LedgerPage(rows, (m['total'] as num?)?.toInt() ?? rows.length);
    }

    if (page > 1) return Saved(parse(await fetch()));
    return cachedFetch(_db, 'ledger.list.${q.key}', fetch, parse);
  }

  Future<Saved<LedgerStats>> stats(LedgerQuery q) => cachedFetch(
    _db,
    'ledger.stats.${q.key}',
    () async => (await _api.get<Map<String, dynamic>>(
      '${q.kind.path}/stats',
      query: q.params(DateTime.now()),
    )).data,
    (j) => LedgerStats.fromJson(j as Map<String, dynamic>),
  );

  /// Distributors in scope, each with its balance: every page of 100 (an
  /// Admin's scope can be larger than one page; capped at 50 pages).
  Future<Saved<List<LedgerDistributor>>> distributors() => cachedFetch(
    _db,
    'ledger.distributors',
    () async {
      final all = <dynamic>[];
      for (var page = 1; page <= 50; page++) {
        final res = await _api.get<List<dynamic>>(
          '/distributors',
          query: {'page': page, 'limit': 100},
        );
        all.addAll(res.data);
        final total = (res.meta?['total'] as num?)?.toInt();
        if (res.data.length < 100 || (total != null && all.length >= total)) {
          break;
        }
      }
      return all;
    },
    (j) => [
      for (final r in j as List)
        LedgerDistributor.fromJson(r as Map<String, dynamic>),
    ]..sort((a, b) => a.name.compareTo(b.name)),
  );

  /// The balance summed over every distributor in scope.
  Future<Saved<String>> totalOutstanding() => cachedFetch(
    _db,
    'ledger.outstanding',
    () async =>
        (await _api.get<Map<String, dynamic>>('/distributors/stats')).data,
    (j) => (j as Map<String, dynamic>)['outstanding'] as String? ?? '0.00',
  );

  /// Records it (201) and returns the record. Never queued: an amount
  /// that moves a balance is saved while the user watches.
  Future<LedgerEntry> record(LedgerKind kind, NewLedgerEntry e) async {
    final res = await _api.post<Map<String, dynamic>>(
      kind.path,
      body: e.toJson(kind),
    );
    return LedgerEntry.fromJson(res.data, kind);
  }

  Future<void> voidEntry(LedgerKind kind, String id, String reason) =>
      _api.post<Object?>('${kind.path}/$id/void', body: {'reason': reason});
}

final ledgerRepositoryProvider = Provider<LedgerRepository>(
  (ref) => LedgerRepository(
    ref.watch(apiClientProvider),
    ref.watch(databaseProvider),
  ),
);

final ledgerStatsProvider = FutureProvider.autoDispose
    .family<Saved<LedgerStats>, LedgerQuery>(
      (ref, q) => ref.watch(ledgerRepositoryProvider).stats(q),
    );

final ledgerFirstPageProvider = FutureProvider.autoDispose
    .family<Saved<LedgerPage>, LedgerQuery>(
      (ref, q) => ref.watch(ledgerRepositoryProvider).page(q, 1),
    );

final ledgerDistributorsProvider =
    FutureProvider.autoDispose<Saved<List<LedgerDistributor>>>(
      (ref) => ref.watch(ledgerRepositoryProvider).distributors(),
    );

final totalOutstandingProvider = FutureProvider.autoDispose<Saved<String>>(
  (ref) => ref.watch(ledgerRepositoryProvider).totalOutstanding(),
);
