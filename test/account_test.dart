import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:velora/app/router.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/account/ui/profile_screen.dart';
import 'package:velora/features/account/ui/two_factor_settings_screen.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/auth/ui/two_factor_setup_screen.dart';

import 'support/fake_server.dart';

Map<String, Object?> _meJson({
  bool required = false,
  bool enabled = false,
  int codesLeft = 0,
}) => {
  'id': 'me',
  'name': 'Arif Hossain',
  'phone': '01711000001',
  'email': null,
  'role': {'id': 'r10', 'name': 'Sales Officer', 'level': 10},
  'permissions': ['dashboard.so'],
  'reportsTo': {'id': 'asm', 'name': 'ASM Karim'},
  'scope': {
    'zones': [
      {'id': 'z1', 'name': 'Dhaka North'},
    ],
    'areas': [
      {'id': 'a1', 'name': 'Mirpur'},
    ],
  },
  'distributors': [
    {
      'id': 'd1',
      'name': 'ABC Traders',
      'code': 'D-001',
      'zone': {'id': 'z1', 'name': 'Dhaka North'},
    },
  ],
  'tracking': {
    'enabled': true,
    'workDays': [6, 7, 1, 2, 3, 4],
    'workStart': '09:00',
    'workEnd': '18:00',
    'inactivityMinutes': 20,
    'radiusM': 50,
    'pingIntervalS': 60,
  },
  'mustChangePassword': false,
  'twoFactor': {
    'required': required,
    'enabled': enabled,
    'skipped': !enabled,
    'recoveryCodesLeft': codesLeft,
  },
  'sessionExpiresAt': '2026-12-17T05:00:00.000Z',
  'serverTime': null,
};

/// Signed in as [me] (the profile's starting state).
SessionController Function() _as(Map<String, Object?> me) =>
    () => _Fixed(me);

GoRouter? _router;

/// Signed in as [me]; reloadMe() reads `/auth/me` like the real one.
class _Reloading extends SessionController {
  _Reloading();
  Map<String, Object?> me = const {};

  @override
  SessionState build() => SignedIn(Me.fromJson(me));
}

extension on _Reloading Function() {
  _Reloading Function() withMe(Map<String, Object?> me) =>
      () => this()..me = me;
}

class _Fixed extends SessionController {
  _Fixed(this.me);
  final Map<String, Object?> me;

  @override
  SessionState build() => SignedIn(Me.fromJson(me));
}

const _codes = [
  'aaaa-1111',
  'bbbb-2222',
  'cccc-3333',
  'dddd-4444',
  'eeee-5555',
  'ffff-6666',
  'gggg-7777',
  'hhhh-8888',
  'iiii-9999',
  'jjjj-0000',
];

void main() {
  setUpAll(() async {
    fmt.initFormats();
    // The real fonts, so the 1.4× checks measure as on the phone.
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      await loader.load();
    }

    await load('Poppins', [
      'Poppins-Regular',
      'Poppins-Medium',
      'Poppins-SemiBold',
    ]);
    await load('HindSiliguri', ['HindSiliguri-Regular', 'HindSiliguri-Medium']);
  });

  Future<FakeServer> pump(
    WidgetTester tester,
    Widget home,
    Map<String, Object?> me,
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
          sessionProvider.overrideWith(_as(me)),
          secureStoreProvider.overrideWithValue(store),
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

  /// Types the 6-digit code into the open sheet.
  Future<void> typeCode(WidgetTester tester, String code) async {
    await tester.enterText(find.byType(TextField).last, code);
    await tester.pumpAndSettle();
  }

  const invalidCode = (
    401,
    {
      'error': {'code': 'INVALID_TWO_FACTOR_CODE', 'message': 'Invalid code'},
    },
  );

  test('work days in the order given', () {
    expect(workDaysLabel([6, 7, 1, 2, 3, 4]), 'Sat, Sun, Mon, Tue, Wed, Thu');
    expect(workDaysLabel([]), fmt.dash);
  });

  testWidgets('profile: who, contact, distributor, area, hours, sign-in', (
    tester,
  ) async {
    await pump(tester, const ProfileScreen(), _meJson(), (_) => (404, null));
    expect(find.text('Arif Hossain'), findsOneWidget);
    expect(find.text('Sales Officer'), findsOneWidget);
    expect(find.text('AH'), findsOneWidget);
    expect(find.text('01711000001'), findsOneWidget);
    expect(find.text('ASM Karim'), findsOneWidget);
    expect(find.text('D-001'), findsOneWidget);
    expect(find.text('ABC Traders\nDhaka North'), findsOneWidget);
    expect(find.text('Mirpur'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Sat, Sun, Mon, Tue, Wed, Thu'),
      200,
    );
    expect(find.text('Sat, Sun, Mon, Tue, Wed, Thu'), findsOneWidget);
    expect(find.text('9:00 am – 6:00 pm'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Ends'), 200);
    expect(find.text('17/12/2026, 11:00 am'), findsOneWidget);
  });

  testWidgets('two-factor off and optional: only Turn On', (tester) async {
    await pump(
      tester,
      const TwoFactorSettingsScreen(),
      _meJson(),
      (_) => (404, null),
    );
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Optional for your account.'), findsOneWidget);
    expect(find.text('Turn On'), findsOneWidget);
    expect(find.text('Make New Recovery Codes'), findsNothing);
    expect(find.text('Turn Off'), findsNothing);
  });

  testWidgets('two-factor required: no Turn Off; few codes warned', (
    tester,
  ) async {
    await pump(
      tester,
      const TwoFactorSettingsScreen(),
      _meJson(required: true, enabled: true, codesLeft: 2),
      (_) => (404, null),
    );
    expect(find.text('On'), findsOneWidget);
    expect(
      find.text('Your company requires it for your account.'),
      findsOneWidget,
    );
    expect(find.text('2 codes left.'), findsOneWidget);
    expect(find.textContaining('Make new codes soon'), findsOneWidget);
    expect(find.text('Make New Recovery Codes'), findsOneWidget);
    expect(find.text('Turn Off'), findsNothing);
  });

  testWidgets('turn off: a wrong code is said in the sheet, then off', (
    tester,
  ) async {
    var off = false;
    final server = await pump(
      tester,
      const TwoFactorSettingsScreen(),
      _meJson(enabled: true, codesLeft: 10),
      (o) => switch (o.path) {
        '/auth/2fa/disable' when o.data['code'] == '111111' => invalidCode,
        '/auth/2fa/disable' => () {
          off = true;
          return (204, null);
        }(),
        '/auth/me' => (200, {'data': _meJson(enabled: !off)}),
        _ => (404, null),
      },
    );

    await tester.tap(find.text('Turn Off'));
    await tester.pumpAndSettle();
    expect(find.text('Turn off two-factor login?'), findsOneWidget);

    await typeCode(tester, '111111');
    expect(find.textContaining("That code isn't right"), findsOneWidget);
    expect(find.text('Turn off two-factor login?'), findsOneWidget);

    await typeCode(tester, '222222');
    expect(find.text('Turn off two-factor login?'), findsNothing);
    expect(find.text('Two-factor login is off'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Turn On'), findsOneWidget);
    expect(server.count('/auth/2fa/disable'), 2);
    expect(server.count('/auth/me'), 1);
  });

  testWidgets('new recovery codes: shown once, Continue after "saved"', (
    tester,
  ) async {
    final server = await pump(
      tester,
      const TwoFactorSettingsScreen(),
      _meJson(enabled: true, codesLeft: 1),
      (o) => switch (o.path) {
        '/auth/2fa/recovery-codes' => (
          200,
          {
            'data': {'recoveryCodes': _codes},
          },
        ),
        '/auth/me' => (200, {'data': _meJson(enabled: true, codesLeft: 10)}),
        _ => (404, null),
      },
    );
    expect(find.text('1 code left.'), findsOneWidget);

    await tester.tap(find.text('Make New Recovery Codes'));
    await tester.pumpAndSettle();
    await typeCode(tester, '123456');
    expect(server.calls.last.data, {'code': '123456'});

    expect(find.text('Save Your New Recovery Codes'), findsOneWidget);
    expect(find.text('aaaa-1111'), findsOneWidget);
    expect(find.text('jjjj-0000'), findsOneWidget);

    // Back doesn't lose them.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Save Your New Recovery Codes'), findsOneWidget);

    // Continue waits for the tick.
    await tester.scrollUntilVisible(find.text('Continue'), 200);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Save Your New Recovery Codes'), findsOneWidget);

    await tester.tap(find.text("I've saved these codes"));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Save Your New Recovery Codes'), findsNothing);
    expect(find.text('10 codes left.'), findsOneWidget);
  });

  testWidgets('turn on from More: Back, no Skip or Log Out; codes once', (
    tester,
  ) async {
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
    final server = await pump(
      tester,
      const TwoFactorSetupScreen(fromSettings: true),
      _meJson(),
      (o) => switch (o.path) {
        '/auth/2fa/setup' => (
          200,
          {
            'data': {
              'secret': 'JBSWY3DPEHPK3PXP',
              'otpauthUri': 'otpauth://totp/Velora',
              'qrCode': 'data:image/png;base64,$png',
            },
          },
        ),
        '/auth/2fa/enable' => (
          200,
          {
            'data': {'recoveryCodes': _codes},
          },
        ),
        '/auth/me' => (200, {'data': _meJson(enabled: true, codesLeft: 10)}),
        _ => (404, null),
      },
    );
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('Log Out'), findsNothing);
    expect(find.text('Skip for now'), findsNothing);
    expect(find.text('JBSWY3DPEHPK3PXP'), findsOneWidget);

    await typeCode(tester, '123456');
    expect(find.text('Save Your Recovery Codes'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);

    await tester.scrollUntilVisible(find.text("I've saved these codes"), 200);
    await tester.tap(find.text("I've saved these codes"));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(server.count('/auth/me'), 1);
  });

  testWidgets('turn on from More: Continue goes back to Two-factor (router)', (
    tester,
  ) async {
    // As the app: a GoRouter refreshed by every session change, so the
    // profile re-read after Continue must not rebuild the setup screen.
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    var enabled = false;
    final server = FakeServer(
      (o) => switch (o.path) {
        '/auth/2fa/setup' =>
          enabled
              ? (
                  409,
                  {
                    'error': {
                      'code': 'CONFLICT',
                      'message': 'Two-factor login is already on',
                    },
                  },
                )
              : (
                  200,
                  {
                    'data': {
                      'secret': 'JBSWY3DPEHPK3PXP',
                      'otpauthUri': 'otpauth://totp/Velora',
                      'qrCode': 'data:image/png;base64,$png',
                    },
                  },
                ),
        '/auth/2fa/enable' => () {
          enabled = true;
          return (
            200,
            {
              'data': {'recoveryCodes': _codes},
            },
          );
        }(),
        '/auth/me' => (
          200,
          {'data': _meJson(enabled: enabled, codesLeft: enabled ? 10 : 0)},
        ),
        _ => (404, null),
      },
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    final me = _meJson(); // off, skipped: no setup forced at sign-in
    late final ProviderContainer c;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sessionProvider.overrideWith(_Reloading.new.withMe(me)),
          secureStoreProvider.overrideWithValue(store),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            c = ProviderScope.containerOf(context);
            final refresh = ValueNotifier<SessionState>(
              ref.read(sessionProvider),
            );
            ref.listen(sessionProvider, (_, next) => refresh.value = next);
            return MaterialApp.router(
              routerConfig: _router ??= GoRouter(
                initialLocation: Routes.twoFactorSettings,
                refreshListenable: refresh,
                redirect: (_, state) => sessionRedirect(
                  c.read(sessionProvider),
                  state.matchedLocation,
                ),
                routes: [
                  GoRoute(
                    path: Routes.twoFactorSettings,
                    builder: (_, _) => const TwoFactorSettingsScreen(),
                  ),
                  GoRoute(
                    path: Routes.twoFactorTurnOn,
                    builder: (_, _) =>
                        const TwoFactorSetupScreen(fromSettings: true),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn On'));
    await tester.pumpAndSettle();
    await typeCode(tester, '123456');
    expect(find.text('Save Your Recovery Codes'), findsOneWidget);
    await tester.scrollUntilVisible(find.text("I've saved these codes"), 200);
    await tester.tap(find.text("I've saved these codes"));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Set Up Two-factor Login'), findsNothing);
    expect(find.text('Two-factor login is already on'), findsNothing);
    expect(server.count('/auth/2fa/setup'), 1);
    expect(find.text('Turn Off'), findsOneWidget);
    _router = null;
  });

  // Largest text the app allows on a 360 dp phone: any overflow fails.
  group('at 1.4×', () {
    testWidgets('profile', (tester) async {
      await pump(
        tester,
        const ProfileScreen(),
        _meJson(),
        (_) => (404, null),
        scale: 1.4,
      );
      expect(find.text('Arif Hossain'), findsOneWidget);
    });

    testWidgets('two-factor, on and optional', (tester) async {
      await pump(
        tester,
        const TwoFactorSettingsScreen(),
        _meJson(enabled: true, codesLeft: 2),
        (_) => (404, null),
        scale: 1.4,
      );
      await tester.scrollUntilVisible(find.text('Turn Off'), 200);
      await tester.tap(find.text('Turn Off'));
      await tester.pumpAndSettle();
      expect(find.text('Turn off two-factor login?'), findsOneWidget);
    });

    testWidgets('new recovery codes', (tester) async {
      await pump(
        tester,
        const NewRecoveryCodesScreen(_codes),
        _meJson(enabled: true),
        (_) => (404, null),
        scale: 1.4,
      );
      expect(find.text('jjjj-0000'), findsOneWidget);
    });
  });
}
