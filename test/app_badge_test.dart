import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/notifications/data/notifications.dart';
import 'package:velora/features/push/app_badge.dart';

class _Badge extends AppBadge {
  final counts = <int>[];

  @override
  Future<void> set(int count) async => counts.add(count);
}

/// Starts signed in; [signOut] flips it.
class _Session extends SessionController {
  @override
  SessionState build() => SignedIn(
    Me.fromJson({
      'id': 'me',
      'name': 'Rakibul Islam',
      'phone': '01700000000',
      'email': null,
      'role': {'id': 'r50', 'name': 'ASM', 'level': 50},
      'permissions': <String>[],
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

  void signOut() => state = const SignedOut();
}

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('the icon follows the unread count and clears on sign-out', () async {
    final badge = _Badge();
    var unread = 3;
    final c = ProviderContainer(
      overrides: [
        appBadgeProvider.overrideWithValue(badge),
        sessionProvider.overrideWith(_Session.new),
        unreadCountProvider.overrideWith((ref) async => unread),
      ],
    );
    addTearDown(c.dispose);

    c.listen(appBadgeSyncProvider, (_, _) {});
    await _settle();
    expect(badge.counts.last, 3);

    // A push or a read: the count is read again.
    unread = 1;
    c.invalidate(unreadCountProvider);
    await _settle();
    expect(badge.counts.last, 1);

    (c.read(sessionProvider.notifier) as _Session).signOut();
    await _settle();
    expect(badge.counts.last, 0);
  });

  test('a failed read leaves the icon as it was', () async {
    final badge = _Badge();
    final c = ProviderContainer(
      overrides: [
        appBadgeProvider.overrideWithValue(badge),
        sessionProvider.overrideWith(_Session.new),
        unreadCountProvider.overrideWith((ref) async => throw Exception('x')),
      ],
    );
    addTearDown(c.dispose);

    c.listen(appBadgeSyncProvider, (_, _) {});
    await _settle();
    expect(badge.counts, isEmpty);
  });
}
