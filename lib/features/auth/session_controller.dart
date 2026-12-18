import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/error_reporting.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers.dart';
import 'data/auth_repository.dart';
import 'models/me.dart';

/// Where the user is in the sign-in flow. The router reads this to decide
/// which screen to show.
sealed class SessionState {
  const SessionState();
}

/// Restoring a saved session at startup (splash).
class SessionRestoring extends SessionState {
  const SessionRestoring();
}

class SignedOut extends SessionState {
  const SignedOut({this.message});

  /// Why the user was signed out, shown on the login screen.
  final String? message;
}

/// Password was right; waiting for the 6-digit code.
class AwaitingTwoFactor extends SessionState {
  const AwaitingTwoFactor(this.challengeToken, this.expiresAt, this.phone);
  final String challengeToken;
  final DateTime expiresAt;
  final String phone;
}

class SignedIn extends SessionState {
  const SignedIn(this.me, {this.offline = false});
  final Me me;

  /// Opened from the cached profile because the server couldn't be reached.
  final bool offline;
}

/// Steps run at the start of an explicit logout, while the session still
/// works. Features add to it (push unregisters the phone), so the session
/// doesn't depend on them: they already depend on the session.
final beforeLogoutProvider = Provider<List<Future<void> Function()>>((_) => []);

final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);

/// The signed-in user's id. State that outlives its screen (a list, a
/// filter, a count) watches this, so the next user on the same phone never
/// sees the last one's.
final currentUserIdProvider = Provider<String?>(
  (ref) =>
      ref.watch(sessionProvider.select((s) => s is SignedIn ? s.me.id : null)),
);

class SessionController extends Notifier<SessionState> {
  AuthRepository get _auth => ref.read(authRepositoryProvider);

  @override
  SessionState build() {
    final api = ref.read(apiClientProvider);
    api.onRefreshed = (data) {
      final user = data['user'];
      if (user is Map) _setMe(Me.fromJson(user.cast()));
    };
    api.onSessionEnded = () {
      if (state is! SignedOut) {
        _signOutLocally('Your session has ended. Please sign in again.');
      }
    };
    // A route answered 403 PASSWORD_CHANGE_REQUIRED or
    // TWO_FACTOR_SETUP_REQUIRED: re-read the profile and the router follows.
    api.onAccessRestricted = () => reloadMe().catchError((_) {});
    Future.microtask(_restore);
    return const SessionRestoring();
  }

  /// Startup: use the saved refresh token. Offline, open with the cached
  /// profile so field work (invoices, outlets, the alarm) still works.
  Future<void> _restore() async {
    final store = ref.read(secureStoreProvider);
    final api = ref.read(apiClientProvider);
    if (await store.readRefreshToken() == null) {
      state = const SignedOut();
      return;
    }
    if (await api.refresh()) {
      // onRefreshed set the state, unless the tracking service had just
      // refreshed and its token was used: then read the profile.
      if (state is SessionRestoring) {
        // (reloadMe would do nothing here: it only runs once signed in.)
        try {
          _setMe(await _auth.me());
          return;
        } catch (_) {
          // Fall through to the cached profile.
        }
      } else {
        return;
      }
    }
    if (state is SignedOut) return; // refresh rejected → session ended

    final cached = await store.readCachedMe();
    if (cached != null) {
      _setMe(
        Me.fromJson(jsonDecode(cached) as Map<String, dynamic>),
        offline: true,
      );
    } else {
      state = const SignedOut();
    }
  }

  void _setMe(Me me, {bool offline = false}) {
    state = SignedIn(me, offline: offline);
    if (!offline) {
      ref.read(secureStoreProvider).writeCachedMe(jsonEncode(me.raw));
    }
    ErrorReporting.setUser(me.id);
  }

  Future<void> login(String phone, String password) async {
    final r = await _auth.login(phone, password);
    switch (r) {
      case LoginSession(:final me):
        _setMe(me);
      case LoginChallenge(:final challengeToken, :final expiresAt):
        state = AwaitingTwoFactor(challengeToken, expiresAt, phone);
    }
  }

  Future<void> verifyTwoFactor({String? code, String? recoveryCode}) async {
    final s = state;
    if (s is! AwaitingTwoFactor) return;
    try {
      final me = await _auth.verifyTwoFactor(
        s.challengeToken,
        code: code,
        recoveryCode: recoveryCode,
      );
      _setMe(me);
    } on ApiException catch (e) {
      // A wrong code (INVALID_TWO_FACTOR_CODE) keeps the same challenge.
      // An expired or used one can't be retried: back to the password.
      if (e.code == 'TWO_FACTOR_CHALLENGE_EXPIRED' ||
          DateTime.now().isAfter(s.expiresAt)) {
        state = const SignedOut(
          message: 'That took too long. Please sign in again.',
        );
      } else if (e.code == 'TOO_MANY_ATTEMPTS') {
        state = const SignedOut(
          message:
              'Too many wrong attempts. Your account is locked for 15 minutes.',
        );
      }
      rethrow;
    }
  }

  void cancelTwoFactor() => state = const SignedOut();

  /// Re-load the profile and permissions (on app foreground, after changes).
  Future<void> reloadMe() async {
    if (state is! SignedIn) return;
    try {
      _setMe(await _auth.me());
    } on ApiException catch (e) {
      if (!e.isRetryable) rethrow;
    }
  }

  /// This session stays logged in; the server ends every other session of
  /// the user (auth.md). Re-read the profile so `mustChangePassword` clears.
  /// A wrong current password is `401 INVALID_CREDENTIALS`, for the screen.
  Future<void> changePassword(String current, String next) async {
    if (state is! SignedIn) return;
    await _auth.changePassword(current, next);
    await reloadMe();
  }

  Future<List<String>> enableTwoFactor(String code) async {
    final codes = await _auth.enableTwoFactor(code);
    return codes; // reloadMe() after the user has saved the codes
  }

  /// The new codes are shown first; reloadMe() once they're saved.
  Future<List<String>> newRecoveryCodes(String code) =>
      _auth.newRecoveryCodes(code);

  /// Turning it off also counts as skipped, so sign-in won't offer the
  /// setup again (auth.md "Turn off").
  Future<void> disableTwoFactor(String code) async {
    await _auth.disableTwoFactor(code);
    await reloadMe();
  }

  Future<void> skipTwoFactor() async {
    await _auth.skipTwoFactor();
    await reloadMe();
  }

  /// TODO(outbox): block logout while unsynced invoices exist, unless the
  /// user confirms losing them (offline-sync.md, edge cases).
  /// Explicit logout: the server session ends and everything local goes
  /// with it (the More screen warns first if anything is still unsent).
  Future<void> logout() async {
    // While the session still works, e.g. this phone stops getting pushes.
    for (final step in List.of(ref.read(beforeLogoutProvider))) {
      await step();
    }
    await _auth.logout();
    _signOutLocally(null);
    await ref.read(databaseProvider).wipe();
  }

  void _signOutLocally(String? message) {
    ref.read(apiClientProvider).clearTokens();
    ErrorReporting.setUser(null);
    state = SignedOut(message: message);
  }
}
