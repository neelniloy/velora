import 'package:drift/drift.dart';

import '../../../core/db/app_database.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

/// Sends the field-tracking data kept on the phone: location pings
/// (`POST /tracking/pings`) and inactivity alerts with the SO's answers
/// (`POST /tracking/alerts`, `/so-response`).
///
/// The tracking service sends while it runs. The app (Sync now, network
/// back) and the background job use this too, so what was left when the
/// service stopped offline (a check-out with no signal) still reaches the
/// server. Both endpoints are safe to resend (docs/api/tracking.md), so two
/// senders at once can't make duplicates.
class TrackingUploader {
  TrackingUploader(this._db, this._api);

  final AppDatabase _db;
  final ApiClient _api;

  static const batch = 500;

  /// One sender per uploader at a time.
  bool _busy = false;

  /// Called after an alert or an answer reached the server (the app's
  /// open-alert counts are stale then).
  void Function()? onAlertsSent;

  /// Pings, then alerts and answers. Network trouble leaves the rest for
  /// next time; never throws for that.
  Future<void> sendAll({required String userId}) async {
    if (_busy) return;
    _busy = true;
    try {
      await _sendPings();
      await sendAlerts(userId);
    } finally {
      _busy = false;
    }
  }

  /// Whether anything is waiting to go.
  Future<bool> hasWaiting(String userId) async {
    final w = await waiting(_db, userId);
    return w.pings > 0 || w.alerts > 0;
  }

  Future<void> _sendPings() async {
    try {
      while (true) {
        final rows =
            await (_db.select(_db.pingBuffer)
                  ..orderBy([(p) => OrderingTerm.asc(p.recordedAt)])
                  ..limit(batch))
                .get();
        if (rows.isEmpty) return;
        try {
          await _api.post<Object?>(
            '/tracking/pings',
            body: {
              'pings': [for (final p in rows) pingJson(p)],
            },
          );
        } on ApiException catch (e) {
          // A batch refused outright (bad data) would block every later
          // one: drop it. Network trouble keeps it for the next round.
          if (e.isRetryable) rethrow;
        }
        // Accepted or rejected, the server is done with them: rejected
        // pings (outside hours, not checked in) are never resent.
        await (_db.delete(
          _db.pingBuffer,
        )..where((p) => p.id.isIn(rows.map((r) => r.id)))).go();
        if (rows.length < batch) return;
      }
    } on ApiException catch (_) {
      // Offline or the server is busy: they wait for the next round.
    }
  }

  /// Alerts and answers only, at once: the server starts the escalation
  /// from receipt, so these don't wait behind a ping upload. Safe to run
  /// alongside [sendAll] (resends are ignored by id).
  Future<void> sendAlerts(String userId) async {
    final rows = await (_db.select(
      _db.trackingAlerts,
    )..where((a) => a.userId.equals(userId))).get();
    var sent = false;
    try {
      for (final a in rows) {
        try {
          if (!a.raisedSent) {
            await _api.post<Object?>(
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
            sent = true;
          }
          if (a.response != null && !a.responseSent) {
            await _api.post<Object?>(
              '/tracking/alerts/${a.id}/so-response',
              body: {
                'response': a.response,
                'respondedAt': a.respondedAt!.toUtc().toIso8601String(),
              },
            );
            await _mark(a.id, answered: true);
            sent = true;
          }
        } on ApiException catch (e) {
          if (e.isRetryable) return; // the rest wait too (finally reports)
          // Refused for good (too old, someone else's id): drop it rather
          // than retry forever.
          await _mark(a.id, raised: true, answered: true);
        }
      }
    } finally {
      if (sent) onAlertsSent?.call();
    }
    // Done with: both sides on the server.
    await (_db.delete(_db.trackingAlerts)..where(
          (a) => a.raisedSent.equals(true) & a.responseSent.equals(true),
        ))
        .go();
  }

  Future<void> _mark(String id, {bool raised = false, bool answered = false}) =>
      (_db.update(_db.trackingAlerts)..where((a) => a.id.equals(id))).write(
        TrackingAlertsCompanion(
          raisedSent: raised ? const Value(true) : const Value.absent(),
          responseSent: answered ? const Value(true) : const Value.absent(),
        ),
      );

  /// One ping as the API takes it. Battery is a whole percentage, 0–100.
  static Map<String, Object?> pingJson(PingEntry p) => {
    'recordedAt': p.recordedAt.toUtc().toIso8601String(),
    'lat': p.lat,
    'lng': p.lng,
    'accuracyM': ?p.accuracyM,
    'speed': ?p.speed,
    'battery': ?p.battery?.round().clamp(0, 100),
    'isMocked': p.isMocked,
  };

  /// What is still on the phone: pings (all of this phone's, the buffer is
  /// wiped on sign-out), and [userId]'s alerts or answers the server
  /// doesn't have, with the oldest ping's time.
  static Future<TrackingWaiting> waiting(AppDatabase db, String userId) async {
    final count = db.pingBuffer.id.count();
    final oldest = db.pingBuffer.recordedAt.min();
    final p = await (db.selectOnly(
      db.pingBuffer,
    )..addColumns([count, oldest])).getSingle();
    final alerts =
        await (db.select(db.trackingAlerts)..where(
              (a) =>
                  a.userId.equals(userId) &
                  (a.raisedSent.equals(false) |
                      (a.response.isNotNull() & a.responseSent.equals(false))),
            ))
            .get();
    return TrackingWaiting(
      pings: p.read(count) ?? 0,
      oldestPing: p.read(oldest),
      alerts: alerts.where((a) => !a.raisedSent).length,
      answers: alerts
          .where((a) => a.response != null && !a.responseSent)
          .length,
    );
  }
}

/// Field-tracking data not yet on the server.
class TrackingWaiting {
  const TrackingWaiting({
    this.pings = 0,
    this.oldestPing,
    this.alerts = 0,
    this.answers = 0,
  });

  final int pings;
  final DateTime? oldestPing;

  /// Alerts the server hasn't been told about.
  final int alerts;

  /// The SO's answers ("I'm working" / Acknowledge) not yet sent.
  final int answers;

  bool get isEmpty => pings == 0 && alerts == 0 && answers == 0;
}
