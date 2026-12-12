import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../../core/db/app_database.dart';
import 'tracking_bus.dart';

/// The field alarm and the GPS warning (field-tracking.md "Platform notes
/// for the buzzer"). Used from the tracking service, the app and the
/// isolate that handles the alarm's buttons.
abstract final class TrackingNotifications {
  static final plugin = FlutterLocalNotificationsPlugin();

  // Channel sound and vibration are fixed when a channel is first made;
  // change the id (v2…) to change them.
  static const alarmChannel = 'field_alarm_v1';
  static const gpsChannel = 'tracking_gps_v1';
  static const alarmId = 7001;
  static const gpsId = 7002;

  /// A pushed field alarm (a manager buzzed, or the SO's zone exit).
  static const buzzerId = 7003;

  /// Pushes shown by the app while it's open (FCM shows nothing then).
  static const generalChannel = 'general_v1';

  /// Taps on notifications that aren't the field alarm (pushes).
  static void Function(NotificationResponse)? onOtherOpen;

  /// The phone's own alarm tone, on the alarm stream: it plays in silent
  /// mode, like an alarm clock.
  static const _alarmSound = UriAndroidNotificationSound(
    'content://settings/system/alarm_alert',
  );

  static bool _ready = false;

  static Future<void> init({
    void Function(NotificationResponse)? onOpen,
    void Function(NotificationResponse)? onAnswered,
  }) async {
    if (_ready && onOpen == null) return;
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_stat_velora'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (r) {
        if (_isAnswer(r)) {
          onAlarmAction(r);
          onAnswered?.call(r);
        } else {
          onOpen?.call(r);
          if (alarmIdFrom(r.payload) == null) onOtherOpen?.call(r);
        }
      },
      onDidReceiveBackgroundNotificationResponse: onAlarmAction,
    );
    _ready = true;
  }

  static bool _isAnswer(NotificationResponse r) =>
      r.actionId == AlarmAnswer.working ||
      r.actionId == AlarmAnswer.acknowledged;

  static String alarmPayload(String alertId) =>
      jsonEncode({'kind': 'alarm', 'alertId': alertId});

  /// The alert id when [payload] is the field alarm's.
  static String? alarmIdFrom(String? payload) {
    if (payload == null) return null;
    try {
      final m = jsonDecode(payload);
      return m is Map && m['kind'] == 'alarm' ? m['alertId'] as String? : null;
    } catch (_) {
      return null;
    }
  }

  /// Loud, looping (FLAG_INSISTENT) and full screen over the lock screen,
  /// with the two answers as buttons.
  static Future<void> showAlarm({
    required String alertId,
    required String title,
    required String body,
  }) => plugin.show(
    id: alarmId,
    title: title,
    body: body,
    payload: alarmPayload(alertId),
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        alarmChannel,
        'Field alarm',
        channelDescription:
            'Rings when you have stayed in one place too long during work hours.',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        fullScreenIntent: true,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        sound: _alarmSound,
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 900, 500, 900, 500, 900]),
        additionalFlags: Int32List.fromList([4]), // FLAG_INSISTENT
        ongoing: true,
        autoCancel: false,
        visibility: NotificationVisibility.public,
        actions: const [
          AndroidNotificationAction(
            AlarmAnswer.working,
            "I'm working",
            cancelNotification: true,
          ),
          AndroidNotificationAction(
            AlarmAnswer.acknowledged,
            'Acknowledge',
            cancelNotification: true,
          ),
        ],
      ),
      iOS: const DarwinNotificationDetails(
        presentSound: true,
        presentAlert: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      ),
    ),
  );

  static Future<void> cancelAlarm() => plugin.cancel(id: alarmId);

  /// Like the field alarm, without answer buttons: opening it shows the
  /// alarm screen, where the answer is sent.
  static Future<void> showBuzzer({
    required String title,
    required String body,
    required String payload,
  }) => plugin.show(
    id: buzzerId,
    title: title,
    body: body,
    payload: payload,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        alarmChannel,
        'Field alarm',
        channelDescription:
            'Rings when you have stayed in one place too long during work hours.',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        fullScreenIntent: true,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        sound: _alarmSound,
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 900, 500, 900, 500, 900]),
        additionalFlags: Int32List.fromList([4]), // FLAG_INSISTENT
        ongoing: true,
        autoCancel: false,
        visibility: NotificationVisibility.public,
      ),
      iOS: const DarwinNotificationDetails(
        presentSound: true,
        presentAlert: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      ),
    ),
  );

  static Future<void> cancelBuzzer() => plugin.cancel(id: buzzerId);

  /// The ringing buzzer's payload, if one is in the shade.
  static Future<String?> buzzerPayload() async {
    try {
      final active = await plugin.getActiveNotifications();
      return active.where((n) => n.id == buzzerId).firstOrNull?.payload;
    } catch (_) {
      return null;
    }
  }

  /// A normal notification, for a push that arrives while the app is open.
  static Future<void> showGeneral({
    required int id,
    required String title,
    required String body,
    required String payload,
  }) => plugin.show(
    id: id,
    title: title,
    body: body,
    payload: payload,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        generalChannel,
        'Notifications',
        channelDescription: 'Targets, announcements, approvals and alerts.',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
    ),
  );

  /// Whether the alarm is still in the shade; true when that can't be read,
  /// so a ringing alarm is never dropped by mistake.
  static Future<bool> alarmShowing() async {
    try {
      final active = await plugin.getActiveNotifications();
      return active.any((n) => n.id == alarmId);
    } catch (_) {
      return true;
    }
  }

  static Future<void> showGpsOff() => plugin.show(
    id: gpsId,
    title: 'Turn on location',
    body:
        'Field tracking needs GPS during work hours. Your manager is alerted if it stays off.',
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        gpsChannel,
        'Location is off',
        channelDescription: 'Shown while GPS is off during work hours.',
        importance: Importance.high,
        priority: Priority.high,
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: true,
      ),
    ),
  );

  static Future<void> cancelGpsOff() => plugin.cancel(id: gpsId);
}

/// An alarm button was pressed. Runs in whichever isolate the plugin uses:
/// the app's, or a background one when the app isn't open. The service
/// gets the answer at once; if it isn't running, the answer is saved and
/// it sends it when it next starts.
@pragma('vm:entry-point')
Future<void> onAlarmAction(NotificationResponse r) async {
  final alertId = TrackingNotifications.alarmIdFrom(r.payload);
  final answer = r.actionId;
  if (alertId == null || answer == null) return;
  if (alertId.startsWith('test-')) return; // the setup screen's test
  final at = DateTime.now().toUtc();
  if (TrackingBus.answer(alertId, answer, at)) return;

  WidgetsFlutterBinding.ensureInitialized();
  final db = AppDatabase.background();
  try {
    await (db.update(
      db.trackingAlerts,
    )..where((a) => a.id.equals(alertId) & a.response.isNull())).write(
      TrackingAlertsCompanion(response: Value(answer), respondedAt: Value(at)),
    );
  } finally {
    await db.close();
  }
}
