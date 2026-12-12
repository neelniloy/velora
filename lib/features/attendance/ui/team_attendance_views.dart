import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/db/saved.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/attendance_models.dart';
import '../data/attendance_repository.dart';
import '../data/team_attendance.dart';
import 'attendance_screen.dart';

WorkCalendar _calendar(WidgetRef ref, String date) =>
    ref.watch(workCalendarProvider(int.parse(date.substring(0, 4)))).value ??
    WorkCalendar.fallback;

/// A person's day as words and a tone, for the team list.
(String, StatusTone) _status(DayKind k, {required bool isToday}) => switch (k) {
  DayKind.present => ('Present', StatusTone.success),
  DayKind.late => ('Late', StatusTone.warning),
  DayKind.live => ('Checked in', StatusTone.success),
  DayKind.incomplete => ('Missed check-out', StatusTone.warning),
  DayKind.absent => ('No check-in', StatusTone.danger),
  DayKind.leave => ('Leave', StatusTone.info),
  DayKind.dayOff => ('Day off', StatusTone.neutral),
  DayKind.holiday => ('Holiday', StatusTone.neutral),
  _ => (isToday ? 'Not checked in' : '—', StatusTone.neutral),
};

// ------------------------------------------------------------- one day

/// Everyone in scope on [date] (`GET /attendance/daily`), with chips to
/// show only those checked in, not in, or on leave.
class TeamDayView extends ConsumerStatefulWidget {
  const TeamDayView({super.key, required this.date});
  final String date;

  @override
  ConsumerState<TeamDayView> createState() => _TeamDayViewState();
}

class _TeamDayViewState extends ConsumerState<TeamDayView> {
  TeamStatus? _only;

  @override
  void didUpdateWidget(TeamDayView old) {
    super.didUpdateWidget(old);
    if (old.date != widget.date) _only = null;
  }

  @override
  Widget build(BuildContext context) {
    final date = widget.date;
    final data = ref.watch(teamDayProvider(date));
    final calendar = _calendar(ref, date);
    return _Loaded(
      value: data,
      what: 'this day',
      onRetry: () => ref.invalidate(teamDayProvider(date)),
      builder: (saved) => _content(context, saved, calendar),
    );
  }

  Widget _content(
    BuildContext context,
    Saved<List<TeamDayRow>> saved,
    WorkCalendar calendar,
  ) {
    final date = widget.date;
    final today = fmt.apiDate(DateTime.now());
    final rows = [
      for (final r in saved.data)
        (
          row: r,
          kind: r.status != null
              ? kindFromStatus(r.status!, date: date, today: today, day: r.day)
              : classifyDay(
                  date: date,
                  today: today,
                  day: r.day,
                  hasPending: false,
                  calendar: calendar,
                  onLeave: r.leave != null,
                ),
        ),
    ];
    int count(TeamStatus s) =>
        rows.where((r) => teamStatus(r.kind) == s).length;
    final shown = _only == null
        ? rows
        : rows.where((r) => teamStatus(r.kind) == _only).toList();
    final holiday = calendar.holidays[date];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SavedNote(savedAt: saved.savedAt),
        if (holiday != null || calendar.isOff(date))
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x3),
            child: Text(
              holiday != null ? 'Holiday: $holiday' : 'A weekly day off',
              style: AppText.caption,
              textAlign: TextAlign.center,
            ),
          ),
        Wrap(
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            PillChip(
              label: 'All',
              count: rows.length,
              selected: _only == null,
              onTap: () => setState(() => _only = null),
            ),
            for (final (s, label) in [
              (TeamStatus.checkedIn, 'Checked in'),
              (TeamStatus.notIn, 'Not in'),
              (TeamStatus.leave, 'Leave'),
            ])
              if (count(s) > 0 || _only == s)
                PillChip(
                  label: label,
                  count: count(s),
                  selected: _only == s,
                  onTap: () => setState(() => _only = s),
                ),
          ],
        ),
        const SizedBox(height: Space.x4),
        if (shown.isEmpty)
          Text(
            rows.isEmpty ? 'No one in your team yet.' : 'No one here.',
            style: AppText.caption,
            textAlign: TextAlign.center,
          ),
        for (final r in shown) ...[
          _PersonDay(row: r.row, kind: r.kind, isToday: date == today),
          const SizedBox(height: Space.x3),
        ],
      ],
    );
  }
}

class _PersonDay extends StatelessWidget {
  const _PersonDay({
    required this.row,
    required this.kind,
    required this.isToday,
  });

  final TeamDayRow row;
  final DayKind kind;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final day = row.day;
    final leave = row.leave;
    final (label, tone) = _status(kind, isToday: isToday);
    return SoftCard(
      onTap: day != null
          ? () => showDaySheet(context, day)
          : leave != null
          ? () => _showLeave(context, row.person.name, leave)
          : null,
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdaptiveTrailing(
            main: _Name(person: row.person),
            trailing: StatusPill(label: label, tone: tone),
          ),
          if (day?.checkIn != null) ...[
            const SizedBox(height: Space.x3),
            AttendanceSpan(
              inAt: day!.checkIn!.at,
              outAt: day.checkOut?.at,
              colour: dayColours(kind).fg,
              worked: workedOf(day),
            ),
            if (dayNotesLine(day) case final notes?) ...[
              const SizedBox(height: Space.x2),
              Text(notes, style: AppText.caption),
            ],
          ],
          if (day?.checkIn?.isMocked == true ||
              day?.checkOut?.isMocked == true) ...[
            const SizedBox(height: Space.x2),
            Text(
              'Mock location detected',
              style: AppText.caption.copyWith(color: AppColors.danger),
            ),
          ],
          if (leave != null && day?.checkIn == null) ...[
            const SizedBox(height: Space.x2),
            Text(leave.reason, style: AppText.caption),
          ],
        ],
      ),
    );
  }
}

class _Name extends StatelessWidget {
  const _Name({required this.person});
  final TeamPerson person;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(person.name, style: AppText.bodyStrong),
      if (person.role case final role?)
        Text(role, style: AppText.caption.copyWith(fontSize: 12)),
    ],
  );
}

Future<void> _showLeave(BuildContext context, String name, Leave leave) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.x5, 0, Space.x5, Space.x5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '$name · ${weekdayShort(leave.date)}, ${fmt.date(leave.date)}',
                style: AppText.headline,
              ),
              const SizedBox(height: Space.x3),
              FactRow(label: 'Leave', value: leave.reason),
              if (leave.markedBy case final by?)
                FactRow(label: 'Marked by', value: by),
            ],
          ),
        ),
      ),
    );

// ------------------------------------------------------------ the month

/// Each person's month in short (`GET /attendance/monthly`); a row opens
/// their month grid.
class TeamMonthView extends ConsumerWidget {
  const TeamMonthView({super.key, required this.month});
  final String month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(teamMonthProvider(month));
    final calendar = _calendar(ref, '$month-01');
    final today = fmt.apiDate(DateTime.now());
    return _Loaded(
      value: data,
      what: 'this month',
      onRetry: () => ref.invalidate(teamMonthProvider(month)),
      builder: (saved) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SavedNote(savedAt: saved.savedAt),
          if (saved.data.isEmpty)
            Text(
              'No one in your team yet.',
              style: AppText.caption,
              textAlign: TextAlign.center,
            ),
          for (final r in saved.data) ...[
            _PersonMonth(
              row: r,
              tally: MonthTally.forRow(
                r,
                r.kinds(month, today: today, calendar: calendar).values,
              ),
              onTap: () =>
                  context.push(Routes.teamAttendance(r.person.id, month)),
            ),
            const SizedBox(height: Space.x3),
          ],
          if (!calendar.known)
            Text(
              'Fridays are counted as days off. Holidays may not be counted.',
              style: AppText.caption.copyWith(fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class _PersonMonth extends StatelessWidget {
  const _PersonMonth({
    required this.row,
    required this.tally,
    required this.onTap,
  });

  final TeamMonthRow row;
  final MonthTally tally;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Widget figure(String label, int n, Color colour) => Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$n',
            style: AppText.bodyStrong.copyWith(
              color: n == 0 ? AppColors.textSecondary : colour,
              fontFeatures: AppText.tabular,
            ),
          ),
          TextSpan(text: ' $label', style: AppText.caption),
        ],
      ),
    );
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Space.x4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Name(person: row.person),
                const SizedBox(height: Space.x2),
                Wrap(
                  spacing: Space.x4,
                  runSpacing: Space.x1,
                  children: [
                    figure('present', tally.present, AppColors.success),
                    if (tally.late > 0)
                      figure('late', tally.late, AppColors.warning),
                    figure('absent', tally.absent, AppColors.danger),
                    if (tally.leave > 0)
                      figure('leave', tally.leave, AppColors.info),
                    if (tally.noCheckOut > 0)
                      figure(
                        'missed check-out',
                        tally.noCheckOut,
                        AppColors.warning,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.x2),
          const Icon(
            AppIcons.chevronRight,
            size: Sizes.icon,
            color: AppColors.textTertiary,
          ),
        ],
      ),
    );
  }
}

/// One person's month: the grid, the figures, their days and leave.
class TeamMemberScreen extends ConsumerStatefulWidget {
  const TeamMemberScreen({super.key, required this.userId, this.month});

  final String userId;
  final String? month;

  @override
  ConsumerState<TeamMemberScreen> createState() => _TeamMemberScreenState();
}

class _TeamMemberScreenState extends ConsumerState<TeamMemberScreen> {
  late String _month = widget.month ?? fmt.apiMonth(DateTime.now());
  String? _name;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(teamMonthProvider(_month));
    final calendar = _calendar(ref, '$_month-01');
    final row = data.value?.data
        .where((r) => r.person.id == widget.userId)
        .firstOrNull;
    if (row != null) _name = row.person.name;
    final thisMonth = fmt.apiMonth(DateTime.now());
    final bottom = MediaQuery.paddingOf(context).bottom;
    final session = ref.watch(sessionProvider);
    final canViewUsers = session is SignedIn && session.me.can('users.view');

    return Scaffold(
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(
              title: _name ?? 'Attendance',
              trailing: canViewUsers
                  ? CircleIconButton(
                      icon: AppIcons.user,
                      tooltip: 'Details',
                      onPressed: () => context.push(Routes.user(widget.userId)),
                    )
                  : null,
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () => ref.refresh(teamMonthProvider(_month).future),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    bottom + Space.x6,
                  ),
                  children: [
                    Row(
                      children: [
                        CircleIconButton(
                          icon: AppIcons.backIos,
                          tooltip: 'Previous month',
                          onPressed: () =>
                              setState(() => _month = shiftMonth(_month, -1)),
                        ),
                        Expanded(
                          child: Text(
                            fmt.month(_month),
                            textAlign: TextAlign.center,
                            style: AppText.headline,
                          ),
                        ),
                        if (_month == thisMonth)
                          const SizedBox(width: Sizes.circleButton)
                        else
                          CircleIconButton(
                            icon: AppIcons.chevronRight,
                            tooltip: 'Next month',
                            onPressed: () =>
                                setState(() => _month = shiftMonth(_month, 1)),
                          ),
                      ],
                    ),
                    const SizedBox(height: Space.x3),
                    _Loaded(
                      value: data,
                      what: 'this month',
                      onRetry: () => ref.invalidate(teamMonthProvider(_month)),
                      builder: (saved) => row == null
                          ? Text(
                              'No attendance for this person in ${fmt.month(_month)}.',
                              style: AppText.caption,
                              textAlign: TextAlign.center,
                            )
                          : _memberMonth(context, row, saved, calendar),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _memberMonth(
    BuildContext context,
    TeamMonthRow row,
    Saved<List<TeamMonthRow>> saved,
    WorkCalendar calendar,
  ) {
    final today = fmt.apiDate(DateTime.now());
    final kinds = row.kinds(_month, today: today, calendar: calendar);
    final tally = MonthTally.forRow(row, kinds.values);
    final dates = datesOfMonth(_month);
    final listed = [
      for (final d in dates.reversed)
        if (row.days.containsKey(d) || row.leaves.containsKey(d)) d,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SavedNote(savedAt: saved.savedAt),
        SoftCard(
          padding: const EdgeInsets.all(Space.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StatTileRow(
                tiles: [
                  StatTile(label: 'Present', value: '${tally.present}'),
                  StatTile(label: 'Late', value: '${tally.late}'),
                  StatTile(label: 'No check-in', value: '${tally.absent}'),
                ],
              ),
              if (row.totals case final t?) ...[
                const SizedBox(height: Space.x3),
                MonthSummary(totals: t),
              ],
              const SizedBox(height: Space.x4),
              AttendanceGrid(
                dates: dates,
                kinds: kinds,
                today: today,
                onTap: (d) {
                  final day = row.days[d];
                  final leave = row.leaves[d];
                  if (day != null) {
                    showDaySheet(context, day);
                  } else if (leave != null) {
                    _showLeave(context, row.person.name, leave);
                  }
                },
              ),
              const SizedBox(height: Space.x4),
              const AttendanceLegend(shown: AttendanceLegend.team),
              if (row.since case final since?
                  when since.compareTo(dates.first) > 0) ...[
                const SizedBox(height: Space.x2),
                Text(
                  'Account made ${fmt.date(since)}: earlier days aren\'t counted.',
                  style: AppText.caption.copyWith(fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        const SectionHeader(title: 'Days'),
        if (listed.isEmpty)
          Text('No attendance this month.', style: AppText.caption),
        for (final d in listed) ...[
          _MemberDayRow(
            name: row.person.name,
            date: d,
            day: row.days[d],
            leave: row.leaves[d],
            kind: kinds[d]!,
          ),
          const SizedBox(height: Space.x3),
        ],
      ],
    );
  }
}

class _MemberDayRow extends StatelessWidget {
  const _MemberDayRow({
    required this.name,
    required this.date,
    required this.day,
    required this.leave,
    required this.kind,
  });

  final String name;
  final String date;
  final AttendanceDay? day;
  final Leave? leave;
  final DayKind kind;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = _status(kind, isToday: false);
    final d = day;
    return SoftCard(
      onTap: d != null
          ? () => showDaySheet(context, d)
          : () => _showLeave(context, name, leave!),
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdaptiveTrailing(
            main: Text(
              '${weekdayShort(date)}, ${fmt.date(date)}',
              style: AppText.bodyStrong,
            ),
            trailing: StatusPill(label: label, tone: tone),
          ),
          const SizedBox(height: Space.x3),
          if (d?.checkIn != null)
            AttendanceSpan(
              inAt: d!.checkIn!.at,
              outAt: d.checkOut?.at,
              colour: dayColours(kind).fg,
              worked: workedOf(d),
            )
          else if (leave != null)
            Text(leave!.reason, style: AppText.caption),
          if (d != null && dayNotesLine(d) != null) ...[
            const SizedBox(height: Space.x2),
            Text(dayNotesLine(d)!, style: AppText.caption),
          ],
          if (d?.checkIn?.isMocked == true ||
              d?.checkOut?.isMocked == true) ...[
            const SizedBox(height: Space.x2),
            Text(
              'Mock location detected',
              style: AppText.caption.copyWith(color: AppColors.danger),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- shared

class _SavedNote extends StatelessWidget {
  const _SavedNote({required this.savedAt});
  final DateTime? savedAt;

  @override
  Widget build(BuildContext context) {
    final at = savedAt;
    if (at == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x2),
      child: Text(
        'Offline · saved ${fmt.relative(at)}',
        style: AppText.caption,
        textAlign: TextAlign.center,
      ),
    );
  }
}

/// Loading spinner, an error card with Try again, or [builder]'s content.
/// The last good data stays while a refresh runs.
class _Loaded<T> extends StatelessWidget {
  const _Loaded({
    required this.value,
    required this.what,
    required this.onRetry,
    required this.builder,
  });

  final AsyncValue<T> value;
  final String what;
  final VoidCallback onRetry;
  final Widget Function(T) builder;

  @override
  Widget build(BuildContext context) => switch (value) {
    AsyncValue(:final value?) => builder(value),
    AsyncError(:final error) => SoftCard(
      child: Column(
        children: [
          Text(
            "Couldn't load $what",
            style: AppText.cardTitle,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Space.x1),
          Text(
            friendlyError(error),
            style: AppText.caption,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Space.x3),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
            child: const Text('Try again'),
          ),
        ],
      ),
    ),
    _ => const Padding(
      padding: EdgeInsets.all(Space.x12),
      child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
    ),
  };
}
