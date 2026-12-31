import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:velora_alarm_sound/velora_alarm_sound.dart';

import '../../../core/db/app_database.dart';
import 'buzzer_store.dart';
import 'tracking_bus.dart';

/// The field alarm and the GPS warning (field-tracking.md "Platform notes
/// for the buzzer"). Used from the tracking service, the app and the
/// isolate that handles the alarm's buttons.
abstract final class TrackingNotifications {
  static final plugin = FlutterLocalNotificationsPlugin();

  // Channel sound and vibration are fixed when a channel is first made;
  // change the id (v3…) to change them, and add the old id to
  // [_oldChannels]. v1 used the phone's alarm tone, which some phones
  // played as the plain notification sound.
  static const alarmChannel = 'field_alarm_v2';
  static const _oldChannels = ['field_alarm_v1'];
  static const gpsChannel = 'tracking_gps_v1';
  static const alarmId = 7001;
  static const gpsId = 7002;

  /// A pushed field alarm (a manager buzzed, or the SO's zone exit).
  static const buzzerId = 7003;

  /// Pushes shown by the app while it's open (FCM shows nothing then).
  static const generalChannel = 'general_v1';

  /// Taps on notifications that aren't the field alarm (pushes).
  static void Function(NotificationResponse)? onOtherOpen;

  /// Velora's own buzzer (android/app/src/main/res/raw/velora_buzzer.ogg;
  /// to change it, replace that file with the same name and bump
  /// [alarmChannel]). On the alarm stream. The phone mutes a notification's
  /// sound on silent or vibrate, so there the app plays it itself
  /// ([_ringThroughSilent]), like an alarm clock.
  static const _soundName = 'velora_buzzer';
  static const _alarmSound = RawResourceAndroidNotificationSound(_soundName);

  /// The field alarm and the buzzer on iOS. The same beep repeated for 27 s
  /// (ios/Runner/velora_buzzer.caf): iOS plays a notification's sound once
  /// and replaces one of 30 s or more with the default. Muted on silent
  /// without Apple's Critical Alerts entitlement.
  @visibleForTesting
  static const iosAlarm = DarwinNotificationDetails(
    presentSound: true,
    presentAlert: true,
    sound: '$_soundName.caf',
    interruptionLevel: InterruptionLevel.timeSensitive,
  );

  /// The field alarm's two answers as buttons (the buzzer has none, as on
  /// Android). They answer without opening the app.
  static const _iosAlarmCategory = 'field_alarm';
  static const _iosFieldAlarm = DarwinNotificationDetails(
    presentSound: true,
    presentAlert: true,
    sound: '$_soundName.caf',
    interruptionLevel: InterruptionLevel.timeSensitive,
    categoryIdentifier: _iosAlarmCategory,
  );

  /// Rings on silent or vibrate too; stops by itself once neither the
  /// alarm nor the buzzer is showing.
  static Future<void> _ringThroughSilent() => VeloraAlarmSound.start(
    sound: _soundName,
    notificationIds: const [alarmId, buzzerId],
  );

  static bool _ready = false;

  static Future<void> init({
    void Function(NotificationResponse)? onOpen,
    void Function(NotificationResponse)? onAnswered,
  }) async {
    if (_ready && onOpen == null) return;
    await plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings(
          '@drawable/ic_stat_velora',
        ),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: [
            DarwinNotificationCategory(
              _iosAlarmCategory,
              actions: [
                DarwinNotificationAction.plain(
                  AlarmAnswer.working,
                  "I'm working",
                ),
                DarwinNotificationAction.plain(
                  AlarmAnswer.acknowledged,
                  'Acknowledge',
                ),
              ],
            ),
          ],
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
    final android = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    for (final id in _oldChannels) {
      await android?.deleteNotificationChannel(channelId: id);
    }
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
  }) async {
    await _showAlarm(alertId: alertId, title: title, body: body);
    await _ringThroughSilent();
  }

  static Future<void> _showAlarm({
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
      iOS: _iosFieldAlarm,
    ),
  );

  static Future<void> cancelAlarm() async {
    await plugin.cancel(id: alarmId);
    await VeloraAlarmSound.sync();
  }

  /// Like the field alarm, without answer buttons: opening it shows the
  /// alarm screen, where the answer is sent.
  static Future<void> showBuzzer({
    required String title,
    required String body,
    required String payload,
  }) async {
    // Kept on the side first: Android gives back no payload for a
    // notification still in the shade (see [buzzerPayload]).
    await _buzzerStore.write(payload);
    await _showBuzzer(title: title, body: body, payload: payload);
    await _ringThroughSilent();
  }

  static Future<void> _showBuzzer({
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
      iOS: iosAlarm,
    ),
  );

  static Future<void> cancelBuzzer() async {
    await plugin.cancel(id: buzzerId);
    await _buzzerStore.clear();
    await VeloraAlarmSound.sync();
  }

  /// Signed out: nothing of the last user's stays in the shade (alarms,
  /// and pushes the system showed) or goes on ringing.
  static Future<void> clearAll() async {
    await init();
    await plugin.cancelAll();
    await _buzzerStore.clear();
    await VeloraAlarmSound.sync();
  }

  /// Where the ringing buzzer's payload is kept. Swappable in tests.
  @visibleForTesting
  static BuzzerStore buzzerStoreForTest = FileBuzzerStore();
  static BuzzerStore get _buzzerStore => buzzerStoreForTest;

  /// The ringing buzzer's payload, if one is in the shade. The plugin's
  /// list of active notifications has no payloads on Android (only id,
  /// title and text), so it's the payload kept when the buzzer was shown.
  static Future<String?> buzzerPayload() async {
    try {
      final active = await plugin.getActiveNotifications();
      return buzzerPayloadFrom(
        inShade: active.any((n) => n.id == buzzerId),
        store: _buzzerStore,
      );
    } catch (_) {
      return null;
    }
  }

  /// [buzzerPayload] without the plugin: the kept payload while a buzzer
  /// is in the shade; otherwise null, and a stale one is dropped (answered
  /// from the notification, or swiped away).
  @visibleForTesting
  static Future<String?> buzzerPayloadFrom({
    required bool inShade,
    required BuzzerStore store,
  }) async {
    if (!inShade) {
      await store.clear();
      return null;
    }
    return store.read();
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
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      ),
    ),
  );

  static Future<void> cancelGpsOff() => plugin.cancel(id: gpsId);

  /// How long after tracking's last sign of life iOS shows [armStopped].
  static const stoppedAfter = Duration(minutes: 2);

  /// iOS pauses Velora the moment location is turned off, before any of our
  /// code runs, so [showGpsOff] comes too late when Velora is in the
  /// background. This leaves a notice with iOS ahead of time; each tick moves
  /// it on, and it shows once the ticks stop. Same id as [showGpsOff]: one
  /// replaces the other, and [cancelGpsOff] clears both.
  static Future<void> armStopped() async {
    await cancelGpsOff();
    await plugin.zonedSchedule(
      id: gpsId,
      title: 'Field tracking has stopped',
      body: 'Check that location is on, then open Velora to go on.',
      scheduledDate: tz.TZDateTime.now(tz.UTC).add(stoppedAfter),
      androidScheduleMode: AndroidScheduleMode.inexact, // not used on Android
      notificationDetails: const NotificationDetails(
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
    );
  }
}

/// An alarm button was pressed. Runs in whichever isolate the plugin uses:
/// the app's, or a background one when the app isn't open. The service
/// gets the answer at once; if it isn't running, the answer is saved and
/// it sends it when it next starts.
@pragma('vm:entry-point')
Future<void> onAlarmAction(NotificationResponse r) async {
  // The button already took the notification away: quiet at once.
  await VeloraAlarmSound.sync();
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
