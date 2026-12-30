import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull, Column;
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
import 'package:velora/core/sync/sync_engine.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/invoices/data/invoice_models.dart';
import 'package:velora/features/invoices/ui/invoice_detail_screen.dart';
import 'package:velora/features/invoices/ui/invoices_screen.dart';
import 'package:velora/features/invoices/ui/new_invoice_screen.dart';
import 'package:velora/features/invoices/ui/outbox_screen.dart';

import 'support/fake_server.dart';

class _So extends SessionController {
  @override
  SessionState build() => SignedIn(
    Me.fromJson({
      'id': 'me',
      'name': 'Arif Hossain',
      'phone': '01711000009',
      'email': null,
      'role': {'id': 'r10', 'name': 'SO', 'level': 10},
      'permissions': ['invoices.create', 'invoices.view', 'stock.view'],
      'reportsTo': null,
      'scope': {'zones': [], 'areas': []},
      'distributors': [
        {
          'id': 'd1',
          'name': 'Rahman Enterprise',
          'code': 'D-1',
          'zone': {'id': 'z', 'name': 'Dhaka'},
        },
      ],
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

const _outlet = OutletRow(
  id: 'o1',
  distributorId: 'd1',
  name: 'Mayer Doa Store',
  ownerName: null,
  phone: null,
  address: null,
  areaName: null,
  lat: null,
  lng: null,
  pendingSync: false,
);

/// The order screen and stock (docs/api/stock.md "App implementation").
void main() {
  setUpAll(fmt.initFormats);
  late AppDatabase db;

  /// What the server says is held; null: it can't be reached.
  Map<String, int>? held;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    held = {'p1': 24, 'p2': 0};
    for (final (id, name) in [('p1', 'Choco Cream'), ('p2', 'Rose Soap')]) {
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: id,
              name: name,
              unit: 'pcs',
              categoryId: 'c',
              categoryName: 'Cream',
              mrp: '100.00',
              invoicePrice: '90.00',
            ),
          );
    }
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
  }

  // Stream timers (drift's, the tracking poll) close only once the widgets
  // are gone.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 1200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final server = FakeServer(
      (o) => switch (o.path) {
        '/stock/distributors/d1' when held != null => (
          200,
          {
            'data': [
              for (final e in held!.entries)
                {
                  'product': {'id': e.key, 'name': e.key},
                  'qty': e.value,
                },
            ],
          },
        ),
        _ => (503, null),
      },
    );
    final api = ApiClient(
      store: store,
      deviceHeaders: DeviceHeaders(store),
      dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = server,
    )..setTokens(const TokenPair('at', 'rt'));
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sessionProvider.overrideWith(_So.new),
          databaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(api),
          syncEngineProvider.overrideWithValue(
            SyncEngine(db: db, api: api)..debugSetUser('me', stockOf: ['d1']),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: screen,
        ),
      ),
    );
    await settle(tester);
  }

  /// An order of [qty] Choco Cream still on this phone.
  Future<void> unsent(
    WidgetTester tester,
    int qty, {
    String status = 'pending',
  }) async {
    final failed = status == 'failed';
    const why = "The distributor doesn't hold enough of this order.";
    await tester.runAsync(() async {
      await db
          .into(db.localInvoices)
          .insert(
            LocalInvoicesCompanion.insert(
              id: 'i1',
              userId: 'me',
              distributorId: 'd1',
              distributorName: 'Rahman Enterprise',
              outletId: 'o1',
              outletName: 'Mayer Doa Store',
              clientCreatedAt: DateTime.utc(2026, 12, 30, 5),
              linesJson: jsonEncode([
                {
                  'productId': 'p1',
                  'name': 'Choco Cream',
                  'unit': 'pcs',
                  'price': '90.00',
                  'qty': qty,
                },
              ]),
              itemCount: 1,
              total: '900.00',
              syncStatus: Value(status),
              errorMessage: Value(failed ? why : null),
            ),
          );
      await db
          .into(db.outbox)
          .insert(
            OutboxCompanion.insert(
              id: 'i1',
              kind: 'invoice',
              payload: jsonEncode({
                'id': 'i1',
                'distributorId': 'd1',
                'outletId': 'o1',
                'items': [
                  {'productId': 'p1', 'qty': qty},
                ],
              }),
              createdAt: DateTime(2026, 12, 30, 11),
              userId: const Value('me'),
              status: Value(status),
              lastErrorCode: Value(failed ? 'STOCK_INSUFFICIENT' : null),
              lastErrorMessage: Value(failed ? why : null),
              shortProducts: Value(
                failed
                    ? jsonEncode([
                        {
                          'productId': 'p1',
                          'productName': 'Choco Cream',
                          'available': 24,
                          'requested': qty,
                        },
                      ])
                    : null,
              ),
            ),
          );
    });
  }

  Future<void> type(WidgetTester tester, String current, String qty) async {
    await tester.tap(find.text(current));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      qty,
    );
    await tester.pumpAndSettle();
  }

  /// Is the stepper's `+` (or the first Add) switched on?
  bool enabled(WidgetTester tester, String tooltip) =>
      tester
          .widget<InkWell>(
            find.descendant(
              of: find.byTooltip(tooltip),
              matching: find.byType(InkWell),
            ),
          )
          .onTap !=
      null;

  const order = NewInvoiceScreen(initialOutlet: _outlet);

  testWidgets('quantities stop at what is available, typed or tapped', (
    tester,
  ) async {
    await unsent(tester, 4);
    await pump(tester, order);
    expect(find.text('Available: 20'), findsOneWidget); // 24 less 4 unsent
    expect(find.text('None available'), findsOneWidget);
    expect(enabled(tester, 'Add Rose Soap'), isFalse);

    await tester.tap(find.byTooltip('Add Choco Cream'));
    await tester.pumpAndSettle();
    await type(tester, '1', '21');
    expect(find.text('Only 20 available.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'refused');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '19',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'One more'), isTrue);
    await tester.tap(find.byTooltip('One more'));
    await tester.pumpAndSettle();
    expect(find.text('20'), findsOneWidget);
    expect(enabled(tester, 'One more'), isFalse);
    await unmount(tester);
  });

  testWidgets('never loaded and offline: says so, and lets the order through', (
    tester,
  ) async {
    held = null;
    await pump(tester, order);
    expect(find.textContaining("stock isn't on this phone yet"), findsOne);
    expect(find.textContaining('vailable:'), findsNothing);
    await tester.tap(find.byTooltip('Add Rose Soap'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review'));
    await settle(tester);
    expect(find.text('Review order'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('offline with saved figures: still capped', (tester) async {
    await pump(tester, order);
    await unmount(tester);
    held = null;
    await pump(tester, order);
    expect(find.text('Available: 24'), findsOneWidget);
    expect(find.textContaining('Stock checked'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Review reads the stock again and offers to lower the order', (
    tester,
  ) async {
    await pump(tester, order);
    await tester.tap(find.byTooltip('Add Choco Cream'));
    await tester.pumpAndSettle();
    await type(tester, '1', '24');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    held = {'p1': 10, 'p2': 0}; // sold elsewhere meanwhile
    await tester.tap(find.text('Review'));
    await settle(tester);
    expect(find.text('Not enough stock'), findsOneWidget);
    expect(find.text('10 available · 24 ordered'), findsOneWidget);
    expect(find.text('Review order'), findsNothing);
    await tester.tap(find.text('Lower to available'));
    await tester.pumpAndSettle();
    expect(find.text('10'), findsOneWidget);

    await tester.tap(find.text('Review'));
    await settle(tester);
    expect(find.text('Review order'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets("editing a refused order: it doesn't count against itself", (
    tester,
  ) async {
    await unsent(tester, 30, status: 'failed');
    await pump(tester, const NewInvoiceScreen(editId: 'i1'));
    expect(find.textContaining("doesn't hold enough"), findsOneWidget);
    expect(find.text('Available: 24'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    expect(enabled(tester, 'One more'), isFalse);
    expect(enabled(tester, 'One less'), isTrue);
    await unmount(tester);
  });

  testWidgets('sync status lists what is short; only Edit, no Try again', (
    tester,
  ) async {
    await unsent(tester, 30, status: 'failed');
    await pump(tester, const OutboxScreen());
    expect(find.text('24 available · 30 ordered'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    await unmount(tester);

    await pump(tester, const InvoiceDetailScreen(id: 'i1'));
    expect(find.text('24 available · 30 ordered'), findsOneWidget);
    expect(find.text('Edit Invoice'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('order screen and sync status fit at 1.4×', (tester) async {
    await unsent(tester, 30, status: 'failed');
    await pump(tester, const NewInvoiceScreen(editId: 'i1'), scale: 1.4);
    await tester.tap(find.text('Review'));
    await settle(tester);
    expect(find.text('Not enough stock'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmount(tester);
    await pump(tester, const OutboxScreen(), scale: 1.4);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  group('Short stock tag', () {
    Map<String, dynamic> json({
      required Object? short,
      String status = 'active',
    }) => {
      'id': 'i9',
      'invoiceNo': 'INV-2612-000009',
      'status': status,
      'invoiceDate': '2026-12-30',
      'distributor': {'id': 'd1', 'name': 'Rahman Enterprise'},
      'outlet': {'id': 'o1', 'name': 'Mayer Doa Store'},
      'itemCount': 1,
      'total': '900.00',
      'stockShort': ?short,
    };

    for (final scale in [1.0, 1.4]) {
      testWidgets('in the list (×$scale)', (tester) async {
        await pump(
          tester,
          Scaffold(
            body: Column(
              children: [
                for (final j in [
                  json(short: true),
                  json(short: false),
                  json(short: null),
                  json(short: true, status: 'cancelled'),
                ])
                  InvoiceRow(
                    row: InvoiceRowView.fromInvoice(Invoice.fromJson(j)),
                    meId: 'me',
                    onTap: () {},
                  ),
              ],
            ),
          ),
          scale: scale,
        );
        expect(find.text('Short stock'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await unmount(tester);
      });
    }
  });
}
