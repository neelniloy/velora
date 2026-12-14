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
import 'package:velora/features/ledger/data/ledger.dart';
import 'package:velora/features/ledger/ui/ledger_screen.dart';
import 'package:velora/features/ledger/ui/record_entry_screen.dart';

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

class _Recorder extends SessionController {
  @override
  SessionState build() => SignedIn(
    _me([
      'primary_sales.view',
      'primary_sales.create',
      'collections.view',
      'collections.create',
    ]),
  );
}

class _Viewer extends SessionController {
  @override
  SessionState build() =>
      SignedIn(_me(['primary_sales.view', 'collections.view']));
}

Map<String, Object?> _so(String id, String name) => {
  'id': id,
  'name': name,
  'phone': '01711000000',
  'startsOn': '2026-01-01',
};

final _dists = [
  {
    'id': 'd1',
    'name': 'Lake View Traders',
    'code': 'D-001',
    'isActive': true,
    'salesOfficers': [_so('arif', 'Arif Hossain')],
    'outstanding': '595000.00',
  },
  {
    'id': 'd2',
    'name': 'Northern Trade Link',
    'code': 'D-002',
    'isActive': true,
    'salesOfficers': [
      _so('shakil', 'Shakil Ahmed'),
      _so('imran', 'Imran Kabir'),
    ],
    'outstanding': '-2500.00',
  },
  {
    'id': 'd3',
    'name': 'Closed Traders',
    'code': 'D-003',
    'isActive': false,
    'salesOfficers': [],
    'outstanding': '0.00',
  },
];

(int, Object?) _server(RequestOptions o, {(int, Object?)? onPost}) {
  if (o.method == 'POST') {
    if (onPost != null) return onPost;
    final b = o.data as Map;
    final collection = o.path == '/collections';
    return (
      201,
      {
        'data': {
          'id': 'new',
          'distributor': {'id': b['distributorId'], 'name': 'X'},
          'so': null,
          collection ? 'collectionDate' : 'saleDate':
              b[collection ? 'collectionDate' : 'saleDate'],
          'amount': b['amount'],
          'method': b['method'],
          'reference': b['reference'],
          'note': b['note'],
          'status': 'active',
          'voidReason': null,
          'recordedBy': {'id': 'me', 'name': 'Farhana Rahman'},
          'createdAt': '2026-12-14T04:00:00.000Z',
        },
      },
    );
  }
  return switch (o.path) {
    '/distributors' => (
      200,
      {
        'data': _dists,
        'meta': {'total': 3},
      },
    ),
    '/distributors/stats' => (
      200,
      {
        'data': {'outstanding': '592500.00'},
      },
    ),
    '/primary-sales' || '/collections' => (
      200,
      {
        'data': [],
        'meta': {'total': 0},
      },
    ),
    '/primary-sales/stats' || '/collections/stats' => (
      200,
      {
        'data': {'count': 0, 'active': 0, 'voided': 0, 'amount': '0.00'},
      },
    ),
    _ => (404, null),
  };
}

void main() {
  setUpAll(fmt.initFormats);
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
  }

  // Drift's stream timers close only once the widgets are gone.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  /// A home with an Open button that pushes [screen] and keeps what it
  /// pops with.
  Future<(FakeServer, List<Object?>)> pump(
    WidgetTester tester,
    Widget screen,
    (int, Object?) Function(RequestOptions) h, {
    SessionController Function() session = _Recorder.new,
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final server = FakeServer(h);
    final popped = <Object?>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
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
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async => popped.add(
                    await Navigator.of(context).push<Object?>(
                      MaterialPageRoute<Object?>(builder: (_) => screen),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await settle(tester);
    return (server, popped);
  }

  Finder input(String label) => find.descendant(
    of: find
        .ancestor(of: find.text(label), matching: find.byType(Column))
        .first,
    matching: find.byType(TextField),
  );

  Future<void> reveal(WidgetTester tester, Finder f) =>
      tester.scrollUntilVisible(
        f,
        120,
        scrollable: find
            .descendant(
              of: find.byType(RecordEntryScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );

  Future<void> enter(WidgetTester tester, String label, String text) async {
    await reveal(tester, find.text(label));
    await tester.enterText(input(label), text);
    await tester.pump();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await reveal(tester, find.text(text));
    await tester.tap(find.text(text));
    await settle(tester);
  }

  Future<void> tapButton(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label).last);
    await tester.tap(find.text(label).last);
    await settle(tester);
  }

  String today() => fmt.apiDate(DateTime.now());

  test('the SOs who served on a date; the body for each kind', () {
    const s = ServingSo('a', 'Arif', '2026-12-10');
    expect(s.servedOn('2026-12-09'), isFalse);
    expect(s.servedOn('2026-12-10'), isTrue);
    expect(const ServingSo('a', 'Arif', '').servedOn('2020-01-01'), isTrue);

    const sale = NewLedgerEntry(
      distributorId: 'd1',
      date: '2026-12-10',
      amount: '250000.00',
      method: 'cash',
    );
    expect(sale.toJson(LedgerKind.primary), {
      'distributorId': 'd1',
      'saleDate': '2026-12-10',
      'amount': '250000.00',
    });
    expect(sale.toJson(LedgerKind.collection), {
      'distributorId': 'd1',
      'collectionDate': '2026-12-10',
      'amount': '250000.00',
      'method': 'cash',
    });
  });

  testWidgets('primary sale: the list\'s distributor and its one SO', (
    tester,
  ) async {
    final (server, popped) = await pump(
      tester,
      const RecordEntryScreen(kind: LedgerKind.primary, distributorId: 'd1'),
      _server,
    );
    expect(find.text('Lake View Traders · D-001'), findsOneWidget);
    expect(find.text('Arif Hossain'), findsOneWidget);
    expect(find.textContaining('Outstanding now'), findsOneWidget);
    expect(find.textContaining('Today, '), findsOneWidget);

    await enter(tester, 'Amount', '250000');
    await enter(tester, 'Reference (optional)', ' CH-5531 ');
    await tester.pump();
    expect(find.text(fmt.money('250000.00')), findsOneWidget);
    await tapButton(tester, 'Record primary sale');

    // Asks first: records are never edited.
    expect(find.text('Record ${fmt.money('250000.00')}?'), findsOneWidget);
    expect(
      find.textContaining("Arif Hossain’s primary target"),
      findsOneWidget,
    );
    expect(server.calls.where((c) => c.method == 'POST'), isEmpty);
    await tapButton(tester, 'Record');

    final post = server.calls.singleWhere((c) => c.method == 'POST');
    expect(post.path, '/primary-sales');
    expect(post.data, {
      'distributorId': 'd1',
      'soId': 'arif',
      'saleDate': today(),
      'amount': '250000.00',
      'reference': 'CH-5531',
    });
    expect(find.byType(RecordEntryScreen), findsNothing);
    expect((popped.single as LedgerEntry).amount, '250000.00');
    await unmount(tester);
  });

  testWidgets('collection: nothing sent until distributor, SO, amount and '
      'method are given', (tester) async {
    final (server, _) = await pump(
      tester,
      const RecordEntryScreen(kind: LedgerKind.collection),
      _server,
    );
    await tapButton(tester, 'Record collection');
    expect(find.text('Pick a distributor.'), findsOneWidget);
    expect(find.text('Enter the amount.'), findsOneWidget);
    expect(find.text('Pick how it was paid.'), findsOneWidget);

    // Inactive distributors aren't offered.
    await tester.tap(find.text('Pick a distributor'));
    await settle(tester);
    expect(find.text('Closed Traders'), findsNothing);
    await tester.tap(find.text('Northern Trade Link'));
    await settle(tester);
    expect(find.textContaining('Advance now'), findsOneWidget);
    expect(find.text('Pick whose target gets the credit.'), findsOneWidget);

    await tapText(tester, 'Shakil Ahmed');
    await enter(tester, 'Amount', '0');
    await tester.pump();
    expect(find.text('Enter an amount above 0.'), findsOneWidget);
    await enter(tester, 'Amount', '100000.5');
    await tapText(tester, 'Bank');
    await settle(tester);
    expect(server.calls.where((c) => c.method == 'POST'), isEmpty);

    await tapButton(tester, 'Record collection');
    expect(
      find.textContaining('Collection from Northern Trade Link'),
      findsOne,
    );
    await tapButton(tester, 'Record');
    final post = server.calls.singleWhere((c) => c.method == 'POST');
    expect(post.path, '/collections');
    expect(post.data, {
      'distributorId': 'd2',
      'soId': 'shakil',
      'collectionDate': today(),
      'amount': '100000.50',
      'method': 'bank',
    });
    await unmount(tester);
  });

  testWidgets('a refused SO is marked on the SO, and the form stays', (
    tester,
  ) async {
    final (server, _) = await pump(
      tester,
      const RecordEntryScreen(kind: LedgerKind.primary, distributorId: 'd1'),
      (o) => _server(
        o,
        onPost: (
          422,
          {
            'error': {
              'code': 'DISTRIBUTOR_NOT_ASSIGNED',
              'message': 'Not assigned',
              'details': [],
            },
          },
        ),
      ),
    );
    await enter(tester, 'Amount', '5000');
    await tester.pump();
    await tapButton(tester, 'Record primary sale');
    await tapButton(tester, 'Record');
    expect(server.calls.where((c) => c.method == 'POST'), hasLength(1));
    await reveal(
      tester,
      find.text("Arif Hossain didn't serve Lake View Traders on that date."),
    );
    await reveal(
      tester,
      find.text('Not saved. Check the fields marked in red.'),
    );
    expect(find.byType(RecordEntryScreen), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Back: closes when untouched, asks once something is typed', (
    tester,
  ) async {
    await pump(
      tester,
      const RecordEntryScreen(kind: LedgerKind.primary, distributorId: 'd1'),
      _server,
    );
    await tester.pageBack();
    await settle(tester);
    expect(find.byType(RecordEntryScreen), findsNothing);

    await tester.tap(find.text('Open'));
    await settle(tester);
    await enter(tester, 'Amount', '12');
    await tester.pump();
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Discard this primary sale?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await settle(tester);
    expect(find.byType(RecordEntryScreen), findsNothing);
    await unmount(tester);
  });

  testWidgets('collection form at 1.4× on a 360 dp phone', (tester) async {
    await pump(
      tester,
      const RecordEntryScreen(kind: LedgerKind.collection),
      _server,
      textScale: 1.4,
    );
    await tester.tap(find.text('Pick a distributor'));
    await settle(tester);
    await tester.tap(find.text('Northern Trade Link'));
    await settle(tester);
    await tapButton(tester, 'Record collection');
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('Record shows only with the create permission', (tester) async {
    await pump(
      tester,
      const LedgerScreen(kind: LedgerKind.collection),
      _server,
    );
    expect(find.text('Record'), findsOneWidget);
    await tester.tap(find.text('Record'));
    await settle(tester);
    expect(find.byType(RecordEntryScreen), findsOneWidget);
    await unmount(tester);

    await pump(
      tester,
      const LedgerScreen(kind: LedgerKind.collection),
      _server,
      session: _Viewer.new,
    );
    expect(find.text('Record'), findsNothing);
    await unmount(tester);
  });
}
