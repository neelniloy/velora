import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_client.dart';
import '../../../core/network/device_headers.dart';
import '../../../core/storage/secure_store.dart';
import '../../auth/models/me.dart' show TrackingConfig;
import '../data/attendance_check.dart';
import '../data/tracking_rules.dart';
import '../data/tracking_upload.dart';
import 'tracking_bus.dart';
import 'tracking_notifications.dart';

/// What the app hands the service when it starts it (saved with
/// `FlutterForegroundTask.saveData`, so a restart by the system finds it).
class TrackingJob {
  const TrackingJob({
    required this.userId,
    required this.day,
    required this.config,
  });

  final String userId;

  /// The Dhaka date of the check-in. Tracking never carries over to the
  /// next day: that needs a new check-in (BR-7.1, D-052).
  final String day;
  final Map<String, dynamic> config;

  static const key = 'velora.tracking.job';

  String encode() =>
      jsonEncode({'userId': userId, 'day': day, 'config': config});

  static TrackingJob? decode(Object? s) {
    if (s is! String) return null;
    try {
      final m = jsonDecode(s) as Map<String, dynamic>;
      return TrackingJob(
        userId: m['userId'] as String,
        day: m['day'] as String,
        config: (m['config'] as Map).cast(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// The service's report to the app (sent with every tick and on request).
abstract final class StatusKeys {
  static const type = 'status';
}

@pragma('vm:entry-point')
void trackingServiceMain() {
  FlutterForegroundTask.setTaskHandler(TrackingTaskHandler());
}

/// Runs in the foreground service's own isolate, from check-in to check-out
/// or the end of work hours, whether or not the app is open
/// (field-tracking.md "Lifecycle"). It takes fixes, keeps them in the ping
/// buffer, uploads them every 2 minutes, runs the inactivity timer and
/// rings the alarm. It sends its own alerts and answers.
///
/// iPhones have no foreground service: this runs in a second engine of the
/// app, and iOS lets the app run in the background only while it receives
/// locations. So there the location stream starts with the service, while
/// the app is open, and is never restarted: with "While Using" location,
/// iOS refuses a stream started in the background. Closing the app from
/// the app switcher ends it (AppDelegate tells the SO to open it again).
class TrackingTaskHandler extends TaskHandler {
  static const _uploadEvery = Duration(minutes: 2);
  static const _configEvery = Duration(minutes: 30);
  static const _ring = RingSchedule();

  late TrackingJob _job;
  late TrackingConfig _config;
  late InactivityDetector _detector;
  AppDatabase? _db;
  ApiClient? _api;
  TrackingUploader? _uploader;
  AttendanceCheck? _attendance;
  final _battery = Battery();

  /// Last battery reading (0–100), taken each tick and sent with every fix.
  int? _batteryLevel;

  final _port = ReceivePort();
  StreamSubscription<Position>? _fixes;
  final _pings = PingFilter();
  StreamSubscription<List<ConnectivityResult>>? _net;

  DateTime? _lastFixAt;
  DateTime? _lastUpload;
  DateTime? _lastConfig;
  bool _gpsOn = true;
  bool _uploading = false;
  bool _finishing = false;
  String _notice = '';

  // The alert ringing now, if any.
  String? _alertId;
  DateTime? _alertRaisedAt;
  bool _sounding = false;
  DateTime? _shownAt;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    fmt.initFormats();
    IsolateNameServer.removePortNameMapping(TrackingBus.servicePort);
    IsolateNameServer.registerPortWithName(
      _port.sendPort,
      TrackingBus.servicePort,
    );
    _port.listen((m) {
      if (m is Map) unawaited(_onMessage(m.cast()));
    });

    final job = TrackingJob.decode(
      await FlutterForegroundTask.getData<String>(key: TrackingJob.key),
    );
    if (job == null || job.day != fmt.apiDate(DateTime.now())) {
      // Restarted by the system on another day, or never set up.
      await FlutterForegroundTask.stopService();
      return;
    }
    _job = job;
    _config = TrackingConfig.fromJson(job.config);
    _detector = InactivityDetector(
      radiusM: _config.radiusM.toDouble(),
      limit: Duration(minutes: _config.inactivityMinutes),
    );

    _db = AppDatabase.background();
    final store = SecureStore();
    final headers = DeviceHeaders(store);
    await headers.init();
    final api = ApiClient(store: store, deviceHeaders: headers);
    api.onSessionEnded = () => unawaited(_finish('Signed out'));
    await api.adoptStoredAccessToken();
    _api = api;
    _attendance = AttendanceCheck(api, day: job.day, startedAt: DateTime.now());
    _uploader = TrackingUploader(_db!, api)
      ..onAlertsSent = () =>
          FlutterForegroundTask.sendDataToMain({'type': 'alertsSent'});

    await TrackingNotifications.init();
    _net = Connectivity().onConnectivityChanged.listen((r) {
      if (!r.contains(ConnectivityResult.none)) unawaited(_upload());
    });

    await _resumeOpenAlert();
    await _tick(DateTime.now());
  }

  @override
  void onRepeatEvent(DateTime timestamp) => unawaited(_tick(DateTime.now()));

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _fixes?.cancel();
    await _net?.cancel();
    IsolateNameServer.removePortNameMapping(TrackingBus.servicePort);
    _port.close();
    await TrackingNotifications.cancelGpsOff();
    if (_sounding) await TrackingNotifications.cancelAlarm();
    // One last try for whatever is still on the phone.
    try {
      await _upload(force: true).timeout(const Duration(seconds: 10));
    } catch (_) {}
    await _db?.close();
  }

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp();

  // ------------------------------------------------------------ the tick

  Future<void> _tick(DateTime now) async {
    if (_db == null || _finishing) return;
    if (fmt.apiDate(now) != _job.day) return _finish('A new day');

    switch (workPhase(_config, now)) {
      case WorkPhase.after:
        return _finish('Work hours are over');
      case WorkPhase.dayOff:
        return _finish('Not a work day');
      case WorkPhase.before:
        if (Platform.isIOS) {
          // Keeps the app awake until work starts; nothing is recorded
          // before then (_onFix).
          await _checkGps();
          if (_gpsOn) await _startFixes();
          await _armStopped();
        } else {
          await _stopFixes();
        }
        _setNotice('Starts at ${fmt.clock(_config.workStart)}');
        if (await _checkedOutElsewhere(now)) return;
      case WorkPhase.during:
        await _readBattery();
        await _checkGps();
        if (_gpsOn) await _startFixes();
        await _armStopped();
        if (_detector.check(now.toUtc())) await _raise(now.toUtc());
        await _updateRing(now);
        if (_lastUpload == null ||
            now.difference(_lastUpload!) >= _uploadEvery) {
          await _upload();
        }
        if (_lastConfig == null ||
            now.difference(_lastConfig!) >= _configEvery) {
          await _refreshConfig();
        }
        if (await _checkedOutElsewhere(now)) return;
        _setNotice(
          _gpsOn
              ? (_lastFixAt == null
                    ? 'Finding your location…'
                    : 'Last location ${fmt.time(_lastFixAt)}')
              : 'Location is off',
        );
    }
    await _report();
  }

  /// Ends tracking when the server has a check-out this phone didn't make.
  Future<bool> _checkedOutElsewhere(DateTime now) async {
    if (!(await _attendance?.ended(now) ?? false)) return false;
    await _finish(TrackingBus.checkedOutElsewhere);
    return true;
  }

  void _setNotice(String text) {
    if (text == _notice) return;
    _notice = text;
    FlutterForegroundTask.updateService(
      notificationTitle: 'Field tracking is on',
      notificationText: text,
    );
  }

  Future<void> _readBattery() async {
    try {
      _batteryLevel = await _battery.batteryLevel;
    } catch (_) {
      // Not available on this phone: pings go without it.
    }
  }

  Future<void> _checkGps() async {
    final on =
        await Geolocator.isLocationServiceEnabled() &&
        switch (await Geolocator.checkPermission()) {
          LocationPermission.always || LocationPermission.whileInUse => true,
          _ => false,
        };
    if (on == _gpsOn) return;
    _gpsOn = on;
    if (on) {
      await TrackingNotifications.cancelGpsOff();
    } else {
      await _stopFixes();
      await TrackingNotifications.showGpsOff();
    }
  }

  /// iOS only: see [TrackingNotifications.armStopped]. With location off the
  /// SO has been told already.
  Future<void> _armStopped() async {
    if (!Platform.isIOS || !_gpsOn || _finishing) return;
    try {
      await TrackingNotifications.armStopped();
    } catch (e) {
      debugPrint('Tracking notice not scheduled: $e');
    }
  }

  Future<void> _startFixes() async {
    if (_fixes != null) return;
    _fixes =
        Geolocator.getPositionStream(
          locationSettings: Platform.isIOS
              ? AppleSettings(
                  accuracy: LocationAccuracy.high,
                  distanceFilter: 0,
                  pauseLocationUpdatesAutomatically: false,
                  allowBackgroundLocationUpdates: true,
                  showBackgroundLocationIndicator: true,
                )
              : AndroidSettings(
                  accuracy: LocationAccuracy.high,
                  distanceFilter: 0,
                  intervalDuration: Duration(seconds: _config.pingIntervalS),
                ),
        ).listen(
          (p) => unawaited(_onFix(p)),
          // iOS: only location being off ends the stream, and the SO is
          // told at once, before iOS puts the app to sleep.
          // Android: the next tick retries.
          onError: (_) =>
              unawaited(Platform.isIOS ? _checkGps() : _stopFixes()),
        );
  }

  Future<void> _stopFixes() async {
    await _fixes?.cancel();
    _fixes = null;
  }

  Future<void> _onFix(Position p) async {
    final db = _db;
    if (db == null) return;
    final at = p.timestamp.toUtc();
    if (Platform.isIOS) {
      final now = DateTime.now();
      if (workPhase(_config, now) != WorkPhase.during) return;
      if (PingFilter.isStale(at, now)) return;
    }
    _lastFixAt = at;
    // Android already sends them at the interval.
    final keep =
        !Platform.isIOS ||
        _pings.keep(at, Duration(seconds: _config.pingIntervalS));
    if (keep) await _savePing(db, p, at);
    final due = _detector.onFix(
      Fix(p.latitude, p.longitude, at, accuracyM: p.accuracy),
    );
    if (due) await _raise(DateTime.now().toUtc());
  }

  Future<void> _savePing(AppDatabase db, Position p, DateTime at) async {
    await db
        .into(db.pingBuffer)
        .insert(
          PingBufferCompanion.insert(
            lat: p.latitude,
            lng: p.longitude,
            accuracyM: Value(p.accuracy),
            speed: Value(p.speed < 0 ? null : p.speed),
            battery: Value(_batteryLevel?.toDouble()),
            isMocked: Value(p.isMocked),
            recordedAt: at,
          ),
        );
  }

  // ------------------------------------------------------------ messages

  Future<void> _onMessage(Map<String, Object?> m) async {
    switch (m['type']) {
      case 'activity':
        _detector.onActivity(DateTime.now().toUtc());
      case 'answer':
        await _answer(
          m['alertId'] as String,
          m['response'] as String,
          DateTime.parse(m['at'] as String),
        );
      case 'config':
        _applyConfig((m['config'] as Map).cast());
      case 'refreshConfig':
        await _refreshConfig();
      case 'finish':
        await _finish('Checked out');
        return;
    }
    await _report();
  }

  void _applyConfig(Map<String, dynamic> json) {
    _config = TrackingConfig.fromJson(json);
    debugPrint(
      'Tracking settings: ${_config.workStart}–${_config.workEnd}, '
      'still ${_config.inactivityMinutes} min, ${_config.radiusM} m, '
      'every ${_config.pingIntervalS} s',
    );
    _detector
      ..radiusM = _config.radiusM.toDouble()
      ..limit = Duration(minutes: _config.inactivityMinutes);
    // Restarts with the new interval next tick. Not on iOS: the interval is
    // applied in _onFix there, and the stream must not stop.
    if (!Platform.isIOS) unawaited(_stopFixes());
  }

  Future<void> _refreshConfig() async {
    _lastConfig = DateTime.now();
    try {
      final r = await _api!.get<Map<String, dynamic>>('/tracking/config');
      if (r.data['enabled'] == false) return _finish('Tracking turned off');
      _applyConfig(r.data);
    } catch (_) {
      // Keep the one we have.
    }
  }

  /// Tells the app (if it's open) what's going on, for the Home chip and
  /// the alarm screen.
  Future<void> _report() async {
    final db = _db;
    if (db == null) return;
    final pending = await db.pingBuffer.count().getSingle();
    FlutterForegroundTask.sendDataToMain({
      'type': StatusKeys.type,
      'phase': workPhase(_config, DateTime.now()).name,
      'gpsOn': _gpsOn,
      'lastFixAt': _lastFixAt?.toIso8601String(),
      'pendingPings': pending,
      'alertId': _alertId,
      'alertStartedAt': _detector.anchor?.at.toIso8601String(),
    });
  }

  // ------------------------------------------------------------ alerts

  Future<void> _raise(DateTime now) async {
    final anchor = _detector.anchor;
    if (anchor == null || _alertId != null) return;
    _detector.alertOpen = true;
    final id = const Uuid().v4();
    await _db!
        .into(_db!.trackingAlerts)
        .insert(
          TrackingAlertsCompanion.insert(
            id: id,
            userId: _job.userId,
            startedAt: anchor.at,
            lat: Value(anchor.lat),
            lng: Value(anchor.lng),
          ),
        );
    _alertId = id;
    _alertRaisedAt = now;
    await _updateRing(now);
    // Not at once: Android launches the full-screen alarm only while the
    // phone isn't in use, and a screen we just woke counts as in use
    // (seen 12/12 and 13/12: edge lighting only, no alarm screen). The
    // launch turns the screen on itself; this is the fallback for phones
    // that don't allow full-screen alarms, so the notification is seen.
    Future<void>.delayed(
      const Duration(seconds: 3),
      FlutterForegroundTask.wakeUpScreen,
    );
    unawaited(_sendAlerts()); // escalation runs from receipt: send now
  }

  /// After a restart: an alert still unanswered keeps ringing.
  Future<void> _resumeOpenAlert() async {
    final db = _db!;
    final open =
        await (db.select(db.trackingAlerts)
              ..where((a) => a.userId.equals(_job.userId) & a.response.isNull())
              ..orderBy([(a) => OrderingTerm.desc(a.startedAt)])
              ..limit(1))
            .getSingleOrNull();
    if (open == null) return;
    _alertId = open.id;
    _alertRaisedAt = DateTime.now();
    _detector.alertOpen = true;
  }

  Future<void> _updateRing(DateTime now) async {
    final id = _alertId;
    if (id == null) return;
    final ring = _ring.ringingAt(now.difference(_alertRaisedAt ?? now));
    final again =
        Platform.isIOS &&
        _shownAt != null &&
        now.difference(_shownAt!) >= RingSchedule.iosRepeat;
    if (ring && (!_sounding || again)) {
      _sounding = true;
      _shownAt = now;
      final minutes = _config.inactivityMinutes;
      await TrackingNotifications.showAlarm(
        alertId: id,
        title: 'Are you working?',
        body:
            "You've been in one place for $minutes minutes. Tap I'm working or Acknowledge.",
      );
    } else if (!ring && _sounding) {
      _sounding = false;
      // On an iPhone it has gone quiet by itself: leave it on the lock
      // screen to answer.
      if (!Platform.isIOS) await TrackingNotifications.cancelAlarm();
    }
  }

  Future<void> _answer(String alertId, String response, DateTime at) async {
    final db = _db!;
    await (db.update(
      db.trackingAlerts,
    )..where((a) => a.id.equals(alertId) & a.response.isNull())).write(
      TrackingAlertsCompanion(
        response: Value(response),
        respondedAt: Value(at.toUtc()),
      ),
    );
    if (alertId == _alertId) {
      _alertId = null;
      _alertRaisedAt = null;
      _sounding = false;
      await TrackingNotifications.cancelAlarm();
      _detector.onAnswered(DateTime.now().toUtc());
    }
    unawaited(_sendAlerts());
  }

  // ------------------------------------------------------------ network

  /// Pings in batches, then any alert or answer the server doesn't have.
  Future<void> _upload({bool force = false}) async {
    final uploader = _uploader;
    if (uploader == null || _uploading) return;
    _uploading = true;
    _lastUpload = DateTime.now();
    try {
      await uploader.sendAll(userId: _job.userId);
    } finally {
      _uploading = false;
    }
  }

  /// Alerts and answers only: sent the moment they happen (escalation runs
  /// from the server's receipt), without waiting for the pings.
  Future<void> _sendAlerts() async {
    try {
      await _uploader?.sendAlerts(_job.userId);
    } catch (_) {
      // Sent with the next upload.
    }
  }

  // ------------------------------------------------------------ the end

  Future<void> _finish(String why) async {
    if (_finishing) return;
    _finishing = true;
    // Quiet at once: the last upload below can take a while.
    if (_sounding) await TrackingNotifications.cancelAlarm();
    await _stopFixes();
    try {
      await _upload(force: true).timeout(const Duration(seconds: 20));
    } catch (_) {}
    await FlutterForegroundTask.removeData(key: TrackingJob.key);
    FlutterForegroundTask.sendDataToMain({'type': 'stopped', 'why': why});
    await FlutterForegroundTask.stopService();
  }
}
