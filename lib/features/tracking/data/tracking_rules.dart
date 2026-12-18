import 'dart:math' as math;

import '../../../core/format/format.dart' as fmt;
import '../../auth/models/me.dart' show TrackingConfig;

/// Field-tracking rules that run on the phone (BR-7.1, BR-7.2), kept free of
/// plugins so they can be tested.

/// Great-circle distance in metres.
double distanceM(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.sqrt(a));
}

class Fix {
  const Fix(this.lat, this.lng, this.at, {this.accuracyM});
  final double lat;
  final double lng;
  final DateTime at;
  final double? accuracyM;
}

/// Which fixes to keep as pings. An iPhone sends one about every second
/// while tracking (that stream is what keeps the app awake in the
/// background), and can open with an old, remembered one.
class PingFilter {
  DateTime? _last;

  static const maxAge = Duration(minutes: 1);

  /// Too old to say where the SO is now.
  static bool isStale(DateTime at, DateTime now) => now.difference(at) > maxAge;

  /// True once per [every]; a second early still counts, as fixes don't
  /// land exactly on the interval.
  bool keep(DateTime at, Duration every) {
    final l = _last;
    if (l != null && at.difference(l) < every - const Duration(seconds: 1)) {
      return false;
    }
    _last = at;
    return true;
  }
}

/// BR-7.2: the SO stays within [radiusM] of an anchor for [limit] → alert.
/// Moving beyond the radius, or any activity (invoice, outlet, using the
/// app), starts the timer again. Fixes worse than 100 m don't move anything.
class InactivityDetector {
  InactivityDetector({required this.radiusM, required this.limit});

  double radiusM;
  Duration limit;

  Fix? _anchor;

  /// The last usable fix, so activity can re-anchor where the SO is.
  Fix? _last;

  /// Set while an alert is open: no second one until it's answered.
  bool alertOpen = false;

  Fix? get anchor => _anchor;

  static const maxAccuracyM = 100.0;

  /// Feeds a fix. True when it's time to raise an alert.
  bool onFix(Fix f) {
    if ((f.accuracyM ?? 0) > maxAccuracyM) return check(f.at);
    _last = f;
    final a = _anchor;
    if (a == null || distanceM(a.lat, a.lng, f.lat, f.lng) > radiusM) {
      _anchor = f;
    }
    return check(f.at);
  }

  /// Time alone (no new fix): has the SO been still long enough?
  bool check(DateTime now) {
    final a = _anchor;
    if (a == null || alertOpen) return false;
    return !now.isBefore(a.at.add(limit));
  }

  /// The SO did something: the timer starts again from where they are.
  void onActivity(DateTime now) {
    final l = _last;
    _anchor = l == null ? null : Fix(l.lat, l.lng, now, accuracyM: l.accuracyM);
  }

  /// After the SO answers: start fresh from the current spot.
  void onAnswered(DateTime now) {
    alertOpen = false;
    onActivity(now);
  }
}

/// Where "now" falls against the SO's working hours (BR-7.1), in Dhaka.
enum WorkPhase { before, during, after, dayOff }

WorkPhase workPhase(TrackingConfig c, DateTime now) {
  final d = fmt.toDhaka(now);
  if (!c.workDays.contains(d.weekday)) return WorkPhase.dayOff;
  final minutes = d.hour * 60 + d.minute;
  int parse(String hhmm) {
    final p = hhmm.split(':');
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  if (minutes < parse(c.workStart)) return WorkPhase.before;
  if (minutes >= parse(c.workEnd)) return WorkPhase.after;
  return WorkPhase.during;
}

/// The alarm keeps going until answered: rings for [ringFor], quiet for
/// [pause], rings again (field-tracking.md "Raise alert" 4).
class RingSchedule {
  const RingSchedule({
    this.ringFor = const Duration(seconds: 60),
    this.pause = const Duration(minutes: 2),
  });

  /// iPhones play a notification's sound once (27 s, velora_buzzer.caf), so
  /// the alarm is shown again this often while it rings. Under 30 s, so the
  /// second 15-second tick is never just too early.
  static const iosRepeat = Duration(seconds: 28);

  final Duration ringFor;
  final Duration pause;

  /// Should the alarm be sounding [elapsed] after the alert was raised?
  bool ringingAt(Duration elapsed) {
    final cycle = ringFor + pause;
    final inCycle = elapsed.inMilliseconds % cycle.inMilliseconds;
    return inCycle < ringFor.inMilliseconds;
  }
}
