import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/clock_warning.dart';
import '../../core/widgets/soft.dart';
import '../attendance/ui/attendance_actions.dart';
import '../attendance/ui/attendance_banner.dart';
import '../attendance/ui/work_hours_line.dart';
import '../auth/session_controller.dart';
import 'home_header.dart';

/// Home for someone with no dashboard (in-house staff of a group company):
/// today's attendance, their hours, and what they use most.
class InHouseHomeScreen extends ConsumerWidget {
  const InHouseHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final pad = MediaQuery.paddingOf(context);
    final links = [
      if (me.canAny(['attendance.self', 'attendance.view']))
        ('Attendance', AppIcons.attendance, Routes.attendance),
      if (me.can('leave.apply')) ('Leave', AppIcons.leave, Routes.leave),
      if (me.can('payroll.own_payslip'))
        ('Payslips', AppIcons.payslips, Routes.payslips),
      ('Announcements', AppIcons.announcements, Routes.announcements),
    ];

    return WarmBackground(
      child: Stack(
        children: [
          RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async {
              refreshAttendance(ref);
              try {
                await ref.read(sessionProvider.notifier).reloadMe();
              } catch (_) {
                // Offline: the saved profile stays.
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                Space.x5,
                pad.top + Space.x4,
                Space.x5,
                pad.bottom + Space.x6,
              ),
              children: [
                HomeHeader(me: me),
                const ClockWarning(padding: EdgeInsets.only(top: Space.x4)),
                if (session.offline)
                  const Padding(
                    padding: EdgeInsets.only(top: Space.x4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: StatusPill(
                        label: 'Offline',
                        tone: StatusTone.neutral,
                        icon: AppIcons.offline,
                      ),
                    ),
                  ),
                const SizedBox(height: Space.x5),
                if (me.can('attendance.self')) ...[
                  const AttendanceBanner(),
                  const WorkHoursLine(),
                  const SizedBox(height: Space.x5),
                ],
                for (final (label, icon, route) in links) ...[
                  SoftCard(
                    onTap: () => context.push(route),
                    semanticLabel: label,
                    padding: const EdgeInsets.all(Space.x4),
                    child: Row(
                      children: [
                        IconCircle(icon: icon, size: 40),
                        const SizedBox(width: Space.x3),
                        Expanded(child: Text(label, style: AppText.cardTitle)),
                        const Icon(
                          AppIcons.chevronRight,
                          size: Sizes.icon,
                          color: AppColors.mutedFg,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.x3),
                ],
              ],
            ),
          ),
          // Keeps scrolled content from running under the status bar icons.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: pad.top,
            child: const ColoredBox(color: AppColors.canvasTop),
          ),
        ],
      ),
    );
  }
}
