import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/format.dart' as f;
import 'package:velora/features/attendance/data/attendance_models.dart';

AttendanceDay _day(String date, {bool out = true}) => AttendanceDay.fromJson({
  'id': 'd-$date',
  'date': date,
  'status': out ? 'checked_out' : 'checked_in',
  'checkIn': {'at': '${date}T03:02:00.000Z', 'hasSelfie': true},
  'checkOut': out ? {'at': '${date}T12:00:00.000Z', 'hasSelfie': true} : null,
});

PendingMark _mark(MarkKind k, DateTime at, {String status = 'pending'}) =>
    PendingMark(id: '$k', kind: k, recordedAt: at, status: status);

void main() {
  setUpAll(f.initFormats);
  const today = '2026-12-10';

  group('today', () {
    test('nothing yet → Check In', () {
      final t = todayAttendance(server: null, pending: [], today: today);
      expect(t.next, NextMark.checkIn);
    });

    test('a check-in saved offline counts at once', () {
      final at = DateTime.utc(2026, 12, 10, 3);
      final t = todayAttendance(
        server: null,
        pending: [_mark(MarkKind.checkIn, at)],
        today: today,
      );
      expect(t.next, NextMark.checkOut);
      expect(t.inAt, at);
      expect(t.inPending, isTrue);
    });

    test("the server's day wins; check-out pending → done", () {
      final t = todayAttendance(
        server: _day(today, out: false),
        pending: [_mark(MarkKind.checkOut, DateTime.utc(2026, 12, 10, 12))],
        today: today,
      );
      expect(t.next, NextMark.done);
      expect(t.inPending, isFalse);
      expect(t.outPending, isTrue);
    });

    test("a failed mark doesn't count but is reported", () {
      final t = todayAttendance(
        server: null,
        pending: [
          _mark(
            MarkKind.checkIn,
            DateTime.utc(2026, 12, 10, 3),
            status: 'failed',
          ),
        ],
        today: today,
      );
      expect(t.next, NextMark.checkIn);
      expect(t.failed, isNotNull);
    });

    test("yesterday's open day isn't today", () {
      final t = todayAttendance(
        server: _day('2026-12-09', out: false),
        pending: [],
        today: today,
      );
      expect(t.next, NextMark.checkIn);
    });

    test('a mark after midnight in Dhaka belongs to the next day', () {
      // 18:30 UTC on the 9th is 00:30 on the 10th in Dhaka.
      final m = _mark(MarkKind.checkIn, DateTime.utc(2026, 12, 9, 18, 30));
      expect(m.date, today);
    });
  });

  group('classifyDay', () {
    const cal = WorkCalendar(
      weeklyOffDays: {5},
      holidays: {'2026-12-16': 'Victory Day'},
      known: true,
    );
    DayKind k(String date, {AttendanceDay? day, bool pending = false}) =>
        classifyDay(
          date: date,
          today: today,
          day: day,
          hasPending: pending,
          calendar: cal,
        );

    test('present, live and no check-out', () {
      expect(k('2026-12-08', day: _day('2026-12-08')), DayKind.present);
      expect(k(today, day: _day(today, out: false)), DayKind.live);
      expect(
        k('2026-12-08', day: _day('2026-12-08', out: false)),
        DayKind.incomplete,
      );
    });

    test('days off, holidays, absences and the future', () {
      expect(k('2026-12-04'), DayKind.dayOff); // a Friday
      expect(k('2026-12-16'), DayKind.holiday);
      expect(k('2026-12-08'), DayKind.absent);
      expect(k('2026-12-20'), DayKind.future);
      expect(k(today), DayKind.none);
      expect(k('2026-12-08', pending: true), DayKind.waiting);
    });

    test('a check-in on a day off still counts', () {
      expect(k('2026-12-04', day: _day('2026-12-04')), DayKind.present);
    });
  });

  test('month helpers', () {
    expect(datesOfMonth('2026-02').length, 28);
    expect(datesOfMonth('2028-02').last, '2028-02-29');
    expect(shiftMonth('2026-01', -1), '2025-12');
    expect(shiftMonth('2026-12', 1), '2027-01');
  });
}
