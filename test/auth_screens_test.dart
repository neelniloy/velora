import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/auth/ui/change_password_screen.dart';
import 'package:velora/features/auth/ui/login_screen.dart';
import 'package:velora/features/auth/ui/two_factor_code_screen.dart';
import 'package:velora/features/auth/ui/two_factor_setup_screen.dart';

import 'support/fake_server.dart';

/// The sign-in steps in the soft style, drawn with the real fonts on a
/// 360 dp phone at normal and the largest text (1.4×): any overflow fails.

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

class _Session extends SessionController {
  _Session(this.start);
  final SessionState start;
  bool cancelled = false;
  bool loggedOut = false;

  @override
  SessionState build() => start;

  @override
  void cancelTwoFactor() {
    cancelled = true;
    super.cancelTwoFactor();
  }

  @override
  Future<void> logout() async => loggedOut = true;
}

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

void main() {
  setUpAll(() async {
    fmt.initFormats();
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

  /// Returns a getter: the session is made when a screen first reads it.
  Future<_Session Function()> pump(
    WidgetTester tester,
    Widget home,
    SessionState start, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final server = FakeServer(
      (o) => switch (o.path) {
        '/auth/2fa/setup' => (
          200,
          {
            'data': {
              'secret': 'JBSWY3DPEHPK3PXP',
              'otpauthUri': 'otpauth://totp/Velora',
              'qrCode': 'data:image/png;base64,$_png',
            },
          },
        ),
        _ => (404, null),
      },
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    late _Session session;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sessionProvider.overrideWith(() => session = _Session(start)),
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
    return () => session;
  }

  final signedIn = SignedIn(Me.fromJson(_meJson()));
  final awaiting = AwaitingTwoFactor(
    'challenge',
    DateTime.now().add(const Duration(minutes: 5)),
    '01711000001',
  );

  for (final scale in [1.0, 1.4]) {
    group('at $scale×', () {
      testWidgets('sign in: no Back or Log Out; error box', (tester) async {
        await pump(
          tester,
          const LoginScreen(),
          const SignedOut(
            message: 'Your session has ended. Please sign in again.',
          ),
          scale: scale,
        );
        expect(find.text('Sign In'), findsWidgets);
        expect(find.byTooltip('Back'), findsNothing);
        expect(find.text('Log Out'), findsNothing);
        expect(
          find.text('Your session has ended. Please sign in again.'),
          findsOneWidget,
        );
      });

      testWidgets('two-factor code: Back returns to sign in', (tester) async {
        final s = await pump(
          tester,
          const TwoFactorCodeScreen(),
          awaiting,
          scale: scale,
        );
        await tester.tap(find.byTooltip('Back to sign in'));
        await tester.pump();
        expect(s().cancelled, isTrue);
      });

      testWidgets('forced password change: Log Out pill', (tester) async {
        final s = await pump(
          tester,
          const ChangePasswordScreen(forced: true),
          signedIn,
          scale: scale,
        );
        expect(find.byTooltip('Back'), findsNothing);
        await tester.tap(find.text('Log Out'));
        await tester.pump();
        expect(s().loggedOut, isTrue);
      });

      testWidgets('two-factor setup: Log Out pill, QR and key', (tester) async {
        final s = await pump(
          tester,
          const TwoFactorSetupScreen(),
          signedIn,
          scale: scale,
        );
        expect(find.text('JBSWY3DPEHPK3PXP'), findsOneWidget);
        expect(find.text('Skip for now'), findsOneWidget);
        await tester.tap(find.text('Log Out'));
        await tester.pump();
        expect(s().loggedOut, isTrue);
      });
    });
  }
}
