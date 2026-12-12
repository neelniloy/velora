import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../service/tracking_notifications.dart';
import '../tracking_controller.dart';

/// Meta key: the Dhaka day the full-screen alarm was last asked for.
const fullScreenAskedKey = 'tracking.fullScreenAsked';

/// After a tracked check-in: Android 14+ doesn't let the field alarm wake a
/// locked phone until the user allows full-screen notifications, and most
/// phones start without it. Asks at most once a day until it's allowed.
/// [canFullScreen] and [openSettings] are for tests.
Future<void> askFullScreenAlarm(
  BuildContext context,
  AppDatabase db, {
  Future<bool> Function()? canFullScreen,
  Future<void> Function()? openSettings,
  DateTime? now,
}) async {
  if (canFullScreen == null && !Platform.isAndroid) return;
  if (await (canFullScreen ?? canUseFullScreenAlarm)()) return;
  final today = fmt.apiDate(now ?? DateTime.now());
  if (await db.readMeta(fullScreenAskedKey) == today) return;
  await db.writeMeta(fullScreenAskedKey, today);
  if (!context.mounted) return;

  final allow = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Let the field alarm wake your phone'),
      content: const Text(
        'If you stay in one place too long, an alarm asks if you\'re '
        'working. Without this setting it only shows as a notification '
        'and you may miss it, and then your manager is alerted.\n\n'
        'On the next screen, turn on Velora.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Allow'),
        ),
      ],
    ),
  );
  if (allow != true) return;
  await (openSettings ?? _openFullScreenSettings)();
}

Future<void> _openFullScreenSettings() async {
  await TrackingNotifications.plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.requestFullScreenIntentPermission();
}
