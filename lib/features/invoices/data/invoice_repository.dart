import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/db/app_database.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import '../../auth/session_controller.dart';
import 'invoice_models.dart';

/// Server side of invoice history (docs/api/outlets-invoices.md):
/// list, detail, PDF and cancel. Saving lives in `OrderRepository`.
class InvoiceRepository {
  InvoiceRepository(this._api);
  final ApiClient _api;

  static const pageSize = 20;

  /// One page, newest first, without items. Returns the rows and the total.
  /// [search] is searched on the server, across every page.
  Future<({List<Invoice> rows, int total})> list({
    required InvoiceFilter filter,
    int page = 1,
    String search = '',
    DateTime? now,
  }) async {
    final r = filter.range(now ?? DateTime.now());
    final q = normalizeInvoiceSearch(search);
    final res = await _api.get<List<dynamic>>(
      '/invoices',
      query: {
        'from': r.from,
        'to': r.to,
        'status': filter.status,
        if (q.isNotEmpty) 'search': q,
        'page': page,
        'limit': pageSize,
      },
    );
    final rows = [
      for (final j in res.data) Invoice.fromJson(j as Map<String, dynamic>),
    ];
    final total = (res.meta?['total'] as num?)?.toInt() ?? rows.length;
    return (rows: rows, total: total);
  }

  /// The latest invoices of one outlet, any date (outlet detail).
  Future<List<Invoice>> forOutlet(String outletId, {int limit = 10}) async {
    final res = await _api.get<List<dynamic>>(
      '/invoices',
      query: {'outletId': outletId, 'page': 1, 'limit': limit},
    );
    return [
      for (final j in res.data) Invoice.fromJson(j as Map<String, dynamic>),
    ];
  }

  Future<Invoice> detail(String id) async {
    final res = await _api.get<Map<String, dynamic>>('/invoices/$id');
    return Invoice.fromJson(res.data);
  }

  Future<Invoice> cancel(String id, String reason) async {
    final res = await _api.post<Map<String, dynamic>>(
      '/invoices/$id/cancel',
      body: {'reason': reason.trim()},
    );
    return Invoice.fromJson(res.data);
  }

  /// Downloads the PDF to a temp file for the share sheet.
  Future<File> downloadPdf(Invoice invoice) async {
    final bytes = await _api.bytes('/invoices/${invoice.id}/pdf');
    final dir = await getTemporaryDirectory();
    final name = invoice.invoiceNo.isEmpty ? invoice.id : invoice.invoiceNo;
    final file = File('${dir.path}/$name.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}

final invoiceRepositoryProvider = Provider<InvoiceRepository>(
  (ref) => InvoiceRepository(ref.watch(apiClientProvider)),
);

/// The Invoices tab's filter. Home sets it (e.g. Today) before switching tab.
final invoiceFilterProvider =
    NotifierProvider<InvoiceFilterController, InvoiceFilter>(
      InvoiceFilterController.new,
    );

class InvoiceFilterController extends Notifier<InvoiceFilter> {
  @override
  InvoiceFilter build() {
    ref.watch(currentUserIdProvider);
    return const InvoiceFilter();
  }

  void set(InvoiceFilter f) => state = f;
}

/// The Invoices tab's search, once typing has paused: the list reloads
/// from the server with it.
final invoiceSearchProvider = NotifierProvider<InvoiceSearchController, String>(
  InvoiceSearchController.new,
);

class InvoiceSearchController extends Notifier<String> {
  @override
  String build() {
    ref.watch(currentUserIdProvider);
    return '';
  }

  void set(String q) {
    final n = normalizeInvoiceSearch(q);
    if (n != state) state = n;
  }
}

// -------------------------------------------------------------- the list

class InvoiceListState {
  const InvoiceListState({
    this.rows,
    this.total = 0,
    this.page = 0,
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.search = '',
  });

  /// The server's rows loaded so far; null when it couldn't be reached.
  final List<Invoice>? rows;
  final int total;
  final int page;
  final bool loading;
  final bool loadingMore;
  final Object? error;

  /// The search [rows] were loaded with.
  final String search;

  bool get hasMore => rows != null && rows!.length < total;

  /// Couldn't reach the server: the list falls back to this phone's copy.
  bool get offline =>
      rows == null &&
      error is ApiException &&
      (error as ApiException).isRetryable;
}

/// Pages of `GET /invoices` for the current filter. A newer load wins over
/// one still in flight.
final invoiceListProvider =
    NotifierProvider<InvoiceListController, InvoiceListState>(
      InvoiceListController.new,
    );

class InvoiceListController extends Notifier<InvoiceListState> {
  int _generation = 0;

  @override
  InvoiceListState build() {
    ref.watch(currentUserIdProvider);
    ref.watch(invoiceFilterProvider);
    // A new search keeps the rows shown until the server answers.
    ref.listen(invoiceSearchProvider, (_, _) => reload());
    Future.microtask(reload);
    return const InvoiceListState(loading: true);
  }

  Future<void> reload() async {
    final gen = ++_generation;
    final filter = ref.read(invoiceFilterProvider);
    final search = ref.read(invoiceSearchProvider);
    state = InvoiceListState(
      rows: state.rows,
      total: state.total,
      page: state.page,
      loading: true,
      search: state.search,
    );
    try {
      final r = await ref
          .read(invoiceRepositoryProvider)
          .list(filter: filter, search: search);
      if (gen != _generation) return;
      state = InvoiceListState(
        rows: r.rows,
        total: r.total,
        page: 1,
        search: search,
      );
    } catch (e) {
      if (gen != _generation) return;
      state = InvoiceListState(error: e);
    }
  }

  Future<void> loadMore() async {
    final s = state;
    if (!s.hasMore || s.loading || s.loadingMore) return;
    final gen = _generation;
    final filter = ref.read(invoiceFilterProvider);
    state = InvoiceListState(
      rows: s.rows,
      total: s.total,
      page: s.page,
      loadingMore: true,
      search: s.search,
    );
    try {
      final r = await ref
          .read(invoiceRepositoryProvider)
          .list(filter: filter, page: s.page + 1, search: s.search);
      if (gen != _generation) return;
      final seen = {for (final i in s.rows!) i.id};
      state = InvoiceListState(
        rows: [...s.rows!, ...r.rows.where((i) => !seen.contains(i.id))],
        total: r.total,
        page: s.page + 1,
        search: s.search,
      );
    } catch (e) {
      if (gen != _generation) return;
      // Keep what's shown; the footer offers a retry.
      state = InvoiceListState(
        rows: s.rows,
        total: s.total,
        page: s.page,
        error: e,
        search: s.search,
      );
    }
  }
}

// ------------------------------------------------------------- the detail

final invoiceDetailProvider = FutureProvider.autoDispose
    .family<Invoice, String>(
      (ref, id) => ref.watch(invoiceRepositoryProvider).detail(id),
    );

/// This phone's copy of an invoice, if it was taken here.
final localInvoiceProvider = StreamProvider.autoDispose
    .family<LocalInvoiceRow?, String>((ref, id) {
      final db = ref.watch(databaseProvider);
      return (db.select(
        db.localInvoices,
      )..where((i) => i.id.equals(id))).watchSingleOrNull();
    });
