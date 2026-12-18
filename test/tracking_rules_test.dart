import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/tracking/data/tracking_rules.dart';

void main() {
  setUpAll(fmt.initFormats);

  final t0 = DateTime.utc(2026, 12, 12, 4); // 10:00 in Dhaka, a Saturday
  Fix at(int minutes, {double dLat = 0, double? acc}) => Fix(
    23.7656 + dLat,
    90.3589,
    t0.add(Duration(minutes: minutes)),
    accuracyM: acc,
  );

  test('distance: ~111 m per 0.001° of latitude', () {
    expect(distanceM(23.7656, 90.3589, 23.7666, 90.3589), closeTo(111, 1));
  });

  group('inactivity (BR-7.2)', () {
    InactivityDetector d() =>
        InactivityDetector(radiusM: 50, limit: const Duration(minutes: 20));

    test('20 minutes within 50 m raises', () {
      final x = d();
      expect(x.onFix(at(0)), isFalse);
      expect(x.onFix(at(10, dLat: 0.0002)), isFalse); // ~22 m
      expect(x.onFix(at(19, dLat: 0.0003)), isFalse);
      expect(x.onFix(at(20, dLat: 0.0001)), isTrue);
    });

    test('moving beyond the radius starts again', () {
      final x = d();
      x.onFix(at(0));
      x.onFix(at(15, dLat: 0.001)); // ~111 m: new anchor
      expect(x.onFix(at(25, dLat: 0.001)), isFalse);
      expect(x.onFix(at(35, dLat: 0.001)), isTrue);
    });

    test('inaccurate fixes neither move nor anchor', () {
      final x = d();
      x.onFix(at(0));
      expect(x.onFix(at(10, dLat: 0.01, acc: 250)), isFalse);
      expect(x.anchor!.at, t0);
      expect(x.check(t0.add(const Duration(minutes: 20))), isTrue);
    });

    test('activity resets the timer; an open alert stops repeats', () {
      final x = d();
      x.onFix(at(0));
      x.onActivity(t0.add(const Duration(minutes: 15)));
      expect(x.check(t0.add(const Duration(minutes: 30))), isFalse);
      expect(x.check(t0.add(const Duration(minutes: 35))), isTrue);
      x.alertOpen = true;
      expect(x.check(t0.add(const Duration(minutes: 50))), isFalse);
      x.onAnswered(t0.add(const Duration(minutes: 50)));
      expect(x.check(t0.add(const Duration(minutes: 69))), isFalse);
      expect(x.check(t0.add(const Duration(minutes: 70))), isTrue);
    });
  });

  group('work hours (BR-7.1), Dhaka time', () {
    final c = TrackingConfig.fromJson({
      'enabled': true,
      'workDays': [6, 7, 1, 2, 3, 4], // Friday off
      'workStart': '09:00',
      'workEnd': '18:00',
      'inactivityMinutes': 20,
      'radiusM': 50,
      'pingIntervalS': 60,
    });

    test('before, during, after, day off', () {
      // 12/12/2026 is a Saturday.
      expect(workPhase(c, DateTime.utc(2026, 12, 12, 2, 59)), WorkPhase.before);
      expect(workPhase(c, DateTime.utc(2026, 12, 12, 3)), WorkPhase.during);
      expect(
        workPhase(c, DateTime.utc(2026, 12, 12, 11, 59)),
        WorkPhase.during,
      );
      expect(workPhase(c, DateTime.utc(2026, 12, 12, 12)), WorkPhase.after);
      expect(workPhase(c, DateTime.utc(2026, 12, 11, 6)), WorkPhase.dayOff);
    });
  });

  test('the alarm rings 60 s, rests 2 min, rings again', () {
    const r = RingSchedule();
    expect(r.ringingAt(Duration.zero), isTrue);
    expect(r.ringingAt(const Duration(seconds: 59)), isTrue);
    expect(r.ringingAt(const Duration(seconds: 61)), isFalse);
    expect(r.ringingAt(const Duration(minutes: 2, seconds: 59)), isFalse);
    expect(r.ringingAt(const Duration(minutes: 3, seconds: 1)), isTrue);
  });

  test('an iPhone sends a fix a second: one ping is kept per interval', () {
    final f = PingFilter();
    final t = DateTime.utc(2026, 12, 19, 4);
    const every = Duration(seconds: 60);
    final kept = [
      for (var s = 0; s <= 180; s++)
        if (f.keep(t.add(Duration(seconds: s)), every)) s,
    ];
    expect(kept, [0, 59, 118, 177]);
    // A shorter interval from the server counts at once.
    expect(
      f.keep(t.add(const Duration(seconds: 187)), const Duration(seconds: 10)),
      isTrue,
    );
  });

  test('a remembered, old fix is not where the SO is now', () {
    final now = DateTime.utc(2026, 12, 19, 4);
    expect(
      PingFilter.isStale(now.subtract(const Duration(minutes: 5)), now),
      isTrue,
    );
    expect(
      PingFilter.isStale(now.subtract(const Duration(seconds: 20)), now),
      isFalse,
    );
  });
}
