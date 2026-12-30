import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../auth/session_controller.dart';
import '../data/attendance_models.dart';
import '../data/attendance_repository.dart';
import '../data/team_attendance.dart';
import 'attendance_actions.dart';
import 'attendance_banner.dart';
import 'team_attendance_views.dart';
import 'work_hours_line.dart';

/// The Attendance tab (design guide §13.9): today's banner with Check In /
/// Check Out, then a month of coloured squares and the list of days.
/// With `attendance.view`, the team too: everyone on one day, or each
/// person's month (overview.md §5.9). [pushed] when opened from More.
class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({super.key, this.pushed = false, this.month});

  final bool pushed;

  /// The month to open on (`YYYY-MM`); this month when null.
  final String? month;

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

enum _View { mine, teamDay, teamMonth }

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  late String _month = widget.month ?? fmt.apiMonth(DateTime.now());
  late String _date = fmt.apiDate(DateTime.now());
  _View? _view;

  Future<void> _refresh(_View view) => switch (view) {
    _View.mine => ref.refresh(attendanceMonthProvider(_month).future),
    _View.teamDay => ref.refresh(teamDayProvider(_date).future),
    _View.teamMonth => ref.refresh(teamMonthProvider(_month).future),
  };

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final thisMonth = fmt.apiMonth(DateTime.now());
    final today = fmt.apiDate(DateTime.now());
    final mine = me.can('attendance.self');
    final team = me.can('attendance.view');
    final view = _view ?? (mine ? _View.mine : _View.teamDay);

    Widget monthNav() => _Stepper(
      label: fmt.month(_month),
      onBack: () => setState(() => _month = shiftMonth(_month, -1)),
      // No months after this one.
      onForward: _month == thisMonth
          ? null
          : () => setState(() => _month = shiftMonth(_month, 1)),
      backTip: 'Previous month',
      forwardTip: 'Next month',
    );

    return WarmBackground(
      child: Stack(
        children: [
          RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () => _refresh(view),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                Space.x4,
                top + Space.x4,
                Space.x4,
                bottom + Space.x6,
              ),
              children: [
                Row(
                  children: [
                    if (widget.pushed) ...[
                      CircleIconButton(
                        icon: Platform.isIOS
                            ? AppIcons.backIos
                            : AppIcons.backAndroid,
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: Space.x3),
                    ],
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.x1,
                        ),
                        child: Semantics(
                          header: true,
                          child: Text(
                            'Attendance',
                            style: AppText.title.copyWith(fontSize: 26),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.x4),
                const AttendanceBanner(),
                if (mine) const WorkHoursLine(),
                if (team) ...[
                  const SizedBox(height: Space.x4),
                  Wrap(
                    spacing: Space.x2,
                    runSpacing: Space.x2,
                    children: [
                      for (final (v, label) in [
                        if (mine) (_View.mine, 'Mine'),
                        (_View.teamDay, 'Team by day'),
                        (_View.teamMonth, 'Team by month'),
                      ])
                        PillChip(
                          label: label,
                          selected: view == v,
                          onTap: () => setState(() => _view = v),
                        ),
                    ],
                  ),
                ],
                if (view == _View.mine && mine) ...[
                  const SizedBox(height: Space.x5),
                  monthNav(),
                  const SizedBox(height: Space.x3),
                  _Month(month: _month),
                ] else if (view == _View.teamDay && team) ...[
                  const SizedBox(height: Space.x5),
                  _Stepper(
                    label: _date == today
                        ? 'Today, ${fmt.date(_date)}'
                        : '${weekdayShort(_date)}, ${fmt.date(_date)}',
                    onBack: () => setState(() => _date = shiftDate(_date, -1)),
                    onForward: _date == today
                        ? null
                        : () => setState(() => _date = shiftDate(_date, 1)),
                    backTip: 'Previous day',
                    forwardTip: 'Next day',
                    onLabel: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: DateTime.parse(_date),
                        firstDate: DateTime(2025),
                        lastDate: DateTime.parse(today),
                      );
                      if (picked != null) {
                        setState(
                          () => _date =
                              '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}',
                        );
                      }
                    },
                  ),
                  const SizedBox(height: Space.x3),
                  TeamDayView(date: _date),
                ] else if (view == _View.teamMonth && team) ...[
                  const SizedBox(height: Space.x5),
                  monthNav(),
                  const SizedBox(height: Space.x3),
                  TeamMonthView(month: _month),
                ],
              ],
            ),
          ),
          // Keeps scrolled content from running under the status bar.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top,
            child: const ColoredBox(color: AppColors.canvasTop),
          ),
        ],
      ),
    );
  }
}

/// `‹  December 2026  ›`; no forward button when [onForward] is null.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.onBack,
    required this.onForward,
    required this.backTip,
    required this.forwardTip,
    this.onLabel,
  });

  final String label;
  final VoidCallback onBack;
  final VoidCallback? onForward;
  final String backTip;
  final String forwardTip;
  final VoidCallback? onLabel;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      textAlign: TextAlign.center,
      style: AppText.headline,
    );
    return Row(
      children: [
        CircleIconButton(
          icon: AppIcons.backIos,
          tooltip: backTip,
          onPressed: onBack,
        ),
        Expanded(
          child: onLabel == null
              ? text
              : InkWell(
                  onTap: onLabel,
                  borderRadius: BorderRadius.circular(Radii.tile),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: Sizes.touchTarget,
                    ),
                    child: Center(
                      child: Semantics(hint: 'Pick a date', child: text),
                    ),
                  ),
                ),
        ),
        if (onForward == null)
          const SizedBox(width: Sizes.circleButton)
        else
          CircleIconButton(
            icon: AppIcons.chevronRight,
            tooltip: forwardTip,
            onPressed: onForward,
          ),
      ],
    );
  }
}

class _Month extends ConsumerWidget {
  const _Month({required this.month});
  final String month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(attendanceMonthProvider(month));
    final calendar =
        ref
            .watch(workCalendarProvider(int.parse(month.substring(0, 4))))
            .value ??
        WorkCalendar.fallback;
    final pending = ref.watch(pendingMarksProvider).value ?? const [];

    return switch (data) {
      AsyncData(:final value) => _content(
        context,
        value.detail,
        value.savedAt,
        calendar,
        pending,
      ),
      AsyncError(:final error) => SoftCard(
        child: Column(
          children: [
            Text(
              "Couldn't load this month",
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
              onPressed: () => ref.invalidate(attendanceMonthProvider(month)),
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
      _ => const Padding(
        padding: EdgeInsets.all(Space.x12),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      ),
    };
  }

  Widget _content(
    BuildContext context,
    TeamMonthRow detail,
    DateTime? savedAt,
    WorkCalendar calendar,
    List<PendingMark> pending,
  ) {
    final today = fmt.apiDate(DateTime.now());
    final byDate = detail.days;
    // A mark the server refused isn't waiting: it shows as not accepted.
    final waitingDates = {
      for (final p in pending)
        if (p.date.startsWith(month) && !p.failed) p.date,
    };
    final refusedDates = {
      for (final p in pending)
        if (p.date.startsWith(month) && p.failed) p.date,
    };
    final dates = datesOfMonth(month);
    // The server judges every day (the calculator payroll uses); a mark
    // still on this phone from an older version shows as waiting.
    final kinds = {
      for (final e
          in detail.kinds(month, today: today, calendar: calendar).entries)
        e.key: byDate[e.key] == null && waitingDates.contains(e.key)
            ? DayKind.waiting
            : e.value,
    };
    final tally = MonthTally.forRow(detail, kinds.values);
    final listed = [
      for (final d in dates.reversed)
        if (byDate[d] != null ||
            detail.leaves.containsKey(d) ||
            waitingDates.contains(d) ||
            refusedDates.contains(d))
          d,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (savedAt != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x2),
            child: Text(
              'Offline · saved ${fmt.relative(savedAt)}',
              style: AppText.caption,
              textAlign: TextAlign.center,
            ),
          ),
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
              if (detail.totals case final t?) ...[
                const SizedBox(height: Space.x3),
                MonthSummary(totals: t),
              ],
              const SizedBox(height: Space.x4),
              AttendanceGrid(
                dates: dates,
                kinds: kinds,
                today: today,
                onTap: (d) {
                  final day = byDate[d];
                  if (day != null) showDaySheet(context, day);
                },
              ),
              const SizedBox(height: Space.x4),
              const AttendanceLegend(),
              if (!calendar.known && detail.statuses.isEmpty) ...[
                const SizedBox(height: Space.x2),
                Text(
                  'Fridays are shown as days off. Holidays come from your admin and may not show here.',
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
          _DayRow(
            date: d,
            day: byDate[d],
            leave: detail.leaves[d],
            pending: [
              for (final p in pending)
                if (p.date == d) p,
            ],
            kind: kinds[d]!,
          ),
          const SizedBox(height: Space.x3),
        ],
      ],
    );
  }
}

/// "Worked 56h 30m · 7h 4m a day · 87.5% attendance", from the server's
/// totals.
class MonthSummary extends StatelessWidget {
  const MonthSummary({super.key, required this.totals});
  final MonthTotals totals;

  @override
  Widget build(BuildContext context) {
    final t = totals;
    final parts = [
      if (t.totalWorkedMinutes > 0)
        'Worked ${fmt.duration(Duration(minutes: t.totalWorkedMinutes))}',
      if (t.averageWorkedMinutes > 0)
        '${fmt.duration(Duration(minutes: t.averageWorkedMinutes))} a day',
      if (t.attendanceRate != null)
        '${(t.attendanceRate! * 100).toStringAsFixed(1)}% attendance',
      if (t.leave > 0) '${t.leave} leave',
      if (t.earlyCheckOut > 0) '${t.earlyCheckOut} left early',
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Text(
      parts.join(' · '),
      style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
      textAlign: TextAlign.center,
    );
  }
}

// ------------------------------------------------------------------ grid

({Color fg, Color bg}) dayColours(DayKind k) => switch (k) {
  DayKind.present => (fg: AppColors.onPrimary, bg: AppColors.success),
  DayKind.late => (fg: AppColors.onPrimary, bg: AppColors.warning),
  DayKind.live => (fg: AppColors.success, bg: AppColors.successTint),
  DayKind.incomplete => (fg: AppColors.warning, bg: AppColors.warningTint),
  DayKind.absent => (fg: AppColors.danger, bg: AppColors.dangerTint),
  DayKind.dayOff => (fg: AppColors.neutral, bg: AppColors.neutralTint),
  DayKind.holiday => (fg: AppColors.info, bg: AppColors.infoTint),
  DayKind.leave => (fg: AppColors.onPrimary, bg: AppColors.info),
  DayKind.waiting => (fg: AppColors.warning, bg: AppColors.surface),
  DayKind.future ||
  DayKind.none => (fg: AppColors.textTertiary, bg: AppColors.panel),
};

class AttendanceGrid extends StatelessWidget {
  const AttendanceGrid({
    super.key,
    required this.dates,
    required this.kinds,
    required this.today,
    required this.onTap,
  });

  final List<String> dates;
  final Map<String, DayKind> kinds;
  final String today;
  final ValueChanged<String> onTap;

  // The week starts on Saturday: Bangladesh's work week, Friday last.
  static const _heads = ['Sa', 'Su', 'Mo', 'Tu', 'We', 'Th', 'Fr'];

  @override
  Widget build(BuildContext context) {
    // ISO weekday 6 (Saturday) → column 0.
    final lead = (DateTime.parse(dates.first).weekday + 1) % 7;
    final cells = <String?>[...List.filled(lead, null), ...dates];
    return LayoutBuilder(
      builder: (context, c) {
        const gap = 6.0;
        final size = (c.maxWidth - gap * 6) / 7;
        return Column(
          children: [
            Row(
              children: [
                for (final (i, h) in _heads.indexed) ...[
                  if (i > 0) const SizedBox(width: gap),
                  SizedBox(
                    width: size,
                    child: Text(
                      h,
                      textAlign: TextAlign.center,
                      style: AppText.caption.copyWith(fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: gap),
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final d in cells)
                  d == null
                      ? SizedBox.square(dimension: size)
                      : _Square(
                          date: d,
                          kind: kinds[d]!,
                          isToday: d == today,
                          size: size,
                          onTap: () => onTap(d),
                        ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Square extends StatelessWidget {
  const _Square({
    required this.date,
    required this.kind,
    required this.isToday,
    required this.size,
    required this.onTap,
  });

  final String date;
  final DayKind kind;
  final bool isToday;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = dayColours(kind);
    final day = int.parse(date.substring(8));
    return Semantics(
      label: [
        fmt.date(date),
        if (kind.label.isNotEmpty) kind.label,
        if (isToday) 'today',
      ].join(', '),
      excludeSemantics: true,
      button:
          kind == DayKind.present ||
          kind == DayKind.late ||
          kind == DayKind.live ||
          kind == DayKind.incomplete,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(10),
            border: isToday
                ? Border.all(color: AppColors.primary, width: 2)
                : kind == DayKind.live || kind == DayKind.waiting
                ? Border.all(color: c.fg)
                : null,
          ),
          // Seven fixed columns: the cell's text grows only to 1.2× and
          // shrinks to fit rather than spill; the day sheet shows it in full.
          padding: const EdgeInsets.all(2),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$day',
                    style: AppText.caption.copyWith(
                      fontSize: 11,
                      height: 1.1,
                      color: c.fg,
                    ),
                  ),
                  if (kind.letter.isNotEmpty)
                    Text(
                      kind.letter,
                      style: AppText.label.copyWith(
                        fontSize: 13,
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                        color: c.fg,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AttendanceLegend extends StatelessWidget {
  const AttendanceLegend({super.key, this.shown = mine});

  final List<DayKind> shown;

  static const mine = team;
  static const team = [
    DayKind.present,
    DayKind.late,
    DayKind.incomplete,
    DayKind.absent,
    DayKind.leave,
    DayKind.dayOff,
    DayKind.holiday,
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: Space.x3,
      runSpacing: Space.x2,
      children: [
        for (final k in shown)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: dayColours(k).bg,
                  borderRadius: BorderRadius.circular(5),
                  border: k == DayKind.waiting
                      ? Border.all(color: dayColours(k).fg)
                      : null,
                ),
                child: Text(
                  k.letter,
                  style: AppText.caption.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: dayColours(k).fg,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(k.label, style: AppText.caption.copyWith(fontSize: 12)),
            ],
          ),
      ],
    );
  }
}

// ------------------------------------------------------------- day rows

class _DayRow extends ConsumerWidget {
  const _DayRow({
    required this.date,
    required this.day,
    required this.pending,
    required this.kind,
    this.leave,
  });

  final String date;
  final AttendanceDay? day;
  final List<PendingMark> pending;
  final DayKind kind;
  final Leave? leave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    DateTime? at(MarkKind k) =>
        pending.where((p) => p.kind == k && !p.failed).firstOrNull?.recordedAt;
    final d = day;
    final inAt = d?.checkIn?.at ?? at(MarkKind.checkIn);
    final outAt = d?.checkOut?.at ?? at(MarkKind.checkOut);
    final c = dayColours(kind);
    final waiting = pending.any((p) => !p.failed);
    final refused = !waiting && d == null && pending.any((p) => p.failed);

    return SoftCard(
      onTap: d == null ? null : () => showDaySheet(context, d),
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${weekdayShort(date)}, ${fmt.date(date)}',
                  style: AppText.bodyStrong,
                ),
              ),
              StatusPill(
                label: refused
                    ? 'Not accepted'
                    : waiting && kind != DayKind.waiting
                    ? 'Waiting to sync'
                    : kind.label,
                tone: refused
                    ? StatusTone.danger
                    : switch (kind) {
                        DayKind.present || DayKind.live => StatusTone.success,
                        DayKind.late ||
                        DayKind.incomplete ||
                        DayKind.waiting => StatusTone.warning,
                        DayKind.leave => StatusTone.info,
                        _ => StatusTone.neutral,
                      },
              ),
            ],
          ),
          if (leave != null && d == null) ...[
            const SizedBox(height: Space.x2),
            Text(leave!.reason, style: AppText.caption),
          ] else ...[
            const SizedBox(height: Space.x3),
            AttendanceSpan(
              inAt: inAt,
              outAt: outAt,
              colour: c.fg,
              worked: workedOf(d),
            ),
          ],
          if (d != null) ..._details(context, ref, d),
        ],
      ),
    );
  }

  List<Widget> _details(BuildContext context, WidgetRef ref, AttendanceDay d) {
    final notes = <String>[
      if (d.breakMinutes > 0)
        'Breaks ${fmt.duration(Duration(minutes: d.breakMinutes))}',
      if (d.flags.earlyCheckOut) 'Left early',
      if (d.flags.overtime) 'Overtime',
      if (d.checkIn?.isMocked == true || d.checkOut?.isMocked == true)
        'Mock location detected',
    ];
    return [
      if (notes.isNotEmpty) ...[
        const SizedBox(height: Space.x2),
        Text(
          notes.join(' · '),
          style: AppText.caption.copyWith(
            color: notes.contains('Mock location detected')
                ? AppColors.danger
                : null,
          ),
        ),
      ],
      for (final (k, text) in reasonsFor(d))
        if (text != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.x2),
            child: Text(
              '${k == ReasonKind.late ? 'Late' : 'Left early'}: $text',
              style: AppText.caption,
            ),
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () =>
                  showReasonSheet(context, ref, date: d.date, kind: k),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              child: Text(
                k == ReasonKind.late
                    ? 'Add a reason for being late'
                    : 'Add a reason for leaving early',
              ),
            ),
          ),
    ];
  }
}

/// The server's worked time for a finished day (breaks taken off).
Duration? workedOf(AttendanceDay? d) =>
    d?.workedMinutes == null || d?.checkOut == null
    ? null
    : Duration(minutes: d!.workedMinutes!);

/// "Breaks 30m · Left early · Overtime", or null when there's nothing.
String? dayNotesLine(AttendanceDay d) {
  final parts = [
    if (d.breakMinutes > 0)
      'Breaks ${fmt.duration(Duration(minutes: d.breakMinutes))}',
    if (d.flags.earlyCheckOut) 'Left early',
    if (d.flags.overtime) 'Overtime',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

String weekdayShort(String date) => const [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
][DateTime.parse(date).weekday - 1];

/// `9:02 am ●── 8h 58m ──● 6:00 pm` (design guide §13.9).
class AttendanceSpan extends StatelessWidget {
  const AttendanceSpan({
    super.key,
    required this.inAt,
    required this.outAt,
    required this.colour,
    this.worked,
  });
  final DateTime? inAt;
  final DateTime? outAt;
  final Color colour;

  /// The server's worked time (breaks taken off); else out − in.
  final Duration? worked;

  @override
  Widget build(BuildContext context) {
    final style = AppText.body.copyWith(fontFeatures: AppText.tabular);
    Widget dot(bool filled) => Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? AppColors.primary : AppColors.surface,
        border: Border.all(color: AppColors.primary, width: 2),
      ),
    );
    final span = inAt != null && outAt != null
        ? fmt.duration(worked ?? outAt!.difference(inAt!))
        : 'no check-out';
    return Semantics(
      label: inAt == null
          ? 'No check-in'
          : 'Checked in ${fmt.time(inAt)}, ${outAt == null ? 'no check-out' : 'checked out ${fmt.time(outAt)}, $span'}',
      excludeSemantics: true,
      child: Row(
        children: [
          Text(inAt == null ? '—' : fmt.time(inAt), style: style),
          const SizedBox(width: Space.x2),
          dot(true),
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(height: 2, color: AppColors.hairline),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: Space.x2),
                  color: AppColors.surface,
                  child: Text(
                    span,
                    style: AppText.caption.copyWith(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          dot(outAt != null),
          const SizedBox(width: Space.x2),
          Text(outAt == null ? '—' : fmt.time(outAt), style: style),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- day sheet

/// One day's details with both selfies (fetched with the token, kept in
/// memory only).
Future<void> showDaySheet(BuildContext context, AttendanceDay day) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.x5, 0, Space.x5, Space.x5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${weekdayShort(day.date)}, ${fmt.date(day.date)}',
                style: AppText.headline,
              ),
              const SizedBox(height: Space.x4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _MarkColumn(
                      title: 'Check In',
                      dayId: day.id,
                      which: 'in',
                      mark: day.checkIn,
                    ),
                  ),
                  const SizedBox(width: Space.x3),
                  Expanded(
                    child: _MarkColumn(
                      title: 'Check Out',
                      dayId: day.id,
                      which: 'out',
                      mark: day.checkOut,
                    ),
                  ),
                ],
              ),
              for (final line in _dayFacts(day)) ...[
                const SizedBox(height: Space.x2),
                Text(line, style: AppText.caption),
              ],
            ],
          ),
        ),
      ),
    );

/// Worked time, breaks, flags, reasons and notes for the day sheet.
List<String> _dayFacts(AttendanceDay d) => [
  if (d.missedCheckOut) 'Missed check-out: counts 0 worked minutes until fixed',
  if (d.workedMinutes != null && d.checkOut != null)
    [
      'Worked ${fmt.duration(Duration(minutes: d.workedMinutes!))}',
      if (d.breakMinutes > 0)
        'breaks ${fmt.duration(Duration(minutes: d.breakMinutes))}',
    ].join(' · '),
  if (d.flags.late) 'Late${d.lateReason == null ? '' : ': ${d.lateReason}'}',
  if (d.flags.earlyCheckOut)
    'Left early${d.earlyCheckOutReason == null ? '' : ': ${d.earlyCheckOutReason}'}',
  if (d.flags.overtime) 'Overtime',
  if (d.checkIn?.address case final a? when a.isNotEmpty) 'In: $a',
  if (d.checkOut?.address case final a? when a.isNotEmpty) 'Out: $a',
  if (d.notes case final n? when n.isNotEmpty) 'Notes: $n',
];

class _MarkColumn extends ConsumerWidget {
  const _MarkColumn({
    required this.title,
    required this.dayId,
    required this.which,
    required this.mark,
  });

  final String title;
  final String dayId;
  final String which;
  final AttendanceMark? mark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = mark;
    Widget photo;
    if (m == null || !m.hasSelfie) {
      photo = Center(
        child: Text(
          m == null ? 'Not yet' : 'No selfie',
          style: AppText.caption,
        ),
      );
    } else {
      photo = switch (ref.watch(selfieProvider((dayId, which)))) {
        AsyncData(:final value) => Image.memory(
          value,
          fit: BoxFit.cover,
          semanticLabel: '$title selfie',
        ),
        AsyncError() => Center(
          child: Text(
            "Couldn't load the photo",
            style: AppText.caption,
            textAlign: TextAlign.center,
          ),
        ),
        _ => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      };
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppText.label),
        const SizedBox(height: Space.x2),
        AspectRatio(
          aspectRatio: 3 / 4,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.tile),
            child: ColoredBox(color: AppColors.panel, child: photo),
          ),
        ),
        const SizedBox(height: Space.x2),
        Text(m == null ? '—' : fmt.time(m.at), style: AppText.bodyStrong),
        if (m?.accuracyM != null)
          Text(
            '± ${m!.accuracyM!.round()} m',
            style: AppText.caption.copyWith(fontSize: 12),
          ),
        if (m?.isMocked == true)
          Text(
            'Mock location',
            style: AppText.caption.copyWith(color: AppColors.danger),
          ),
      ],
    );
  }
}
