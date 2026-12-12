import 'dart:async';

import 'package:app_badge_plus/app_badge_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../notifications/data/notifications.dart';

/// The number on the app icon. Launchers that only show a dot ignore it.
class AppBadge {
  const AppBadge();

  Future<void> set(int count) async {
    try {
      if (await AppBadgePlus.isSupported()) {
        await AppBadgePlus.updateBadge(count);
      }
    } catch (_) {
      // No badge on this launcher; the bell in the app still shows it.
    }
  }
}

final appBadgeProvider = Provider<AppBadge>((_) => const AppBadge());

/// Keeps the icon's number equal to the server's unread count (the bell's
/// count): set on sign-in, after every read and every push, cleared on
/// sign-out so the next user never sees someone else's number.
final appBadgeSyncProvider = Provider<void>((ref) {
  final badge = ref.read(appBadgeProvider);
  final signedIn = ref.watch(sessionProvider.select((s) => s is SignedIn));
  if (!signedIn) {
    unawaited(badge.set(0));
    return;
  }
  // A new sign-in reads the count afresh, not the last user's.
  Future.microtask(() => ref.invalidate(unreadCountProvider));
  ref.listen<AsyncValue<int>>(unreadCountProvider, (_, next) {
    final count = next.value;
    if (count != null && !next.isLoading) unawaited(badge.set(count));
  });
});
