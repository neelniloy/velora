import 'dart:convert';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/format/money_math.dart';

/// An invoice from the server (docs/api/outlets-invoices.md). The list
/// returns it without [items]; the detail includes them. Money stays as the
/// API's decimal strings: the app displays it, never recalculates it.
class Invoice {
  const Invoice({
    required this.id,
    required this.invoiceNo,
    required this.status,
    required this.invoiceDate,
    required this.soId,
    required this.soName,
    required this.takenById,
    required this.takenByName,
    required this.distributorName,
    required this.outletName,
    required this.zoneName,
    required this.areaName,
    required this.priceType,
    required this.itemCount,
    required this.subtotal,
    required this.total,
    required this.note,
    required this.clientCreatedAt,
    required this.syncedAt,
    required this.cancelReason,
    required this.cancelledByName,
    required this.cancelledAt,
    required this.items,
    this.distributorId,
    this.stockShort = false,
  });

  final String? distributorId;

  /// Accepted late although the distributor held too little (BR-12.4).
  final bool stockShort;
  final String id;
  final String invoiceNo;
  final String status; // active | cancelled
  final String invoiceDate; // YYYY-MM-DD
  final String? soId;
  final String? soName;
  final String? takenById;
  final String? takenByName;
  final String distributorName;
  final String outletName;
  final String? zoneName;
  final String? areaName;
  final String? priceType;
  final int itemCount;
  final String subtotal;
  final String total;
  final String? note;
  final DateTime? clientCreatedAt;
  final DateTime? syncedAt;
  final String? cancelReason;
  final String? cancelledByName;
  final DateTime? cancelledAt;
  final List<InvoiceItem>? items;

  bool get isCancelled => status == 'cancelled';

  /// Taken by a manager covering the SO (BR-4.1).
  bool get takenByOther =>
      takenById != null && soId != null && takenById != soId;

  factory Invoice.fromJson(Map<String, dynamic> j) {
    String? name(String key) => (j[key] as Map?)?['name'] as String?;
    String? idOf(String key) => (j[key] as Map?)?['id'] as String?;
    DateTime? at(String key) => DateTime.tryParse(j[key] as String? ?? '');
    final rawItems = j['items'] as List?;
    return Invoice(
      id: j['id'] as String,
      invoiceNo: j['invoiceNo'] as String? ?? '',
      status: j['status'] as String? ?? 'active',
      invoiceDate: j['invoiceDate'] as String? ?? '',
      distributorId: idOf('distributor'),
      stockShort: j['stockShort'] == true,
      soId: idOf('so'),
      soName: name('so'),
      takenById: idOf('takenBy'),
      takenByName: name('takenBy'),
      distributorName: name('distributor') ?? '',
      outletName: name('outlet') ?? '',
      zoneName: name('zone'),
      areaName: name('area'),
      priceType: j['priceType'] as String?,
      itemCount: (j['itemCount'] as num?)?.toInt() ?? rawItems?.length ?? 0,
      subtotal: j['subtotal'] as String? ?? j['total'] as String? ?? '0.00',
      total: j['total'] as String? ?? '0.00',
      note: j['note'] as String?,
      clientCreatedAt: at('clientCreatedAt'),
      syncedAt: at('syncedAt'),
      cancelReason: j['cancelReason'] as String?,
      cancelledByName: name('cancelledBy'),
      cancelledAt: at('cancelledAt'),
      items: rawItems == null
          ? null
          : [
              for (final i in rawItems)
                InvoiceItem.fromJson(i as Map<String, dynamic>),
            ],
    );
  }
}

class InvoiceItem {
  const InvoiceItem({
    required this.productId,
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.lineTotal,
    this.unit,
  });

  final String productId;
  final String name;
  final int qty;
  final String unitPrice;
  final String lineTotal;
  final String? unit;

  factory InvoiceItem.fromJson(Map<String, dynamic> j) => InvoiceItem(
    productId: j['productId'] as String? ?? '',
    name: j['productName'] as String? ?? '',
    qty: (j['qty'] as num?)?.toInt() ?? 0,
    unitPrice: j['unitPrice'] as String? ?? '0.00',
    lineTotal: j['lineTotal'] as String? ?? '0.00',
  );
}

/// The lines of an invoice saved on this phone, with the cached prices it
/// was estimated from. The line total is an estimate as well.
List<InvoiceItem> localItems(LocalInvoiceRow row) => [
  for (final l in (jsonDecode(row.linesJson) as List).cast<Map>())
    InvoiceItem(
      productId: l['productId'] as String,
      name: l['name'] as String,
      unit: l['unit'] as String?,
      qty: (l['qty'] as num).toInt(),
      unitPrice: l['price'] as String,
      // Estimated (the one place the app may do money maths).
      lineTotal: fromPaisa(
        toPaisa(l['price'] as String) * (l['qty'] as num).toInt(),
      ),
    ),
];

// ------------------------------------------------------------------ filter

enum DatePreset { today, yesterday, week, month, custom }

extension DatePresetLabel on DatePreset {
  String get label => switch (this) {
    DatePreset.today => 'Today',
    DatePreset.yesterday => 'Yesterday',
    DatePreset.week => '7 days',
    DatePreset.month => 'This month',
    DatePreset.custom => 'Custom',
  };
}

/// What the Invoices list shows: a date range (Asia/Dhaka business dates)
/// and an optional status.
class InvoiceFilter {
  const InvoiceFilter({
    this.preset = DatePreset.month,
    this.customFrom,
    this.customTo,
    this.status,
  });

  final DatePreset preset;

  /// `YYYY-MM-DD`, only for [DatePreset.custom].
  final String? customFrom;
  final String? customTo;

  /// null (all) | active | cancelled
  final String? status;

  InvoiceFilter copyWith({
    DatePreset? preset,
    String? customFrom,
    String? customTo,
    String? Function()? status,
  }) => InvoiceFilter(
    preset: preset ?? this.preset,
    customFrom: customFrom ?? this.customFrom,
    customTo: customTo ?? this.customTo,
    status: status != null ? status() : this.status,
  );

  /// Inclusive `from` and `to` for the API, as Dhaka dates.
  ({String from, String to}) range(DateTime now) {
    final t = fmt.toDhaka(now);
    String day(int offset) =>
        fmt.apiDate(DateTime.utc(t.year, t.month, t.day + offset, 6));
    return switch (preset) {
      DatePreset.today => (from: day(0), to: day(0)),
      DatePreset.yesterday => (from: day(-1), to: day(-1)),
      DatePreset.week => (from: day(-6), to: day(0)),
      DatePreset.month => (from: day(1 - t.day), to: day(0)),
      DatePreset.custom => (
        from: customFrom ?? day(0),
        to: customTo ?? customFrom ?? day(0),
      ),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is InvoiceFilter &&
      other.preset == preset &&
      other.customFrom == customFrom &&
      other.customTo == customTo &&
      other.status == status;

  @override
  int get hashCode => Object.hash(preset, customFrom, customTo, status);
}

// -------------------------------------------------------------- list rows

/// Where a row's state lives: on the phone only, or on the server.
enum RowState { pending, failed, active, cancelled }

/// One row of the Invoices list, from the server or from this phone.
class InvoiceRowView {
  const InvoiceRowView({
    required this.id,
    required this.outletName,
    required this.invoiceNo,
    required this.when,
    required this.date,
    required this.amount,
    required this.state,
    this.soId,
    this.soName,
    this.distributorName,
    this.stockShort = false,
  });

  final String id;
  final String outletName;
  final String? invoiceNo;
  final DateTime? when;
  final String date; // YYYY-MM-DD
  final String amount;
  final RowState state;
  final String? soId;
  final String? soName;
  final String? distributorName;

  /// Shows the "Short stock" tag. Not on a cancelled one: its goods are
  /// back.
  final bool stockShort;

  /// Not priced by the server yet: the amount is an estimate.
  bool get isEstimate => state == RowState.pending || state == RowState.failed;

  factory InvoiceRowView.fromInvoice(Invoice i) => InvoiceRowView(
    id: i.id,
    outletName: i.outletName,
    invoiceNo: i.invoiceNo,
    when: i.clientCreatedAt,
    date: i.invoiceDate,
    amount: i.total,
    state: i.isCancelled ? RowState.cancelled : RowState.active,
    soId: i.soId,
    soName: i.soName,
    distributorName: i.distributorName,
    stockShort: i.stockShort && !i.isCancelled,
  );

  factory InvoiceRowView.fromLocal(LocalInvoiceRow r) => InvoiceRowView(
    id: r.id,
    outletName: r.outletName,
    invoiceNo: r.invoiceNo,
    when: r.clientCreatedAt,
    date: fmt.apiDate(r.clientCreatedAt),
    amount: r.total,
    state: switch (r.syncStatus) {
      'failed' => RowState.failed,
      'synced' => RowState.active,
      _ => RowState.pending,
    },
    distributorName: r.distributorName,
    stockShort: r.stockShort && r.syncStatus == 'synced',
  );

  /// The server's search rule (`GET /invoices?search=`): invoice number,
  /// outlet, distributor or SO name; case-insensitive, contains.
  bool matches(String query) {
    final q = normalizeInvoiceSearch(query).toLowerCase();
    if (q.isEmpty) return true;
    return outletName.toLowerCase().contains(q) ||
        (invoiceNo?.toLowerCase().contains(q) ?? false) ||
        (distributorName?.toLowerCase().contains(q) ?? false) ||
        (soName?.toLowerCase().contains(q) ?? false);
  }
}

/// The search as sent to the server: trimmed, at most 100 characters.
String normalizeInvoiceSearch(String s) {
  final t = s.trim();
  return t.length > 100 ? t.substring(0, 100) : t;
}

/// The list as shown (outlets-invoices.md "History"): this phone's unsent
/// invoices first, then the server's. With no server copy ([remote] null,
/// offline), invoices this phone has already synced stand in for it.
/// Everything is limited to the filter's dates and status and the search.
///
/// [remoteSearch] is the search [remote] was loaded with: when it is the
/// current [search], the server has already searched every page and its
/// rows are kept as they are; otherwise (still typing, or an older answer)
/// they are searched here until the server's answer arrives.
List<InvoiceRowView> mergeInvoiceRows({
  required List<LocalInvoiceRow> local,
  required List<Invoice>? remote,
  required InvoiceFilter filter,
  required String userId,
  String search = '',
  String remoteSearch = '',
  DateTime? now,
}) {
  final serverSearched =
      normalizeInvoiceSearch(search) == normalizeInvoiceSearch(remoteSearch);
  final r = filter.range(now ?? DateTime.now());
  bool inRange(String d) => d.compareTo(r.from) >= 0 && d.compareTo(r.to) <= 0;
  bool statusOk(RowState s) => switch (filter.status) {
    'active' => s != RowState.cancelled,
    'cancelled' => s == RowState.cancelled,
    _ => true,
  };

  final mine = [
    for (final l in local)
      if (l.userId == userId) InvoiceRowView.fromLocal(l),
  ];
  final unsent = mine.where((v) => v.isEstimate);
  final serverRows = remote == null
      ? mine.where((v) => !v.isEstimate)
      : remote.map(InvoiceRowView.fromInvoice);
  final unsentIds = {for (final v in unsent) v.id};

  return [
    ...unsent.where((v) => v.matches(search)),
    ...serverRows.where(
      (v) =>
          !unsentIds.contains(v.id) &&
          ((remote != null && serverSearched) || v.matches(search)),
    ),
  ].where((v) => inRange(v.date) && statusOk(v.state)).toList();
}
