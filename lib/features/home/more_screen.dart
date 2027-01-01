import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/company_brand.dart';
import '../auth/models/me.dart';
import '../../core/providers.dart';
import '../auth/session_controller.dart';
import '../tracking/tracking_controller.dart';
import '../users/data/approvals.dart';
import 'home_shell.dart';

/// The More tab: a grouped list of everything not on a tab (design guide
/// §7). Each item appears only with its permission.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;

    final work = <_Item>[
      // Managers' tabs are full (Reports, Field, Invoices): attendance,
      // theirs and the team's, lives here for them.
      if (!tabIdsFor(me).contains('attendance'))
        _Item(
          'Attendance',
          AppIcons.attendance,
          any: ['attendance.self', 'attendance.view'],
          onTap: () => context.push(Routes.attendance),
        ),
      _Item(
        'Targets',
        AppIcons.targets,
        any: ['targets.view', 'targets.manage'],
        onTap: () => context.push(Routes.targets),
      ),
      _Item(
        'Primary Sales',
        AppIcons.primarySales,
        any: ['primary_sales.view'],
        onTap: () => context.push(Routes.primarySales),
      ),
      _Item(
        'Collections',
        AppIcons.collections,
        any: ['collections.view'],
        onTap: () => context.push(Routes.collections),
      ),
      _Item(
        'Leave',
        AppIcons.leave,
        any: ['leave.apply'],
        onTap: () => context.push(Routes.leave),
      ),
      _Item(
        'Payslips',
        AppIcons.payslips,
        any: ['payroll.own_payslip'],
        onTap: () => context.push(Routes.payslips),
      ),
      _Item(
        'Announcements',
        AppIcons.announcements,
        onTap: () => context.push(Routes.announcements),
      ),
      if (me.tracking.enabled)
        _Item(
          'Field tracking',
          AppIcons.field,
          onTap: () => context.push(Routes.tracking),
        ),
      _Item(
        'Distributors',
        AppIcons.distributors,
        any: ['distributors.manage', 'reports.view'],
        onTap: () => context.push(Routes.distributors),
      ),
      _Item(
        'Products',
        AppIcons.products,
        any: ['products.view'],
        onTap: () => context.push(Routes.products),
      ),
    ].where((i) => i.allowed(me)).toList();

    final admin = <_Item>[
      if (me.can('users.approve') && me.can('users.view'))
        _Item(
          'Approvals',
          AppIcons.check,
          badge: ref.watch(pendingCountProvider).value,
          onTap: () => context.push(Routes.approvals),
        ),
      _Item(
        'Users',
        AppIcons.users,
        any: ['users.view'],
        onTap: () => context.push(Routes.users),
      ),
      _Item(
        'Roles',
        AppIcons.roles,
        any: ['roles.manage'],
        onTap: () => context.push(Routes.roles),
      ),
      _Item(
        'Zones & Areas',
        AppIcons.zones,
        any: ['zones.manage'],
        onTap: () => context.push(Routes.zones),
      ),
      _Item(
        'Settings',
        AppIcons.settings,
        any: ['tracking.settings', 'pricing.manage', 'settings.manage'],
        onTap: () => context.push(Routes.settings),
      ),
    ].where((i) => i.allowed(me)).toList();

    return Scaffold(
      backgroundColor: AppColors.canvasTop,
      appBar: AppBar(
        title: Text('More', style: AppText.title),
        backgroundColor: AppColors.canvasTop,
      ),
      body: ListView(
        padding: EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + Space.x8,
        ),
        children: [
          if (me.company case final c?)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x4,
                Space.x2,
                Space.x4,
                0,
              ),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(Space.x4),
                  child: Row(
                    children: [
                      Flexible(
                        child: CompanyBrand(name: c.name, logoUrl: c.logoUrl),
                      ),
                      if (CompanyBrand.has(c.logoUrl)) ...[
                        const SizedBox(width: Space.x4),
                        const SizedBox(
                          height: Space.x6,
                          child: VerticalDivider(width: 1),
                        ),
                        const SizedBox(width: Space.x4),
                        Expanded(
                          child: ExcludeSemantics(
                            child: Text(
                              c.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.bodyStrong,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          _Group(items: work),
          if (admin.isNotEmpty) _Group(title: 'Admin', items: admin),
          _Group(
            title: 'Account',
            items: [
              _Item(
                'Profile',
                AppIcons.user,
                onTap: () => context.push(Routes.profile),
              ),
              _Item(
                'Change Password',
                AppIcons.key,
                onTap: () => context.push(Routes.changePassword),
              ),
              _Item(
                'Two-factor',
                AppIcons.shield,
                onTap: () => context.push(Routes.twoFactorSettings),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.x4, Space.x5, Space.x4, 0),
            child: Card(
              child: ListTile(
                minTileHeight: 52,
                leading: const Icon(AppIcons.logOut, color: AppColors.danger),
                title: Text(
                  'Log Out',
                  style: AppText.body.copyWith(color: AppColors.danger),
                ),
                onTap: () => _confirmLogout(context, ref),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    // Unsent work is lost on logout (offline-sync.md "Edge cases"): say so
    // plainly and offer to sync first.
    final db = ref.read(databaseProvider);
    final unsent = (await db.select(db.outbox).get()).length;
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(unsent == 0 ? 'Log out?' : 'Unsent work will be lost'),
        content: Text(
          unsent == 0
              ? 'You\'ll need your password to sign in again.'
              : unsent == 1
              ? '1 record on this phone hasn\'t reached the server. If you log out now, it will be deleted.'
              : '$unsent records on this phone haven\'t reached the server. If you log out now, they will be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: Text(unsent == 0 ? 'Log Out' : 'Delete and log out'),
          ),
        ],
      ),
    );
    if (ok == true) {
      // Tracking belongs to this session: it stops with it.
      await ref.read(trackingProvider.notifier).stop();
      await ref.read(sessionProvider.notifier).logout();
    }
  }
}

class _Item {
  _Item(this.label, this.icon, {this.any, this.onTap, this.badge});
  final String label;
  final IconData icon;
  final List<String>? any;
  final VoidCallback? onTap;

  /// A red count (hidden at 0 or while unknown).
  final int? badge;

  bool allowed(Me me) => any == null || me.canAny(any!);
}

class _Group extends StatelessWidget {
  const _Group({required this.items, this.title});
  final String? title;
  final List<_Item> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.x4, Space.x4, Space.x4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(left: Space.x1, bottom: Space.x2),
              child: Text(title!.toUpperCase(), style: AppText.overline),
            ),
          Card(
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const Divider(indent: 56),
                  ListTile(
                    minTileHeight: 52,
                    leading: Icon(items[i].icon, color: AppColors.text),
                    title: Text(items[i].label, style: AppText.body),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if ((items[i].badge ?? 0) > 0)
                          Container(
                            constraints: const BoxConstraints(minWidth: 24),
                            height: 24,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.x2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.alert,
                              borderRadius: BorderRadius.circular(Radii.pill),
                            ),
                            child: Text(
                              '${items[i].badge}',
                              semanticsLabel: '${items[i].badge} waiting',
                              style: AppText.caption.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        const SizedBox(width: Space.x1),
                        const Icon(
                          AppIcons.chevronRight,
                          color: AppColors.mutedFg,
                        ),
                      ],
                    ),
                    onTap:
                        items[i].onTap ??
                        () => ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('${items[i].label} is coming next'),
                          ),
                        ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
