import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/format/format.dart' as f;
import 'package:velora/features/invoices/data/invoice_models.dart';

const _me = 'user-1';

// 11/12/2026, 2:00 am in Dhaka (UTC+6) is still 10/12 in UTC.
final _now = DateTime.utc(2026, 12, 10, 20);

Invoice _server(String id, String date, {String status = 'active'}) =>
    Invoice.fromJson({
      'id': id,
      'invoiceNo': 'INV-$id',
      'status': status,
      'invoiceDate': date,
      'outlet': {'id': 'o', 'name': 'Outlet $id'},
      'distributor': {'id': 'd', 'name': 'ABC Traders'},
      'total': '100.00',
      'itemCount': 1,
    });

LocalInvoiceRow _local(
  String id,
  DateTime at, {
  String sync = 'pending',
  String user = _me,
}) => LocalInvoiceRow(
  id: id,
  userId: user,
  distributorId: 'd',
  distributorName: 'ABC Traders',
  outletId: 'o',
  outletName: 'Local $id',
  clientCreatedAt: at,
  note: null,
  linesJson: jsonEncode([
    {
      'productId': 'p',
      'name': 'Choco',
      'unit': 'pcs',
      'price': '12.50',
      'qty': 3,
    },
  ]),
  itemCount: 1,
  total: '37.50',
  syncStatus: sync,
  invoiceNo: sync == 'synced' ? 'INV-$id' : null,
  errorMessage: null,
  stockShort: false,
);

void main() {
  setUpAll(f.initFormats);

  group('InvoiceFilter.range uses Dhaka dates', () {
    test('today and yesterday', () {
      expect(const InvoiceFilter(preset: DatePreset.today).range(_now), (
        from: '2026-12-11',
        to: '2026-12-11',
      ));
      expect(const InvoiceFilter(preset: DatePreset.yesterday).range(_now), (
        from: '2026-12-10',
        to: '2026-12-10',
      ));
    });

    test('7 days and this month', () {
      expect(const InvoiceFilter(preset: DatePreset.week).range(_now), (
        from: '2026-12-05',
        to: '2026-12-11',
      ));
      expect(const InvoiceFilter().range(_now), (
        from: '2026-12-01',
        to: '2026-12-11',
      ));
    });

    test('yesterday crosses a month and a year', () {
      final jan1 = DateTime.utc(2027, 1, 1, 3); // 9 am in Dhaka
      expect(const InvoiceFilter(preset: DatePreset.yesterday).range(jan1), (
        from: '2026-12-31',
        to: '2026-12-31',
      ));
    });

    test('custom', () {
      expect(
        const InvoiceFilter(
          preset: DatePreset.custom,
          customFrom: '2026-11-03',
          customTo: '2026-11-09',
        ).range(_now),
        (from: '2026-11-03', to: '2026-11-09'),
      );
    });
  });

  test('Invoice.fromJson reads the detail with items', () {
    final i = Invoice.fromJson({
      'id': 'a',
      'invoiceNo': 'INV-2612-000123',
      'status': 'cancelled',
      'invoiceDate': '2026-12-10',
      'so': {'id': 's', 'name': 'Arif Hossain'},
      'takenBy': {'id': 'm', 'name': 'Rakibul Islam'},
      'distributor': {'id': 'd', 'name': 'ABC Traders'},
      'outlet': {'id': 'o', 'name': 'Mayer Doa Store'},
      'area': null,
      'priceType': 'TP',
      'items': [
        {
          'productId': 'p',
          'productName': 'Choco Cream 100g',
          'unitPrice': '108.00',
          'qty': 12,
          'lineTotal': '1296.00',
        },
      ],
      'itemCount': 1,
      'subtotal': '1296.00',
      'total': '1296.00',
      'clientCreatedAt': '2026-12-10T05:12:44.000Z',
      'cancelReason': 'Wrong outlet',
      'cancelledBy': {'id': 'x', 'name': 'Farhana Rahman'},
      'cancelledAt': '2026-12-10T08:00:00.000Z',
    });
    expect(i.isCancelled, isTrue);
    expect(i.takenByOther, isTrue);
    expect(i.areaName, isNull);
    expect(i.items!.single.name, 'Choco Cream 100g');
    expect(i.items!.single.lineTotal, '1296.00');
    expect(i.cancelledByName, 'Farhana Rahman');
  });

  test('local lines carry an estimated line total', () {
    final items = localItems(_local('a', _now));
    expect(items.single.qty, 3);
    expect(items.single.lineTotal, '37.50');
  });

  group('mergeInvoiceRows', () {
    final today = DateTime.utc(2026, 12, 11, 4);
    final lastWeek = DateTime.utc(2026, 12, 2, 4);

    test("unsent invoices come first, then the server's", () {
      final rows = mergeInvoiceRows(
        local: [
          _local('p', today),
          _local('s', today, sync: 'synced'),
        ],
        remote: [_server('s', '2026-12-11'), _server('t', '2026-12-11')],
        filter: const InvoiceFilter(preset: DatePreset.today),
        userId: _me,
        now: _now,
      );
      expect(rows.map((r) => r.id), ['p', 's', 't']);
      expect(rows.first.isEstimate, isTrue);
      expect(rows[1].outletName, 'Outlet s'); // the server's copy wins
    });

    test('offline, synced local invoices stand in for the server', () {
      final rows = mergeInvoiceRows(
        local: [
          _local('s', today, sync: 'synced'),
          _local('old', lastWeek, sync: 'synced'),
          _local('f', today, sync: 'failed'),
        ],
        remote: null,
        filter: const InvoiceFilter(preset: DatePreset.today),
        userId: _me,
        now: _now,
      );
      expect(rows.map((r) => r.id), ['f', 's']);
      expect(rows.first.state, RowState.failed);
    });

    test("another user's local invoices are never shown", () {
      final rows = mergeInvoiceRows(
        local: [_local('x', today, user: 'someone-else')],
        remote: const [],
        filter: const InvoiceFilter(),
        userId: _me,
        now: _now,
      );
      expect(rows, isEmpty);
    });

    test('the cancelled filter hides unsent invoices', () {
      final rows = mergeInvoiceRows(
        local: [_local('p', today)],
        remote: [_server('c', '2026-12-11', status: 'cancelled')],
        filter: const InvoiceFilter(status: 'cancelled'),
        userId: _me,
        now: _now,
      );
      expect(rows.map((r) => r.id), ['c']);
    });

    test('search matches outlet name and invoice number', () {
      List<String> find(String q) => mergeInvoiceRows(
        local: [_local('p', today)],
        remote: [_server('77', '2026-12-11')],
        filter: const InvoiceFilter(),
        userId: _me,
        search: q,
        now: _now,
      ).map((r) => r.id).toList();
      expect(find('local'), ['p']);
      expect(find('inv-77'), ['77']);
      expect(find('nothing'), isEmpty);
    });

    test('search also matches the distributor name', () {
      final rows = mergeInvoiceRows(
        local: [_local('p', today)],
        remote: [_server('77', '2026-12-11')],
        filter: const InvoiceFilter(),
        userId: _me,
        search: 'abc trad',
        now: _now,
      );
      expect(rows.map((r) => r.id), ['p', '77']);
    });

    test("the server's answer for this search is kept as it is", () {
      // The server matched '77' on something the row doesn't carry.
      List<String> find(String remoteSearch) => mergeInvoiceRows(
        local: [_local('p', today)],
        remote: [_server('77', '2026-12-11')],
        filter: const InvoiceFilter(),
        userId: _me,
        search: ' Karim ',
        remoteSearch: remoteSearch,
        now: _now,
      ).map((r) => r.id).toList();
      expect(find('Karim'), ['77']); // unsent ones are still searched here
      expect(find(''), isEmpty); // older rows: searched here meanwhile
    });

    test('offline, the search runs on this phone', () {
      final rows = mergeInvoiceRows(
        local: [
          _local('s', today, sync: 'synced'),
          _local('t', today, sync: 'synced'),
        ],
        remote: null,
        filter: const InvoiceFilter(),
        userId: _me,
        search: 'local s',
        remoteSearch: 'local s',
        now: _now,
      );
      expect(rows.map((r) => r.id), ['s']);
    });

    test('the search sent is trimmed and at most 100 characters', () {
      expect(normalizeInvoiceSearch('  inv-1 '), 'inv-1');
      expect(normalizeInvoiceSearch('x' * 150), hasLength(100));
    });
  });
}
