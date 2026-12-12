import 'dart:async';
import 'dart:io';

import 'package:app_badge_plus/app_badge_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../notifications/data/notifications.dart';
import '../tracking/service/tracking_notifications.dart';

/// The number on the app icon.
///
/// iPhones and some Android launchers show the number set here. Samsung
/// One UI 7 takes its badge from the app's notifications in the shade
/// instead, so once everything is read those are cleared too.
class AppBadge {
  const AppBadge();

  Future<void> set(int count) async {
    try {
      if (await AppBadgePlus.isSupported()) {
        await AppBadgePlus.updateBadge(count);
      }
    } catch (_) {
      // No number on this launcher; the bell in the app still shows it.
    }
    if (count == 0 && Platform.isAndroid) await _clearRead();
  }

  /// Notifications the user has read in the app. Tracking and the alarms
  /// are on other channels and stay.
  Future<void> _clearRead() async {
    try {
      final plugin = TrackingNotifications.plugin;
      for (final n in await plugin.getActiveNotifications()) {
        if (n.channelId == TrackingNotifications.generalChannel &&
            n.id != null) {
          await plugin.cancel(id: n.id!, tag: n.tag);
        }
      }
    } catch (_) {}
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
