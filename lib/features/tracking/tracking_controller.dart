import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/db/app_database.dart';
import '../../core/format/format.dart' as fmt;
import '../../core/providers.dart';
import '../attendance/data/attendance_models.dart' show NextMark;
import '../attendance/data/attendance_repository.dart'
    show attendanceMonthProvider, todayAttendanceProvider;
import '../auth/models/me.dart';
import '../auth/session_controller.dart';
import '../field/data/own_alerts.dart';
import '../home/so_dashboard.dart' show soDashboardProvider;
import 'data/tracking_rules.dart';
import 'service/tracking_bus.dart';
import 'service/tracking_notifications.dart';
import 'service/tracking_service.dart';

/// What the app knows about field tracking, for the Home chip, the setup
/// screen and the alarm.
class TrackingStatus {
  const TrackingStatus({
    this.running = false,
    this.phase,
    this.gpsOn = true,
    this.lastFixAt,
    this.pendingPings = 0,
    this.ringingAlertId,
    this.stoppedWhy,
  });

  final bool running;
  final WorkPhase? phase;
  final bool gpsOn;
  final DateTime? lastFixAt;
  final int pendingPings;

  /// The inactivity alarm waiting for an answer.
  final String? ringingAlertId;

  /// Why the service last stopped by itself (end of hours, signed out…).
  final String? stoppedWhy;

  TrackingStatus copyWith({
    bool? running,
    WorkPhase? Function()? phase,
    bool? gpsOn,
    DateTime? Function()? lastFixAt,
    int? pendingPings,
    String? Function()? ringingAlertId,
    String? Function()? stoppedWhy,
  }) => TrackingStatus(
    running: running ?? this.running,
    phase: phase == null ? this.phase : phase(),
    gpsOn: gpsOn ?? this.gpsOn,
    lastFixAt: lastFixAt == null ? this.lastFixAt : lastFixAt(),
    pendingPings: pendingPings ?? this.pendingPings,
    ringingAlertId: ringingAlertId == null
        ? this.ringingAlertId
        : ringingAlertId(),
    stoppedWhy: stoppedWhy == null ? this.stoppedWhy : stoppedWhy(),
  );
}

final trackingProvider = NotifierProvider<TrackingController, TrackingStatus>(
  TrackingController.new,
);

/// Starts the tracking service at check-in and stops it at check-out
/// (BR-7.1, D-052), passes the SO's activity to it, and shows the alarm.
/// The service does the tracking itself, so it goes on with the app closed.
class TrackingController extends Notifier<TrackingStatus> {
  static const _device = MethodChannel('velora/device');
  static bool _initialised = false;
  DateTime? _lastTouch;

  /// The day the service found checked out by someone else.
  String? _endedDay;

  @override
  TrackingStatus build() {
    if (Platform.isAndroid || Platform.isIOS) {
      _init();
      ref.onDispose(
        () => FlutterForegroundTask.removeTaskDataCallback(_onService),
      );
      // Tracking belongs to the session, however it ended: logged out on
      // any screen, or by the server.
      ref.listen(sessionProvider, (prev, next) {
        if (next is SignedOut && prev is! SignedOut) unawaited(stop());
      });
    }
    return const TrackingStatus();
  }

  void _init() {
    if (!_initialised) {
      _initialised = true;
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'field_tracking',
          channelName: 'Field tracking',
          channelDescription: 'Shown while your work route is being recorded.',
          channelImportance: NotificationChannelImportance.LOW,
          priority: NotificationPriority.LOW,
          onlyAlertOnce: true,
        ),
        iosNotificationOptions: const IOSNotificationOptions(
          showNotification: false,
          playSound: false,
        ),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.repeat(15000),
          autoRunOnBoot: true,
          autoRunOnMyPackageReplaced: true,
          allowWakeLock: true,
          allowWifiLock: true,
        ),
      );
    }
    FlutterForegroundTask.addTaskDataCallback(_onService);
    unawaited(
      TrackingNotifications.init(
        onOpen: (r) {
          final id = TrackingNotifications.alarmIdFrom(r.payload);
          if (id != null) _ring(id);
        },
        // Answered from the notification's buttons with the app open.
        onAnswered: (_) {
          state = state.copyWith(ringingAlertId: () => null);
          unawaited(
            _device
                .invokeMethod<void>('setShowOverLock', false)
                .catchError((_) {}),
          );
        },
      ).then((_) => _checkLaunch()),
    );
    unawaited(_refreshRunning());
  }

  /// Opened by the alarm's full-screen intent or a tap on it.
  Future<void> _checkLaunch() async {
    final NotificationAppLaunchDetails? d = await TrackingNotifications.plugin
        .getNotificationAppLaunchDetails();
    if (d?.didNotificationLaunchApp != true) return;
    final id = TrackingNotifications.alarmIdFrom(
      d!.notificationResponse?.payload,
    );
    if (id != null && d.notificationResponse?.actionId == null) _ring(id);
  }

  void _ring(String alertId) =>
      state = state.copyWith(ringingAlertId: () => alertId);

  Future<void> _refreshRunning() async {
    final running = await FlutterForegroundTask.isRunningService;
    state = state.copyWith(running: running);
    if (running) TrackingBus.send({'type': 'hello'});
  }

  void _onService(Object data) {
    if (data is! Map) return;
    switch (data['type']) {
      case StatusKeys.type:
        final alertId = data['alertId'] as String?;
        state = state.copyWith(
          running: true,
          phase: () => WorkPhase.values
              .where((p) => p.name == data['phase'])
              .firstOrNull,
          gpsOn: data['gpsOn'] as bool? ?? true,
          lastFixAt: () =>
              DateTime.tryParse(data['lastFixAt'] as String? ?? ''),
          pendingPings: (data['pendingPings'] as num?)?.toInt() ?? 0,
          // The service is the truth about the alarm: answered elsewhere
          // (the notification's buttons) clears it here too.
          ringingAlertId: () =>
              _isTest(state.ringingAlertId) ? state.ringingAlertId : alertId,
          stoppedWhy: () => null,
        );
      case 'alertsSent':
        // An alert or an answer reached the server: Home's count is stale.
        ref.invalidate(soDashboardProvider);
        ref.invalidate(myOpenAlertsProvider);
      case 'stopped':
        state = state.copyWith(
          running: false,
          ringingAlertId: () => null,
          stoppedWhy: () => data['why'] as String?,
        );
        if (data['why'] == TrackingBus.checkedOutElsewhere) {
          // Home still has the old day: read it again.
          final now = DateTime.now();
          _endedDay = fmt.apiDate(now);
          ref.invalidate(attendanceMonthProvider(fmt.apiMonth(now)));
          ref.invalidate(todayAttendanceProvider);
        }
    }
  }

  // ------------------------------------------------------------ lifecycle

  /// Should the service run now? Called on start, on foreground and after
  /// attendance changes. Starts it only from the foreground (Android 12+
  /// allows nothing else); never asks the user anything.
  Future<void> ensure() async {
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    final session = ref.read(sessionProvider);
    if (session is! SignedIn) return;
    final me = session.me;
    final today = ref.read(todayAttendanceProvider).value;
    final running = await FlutterForegroundTask.isRunningService;
    if (!me.tracking.enabled || today == null) {
      state = state.copyWith(running: running);
      return;
    }
    final phase = workPhase(me.tracking, DateTime.now());
    final should =
        today.next == NextMark.checkOut &&
        (phase == WorkPhase.before || phase == WorkPhase.during);
    if (should && !running) {
      // The service just stopped for a check-out made elsewhere and today is
      // still being re-read: don't start again from the old copy. The fresh
      // one calls this again (AlarmLayer).
      final now = DateTime.now();
      if (_endedDay == fmt.apiDate(now) &&
          ref.read(attendanceMonthProvider(fmt.apiMonth(now))).isLoading) {
        state = state.copyWith(running: false);
        return;
      }
      if (await essentialsMissing()) {
        state = state.copyWith(running: false);
        return;
      }
      await _start(me);
    } else if (!should && running && today.next != NextMark.checkOut) {
      // Checked out, or no check-in at all: one the server refused (or
      // one deleted) counted while it waited to send, and started this.
      await stop();
    } else {
      state = state.copyWith(running: running);
      if (running) TrackingBus.send({'type': 'hello'});
    }
  }

  /// What the service can't run without. The rest (all-the-time location,
  /// battery, full-screen alarm) is recommended on the setup screen.
  Future<bool> essentialsMissing() async {
    final r = await TrackingReadiness.check();
    return !r.essentialsOk;
  }

  Future<void> _start(Me me) async {
    await FlutterForegroundTask.saveData(
      key: TrackingJob.key,
      value: TrackingJob(
        userId: me.id,
        day: fmt.apiDate(DateTime.now()),
        config: me.raw['tracking'] as Map<String, dynamic>,
      ).encode(),
    );
    final r = await FlutterForegroundTask.startService(
      serviceId: 401,
      serviceTypes: const [ForegroundServiceTypes.location],
      notificationTitle: 'Field tracking is on',
      notificationText: 'Starting…',
      // A white silhouette: Android draws status-bar icons that way.
      notificationIcon: const NotificationIcon(
        metaDataName: 'com.velora.app.notification_icon',
        backgroundColor: Color(0xFF064E3B),
      ),
      callback: trackingServiceMain,
    );
    state = state.copyWith(
      running: r is ServiceRequestSuccess,
      stoppedWhy: () => null,
    );
  }

  /// Check-out, sign-out: the service sends what it holds and stops.
  Future<void> stop() async {
    if (!TrackingBus.send({'type': 'finish'})) {
      await FlutterForegroundTask.removeData(key: TrackingJob.key);
      await FlutterForegroundTask.stopService();
    }
    state = state.copyWith(running: false, ringingAlertId: () => null);
  }

  // ------------------------------------------------------------ activity

  /// The SO used the app: inactivity timer from zero (BR-7.2). Throttled.
  void touch() {
    final now = DateTime.now();
    if (_lastTouch != null &&
        now.difference(_lastTouch!) < const Duration(seconds: 30)) {
      return;
    }
    _lastTouch = now;
    TrackingBus.activity();
  }

  static bool _isTest(String? id) => id?.startsWith('test-') ?? false;

  /// Rings the real alarm after [delay], so the SO can lock the phone and
  /// hear it. Nothing reaches the server.
  Future<void> testAlarm({Duration delay = const Duration(seconds: 10)}) async {
    await Future<void>.delayed(delay);
    final id = 'test-${DateTime.now().millisecondsSinceEpoch}';
    await TrackingNotifications.showAlarm(
      alertId: id,
      title: 'Test alarm',
      body: "This is how the field alarm sounds. Tap I'm working to stop it.",
    );
    _ring(id);
  }

  /// The SO pressed I'm working or Acknowledge on the alarm screen.
  /// An answer from the notification's buttons runs in another isolate and
  /// only removes the notification: drop the alarm screen to match.
  Future<void> syncRinging() async {
    if (state.ringingAlertId == null) return;
    if (await TrackingNotifications.alarmShowing()) return;
    state = state.copyWith(ringingAlertId: () => null);
    try {
      await _device.invokeMethod<void>('setShowOverLock', false);
    } catch (_) {}
  }

  Future<void> answer(String response) async {
    final id = state.ringingAlertId;
    if (id == null) return;
    final at = DateTime.now().toUtc();
    state = state.copyWith(ringingAlertId: () => null);
    await TrackingNotifications.cancelAlarm();
    try {
      await _device.invokeMethod<void>('setShowOverLock', false);
    } catch (_) {}
    if (_isTest(id)) return;
    if (TrackingBus.answer(id, response, at)) return;
    // The service isn't running: save it; it sends it when it next starts.
    final db = ref.read(databaseProvider);
    await (db.update(
      db.trackingAlerts,
    )..where((a) => a.id.equals(id) & a.response.isNull())).write(
      TrackingAlertsCompanion(
        response: Value(response),
        respondedAt: Value(at),
      ),
    );
  }
}

/// One thing the phone needs for tracking, and whether it has it.
class ReadinessItem {
  const ReadinessItem(this.ok, {this.essential = false});
  final bool ok;
  final bool essential;
}

/// Permissions and settings field tracking depends on
/// (field-tracking.md "Lifecycle", "Gotchas").
class TrackingReadiness {
  const TrackingReadiness({
    required this.gpsOn,
    required this.location,
    this.precise = true,
    required this.locationAlways,
    required this.notifications,
    required this.battery,
    required this.fullScreen,
  });

  final bool gpsOn;
  final bool location; // while in use at least

  /// iPhones can give an app only a rough area (kilometres): no use for
  /// tracking. Always true on Android, which tells by each fix's accuracy.
  final bool precise;
  final bool locationAlways;
  final bool notifications;
  final bool battery; // not optimised (Android)
  final bool fullScreen; // full-screen alarm allowed (Android 14+)

  bool get essentialsOk => gpsOn && location && precise && notifications;
  bool get allOk => essentialsOk && locationAlways && battery && fullScreen;

  static Future<TrackingReadiness> check() async {
    final gps = await _gpsOn();
    final perm = await _locationPermission();
    final notif =
        await FlutterForegroundTask.checkNotificationPermission() ==
        NotificationPermission.granted;
    var battery = true, fullScreen = true, precise = true;
    if (Platform.isIOS && perm.$1) {
      precise =
          await Geolocator.getLocationAccuracy() !=
          LocationAccuracyStatus.reduced;
    }
    if (Platform.isAndroid) {
      battery = await FlutterForegroundTask.isIgnoringBatteryOptimizations;
      fullScreen = await canUseFullScreenAlarm();
    }
    return TrackingReadiness(
      gpsOn: gps,
      location: perm.$1,
      precise: precise,
      locationAlways: perm.$2,
      notifications: notif,
      battery: battery,
      fullScreen: fullScreen,
    );
  }
}

Future<bool> _gpsOn() => Geolocator.isLocationServiceEnabled();

/// (granted at least while in use, granted all the time)
Future<(bool, bool)> _locationPermission() async {
  final p = await Geolocator.checkPermission();
  return (
    p == LocationPermission.always || p == LocationPermission.whileInUse,
    p == LocationPermission.always,
  );
}

/// Android 14+ may refuse full-screen alarms until the user allows them.
Future<bool> canUseFullScreenAlarm() async {
  try {
    return await const MethodChannel(
          'velora/device',
        ).invokeMethod<bool>('canFullScreen') ??
        true;
  } catch (_) {
    return true;
  }
}
