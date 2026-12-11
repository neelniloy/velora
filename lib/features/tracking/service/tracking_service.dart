import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/device_headers.dart';
import '../../../core/storage/secure_store.dart';
import '../../auth/models/me.dart' show TrackingConfig;
import '../data/tracking_rules.dart';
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
class TrackingTaskHandler extends TaskHandler {
  static const _uploadEvery = Duration(minutes: 2);
  static const _configEvery = Duration(minutes: 30);
  static const _batch = 500;
  static const _ring = RingSchedule();

  late TrackingJob _job;
  late TrackingConfig _config;
  late InactivityDetector _detector;
  AppDatabase? _db;
  ApiClient? _api;

  final _port = ReceivePort();
  StreamSubscription<Position>? _fixes;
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
        await _stopFixes();
        _setNotice('Starts at ${_config.workStart}');
      case WorkPhase.during:
        await _checkGps();
        if (_gpsOn) await _startFixes();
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

  void _setNotice(String text) {
    if (text == _notice) return;
    _notice = text;
    FlutterForegroundTask.updateService(
      notificationTitle: 'Field tracking is on',
      notificationText: text,
    );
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

  Future<void> _startFixes() async {
    if (_fixes != null) return;
    _fixes =
        Geolocator.getPositionStream(
          locationSettings: AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 0,
            intervalDuration: Duration(seconds: _config.pingIntervalS),
          ),
        ).listen(
          (p) => unawaited(_onFix(p)),
          onError: (_) => unawaited(_stopFixes()), // next tick retries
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
    _lastFixAt = at;
    await db
        .into(db.pingBuffer)
        .insert(
          PingBufferCompanion.insert(
            lat: p.latitude,
            lng: p.longitude,
            accuracyM: Value(p.accuracy),
            speed: Value(p.speed < 0 ? null : p.speed),
            isMocked: Value(p.isMocked),
            recordedAt: at,
          ),
        );
    final due = _detector.onFix(
      Fix(p.latitude, p.longitude, at, accuracyM: p.accuracy),
    );
    if (due) await _raise(DateTime.now().toUtc());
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
      case 'finish':
        await _finish('Checked out');
        return;
    }
    await _report();
  }

  void _applyConfig(Map<String, dynamic> json) {
    _config = TrackingConfig.fromJson(json);
    _detector
      ..radiusM = _config.radiusM.toDouble()
      ..limit = Duration(minutes: _config.inactivityMinutes);
    unawaited(_stopFixes()); // restarts with the new interval next tick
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
    FlutterForegroundTask.wakeUpScreen();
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
    if (ring && !_sounding) {
      _sounding = true;
      final minutes = _config.inactivityMinutes;
      await TrackingNotifications.showAlarm(
        alertId: id,
        title: 'Are you working?',
        body:
            "You've been in one place for $minutes minutes. Tap I'm working or Acknowledge.",
      );
    } else if (!ring && _sounding) {
      _sounding = false;
      await TrackingNotifications.cancelAlarm();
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
    final db = _db, api = _api;
    if (db == null || api == null || _uploading) return;
    _uploading = true;
    _lastUpload = DateTime.now();
    try {
      while (true) {
        final rows =
            await (db.select(db.pingBuffer)
                  ..orderBy([(p) => OrderingTerm.asc(p.recordedAt)])
                  ..limit(_batch))
                .get();
        if (rows.isEmpty) break;
        try {
          await api.post<Object?>(
            '/tracking/pings',
            body: {
              'pings': [
                for (final p in rows)
                  {
                    'recordedAt': p.recordedAt.toUtc().toIso8601String(),
                    'lat': p.lat,
                    'lng': p.lng,
                    'accuracyM': ?p.accuracyM,
                    'speed': ?p.speed,
                    'isMocked': p.isMocked,
                  },
              ],
            },
          );
        } on ApiException catch (e) {
          // A batch refused outright (bad data) would block every later
          // one: drop it. Network trouble keeps it for the next round.
          if (e.isRetryable) rethrow;
        }
        // Accepted or rejected, the server is done with them: rejected
        // pings (outside hours, not checked in) are never resent.
        await (db.delete(
          db.pingBuffer,
        )..where((p) => p.id.isIn(rows.map((r) => r.id)))).go();
        if (rows.length < _batch) break;
      }
    } on ApiException catch (_) {
      // Offline or the server is busy: they wait for the next round.
    } finally {
      _uploading = false;
    }
    await _sendAlerts();
  }

  Future<void> _sendAlerts() async {
    final db = _db, api = _api;
    if (db == null || api == null) return;
    final rows = await (db.select(
      db.trackingAlerts,
    )..where((a) => a.userId.equals(_job.userId))).get();
    for (final a in rows) {
      try {
        if (!a.raisedSent) {
          await api.post<Object?>(
            '/tracking/alerts',
            body: {
              'id': a.id,
              'type': a.type,
              'startedAt': a.startedAt.toUtc().toIso8601String(),
              'lat': ?a.lat,
              'lng': ?a.lng,
            },
          );
          await _mark(a.id, raised: true);
        }
        if (a.response != null && !a.responseSent) {
          await api.post<Object?>(
            '/tracking/alerts/${a.id}/so-response',
            body: {
              'response': a.response,
              'respondedAt': a.respondedAt!.toUtc().toIso8601String(),
            },
          );
          await _mark(a.id, answered: true);
        }
      } on ApiException catch (e) {
        if (e.isRetryable) return; // the rest wait too
        // Refused for good (too old, someone else's id): drop it rather
        // than retry forever.
        await _mark(a.id, raised: true, answered: true);
      }
    }
    // Done with: both sides on the server.
    await (db.delete(db.trackingAlerts)..where(
          (a) => a.raisedSent.equals(true) & a.responseSent.equals(true),
        ))
        .go();
  }

  Future<void> _mark(String id, {bool raised = false, bool answered = false}) =>
      (_db!.update(_db!.trackingAlerts)..where((a) => a.id.equals(id))).write(
        TrackingAlertsCompanion(
          raisedSent: raised ? const Value(true) : const Value.absent(),
          responseSent: answered ? const Value(true) : const Value.absent(),
        ),
      );

  // ------------------------------------------------------------ the end

  Future<void> _finish(String why) async {
    if (_finishing) return;
    _finishing = true;
    await _stopFixes();
    try {
      await _upload(force: true).timeout(const Duration(seconds: 20));
    } catch (_) {}
    await FlutterForegroundTask.removeData(key: TrackingJob.key);
    FlutterForegroundTask.sendDataToMain({'type': 'stopped', 'why': why});
    await FlutterForegroundTask.stopService();
  }
}
