import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../auth/session_controller.dart';
import '../../tracking/tracking_controller.dart';
import '../../tracking/ui/full_screen_prompt.dart';
import '../data/attendance_models.dart';
import '../data/attendance_repository.dart';
import 'attendance_actions.dart';
import 'attendance_capture_screen.dart';

/// Today's attendance with the Check In / Check Out button (design guide
/// §8 status banner, §13.4 and §13.9). Used on Home and the Attendance tab.
class AttendanceBanner extends ConsumerStatefulWidget {
  const AttendanceBanner({super.key});

  @override
  ConsumerState<AttendanceBanner> createState() => _AttendanceBannerState();
}

class _AttendanceBannerState extends ConsumerState<AttendanceBanner> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // "Checked in · 3h 12m" keeps counting.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn || !session.me.can('attendance.self')) {
      return const SizedBox.shrink();
    }
    // A mark reached the server: reload the month for the server's copy.
    ref.listen(pendingMarksProvider, (prev, next) {
      final a = prev?.value?.length, b = next.value?.length;
      if (a != null && b != null && b < a) {
        ref.invalidate(attendanceMonthProvider(fmt.apiMonth(DateTime.now())));
      }
    });
    final today = ref.watch(todayAttendanceProvider);

    return switch (today) {
      AsyncData(:final value) => _Banner(today: value),
      AsyncError() => const _Banner(today: null),
      _ => const SoftCard(
        padding: EdgeInsets.all(Space.x4),
        child: SizedBox(
          height: 44,
          child: Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          ),
        ),
      ),
    };
  }
}

/// Minutes worked today: the server's for a finished day; while open,
/// counted live from check-in minus finished and running breaks.
Duration _worked(TodayAttendance t, DateTime now) {
  final day = t.day;
  if (t.outAt != null && day?.workedMinutes != null) {
    return Duration(minutes: day!.workedMinutes!);
  }
  final end = t.outAt ?? now;
  var d = end.difference(t.inAt!) - Duration(minutes: day?.breakMinutes ?? 0);
  final running = day?.runningBreak;
  if (running != null && t.outAt == null) {
    d -= now.difference(running.startedAt);
  }
  return d.isNegative ? Duration.zero : d;
}

class _MarkButton extends ConsumerWidget {
  const _MarkButton({required this.kind});
  final MarkKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) => FilledButton.icon(
    onPressed: () => startMark(context, ref, kind),
    style: FilledButton.styleFrom(
      shape: const StadiumBorder(),
      minimumSize: const Size(0, Sizes.buttonLg),
    ),
    icon: const Icon(AppIcons.selfie, size: Sizes.icon),
    // Shrinks rather than cuts off at large text sizes.
    label: FittedBox(fit: BoxFit.scaleDown, child: Text(kind.label)),
  );
}

/// Opens the camera for [kind] and shows the result. Check-out asks first:
/// there's one per day.
Future<void> startMark(
  BuildContext context,
  WidgetRef ref,
  MarkKind kind,
) async {
  if (kind == MarkKind.checkOut) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Check out for today?'),
        content: const Text(
          "You can check out only once a day, so do it when you've finished work. A running break ends with it.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Not yet'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Check Out'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  final at = await Navigator.of(context).push<DateTime>(
    MaterialPageRoute(builder: (_) => AttendanceCaptureScreen(kind: kind)),
  );
  if (at == null || !context.mounted) return;
  // Field tracking runs from check-in to check-out (BR-7.1, D-052).
  final tracking = ref.read(trackingProvider.notifier);
  final session = ref.read(sessionProvider);
  var askAlarm = false;
  if (session is SignedIn && session.me.tracking.enabled) {
    if (kind == MarkKind.checkOut) {
      unawaited(tracking.stop());
    } else if (await tracking.essentialsMissing()) {
      if (context.mounted) unawaited(context.push(Routes.tracking));
    } else {
      unawaited(tracking.ensure());
      askAlarm = true;
    }
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          '${kind == MarkKind.checkIn ? 'Checked in' : 'Checked out'} at ${fmt.time(at)}',
        ),
      ),
    );
  if (askAlarm) await askFullScreenAlarm(context, ref.read(databaseProvider));
}

class _Banner extends ConsumerWidget {
  const _Banner({required this.today});

  /// null: today couldn't be loaded (offline, nothing saved).
  final TodayAttendance? today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = today;
    final now = DateTime.now();

    final IconData icon;
    final Color fg, bg;
    final String title;
    final String? line;
    MarkKind? action;

    final day = t?.day;
    final onBreak = t?.onBreak ?? false;
    switch (t?.next) {
      case NextMark.checkOut:
        icon = AppIcons.attendance;
        fg = onBreak ? AppColors.warning : AppColors.success;
        bg = onBreak ? AppColors.warningTint : AppColors.successTint;
        title = onBreak
            ? 'On a break since ${fmt.time(day!.runningBreak!.startedAt)}'
            : 'Checked in at ${fmt.time(t!.inAt)}';
        line = [
          if (onBreak) 'In at ${fmt.time(t!.inAt)}',
          '${fmt.duration(_worked(t!, now))} worked',
          if (t.inPending) 'waiting to sync',
        ].join(' · ');
        action = MarkKind.checkOut;
      case NextMark.done:
        icon = AppIcons.check;
        fg = AppColors.success;
        bg = AppColors.successTint;
        title = 'Checked out at ${fmt.time(t!.outAt)}';
        line = [
          '${fmt.time(t.inAt)} – ${fmt.time(t.outAt)}',
          '${fmt.duration(_worked(t, now))} worked',
          if (t.inPending || t.outPending) 'waiting to sync',
        ].join(' · ');
        action = null;
      case NextMark.checkIn:
        icon = AppIcons.attendance;
        fg = AppColors.warning;
        bg = AppColors.warningTint;
        title = "You haven't checked in";
        line = fmt.date(now);
        action = MarkKind.checkIn;
      case null:
        icon = AppIcons.offline;
        fg = AppColors.mutedFg;
        bg = AppColors.panel;
        title = "Couldn't load today's attendance";
        line = 'Checking in needs a connection.';
        action = MarkKind.checkIn;
    }

    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconCircle(icon: icon, color: fg, background: bg, size: 44),
              const SizedBox(width: Space.x3),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppText.bodyStrong),
                      if (line.isNotEmpty)
                        Text(
                          line,
                          style: AppText.caption.copyWith(
                            fontFeatures: AppText.tabular,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (t?.failed != null) ...[
            const SizedBox(height: Space.x3),
            InkWell(
              onTap: () => context.push(Routes.outbox),
              borderRadius: BorderRadius.circular(Radii.tile),
              child: Container(
                padding: const EdgeInsets.all(Space.x3),
                decoration: BoxDecoration(
                  color: AppColors.dangerTint,
                  borderRadius: BorderRadius.circular(Radii.tile),
                ),
                child: Text(
                  "Your ${t!.failed!.kind == MarkKind.checkIn ? 'check-in' : 'check-out'} wasn't accepted: ${t.failed!.error ?? 'see Sync status'}",
                  style: AppText.caption.copyWith(color: AppColors.danger),
                ),
              ),
            ),
          ],
          if (day != null && (day.flags.late || day.flags.earlyCheckOut)) ...[
            const SizedBox(height: Space.x3),
            Wrap(
              spacing: Space.x2,
              runSpacing: Space.x2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (day.flags.late)
                  const StatusPill(label: 'Late', tone: StatusTone.warning),
                if (day.flags.earlyCheckOut)
                  const StatusPill(
                    label: 'Left early',
                    tone: StatusTone.warning,
                  ),
                for (final (kind, text) in reasonsFor(day))
                  if (text == null)
                    TextButton(
                      onPressed: () => showReasonSheet(
                        context,
                        ref,
                        date: day.date,
                        kind: kind,
                      ),
                      child: Text(
                        kind == ReasonKind.late
                            ? 'Add a reason for being late'
                            : 'Add a reason for leaving early',
                      ),
                    ),
              ],
            ),
          ],
          if (action == MarkKind.checkIn) ...[
            const SizedBox(height: Space.x4),
            _MarkButton(kind: MarkKind.checkIn),
          ] else if (action == MarkKind.checkOut) ...[
            const SizedBox(height: Space.x4),
            Row(
              children: [
                Expanded(child: BreakButton(onBreak: onBreak)),
                const SizedBox(width: Space.x3),
                // Equal halves: "Start break" must read in full.
                const Expanded(child: _MarkButton(kind: MarkKind.checkOut)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
