import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/saved.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import 'attendance_models.dart';

/// Someone in the manager's scope (own plus subtree; Admins everyone).
class TeamPerson {
  const TeamPerson({required this.id, required this.name, required this.role});

  final String id;
  final String name;
  final String? role;

  factory TeamPerson.fromJson(Map<String, dynamic> j) {
    final r = j['role'];
    return TeamPerson(
      id: j['id'] as String,
      name: j['name'] as String? ?? '',
      role: r is Map ? r['name'] as String? : r as String?,
    );
  }
}

/// A day an Admin marked as leave (BR-11.4).
class Leave {
  const Leave({required this.date, required this.reason, this.markedBy});

  final String date;
  final String reason;
  final String? markedBy;

  static Leave? fromJson(Object? j) {
    if (j is! Map) return null;
    final by = j['markedBy'];
    return Leave(
      date: j['date'] as String,
      reason: j['reason'] as String? ?? '',
      markedBy: by is Map ? by['name'] as String? : null,
    );
  }
}

/// One person on one day (`GET /attendance/daily`).
class TeamDayRow {
  const TeamDayRow({required this.person, this.day, this.leave, this.status});

  final TeamPerson person;
  final AttendanceDay? day;
  final Leave? leave;

  /// The server's day status (attendance.md "Day statuses").
  final String? status;

  factory TeamDayRow.fromJson(Map<String, dynamic> j) => TeamDayRow(
    person: TeamPerson.fromJson(j['user'] as Map<String, dynamic>),
    status: j['status'] as String?,
    day: j['day'] is Map
        ? AttendanceDay.fromJson(j['day'] as Map<String, dynamic>)
        : null,
    leave: Leave.fromJson(j['leave']),
  );
}

/// One person over one month (`GET /attendance/monthly`, and the
/// caller's own from `GET /attendance/me/month`).
class TeamMonthRow {
  const TeamMonthRow({
    required this.person,
    required this.since,
    required this.days,
    required this.leaves,
    this.statuses = const {},
    this.totals,
  });

  final TeamPerson person;

  /// Date → the server's day status, every day of the month.
  final Map<String, String> statuses;
  final MonthTotals? totals;

  /// The Dhaka date the account was created: earlier days aren't absences.
  final String? since;
  final Map<String, AttendanceDay> days;
  final Map<String, Leave> leaves;

  factory TeamMonthRow.fromJson(Map<String, dynamic> j) => TeamMonthRow(
    person: j['user'] is Map
        ? TeamPerson.fromJson((j['user'] as Map).cast())
        : const TeamPerson(id: '', name: '', role: null),
    since: j['since'] as String?,
    days: {
      for (final d in (j['days'] as List? ?? const []))
        (d as Map)['date'] as String: AttendanceDay.fromJson(
          d as Map<String, dynamic>,
        ),
    },
    leaves: {
      for (final leave
          in (j['leaves'] as List? ?? const []).map(Leave.fromJson).nonNulls)
        leave.date: leave,
    },
    statuses: {
      for (final s in (j['statuses'] as List? ?? const []))
        if (s is Map) s['date'] as String: s['status'] as String,
    },
    totals: MonthTotals.fromJson(j['totals']),
  );

  /// Every date of [month] classified for the grid: the server's statuses
  /// when it sent them, otherwise worked out here.
  Map<String, DayKind> kinds(
    String month, {
    required String today,
    required WorkCalendar calendar,
  }) => {
    for (final d in datesOfMonth(month))
      d: statuses[d] != null
          ? kindFromStatus(statuses[d]!, date: d, today: today, day: days[d])
          : classifyDay(
              date: d,
              today: today,
              day: days[d],
              hasPending: false,
              calendar: calendar,
              since: since,
              onLeave: leaves.containsKey(d),
            ),
  };
}

/// What a month adds up to for one person.
class MonthTally {
  const MonthTally({
    required this.present,
    required this.absent,
    required this.leave,
    required this.noCheckOut,
    this.late = 0,
  });

  /// The server's totals where it sent them (design guide: show what the
  /// server says); missed check-outs are counted from the days.
  factory MonthTally.forRow(TeamMonthRow row, Iterable<DayKind> kinds) {
    final counted = MonthTally.of(kinds);
    final t = row.totals;
    if (t == null) return counted;
    return MonthTally(
      present: t.present,
      absent: t.absent,
      leave: t.leave,
      late: t.late,
      noCheckOut: counted.noCheckOut,
    );
  }

  /// Days with a check-in (with or without a check-out); late ones too.
  final int present;
  final int absent;
  final int leave;
  final int late;

  /// Past days checked in and never out (BR-11.5).
  final int noCheckOut;

  factory MonthTally.of(Iterable<DayKind> kinds) {
    var p = 0, a = 0, l = 0, i = 0, lt = 0;
    for (final k in kinds) {
      switch (k) {
        case DayKind.present || DayKind.live:
          p++;
        case DayKind.late:
          p++;
          lt++;
        case DayKind.incomplete:
          p++;
          i++;
        case DayKind.absent:
          a++;
        case DayKind.leave:
          l++;
        default:
      }
    }
    return MonthTally(present: p, absent: a, leave: l, noCheckOut: i, late: lt);
  }
}

/// How a person stands on a day in the team list.
enum TeamStatus { checkedIn, notIn, leave, off }

TeamStatus teamStatus(DayKind k) => switch (k) {
  DayKind.present ||
  DayKind.late ||
  DayKind.live ||
  DayKind.incomplete ||
  DayKind.waiting => TeamStatus.checkedIn,
  DayKind.leave => TeamStatus.leave,
  DayKind.dayOff || DayKind.holiday => TeamStatus.off,
  _ => TeamStatus.notIn,
};

/// The team's attendance (`attendance.view`, docs/api/attendance.md).
/// Each day and month opened is kept for offline.
class TeamAttendanceRepository {
  TeamAttendanceRepository(this._api, this._db);

  final ApiClient _api;
  final AppDatabase _db;

  Future<Saved<List<TeamDayRow>>> daily(String date) => cachedFetch(
    _db,
    'attendance.team.day.$date',
    () async => (await _api.get<List<dynamic>>(
      '/attendance/daily',
      query: {'date': date},
    )).data,
    (j) => [
      for (final r in j as List) TeamDayRow.fromJson(r as Map<String, dynamic>),
    ],
  );

  Future<Saved<List<TeamMonthRow>>> monthly(String month) => cachedFetch(
    _db,
    'attendance.team.month.$month',
    () async => (await _api.get<List<dynamic>>(
      '/attendance/monthly',
      query: {'month': month},
    )).data,
    (j) => [
      for (final r in j as List)
        TeamMonthRow.fromJson(r as Map<String, dynamic>),
    ],
  );
}

final teamAttendanceRepositoryProvider = Provider<TeamAttendanceRepository>(
  (ref) => TeamAttendanceRepository(
    ref.watch(apiClientProvider),
    ref.watch(databaseProvider),
  ),
);

final teamDayProvider = FutureProvider.autoDispose
    .family<Saved<List<TeamDayRow>>, String>(
      (ref, date) => ref.watch(teamAttendanceRepositoryProvider).daily(date),
    );

final teamMonthProvider = FutureProvider.autoDispose
    .family<Saved<List<TeamMonthRow>>, String>(
      (ref, month) =>
          ref.watch(teamAttendanceRepositoryProvider).monthly(month),
    );
