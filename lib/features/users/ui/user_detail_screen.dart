import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/router.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../../settings/ui/tracking_settings_screen.dart';
import '../data/user_detail.dart';
import 'edit_user_screen.dart';
import 'user_photo.dart';

/// The web's wording and colours (design-guide.md, section 12).
(String, StatusTone) userStatus(String status) => switch (status) {
  'active' => ('Active', StatusTone.success),
  'pending' => ('Pending approval', StatusTone.warning),
  'rejected' => ('Rejected', StatusTone.danger),
  'inactive' => ('Inactive', StatusTone.neutral),
  _ => (status, StatusTone.neutral),
};

/// One person (`GET /users/:id`, `users.view`): photo, who they are, their
/// role and manager, account dates, and shortcuts to call them, open
/// their attendance or edit them (`users.update`, a lower role). Opened
/// from Users, notifications and Approvals.
class UserDetailScreen extends ConsumerWidget {
  const UserDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userDetailProvider(id));
    final session = ref.watch(sessionProvider);
    final u = user.value;
    // In the header: the row of actions keeps room for Call and Attendance.
    final canEdit =
        u != null && session is SignedIn && canEditUser(session.me, u);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(
              title: 'User',
              trailing: canEdit
                  ? CircleIconButton(
                      icon: AppIcons.edit,
                      tooltip: 'Edit',
                      onPressed: () async {
                        await Navigator.of(context).push<UserDetail>(
                          MaterialPageRoute(
                            builder: (_) => EditUserScreen(id: u.id),
                          ),
                        );
                        ref.invalidate(userDetailProvider(u.id));
                      },
                    )
                  : null,
            ),
            Expanded(
              child: switch (user) {
                AsyncData(:final value) => _Body(user: value),
                AsyncError(:final error) => _Failed(
                  message: friendlyError(error),
                  onRetry: () => ref.invalidate(userDetailProvider(id)),
                ),
                _ => const Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.user});
  final UserDetail user;

  Future<void> _call(BuildContext context) async {
    final ok = await launchUrl(
      Uri(scheme: 'tel', path: user.phone),
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text("Couldn't open an app for this.")),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = user;
    final session = ref.watch(sessionProvider);
    final me = session is SignedIn ? session.me : null;
    final (label, tone) = userStatus(u.status);
    final canAttendance =
        (me?.can('attendance.view') ?? false) &&
        me?.id != u.id &&
        u.status != 'pending' &&
        u.status != 'rejected';
    // Not yourself.
    final canCall = u.phone.isNotEmpty && me?.id != u.id;
    String when(DateTime? t) => t == null ? '—' : fmt.dateTime(t);

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () {
        ref.invalidate(directReportsProvider(u.id));
        return ref.refresh(userDetailProvider(u.id).future);
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          Space.x4,
          Space.x2,
          Space.x4,
          MediaQuery.paddingOf(context).bottom + Space.x8,
        ),
        children: [
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(name: u.name, avatarUrl: u.avatarUrl),
                    const SizedBox(width: Space.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: Space.x2,
                            runSpacing: Space.x2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                u.name,
                                style: AppText.headline.copyWith(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              StatusPill(label: label, tone: tone),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(u.roleName, style: AppText.caption),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.x4),
                for (final (k, v) in [
                  ('Phone', u.phone),
                  if (u.email != null) ('Email', u.email!),
                  if (u.employeeCode != null)
                    ('Employee code', u.employeeCode!),
                  ('Reports to', u.reportsTo ?? '—'),
                  if (u.tracked) ('Field tracking', 'On'),
                  ('Two-factor login', u.twoFactorEnabled ? 'On' : 'Off'),
                ])
                  _Fact(label: k, value: v),
                if (canCall || canAttendance) ...[
                  const SizedBox(height: Space.x4),
                  AdaptiveRow(
                    children: [
                      if (canCall)
                        _SmallAction(
                          icon: AppIcons.call,
                          label: 'Call',
                          onTap: () => _call(context),
                        ),
                      if (canAttendance)
                        _SmallAction(
                          icon: AppIcons.attendance,
                          label: 'Attendance',
                          onTap: () => context.push(
                            Routes.teamAttendance(
                              u.id,
                              fmt.apiMonth(DateTime.now()),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          _Team(user: u),
          if (u.tracked && (me?.can('tracking.settings') ?? false)) ...[
            const SectionHeader(title: 'Field tracking'),
            SoftCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(
                  AppIcons.settings,
                  color: AppColors.primary,
                ),
                title: Text('Tracking settings', style: AppText.body),
                subtitle: Text(
                  'Work hours and alarm, just for them',
                  style: AppText.caption,
                ),
                trailing: const Icon(
                  AppIcons.chevronRight,
                  size: Sizes.iconSm,
                  color: AppColors.textTertiary,
                ),
                onTap: () => Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) =>
                        TrackingSettingsScreen(userId: u.id, userName: u.name),
                  ),
                ),
              ),
            ),
          ],
          const SectionHeader(title: 'Account'),
          SoftCard(
            child: Column(
              children: [
                for (final (k, v) in [
                  ('Created', when(u.createdAt)),
                  if (u.createdBy != null) ('Created by', u.createdBy!),
                  if (u.approvedAt != null) ('Approved', when(u.approvedAt)),
                  (
                    'Last sign-in',
                    u.lastLoginAt == null ? 'Never' : when(u.lastLoginAt),
                  ),
                ])
                  _Fact(label: k, value: v),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Their direct reports, each opening their own details: a manager walks
/// down their tree this way (users-roles.md "My team"). Hidden for people
/// nobody reports to.
class _Team extends ConsumerWidget {
  const _Team({required this.user});
  final UserDetail user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final team = ref.watch(directReportsProvider(user.id));
    return switch (team) {
      AsyncData(:final value) when value.isEmpty => const SizedBox.shrink(),
      AsyncData(:final value) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Team',
            action: value.length == 1 ? '1 person' : '${value.length} people',
          ),
          SoftCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, p) in value.indexed) ...[
                  if (i > 0) const Divider(height: 1, indent: Space.x4),
                  ListTile(
                    onTap: () => context.push(Routes.user(p.id)),
                    title: Text(p.name, style: AppText.body),
                    subtitle: Text(p.roleName, style: AppText.caption),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (p.status != 'active')
                          StatusPill(
                            label: userStatus(p.status).$1,
                            tone: userStatus(p.status).$2,
                          ),
                        const Icon(
                          AppIcons.chevronRight,
                          size: Sizes.iconSm,
                          color: AppColors.textTertiary,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      // Optional extra: a failure here doesn't hide the person.
      _ => const SizedBox.shrink(),
    };
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: FactRow(
      label: label,
      value: value,
      labelWidth: 120,
      labelStyle: AppText.caption.copyWith(color: AppColors.textTertiary),
      valueStyle: AppText.body.copyWith(fontFeatures: AppText.tabular),
    ),
  );
}

class _SmallAction extends StatelessWidget {
  const _SmallAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      shape: const StadiumBorder(),
      minimumSize: const Size(0, Sizes.touchTarget),
      side: const BorderSide(color: AppColors.borderStrong),
      foregroundColor: AppColors.fg,
    ),
    icon: Icon(icon, size: Sizes.iconSm),
    // Shrinks rather than breaking a word in a half-width button.
    label: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(label, maxLines: 1, softWrap: false),
    ),
  );
}

class _Failed extends StatelessWidget {
  const _Failed({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Space.x8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: AppText.caption, textAlign: TextAlign.center),
          const SizedBox(height: Space.x4),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size(0, Sizes.touchTarget),
            ),
            child: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}
