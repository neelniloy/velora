import 'dart:convert';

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
import 'package:velora/features/settings/data/settings.dart';
import 'package:velora/features/settings/ui/pricing_settings_screen.dart';
import 'package:velora/features/settings/ui/settings_screen.dart';
import 'package:velora/features/settings/ui/tracking_settings_screen.dart';

import 'support/fake_server.dart';

Me _me(List<String> permissions) => Me.fromJson({
  'id': 'me',
  'name': 'Farhana Rahman',
  'phone': '01712458903',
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

class _Signed extends SessionController {
  _Signed(this.permissions);
  final List<String> permissions;
  @override
  SessionState build() => SignedIn(_me(permissions));
}

const _global = {
  'workDays': [6, 7, 1, 2, 3, 4],
  'workStart': '09:00',
  'workEnd': '18:00',
  'inactivityMinutes': 20,
  'radiusM': 50,
  'pingIntervalS': 60,
  'signalLostMinutes': 15,
  'escalationTimeoutMinutes': 5,
};

Map<String, dynamic> _json(RequestOptions o) => o.data is String
    ? jsonDecode(o.data as String) as Map<String, dynamic>
    : (o.data as Map).cast();

void main() {
  setUpAll(fmt.initFormats);

  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<FakeServer> pump(
    WidgetTester tester,
    Widget home,
    (int, Object?) Function(RequestOptions) h, {
    List<String> permissions = const [
      'tracking.settings',
      'pricing.manage',
      'products.view',
    ],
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
          sessionProvider.overrideWith(() => _Signed(permissions)),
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

  test(
    'pricing shows only to pricing.manage; Edit on pricing and tracking',
    () {
      expect(visibleGroups(_me(['products.view'])).map((g) => g.key), isEmpty);
      expect(visibleGroups(_me(['pricing.manage'])).map((g) => g.key), [
        'pricing',
      ]);
      final editable = {
        for (final g in settingsGroups)
          if (g.editPermission != null) g.key: g.editPermission,
      };
      expect(editable, {
        'tracking': 'tracking.settings',
        'pricing': 'pricing.manage',
      });
    },
  );

  testWidgets('Settings: Edit on the editable cards only', (tester) async {
    await pump(
      tester,
      const SettingsScreen(),
      (o) => switch (o.path) {
        '/settings/tracking' => (200, {'data': _global}),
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
        _ => (
          200,
          {
            'data': {
              'officeStart': '10:00',
              'lateThreshold': '10:20',
              'earlyCheckOutThreshold': '18:00',
              'officeClose': '18:00',
              'lateRuleDays': 3,
            },
          },
        ),
      },
      permissions: const [
        'tracking.settings',
        'pricing.manage',
        'attendance.self',
      ],
    );
    expect(find.text('Field tracking'), findsOneWidget);
    expect(find.text('Pricing'), findsOneWidget);
    expect(find.text('Edit'), findsNWidgets(2));
    await tester.scrollUntilVisible(find.text('Attendance rules'), 200);
    expect(find.text('Attendance rules'), findsOneWidget);
    expect(find.text('Edit'), findsNWidgets(2));
  });

  group('pricing', () {
    (int, Object?) Function(RequestOptions) server({(int, Object?)? put}) =>
        (o) => o.method == 'PUT'
        ? put ??
              (
                200,
                {
                  'data': {..._json(o), 'invoicePriceType': 'TP'},
                },
              )
        : (
            200,
            {
              'data': {
                'tpPct': '20.00',
                'dpPct': '16.00',
                'invoicePriceType': 'TP',
              },
            },
          );

    for (final scale in [1.0, 1.4]) {
      testWidgets('DP below TP is stopped on the phone at $scale×', (
        tester,
      ) async {
        final s = await pump(
          tester,
          const PricingSettingsScreen(),
          server(),
          scale: scale,
        );
        expect(find.text('20'), findsOneWidget);
        expect(find.text('16'), findsOneWidget);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(
          find.text('DP % must be at least the TP %, so DP is never above TP.'),
          findsOneWidget,
        );
        expect(s.calls.where((c) => c.method == 'PUT'), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('sends only what changed', (tester) async {
      final s = await pump(tester, const PricingSettingsScreen(), server());
      await tester.enterText(find.widgetWithText(TextField, '16'), '25');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final put = s.calls.singleWhere((c) => c.method == 'PUT');
      expect(put.path, '/settings/pricing');
      expect(_json(put), {'dpPct': '25.00'});
    });

    testWidgets("the server's refusal shows under DP", (tester) async {
      await pump(
        tester,
        const PricingSettingsScreen(),
        server(
          put: (
            409,
            {
              'error': {
                'code': 'CONFLICT',
                'message': '3 products would have DP above TP',
                'details': [
                  {
                    'field': 'dpPct',
                    'message':
                        '3 products have their own TP % above this DP %. '
                        'Change those first.',
                  },
                ],
              },
            },
          ),
        ),
      );
      await tester.enterText(find.widgetWithText(TextField, '16'), '21');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          '3 products have their own TP % above this DP %. Change those first.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Not saved. Check the fields marked in red.'),
        findsOneWidget,
      );
    });
  });

  group('tracking', () {
    for (final scale in [1.0, 1.4]) {
      testWidgets('company settings: changed fields only at $scale×', (
        tester,
      ) async {
        final s = await pump(
          tester,
          const TrackingSettingsScreen(),
          (o) => o.method == 'PUT'
              ? (
                  200,
                  {
                    'data': {..._global, ..._json(o)},
                  },
                )
              : (200, {'data': _global}),
          scale: scale,
        );
        expect(find.text('Signal lost after'), findsOneWidget);
        expect(find.text('Company setting'), findsNothing);
        await tester.enterText(find.widgetWithText(TextField, '20'), '25');
        // Friday becomes a work day.
        await tester.tap(find.text('Fri'));
        await tester.pump();
        await tester.ensureVisible(find.text('Save'));
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        final put = s.calls.singleWhere((c) => c.method == 'PUT');
        expect(put.path, '/settings/tracking');
        expect(_json(put), {
          'workDays': [1, 2, 3, 4, 5, 6, 7],
          'inactivityMinutes': 25,
        });
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a number out of range is stopped', (tester) async {
      final s = await pump(
        tester,
        const TrackingSettingsScreen(),
        (o) => (200, {'data': _global}),
      );
      await tester.enterText(find.widgetWithText(TextField, '50'), '5');
      await tester.pump();
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter 10 to 1000 m.'), findsOneWidget);
      expect(s.calls.where((c) => c.method == 'PUT'), isEmpty);
    });

    testWidgets('one SO: own and company fields, back to company', (
      tester,
    ) async {
      final own = {
        ..._global,
        'inactivityMinutes': 25,
        'source': {
          'workDays': 'global',
          'workStart': 'global',
          'workEnd': 'global',
          'inactivityMinutes': 'override',
          'radiusM': 'global',
          'pingIntervalS': 'global',
        },
      };
      final s = await pump(
        tester,
        const TrackingSettingsScreen(userId: 'so1', userName: 'Shakil'),
        (o) => switch ((o.method, o.path)) {
          ('GET', '/settings/tracking') => (200, {'data': _global}),
          (_, '/users/so1/tracking-settings') => (200, {'data': own}),
          _ => (404, null),
        },
      );
      expect(find.text('Tracking: Shakil'), findsOneWidget);
      // Company-only fields aren't offered for one SO.
      expect(find.text('Signal lost after'), findsNothing);
      expect(find.text('Own setting · company: 20 min'), findsOneWidget);
      expect(find.text('Company setting'), findsWidgets);

      await tester.ensureVisible(find.text('Use company'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use company'));
      await tester.pump();
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final put = s.calls.singleWhere((c) => c.method == 'PUT');
      expect(_json(put), {'inactivityMinutes': null});
    });

    testWidgets('one SO: all back to company with DELETE', (tester) async {
      final own = {
        ..._global,
        'radiusM': 80,
        'source': {'radiusM': 'override'},
      };
      final s = await pump(
        tester,
        const TrackingSettingsScreen(userId: 'so1', userName: 'Shakil'),
        (o) => switch ((o.method, o.path)) {
          ('GET', '/settings/tracking') => (200, {'data': _global}),
          (_, '/users/so1/tracking-settings') => (200, {'data': own}),
          _ => (404, null),
        },
      );
      await tester.scrollUntilVisible(
        find.text('Use company settings for all'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use company settings for all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use company settings'));
      await tester.pumpAndSettle();
      expect(
        s.calls.where(
          (c) =>
              c.method == 'DELETE' && c.path == '/users/so1/tracking-settings',
        ),
        hasLength(1),
      );
    });
  });
}
