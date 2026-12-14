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
import 'package:velora/features/targets/data/targets.dart';
import 'package:velora/features/targets/ui/set_targets_screen.dart';
import 'package:velora/features/targets/ui/targets_screen.dart';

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
  SessionState build() =>
      SignedIn(_me(['targets.view', 'targets.manage', 'dashboard.management']));
}

class _Viewer extends SessionController {
  @override
  SessionState build() => SignedIn(_me(['targets.view']));
}

Map<String, Object?> _line(String target) => {
  'target': target,
  'achieved': '0.00',
  'remaining': target,
  'pct': target == '0.00' ? null : '0.00',
};

Map<String, Object?> _t(String id, String name, {bool set = true}) => {
  'so': {'id': id, 'name': name},
  'month': '2026-12',
  'isSet': set,
  'primary': _line(set ? '500000.00' : '0.00'),
  'secondary': _line(set ? '350000.00' : '0.00'),
  'collection': _line(set ? '450000.00' : '0.00'),
  'updatedAt': set ? '2026-12-01T04:00:00.000Z' : null,
};

(int, Object?) _team(RequestOptions o, {(int, Object?)? onPut}) {
  if (o.method == 'PUT') return onPut ?? (200, {'data': <Object>[]});
  return switch (o.path) {
    '/targets' => (
      200,
      {
        'data': [
          _t('arif', 'Arif Hossain'),
          _t('shakil', 'Shakil Ahmed', set: false),
        ],
      },
    ),
    '/targets/me' => (200, {'data': _t('me', 'Farhana Rahman')}),
    '/targets/arif/2026-12' => (
      200,
      {
        'data': {
          'so': {'id': 'arif', 'name': 'Arif Hossain'},
          'chain': [
            {'id': 'r', 'name': 'Rakibul Islam', 'role': 'ASM'},
          ],
          'distributors': [
            {'id': 'd', 'name': 'Lake View Traders'},
          ],
          'month': '2026-12',
          'history': [
            {
              'id': 2,
              'action': 'target.revise',
              'actor': {'id': 'me', 'name': 'Farhana Rahman'},
              'at': '2026-12-04T05:10:00.000Z',
              'before': {
                'primaryTarget': '400000.00',
                'secondaryTarget': '350000.00',
                'collectionTarget': '450000.00',
              },
              'after': {
                'primaryTarget': '500000.00',
                'secondaryTarget': '350000.00',
                'collectionTarget': '450000.00',
              },
            },
          ],
        },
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

  /// Lets the in-memory database answer (real I/O) between frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
  }

  /// Unmounts the screen so its database streams close inside the test.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    // Drift closes its streams on a zero timer: let it run.
    await tester.pump(Duration.zero);
  }

  Future<FakeServer> pump(
    WidgetTester tester,
    Widget home,
    SessionController Function() session,
    (int, Object?) Function(RequestOptions) h, {
    double textScale = 1.0,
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
          home: home,
        ),
      ),
    );
    await settle(tester);
    return server;
  }

  test('amounts: digits with up to 2 decimals, in the API form', () {
    expect(normalizeAmount('500000'), '500000.00');
    expect(normalizeAmount('1250.5'), '1250.50');
    expect(normalizeAmount('0'), '0.00');
    expect(normalizeAmount('007.'), '7.00');
    expect(normalizeAmount('.5'), '0.50');
    expect(normalizeAmount(''), isNull);
    expect(normalizeAmount('.'), isNull);
    expect(normalizeAmount('1.234'), isNull);
    expect(normalizeAmount('-5'), isNull);
    expect(normalizeAmount('1,000'), isNull);
    expect(amountForField('500000.00'), '500000');
    expect(amountForField('1250.50'), '1250.50');
  });

  testWidgets('sends only the SOs changed, all three amounts each', (
    tester,
  ) async {
    final server = await pump(
      tester,
      const SetTargetsScreen(month: '2026-12'),
      _Admin.new,
      _team,
    );
    expect(find.text('Arif Hossain'), findsOneWidget);
    expect(find.text('Not set'), findsOneWidget); // Shakil
    expect(find.text('No changes yet'), findsOneWidget);
    // Arif's current figures fill his fields.
    expect(find.widgetWithText(TextField, '500000'), findsOneWidget);

    // Typing the same figure back is no change.
    await tester.enterText(
      find.widgetWithText(TextField, '500000'),
      '500000.00',
    );
    await tester.pump();
    expect(find.text('No changes yet'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, '500000.00'),
      '600000',
    );
    await tester.pump();
    expect(find.text('Changed'), findsOneWidget);
    expect(find.text('Save 1 change'), findsOneWidget);
    expect(find.text('${fmt.taka} 6,00,000.00'), findsOneWidget);

    await tester.tap(find.text('Save 1 change'));
    await tester.pumpAndSettle();
    expect(find.text('Save targets for Arif Hossain?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    final put = server.calls.singleWhere((c) => c.method == 'PUT');
    expect(put.path, '/targets/bulk');
    expect(put.data, {
      'month': '2026-12',
      'items': [
        {
          'soId': 'arif',
          'primaryTarget': '600000.00',
          'secondaryTarget': '350000.00',
          'collectionTarget': '450000.00',
        },
      ],
    });
    expect(find.byType(SetTargetsScreen), findsNothing); // closed
  });

  testWidgets('a changed SO with an empty amount is caught before sending', (
    tester,
  ) async {
    final server = await pump(
      tester,
      const SetTargetsScreen(month: '2026-12'),
      _Admin.new,
      _team,
    );
    // Shakil has none set: type only his primary.
    final shakil = find.byType(TextField).at(3);
    await tester.enterText(shakil, '300000');
    await tester.pump();
    await tester.tap(find.text('Save 1 change'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Fill in all three amounts for each Sales Officer you change (0 for none).',
      ),
      findsOneWidget,
    );
    expect(find.text('Enter an amount'), findsNWidgets(2));
    expect(server.calls.where((c) => c.method == 'PUT'), isEmpty);
  });

  testWidgets('a refused SO is marked on its card; nothing was saved', (
    tester,
  ) async {
    await pump(
      tester,
      const SetTargetsScreen(month: '2026-12'),
      _Admin.new,
      (o) => _team(
        o,
        onPut: (
          422,
          {
            'error': {
              'code': 'NOT_A_SALES_OFFICER',
              'message': 'Not an active SO',
              'details': [
                {'field': 'items.0.soId', 'message': 'Not an active SO'},
              ],
            },
          },
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '500000'), '1');
    await tester.pump();
    await tester.tap(find.text('Save 1 change'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Nothing was saved. Remove the changes marked below and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('No longer an active Sales Officer.'), findsOneWidget);
    expect(find.byType(SetTargetsScreen), findsOneWidget);
  });

  testWidgets('Back with changes asks first', (tester) async {
    await pump(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SetTargetsScreen(month: '2026-12'),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
      _Admin.new,
      _team,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '500000'), '1');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byType(SetTargetsScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(SetTargetsScreen), findsNothing);
  });

  testWidgets('one SO only, and fits the largest text on a 360 dp phone', (
    tester,
  ) async {
    await pump(
      tester,
      const SetTargetsScreen(month: '2026-12', soId: 'arif'),
      _Admin.new,
      _team,
      textScale: 1.4,
    );
    expect(find.text('Arif Hossain'), findsOneWidget);
    expect(find.text('Shakil Ahmed'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Targets: Set targets and the SO history only with manage', (
    tester,
  ) async {
    await pump(
      tester,
      const TargetsScreen(month: '2026-12'),
      _Admin.new,
      _team,
    );
    await tester.scrollUntilVisible(
      find.text('Set targets for December 2026'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.scrollUntilVisible(
      find.text('Arif Hossain'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Arif Hossain'));
    await settle(tester);
    expect(find.text('Change targets'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Changed by Farhana Rahman'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    // Only the figure that moved.
    expect(
      find.text('Primary ${fmt.taka} 4,00,000.00 → ${fmt.taka} 5,00,000.00'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Secondary ${fmt.taka} 3,50,000.00 →'),
      findsNothing,
    );
    expect(find.text('Reports to Rakibul Islam (ASM)'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Targets: a viewer gets no Set targets', (tester) async {
    final server = await pump(
      tester,
      const TargetsScreen(month: '2026-12'),
      _Viewer.new,
      _team,
    );
    expect(find.textContaining('Set targets'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Arif Hossain'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Arif Hossain'));
    await tester.pumpAndSettle();
    expect(find.text('Change targets'), findsNothing);
    expect(server.count('/targets/arif/2026-12'), 0);
    await unmount(tester);
  });
}
