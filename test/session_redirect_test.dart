import 'package:flutter_test/flutter_test.dart';
import 'package:velora/app/router.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';

Me _me({
  bool mustChangePassword = false,
  bool tfRequired = false,
  bool tfEnabled = false,
  bool tfSkipped = false,
  List<String> permissions = const ['dashboard.so', 'invoices.view'],
}) => Me.fromJson({
  'id': 'u1',
  'name': 'Rahim Uddin',
  'phone': '01711000000',
  'email': null,
  'role': {'id': 'r1', 'name': 'Sales Officer', 'level': 10},
  'permissions': permissions,
  'reportsTo': {'id': 'u0', 'name': 'Karim ASM'},
  'scope': {
    'zones': [
      {'id': 'z1', 'name': 'Dhaka'},
    ],
    'areas': [],
  },
  'distributors': [
    {
      'id': 'd1',
      'name': 'ABC Traders',
      'code': 'ABC',
      'zone': {'id': 'z1', 'name': 'Dhaka'},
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
  'mustChangePassword': mustChangePassword,
  'twoFactor': {
    'required': tfRequired,
    'enabled': tfEnabled,
    'skipped': tfSkipped,
    'recoveryCodesLeft': tfEnabled ? 10 : 0,
  },
  'sessionExpiresAt': '2026-12-17T05:00:00.000Z',
  'serverTime': '2026-12-10T05:00:00.000Z',
});

void main() {
  test('parses /auth/me', () {
    final me = _me();
    expect(me.firstName, 'Rahim');
    expect(me.distributors.single.zone.name, 'Dhaka');
    expect(me.tracking.radiusM, 50);
    expect(me.can('invoices.view'), isTrue);
    expect(me.can('users.approve'), isFalse);
  });

  test('restoring → splash; signed out → login', () {
    expect(
      sessionRedirect(const SessionRestoring(), Routes.home),
      Routes.splash,
    );
    expect(sessionRedirect(const SessionRestoring(), Routes.splash), isNull);
    expect(sessionRedirect(const SignedOut(), Routes.home), Routes.login);
    expect(sessionRedirect(const SignedOut(), Routes.login), isNull);
  });

  test('two-factor challenge → code screen', () {
    final s = AwaitingTwoFactor('t', DateTime(2030), '017');
    expect(sessionRedirect(s, Routes.login), Routes.twoFactor);
  });

  test('forced password change comes before 2FA setup', () {
    final s = SignedIn(_me(mustChangePassword: true, tfRequired: true));
    expect(sessionRedirect(s, Routes.home), Routes.forcedPassword);
  });

  test('2FA setup: required, optional and skipped, enabled', () {
    expect(
      sessionRedirect(SignedIn(_me(tfRequired: true)), Routes.home),
      Routes.twoFactorSetup,
    );
    expect(
      sessionRedirect(SignedIn(_me()), Routes.home),
      Routes.twoFactorSetup,
    );
    expect(
      sessionRedirect(SignedIn(_me(tfSkipped: true)), Routes.home),
      isNull,
    );
    // A skip doesn't count while it's required.
    expect(
      sessionRedirect(
        SignedIn(_me(tfRequired: true, tfSkipped: true)),
        Routes.home,
      ),
      Routes.twoFactorSetup,
    );
    expect(
      sessionRedirect(SignedIn(_me(tfEnabled: true)), Routes.home),
      isNull,
    );
  });

  test('signed in leaves the sign-in screens for home', () {
    final s = SignedIn(_me(tfEnabled: true));
    expect(sessionRedirect(s, Routes.login), Routes.home);
    expect(sessionRedirect(s, Routes.twoFactorSetup), Routes.home);
    expect(sessionRedirect(s, Routes.changePassword), isNull);
  });
}
