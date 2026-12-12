import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:drift/drift.dart' show Value;
import 'package:velora/features/distributors/ui/distributor_detail_screen.dart';
import 'package:velora/features/distributors/ui/distributors_screen.dart';
import 'package:velora/features/products/ui/products_screen.dart';
import 'package:velora/core/widgets/soft.dart';

import 'support/fake_server.dart';

class _Admin extends SessionController {
  @override
  SessionState build() => SignedIn(
    Me.fromJson({
      'id': 'me',
      'name': 'Farhana Rahman',
      'phone': '01711000009',
      'email': null,
      'role': {'id': 'r90', 'name': 'Admin', 'level': 90},
      'permissions': ['users.view', 'distributors.manage', 'products.view'],
      'reportsTo': null,
      'scope': {'zones': [], 'areas': []},
      'distributors': [],
      'tracking': {
        'enabled': false,
        'workDays': [6, 7, 1, 2, 3, 4],
        'workStart': '09:00',
        'workEnd': '18:00',
        'inactivityMinutes': 20,
        'radiusM': 50,
        'pingIntervalS': 60,
      },
      'mustChangePassword': false,
      'twoFactor': {
        'required': false,
        'enabled': false,
        'skipped': false,
        'recoveryCodesLeft': 0,
      },
      'sessionExpiresAt': null,
      'serverTime': null,
    }),
  );
}

Map<String, Object?> _d(int i, {bool active = true}) => {
  'id': 'd$i',
  'name': 'Trader ${i.toString().padLeft(2, '0')}',
  'code': 'D-$i',
  'zone': {'id': 'z1', 'name': 'Dhaka'},
  'area': {'id': 'a1', 'name': 'Mirpur'},
  'ownerName': 'Mr. Abul',
  'phone': '01811000000',
  'address': 'Ring Road, Dhaka',
  'isActive': active,
  'salesOfficers': [
    {
      'id': 'so1',
      'name': 'Shakil Ahmed',
      'phone': '01923768540',
      'startsOn': '2026-12-01',
    },
  ],
  'outstanding': '140000.00',
};

void main() {
  setUpAll(fmt.initFormats);

  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<FakeServer> pump(
    WidgetTester tester,
    Widget home,
    (int, Object?) Function(RequestOptions) h, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final server = FakeServer(h);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sessionProvider.overrideWith(_Admin.new),
          databaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: MaterialApp(
          home: home,
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return server;
  }

  (int, Object?) distributors(RequestOptions o) {
    final all = [for (var i = 0; i < 55; i++) _d(i), _d(90, active: false)];
    final q = o.queryParameters;
    final active = q['isActive'];
    final search = (q['search'] as String? ?? '').toLowerCase();
    final match = [
      for (final d in all)
        if ((active == null || d['isActive'] == active) &&
            (d['name'] as String).toLowerCase().contains(search))
          d,
    ];
    if (o.path == '/distributors/stats') {
      final n = match.where((d) => d['isActive'] == true).length;
      return (
        200,
        {
          'data': {
            'count': match.length,
            'active': n,
            'inactive': match.length - n,
            'outstanding': '0.00',
          },
        },
      );
    }
    if (o.path == '/distributors/d3/summary') {
      return (
        200,
        {
          'data': {
            'month': '2026-12',
            'primarySales': '540000.00',
            'secondarySales': '312500.00',
            'collection': '400000.00',
            'outstanding': '140000.00',
          },
        },
      );
    }
    if (o.path == '/distributors/d3') {
      return (200, {'data': (_d(3)..remove('outstanding'))});
    }
    final page = (q['page'] as int?) ?? 1;
    final rows = match.skip((page - 1) * 50).take(50).toList();
    return (
      200,
      {
        'data': rows,
        'meta': {'total': match.length},
      },
    );
  }

  for (final scale in [1.0, 1.4]) {
    testWidgets('distributors: active first, Show more, search at $scale×', (
      tester,
    ) async {
      final s = await pump(
        tester,
        const DistributorsScreen(),
        distributors,
        scale: scale,
      );
      expect(find.text('Trader 00'), findsOneWidget);
      expect(
        s.calls
            .firstWhere((c) => c.path == '/distributors')
            .queryParameters['isActive'],
        true,
      );
      final more = find.text('Show more (5 left)');
      await tester.scrollUntilVisible(
        more,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Trader 54'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Show more'), findsNothing);

      await tester.scrollUntilVisible(
        find.byType(TextField),
        -400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byType(TextField), 'trader 07');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Trader 07'), findsOneWidget);
      expect(find.text('Trader 00'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('distributor detail: contact, month totals, SOs at $scale×', (
      tester,
    ) async {
      await pump(
        tester,
        const DistributorDetailScreen(id: 'd3'),
        distributors,
        scale: scale,
      );
      expect(find.text('Trader 03'), findsOneWidget);
      expect(find.text('Mr. Abul'), findsOneWidget);
      expect(find.text('Call'), findsOneWidget);
      expect(find.textContaining('5,40,000'), findsOneWidget);
      expect(find.textContaining('1,40,000'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Shakil Ahmed'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final scale in [1.0, 1.4]) {
    testWidgets('products: from the offline catalog, category and search at '
        '$scale×', (tester) async {
      await tester.runAsync(
        () => db.batch((b) {
          b.insertAll(db.categories, [
            CategoriesCompanion.insert(id: 'c1', name: 'Biscuits'),
            CategoriesCompanion.insert(
              id: 'c2',
              name: 'Noodles',
              sortOrder: const Value(1),
            ),
          ]);
          b.insertAll(db.products, [
            ProductsCompanion.insert(
              id: 'p1',
              name: 'Choco Cream 100g',
              brand: const Value('Olympic'),
              sku: const Value('CC-100'),
              unit: 'pcs',
              categoryId: 'c1',
              categoryName: 'Biscuits',
              mrp: '120.00',
              invoicePrice: '108.00',
            ),
            ProductsCompanion.insert(
              id: 'p2',
              name: 'Masala Noodles',
              unit: 'pack',
              categoryId: 'c2',
              categoryName: 'Noodles',
              mrp: '25.00',
              invoicePrice: '22.50',
            ),
          ]);
        }),
      );
      final s = await pump(
        tester,
        const ProductsScreen(),
        (_) => (500, null),
        scale: scale,
      );
      expect(find.text('Choco Cream 100g'), findsOneWidget);
      expect(find.textContaining('108.00'), findsOneWidget);
      expect(find.textContaining('MRP ৳'), findsWidgets);
      expect(s.calls, isEmpty);

      await tester.ensureVisible(find.widgetWithText(PillChip, 'Noodles'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PillChip, 'Noodles'));
      await tester.pumpAndSettle();
      expect(find.text('Choco Cream 100g'), findsNothing);
      expect(find.text('Masala Noodles'), findsOneWidget);

      await tester.ensureVisible(find.widgetWithText(PillChip, 'All'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PillChip, 'All'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'cc-100');
      await tester.pumpAndSettle();
      expect(find.text('Choco Cream 100g'), findsOneWidget);
      expect(find.text('Masala Noodles'), findsNothing);
      expect(tester.takeException(), isNull);
      // Drift closes its streams on a zero timer: let it run.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    });
  }
}
