import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/format/money_math.dart' show normalizePct;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/products/ui/product_form_screen.dart';
import 'package:velora/features/products/ui/products_screen.dart';

import 'support/fake_server.dart';

Me _me(List<String> permissions) => Me.fromJson({
  'id': 'me',
  'name': 'Farhana Rahman',
  'phone': '01711000009',
  'email': null,
  'role': {'id': 'r90', 'name': 'Admin', 'level': 90},
  'permissions': permissions,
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
});

class _Admin extends SessionController {
  @override
  SessionState build() => SignedIn(_me(['products.view', 'products.manage']));
}

class _Viewer extends SessionController {
  @override
  SessionState build() => SignedIn(_me(['products.view']));
}

Map<String, Object?> _product({
  String id = 'p1',
  bool active = true,
  String? brand = 'Olympic',
}) => {
  'id': id,
  'name': id == 'p1' ? 'Choco Cream 100g' : 'Old Wafer',
  'brand': brand,
  'sku': 'CC-100',
  'unit': 'pcs',
  'category': {'id': 'c1', 'name': 'Biscuits'},
  'mrp': '120.00',
  'tpPctOverride': null,
  'dpPctOverride': '15.00',
  'tpPct': '10.00',
  'dpPct': '15.00',
  'tp': '108.00',
  'dp': '102.00',
  'invoicePrice': '108.00',
  'isActive': active,
};

class _World {
  (int, Object?)? answer;
  final writes = <RequestOptions>[];

  (int, Object?) handle(RequestOptions o) {
    if (o.method != 'GET') {
      writes.add(o);
      if (answer != null) return answer!;
      return (o.method == 'POST' ? 201 : 200, {'data': _product()});
    }
    return switch (o.path) {
      '/products/p1' => (200, {'data': _product()}),
      '/products/p9' => (200, {'data': _product(id: 'p9', active: false)}),
      '/products' => (
        200,
        {
          'data': [_product(id: 'p9', active: false)],
          'meta': {'total': 1},
        },
      ),
      '/settings/pricing' => (
        200,
        {
          'data': {
            'tpPct': '10.00',
            'dpPct': '15.00',
            'invoicePriceType': 'TP',
          },
        },
      ),
      _ => (404, null),
    };
  }
}

void main() {
  setUpAll(fmt.initFormats);
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('percentages: 0 to 100, up to 2 decimals', () {
    expect(normalizePct('10'), '10.00');
    expect(normalizePct('7.5'), '7.50');
    expect(normalizePct('100'), '100.00');
    expect(normalizePct('100.01'), isNull);
    expect(normalizePct('150'), isNull);
    expect(normalizePct(''), isNull);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  Future<void> pump(
    WidgetTester tester,
    _World world, {
    SessionController Function() session = _Admin.new,
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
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
        ]);
      }),
    );
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = FakeServer(world.handle);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sessionProvider.overrideWith(session),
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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const ProductsScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  Finder input(String label) => find.descendant(
    of: find
        .ancestor(of: find.text(label), matching: find.byType(Column))
        .first,
    matching: find.byType(TextField),
  );

  Finder scrollable() => find
      .descendant(
        of: find.byType(ProductFormScreen),
        matching: find.byType(Scrollable),
      )
      .first;

  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.scrollUntilVisible(
      find.text(label),
      120,
      scrollable: scrollable(),
    );
    await tester.enterText(input(label), text);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(FilledButton, label));
    await settle(tester);
  }

  testWidgets('without products.manage: a plain price list', (tester) async {
    await pump(tester, _World(), session: _Viewer.new);
    expect(find.byTooltip('Add product'), findsNothing);
    expect(find.text('See inactive products'), findsNothing);
    await tester.tap(find.text('Choco Cream 100g'));
    await settle(tester);
    expect(find.byType(ProductFormScreen), findsNothing);
    await unmount(tester);
  });

  testWidgets('add a product: checks, then every field sent', (tester) async {
    final world = _World();
    await pump(tester, world);
    await tester.tap(find.byTooltip('Add product'));
    await settle(tester);
    expect(find.text('New product'), findsOneWidget);
    expect(find.text('Blank uses the global 10.00 %.'), findsOneWidget);

    await save(tester, 'Add product');
    expect(find.text('Pick a category.'), findsOneWidget);
    expect(find.text('Enter the name.'), findsOneWidget);
    expect(world.writes, isEmpty);

    await tester.tap(find.text('Pick a category'));
    await settle(tester);
    await tester.tap(find.text('Noodles'));
    await settle(tester);
    await type(tester, 'Name', ' Masala Noodles ');
    await type(tester, 'Unit', 'pack');
    await type(tester, 'MRP', '25');
    await type(tester, 'TP % below MRP (optional)', '150');
    await save(tester, 'Add product');
    expect(find.text('Enter 0 to 100, up to 2 decimals.'), findsOneWidget);
    expect(world.writes, isEmpty);

    await type(tester, 'TP % below MRP (optional)', '7.5');
    await save(tester, 'Add product');
    expect(world.writes.single.method, 'POST');
    expect(world.writes.single.data, {
      'categoryId': 'c2',
      'name': 'Masala Noodles',
      'brand': null,
      'sku': null,
      'unit': 'pack',
      'mrp': '25.00',
      'tpPctOverride': '7.50',
      'dpPctOverride': null,
    });
    expect(find.byType(ProductFormScreen), findsNothing);
    await unmount(tester);
  });

  testWidgets('edit: only the changes, asks before a price change', (
    tester,
  ) async {
    final world = _World();
    await pump(tester, world);
    await tester.tap(find.text('Choco Cream 100g'));
    await settle(tester);
    expect(find.text('Edit product'), findsOneWidget);
    expect(find.textContaining('Invoices use ৳'), findsOneWidget);

    // Nothing changed: closes, nothing sent.
    await save(tester, 'Save product');
    expect(world.writes, isEmpty);
    expect(find.byType(ProductFormScreen), findsNothing);

    await tester.tap(find.text('Choco Cream 100g'));
    await settle(tester);
    await type(tester, 'Brand (optional)', '');
    await type(tester, 'MRP', '125');
    await save(tester, 'Save product');
    expect(
      find.textContaining('New invoices use the new price'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(world.writes.single.method, 'PATCH');
    expect(world.writes.single.path, '/products/p1');
    expect(world.writes.single.data, {'brand': null, 'mrp': '125.00'});
    expect(find.text('Choco Cream 100g saved'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('edit: a taken SKU shows on its field', (tester) async {
    final world = _World()
      ..answer = (
        409,
        {
          'error': {
            'code': 'CONFLICT',
            'message': 'SKU taken',
            'details': [
              {'field': 'sku', 'message': 'SKU already used'},
            ],
          },
        },
      );
    await pump(tester, world);
    await tester.tap(find.text('Choco Cream 100g'));
    await settle(tester);
    await type(tester, 'SKU (optional)', 'MN-01');
    await save(tester, 'Save product');
    await tester.scrollUntilVisible(
      find.text('Another product has this SKU.'),
      120,
      scrollable: scrollable(),
    );
    expect(find.text('Another product has this SKU.'), findsOneWidget);
    expect(find.byType(ProductFormScreen), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('DP below TP: stopped here; the server\'s refusal shown', (
    tester,
  ) async {
    final world = _World()
      ..answer = (
        400,
        {
          'error': {
            'code': 'VALIDATION_ERROR',
            'message': 'Invalid',
            'details': [
              {
                'field': 'dpPctOverride',
                'message': 'DP % must be at least TP % (12.00).',
              },
            ],
          },
        },
      );
    await pump(tester, world);
    await tester.tap(find.text('Choco Cream 100g'));
    await settle(tester);
    // TP 12 % with this product's DP 15 %: fine. DP 8 % under the global
    // TP 10 %: stopped on the phone.
    await type(tester, 'DP % below MRP (optional)', '8');
    await save(tester, 'Save product');
    await tester.scrollUntilVisible(
      find.textContaining('DP % must be at least the TP % (10 %)'),
      120,
      scrollable: scrollable(),
    );
    expect(world.writes, isEmpty);

    // Something the phone can't know: the server says no, under DP.
    await type(tester, 'DP % below MRP (optional)', '15');
    await type(tester, 'TP % below MRP (optional)', '12');
    await save(tester, 'Save product');
    if (find.widgetWithText(FilledButton, 'Save').evaluate().isNotEmpty) {
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await settle(tester);
    }
    await tester.scrollUntilVisible(
      find.text('DP % must be at least TP % (12.00).'),
      120,
      scrollable: scrollable(),
    );
    expect(world.writes.single.data, {'tpPctOverride': '12.00'});
    await unmount(tester);
  });

  testWidgets('inactive products: listed from the server, reactivated', (
    tester,
  ) async {
    final world = _World();
    await pump(tester, world);
    await tester.tap(find.text('See inactive products'));
    await settle(tester);
    expect(find.text('Old Wafer'), findsOneWidget);
    await tester.tap(find.text('Old Wafer'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('Active'),
      120,
      scrollable: scrollable(),
    );
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await tester.drag(scrollable(), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await save(tester, 'Save product');
    expect(find.text('Active: SOs can pick it again.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(world.writes.single.path, '/products/p9');
    expect(world.writes.single.data, {'isActive': true});
    await unmount(tester);
  });

  testWidgets('Back after typing asks before discarding', (tester) async {
    await pump(tester, _World());
    await tester.tap(find.byTooltip('Add product'));
    await settle(tester);
    await type(tester, 'Name', 'Something');
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.text('Discard this product?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await settle(tester);
    expect(find.byType(ProductFormScreen), findsNothing);
    await unmount(tester);
  });

  testWidgets('form fits at 1.4× on a 360 dp phone', (tester) async {
    await pump(tester, _World(), textScale: 1.4);
    await tester.tap(find.text('Choco Cream 100g'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('Active'),
      120,
      scrollable: scrollable(),
    );
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });
}
