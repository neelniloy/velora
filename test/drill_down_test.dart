import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/reports/data/drill_down.dart';
import 'package:velora/features/reports/ui/drill_down_screen.dart';

import 'support/fake_server.dart';

Map<String, Object?> _rows(
  List<(String?, String, int, String)> rows,
  String total,
) => {
  'data': {
    'rows': [
      for (final (id, name, count, amount) in rows)
        {
          'key': id == null ? null : {'id': id, 'name': name},
          'count': count,
          'amount': amount,
        },
    ],
    'totalCount': rows.fold<int>(0, (n, r) => n + r.$3),
    'totalAmount': total,
  },
};

void main() {
  setUpAll(fmt.initFormats);
  const p = (from: '2026-12-01', to: '2026-12-11');

  test('each tap narrows the next query; metric and dates stay', () {
    expect(salesQuery(Metric.secondary, p, const []), {
      'metric': 'secondary',
      'groupBy': 'zone',
      'from': '2026-12-01',
      'to': '2026-12-11',
    });
    const crumbs = [
      Crumb(Level.zone, 'z1', 'Dhaka'),
      Crumb(Level.distributor, 'd1', 'Rahman Enterprise'),
    ];
    expect(salesQuery(Metric.collection, p, crumbs), {
      'metric': 'collection',
      'groupBy': 'so',
      'from': '2026-12-01',
      'to': '2026-12-11',
      'zoneId': 'z1',
      'distributorId': 'd1',
    });
    expect(
      levelAfter(const [...crumbs, Crumb(Level.so, 's1', 'Arif')]),
      Level.records,
    );
  });

  test('share of the total in whole paisa, two decimals', () {
    expect(shareOf('74.05', '100.00')!.pct, '74.05');
    expect(shareOf('1', '3')!.pct, '33.33');
    expect(shareOf('0.00', '5.00')!.pct, '0.00');
    expect(shareOf('5.00', '5.00')!.fraction, 1.0);
    expect(shareOf('1.00', '0.00'), isNull);
  });

  test('a month runs to today while it is the current one', () {
    expect(monthPeriod('2026-12', now: DateTime(2026, 12, 11, 12)), (
      from: '2026-12-01',
      to: '2026-12-11',
    ));
    expect(monthPeriod('2026-11', now: DateTime(2026, 12, 11, 12)), (
      from: '2026-11-01',
      to: '2026-11-30',
    ));
    expect(monthPeriod('2024-02', now: DateTime(2026, 12, 11, 12)), (
      from: '2024-02-01',
      to: '2024-02-29',
    ));
  });

  testWidgets('zone › distributor › SO › invoices, and back up', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final server = FakeServer((o) {
      final q = o.queryParameters;
      if (o.path == '/reports/sales') {
        return switch (q['groupBy']) {
          'zone' => (
            200,
            _rows([
              ('z1', 'Dhaka', 3, '300.00'),
              ('z2', 'Chattogram', 1, '100.00'),
            ], '400.00'),
          ),
          'distributor' => (
            200,
            _rows([('d1', 'Rahman Enterprise', 3, '300.00')], '300.00'),
          ),
          _ => (
            200,
            _rows([
              ('s1', 'Arif Hossain', 2, '250.00'),
              (null, '', 1, '50.00'),
            ], '300.00'),
          ),
        };
      }
      if (o.path == '/invoices') {
        return (
          200,
          {
            'data': [
              {
                'id': 'i1',
                'invoiceNo': 'INV-2612-000001',
                'invoiceDate': '2026-12-10',
                'outlet': {'id': 'o1', 'name': 'Karim Store'},
                'distributor': {'id': 'd1', 'name': 'Rahman Enterprise'},
                'so': {'id': 's1', 'name': 'Arif Hossain'},
                'total': '250.00',
                'status': 'active',
              },
            ],
            'meta': {'total': 1},
          },
        );
      }
      return (404, null);
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: const MaterialApp(home: DrillDownScreen(period: p)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Dhaka'), findsOneWidget);
    expect(find.textContaining('75.00%'), findsOneWidget);

    await tester.tap(find.text('Dhaka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rahman Enterprise'));
    await tester.pumpAndSettle();
    expect(find.text('Not credited to a sales officer'), findsOneWidget);
    // The uncredited row goes nowhere.
    await tester.tap(find.text('Not credited to a sales officer'));
    await tester.pumpAndSettle();
    expect(server.calls.last.queryParameters['groupBy'], 'so');

    await tester.tap(find.text('Arif Hossain'));
    await tester.pumpAndSettle();
    final inv = server.calls.last;
    expect(inv.path, '/invoices');
    expect(inv.queryParameters, containsPair('soId', 's1'));
    expect(inv.queryParameters, containsPair('distributorId', 'd1'));
    expect(inv.queryParameters, containsPair('from', '2026-12-01'));
    expect(find.text('Karim Store'), findsOneWidget);

    // The breadcrumb jumps back to the top.
    await tester.ensureVisible(find.text('All zones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All zones'));
    await tester.pumpAndSettle();
    expect(find.text('Chattogram'), findsOneWidget);
  });
}
