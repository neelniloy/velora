import 'dart:convert';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;

/// One check-in or check-out as the server stored it.
class AttendanceMark {
  const AttendanceMark({
    required this.at,
    required this.lat,
    required this.lng,
    required this.accuracyM,
    required this.isMocked,
    required this.hasSelfie,
    this.address,
    this.source,
  });

  final DateTime at;
  final double? lat;
  final double? lng;
  final double? accuracyM;
  final bool isMocked;
  final bool hasSelfie;
  final String? address;

  /// `app`, `web`, or null when an admin set the time or it came from a
  /// missed check-out fix.
  final String? source;

  static AttendanceMark? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse(j['at'] as String? ?? '');
    if (at == null) return null;
    return AttendanceMark(
      at: at,
      lat: (j['lat'] as num?)?.toDouble(),
      lng: (j['lng'] as num?)?.toDouble(),
      accuracyM: (j['accuracyM'] as num?)?.toDouble(),
      isMocked: j['isMocked'] as bool? ?? false,
      hasSelfie: j['hasSelfie'] as bool? ?? false,
      address: j['address'] as String?,
      source: j['source'] as String?,
    );
  }
}

/// The day's flags (BR-11.8). Never set on weekends and holidays.
class DayFlags {
  const DayFlags({
    this.late = false,
    this.earlyCheckIn = false,
    this.earlyCheckOut = false,
    this.lateCheckOut = false,
    this.overtime = false,
  });

  final bool late;
  final bool earlyCheckIn;
  final bool earlyCheckOut;
  final bool lateCheckOut;
  final bool overtime;

  factory DayFlags.fromJson(Object? j) {
    if (j is! Map) return const DayFlags();
    bool f(String k) => j[k] == true;
    return DayFlags(
      late: f('late'),
      earlyCheckIn: f('earlyCheckIn'),
      earlyCheckOut: f('earlyCheckOut'),
      lateCheckOut: f('lateCheckOut'),
      overtime: f('overtime'),
    );
  }
}

class AttendanceBreak {
  const AttendanceBreak({required this.startedAt, this.endedAt, this.minutes});
  final DateTime startedAt;
  final DateTime? endedAt;
  final int? minutes;

  static AttendanceBreak? fromJson(Object? j) {
    if (j is! Map) return null;
    final start = DateTime.tryParse(j['startedAt'] as String? ?? '');
    if (start == null) return null;
    return AttendanceBreak(
      startedAt: start,
      endedAt: DateTime.tryParse(j['endedAt'] as String? ?? ''),
      minutes: (j['minutes'] as num?)?.toInt(),
    );
  }
}

/// One day of attendance (docs/api/attendance.md). [id] is the check-in's.
class AttendanceDay {
  const AttendanceDay({
    required this.id,
    required this.date,
    required this.checkIn,
    required this.checkOut,
    this.status,
    this.flags = const DayFlags(),
    this.workedMinutes,
    this.breakMinutes = 0,
    this.breaks = const [],
    this.lateReason,
    this.earlyCheckOutReason,
    this.notes,
  });

  final String id;
  final String date; // YYYY-MM-DD, Dhaka
  final AttendanceMark? checkIn;
  final AttendanceMark? checkOut;

  /// `not_checked_in`, `checked_in`, `checked_out` or `missed_checkout`.
  final String? status;
  final DayFlags flags;

  /// Finished days: (out − in) − breaks. Today while open: live minutes so
  /// far. A missed check-out counts 0 until fixed.
  final int? workedMinutes;
  final int breakMinutes;
  final List<AttendanceBreak> breaks;
  final String? lateReason;
  final String? earlyCheckOutReason;
  final String? notes;

  bool get missedCheckOut => status == 'missed_checkout';

  /// A break started and not ended.
  AttendanceBreak? get runningBreak =>
      breaks.where((b) => b.endedAt == null).firstOrNull;

  factory AttendanceDay.fromJson(Map<String, dynamic> j) => AttendanceDay(
    id: j['id'] as String,
    date: j['date'] as String,
    checkIn: AttendanceMark.fromJson(j['checkIn']),
    checkOut: AttendanceMark.fromJson(j['checkOut']),
    status: j['status'] as String?,
    flags: DayFlags.fromJson(j['flags']),
    workedMinutes: (j['workedMinutes'] as num?)?.toInt(),
    breakMinutes: (j['breakMinutes'] as num?)?.toInt() ?? 0,
    breaks: [
      for (final b in (j['breaks'] as List? ?? const []))
        ?AttendanceBreak.fromJson(b),
    ],
    lateReason: j['lateReason'] as String?,
    earlyCheckOutReason: j['earlyCheckOutReason'] as String?,
    notes: j['notes'] as String?,
  );
}

/// Working days (BR-11.5): every day but the weekly off days and holidays.
/// [known] is false when the settings couldn't be read (the user may lack
/// `attendance.view`): then Friday, the default, is the only day off.
class WorkCalendar {
  const WorkCalendar({
    required this.weeklyOffDays,
    required this.holidays,
    required this.known,
  });

  static const fallback = WorkCalendar(
    weeklyOffDays: {5},
    holidays: {},
    known: false,
  );

  /// ISO weekdays, 1 = Monday … 7 = Sunday.
  final Set<int> weeklyOffDays;

  /// Date → name.
  final Map<String, String> holidays;
  final bool known;

  factory WorkCalendar.fromJson(Map<String, dynamic> j) => WorkCalendar(
    weeklyOffDays: {
      for (final d in (j['weeklyOffDays'] as List? ?? const [5]))
        (d as num).toInt(),
    },
    holidays: {
      for (final h in (j['holidays'] as List? ?? const []))
        (h as Map)['date'] as String: h['name'] as String? ?? 'Holiday',
    },
    known: true,
  );

  bool isOff(String date) =>
      weeklyOffDays.contains(DateTime.parse(date).weekday);
}

// ------------------------------------------------------- marks on the phone

enum MarkKind { checkIn, checkOut }

extension MarkKindApi on MarkKind {
  /// The outbox `kind`.
  String get outboxKind => this == MarkKind.checkIn ? 'check_in' : 'check_out';
  String get label => this == MarkKind.checkIn ? 'Check In' : 'Check Out';
}

/// A check-in or check-out saved on this phone and not on the server yet.
class PendingMark {
  const PendingMark({
    required this.id,
    required this.kind,
    required this.recordedAt,
    required this.status,
    this.error,
  });

  final String id;
  final MarkKind kind;
  final DateTime recordedAt;
  final String status; // pending | sending | failed
  final String? error;

  String get date => fmt.apiDate(recordedAt);
  bool get failed => status == 'failed';

  static PendingMark? fromOutbox(OutboxEntry e) {
    final kind = switch (e.kind) {
      'check_in' => MarkKind.checkIn,
      'check_out' => MarkKind.checkOut,
      _ => null,
    };
    if (kind == null) return null;
    final body = jsonDecode(e.payload) as Map<String, dynamic>;
    return PendingMark(
      id: e.id,
      kind: kind,
      recordedAt: DateTime.parse(body['recordedAt'] as String),
      status: e.status,
      error: e.lastErrorMessage,
    );
  }
}

// ------------------------------------------------------------------ today

enum NextMark { checkIn, checkOut, done }

/// Today as the user sees it: the server's record with this phone's unsent
/// marks on top (a mark saved offline counts at once).
class TodayAttendance {
  const TodayAttendance({
    required this.inAt,
    required this.outAt,
    required this.inPending,
    required this.outPending,
    required this.failed,
    this.day,
  });

  /// The server's record of today, when there is one.
  final AttendanceDay? day;

  /// On a break now.
  bool get onBreak => outAt == null && day?.runningBreak != null;

  final DateTime? inAt;
  final DateTime? outAt;
  final bool inPending;
  final bool outPending;

  /// A mark the server refused, with its reason.
  final PendingMark? failed;

  NextMark get next => inAt == null
      ? NextMark.checkIn
      : outAt == null
      ? NextMark.checkOut
      : NextMark.done;
}

TodayAttendance todayAttendance({
  required AttendanceDay? server,
  required List<PendingMark> pending,
  required String today,
}) {
  PendingMark? mine(MarkKind k) => pending
      .where((p) => p.kind == k && p.date == today && !p.failed)
      .firstOrNull;
  final pin = mine(MarkKind.checkIn), pout = mine(MarkKind.checkOut);
  final day = server?.date == today ? server : null;
  return TodayAttendance(
    inAt: day?.checkIn?.at ?? pin?.recordedAt,
    outAt: day?.checkOut?.at ?? pout?.recordedAt,
    inPending: day?.checkIn == null && pin != null,
    outPending: day?.checkOut == null && pout != null,
    failed: pending.where((p) => p.failed && p.date == today).firstOrNull,
    day: day,
  );
}

// ------------------------------------------------------------- the month

/// What a day square shows (design guide §12): a colour and a letter.
enum DayKind {
  present, // P
  late, // Lt: checked in after the late threshold (BR-11.8)
  live, // P, today, checked in and not out
  incomplete, // I: a past day with no check-out
  absent, // A: a past working day with no check-in
  dayOff, // O
  holiday, // H
  leave, // L: marked by an Admin (BR-11.4), not an absence
  waiting, // a mark saved on this phone, not synced
  future,
  none, // before the account, or today with nothing yet
}

extension DayKindLabel on DayKind {
  String get letter => switch (this) {
    DayKind.present || DayKind.live => 'P',
    DayKind.late => 'Lt',
    DayKind.incomplete => 'I',
    DayKind.absent => 'A',
    DayKind.dayOff => 'O',
    DayKind.holiday => 'H',
    DayKind.leave => 'L',
    DayKind.waiting => 'S',
    _ => '',
  };

  String get label => switch (this) {
    DayKind.present => 'Present',
    DayKind.late => 'Late',
    DayKind.live => 'Checked in now',
    DayKind.incomplete => 'Missed check-out',
    DayKind.absent => 'No check-in',
    DayKind.dayOff => 'Day off',
    DayKind.holiday => 'Holiday',
    DayKind.leave => 'Leave',
    DayKind.waiting => 'Waiting to sync',
    DayKind.future => '',
    DayKind.none => '',
  };
}

DayKind classifyDay({
  required String date,
  required String today,
  required AttendanceDay? day,
  required bool hasPending,
  required WorkCalendar calendar,
  String? since,
  bool onLeave = false,
}) {
  // A check-in on a leave day still counts as present (BR-11.4).
  if (day?.checkIn != null) {
    if (day!.checkOut != null) return DayKind.present;
    return date == today ? DayKind.live : DayKind.incomplete;
  }
  if (hasPending) return DayKind.waiting;
  if (onLeave) return DayKind.leave;
  if (calendar.holidays.containsKey(date)) return DayKind.holiday;
  if (calendar.isOff(date)) return DayKind.dayOff;
  if (date.compareTo(today) > 0) return DayKind.future;
  if (date == today) return DayKind.none;
  if (since != null && date.compareTo(since) < 0) return DayKind.none;
  return DayKind.absent;
}

/// A day square from the server's day status (attendance.md "Day
/// statuses", the same calculator payroll uses). [day] tells a finished day
/// from one still open or a missed check-out.
DayKind kindFromStatus(
  String status, {
  required String date,
  required String today,
  AttendanceDay? day,
}) {
  switch (status) {
    case 'present' || 'late':
      if (day != null && day.checkIn != null && day.checkOut == null) {
        if (date != today || day.missedCheckOut) return DayKind.incomplete;
        // Open today: a late start stays Late (the server counts it).
        return status == 'late' ? DayKind.late : DayKind.live;
      }
      return status == 'late' ? DayKind.late : DayKind.present;
    case 'holiday':
      return DayKind.holiday;
    case 'weekend':
      return DayKind.dayOff;
    case 'leave':
      return DayKind.leave;
    case 'absent':
      return DayKind.absent;
    case 'upcoming':
      return DayKind.future;
    default: // before_joining, after_leaving, pending (today, not yet in)
      return DayKind.none;
  }
}

/// A month's totals from the server (BR-11.8). [present] includes late days.
class MonthTotals {
  const MonthTotals({
    required this.workingDays,
    required this.workingDaysOver,
    required this.present,
    required this.absent,
    required this.late,
    required this.earlyCheckOut,
    required this.leave,
    required this.totalWorkedMinutes,
    required this.averageWorkedMinutes,
    required this.attendanceRate,
  });

  final int workingDays;
  final int workingDaysOver;
  final int present;
  final int absent;
  final int late;
  final int earlyCheckOut;
  final int leave;
  final int totalWorkedMinutes;
  final int averageWorkedMinutes;

  /// 0–1; null while nothing is expected yet.
  final double? attendanceRate;

  static MonthTotals? fromJson(Object? j) {
    if (j is! Map) return null;
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return MonthTotals(
      workingDays: n('workingDays'),
      workingDaysOver: n('workingDaysOver'),
      present: n('present'),
      absent: n('absent'),
      late: n('late'),
      earlyCheckOut: n('earlyCheckOut'),
      leave: n('leave'),
      totalWorkedMinutes: n('totalWorkedMinutes'),
      averageWorkedMinutes: n('averageWorkedMinutes'),
      attendanceRate: (j['attendanceRate'] as num?)?.toDouble(),
    );
  }
}

/// Every date of [month] (`YYYY-MM`), as `YYYY-MM-DD`.
List<String> datesOfMonth(String month) {
  final y = int.parse(month.substring(0, 4)), m = int.parse(month.substring(5));
  final days = DateTime.utc(y, m + 1, 0).day;
  return [
    for (var d = 1; d <= days; d++) '$month-${d.toString().padLeft(2, '0')}',
  ];
}

/// `YYYY-MM` shifted by [delta] months.
String shiftMonth(String month, int delta) {
  final y = int.parse(month.substring(0, 4)), m = int.parse(month.substring(5));
  final d = DateTime.utc(y, m + delta, 1);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

/// `YYYY-MM-DD` shifted by [delta] days.
String shiftDate(String date, int delta) {
  final d = DateTime.parse('${date}T00:00:00Z').add(Duration(days: delta));
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
