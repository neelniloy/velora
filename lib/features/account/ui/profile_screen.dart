import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide Ref;

import '../../../core/format/format.dart' as fmt;
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/models/me.dart';
import '../../auth/session_controller.dart';
import '../../users/ui/user_photo.dart';
import 'my_details_card.dart';

/// More → Profile: who the server says this user is (`GET /auth/me`).
/// Everyone sets their own photo; the Super Admin (`security.manage`) also
/// edits their own name, phone, email and employee code (`PATCH
/// /users/me`); for everyone else their manager does. Shows when this
/// sign-in ends (`sessionExpiresAt`, auth.md asks for it here).
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Profile'),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () async {
                  try {
                    await ref.read(sessionProvider.notifier).reloadMe();
                  } catch (_) {
                    // The saved profile stays on screen.
                  }
                },
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    MediaQuery.paddingOf(context).bottom + Space.x8,
                  ),
                  children: [
                    if (session.offline)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.x2),
                        child: Text(
                          'Offline · saved profile',
                          style: AppText.caption,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    _Identity(me, offline: session.offline),
                    const SizedBox(height: Space.x3),
                    if (me.can('security.manage') && !session.offline)
                      MyDetailsCard(key: ValueKey(me.raw), me: me)
                    else
                      _Facts(
                        title: 'Contact',
                        rows: [
                          ('Mobile', me.phone),
                          ('Email', me.email ?? fmt.dash),
                          if (me.employeeCode != null)
                            ('Employee code', me.employeeCode!),
                          ('Reports to', me.reportsTo?.name ?? fmt.dash),
                        ],
                      ),
                    if (me.distributors.isNotEmpty) ...[
                      const SizedBox(height: Space.x3),
                      _Facts(
                        title: me.distributors.length == 1
                            ? 'Distributor'
                            : 'Distributors',
                        rows: [
                          for (final d in me.distributors)
                            (d.code, '${d.name}\n${d.zone.name}'),
                        ],
                      ),
                    ],
                    if (me.zones.isNotEmpty || me.areas.isNotEmpty) ...[
                      const SizedBox(height: Space.x3),
                      _Facts(
                        title: 'Area',
                        rows: [
                          if (me.zones.isNotEmpty)
                            (
                              me.zones.length == 1 ? 'Zone' : 'Zones',
                              _names(me.zones),
                            ),
                          if (me.areas.isNotEmpty)
                            (
                              me.areas.length == 1 ? 'Area' : 'Areas',
                              _names(me.areas),
                            ),
                        ],
                      ),
                    ],
                    if (me.tracking.enabled) ...[
                      const SizedBox(height: Space.x3),
                      _Facts(
                        title: 'Work hours',
                        rows: [
                          ('Days', workDaysLabel(me.tracking.workDays)),
                          (
                            'Hours',
                            '${fmt.clock(me.tracking.workStart)} – '
                                '${fmt.clock(me.tracking.workEnd)}',
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: Space.x3),
                    _Facts(
                      title: 'This sign-in',
                      rows: [
                        ('Ends', fmt.dateTime(me.sessionExpiresAt)),
                        ('Two-factor', me.twoFactor.enabled ? 'On' : 'Off'),
                      ],
                    ),
                    if (!me.can('security.manage')) ...[
                      const SizedBox(height: Space.x4),
                      Text(
                        'To change your details, ask your manager.',
                        style: AppText.caption,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Long scopes (an Admin gets every zone) are cut to a count.
  static String _names(List<Ref> refs) {
    const show = 6;
    final names = refs.map((r) => r.name).toList();
    if (names.length <= show) return names.join(', ');
    return '${names.take(show).join(', ')} and ${names.length - show} more';
  }
}

/// ISO weekdays as short names in the given order: `Sat, Sun, Mon, …`.
String workDaysLabel(List<int> days) => fmt.weekdays(days);

class _Identity extends ConsumerWidget {
  const _Identity(this.me, {required this.offline});
  final Me me;
  final bool offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SoftCard(
      padding: const EdgeInsets.all(Space.x5),
      child: Column(
        children: [
          if (offline)
            UserAvatar(name: me.name, avatarUrl: me.avatarUrl, size: 96)
          else
            EditablePhoto(
              name: me.name,
              avatarUrl: me.avatarUrl,
              userId: null,
              onSaved: (_) => ref
                  .read(sessionProvider.notifier)
                  .reloadMe()
                  .catchError((_) {}),
            ),
          const SizedBox(height: Space.x2),
          Text(me.name, style: AppText.headline, textAlign: TextAlign.center),
          const SizedBox(height: Space.x1),
          Text(me.role.name, style: AppText.caption),
        ],
      ),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.title, required this.rows});
  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.all(Space.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AppText.cardTitle),
          for (final (k, v) in rows) ...[
            const SizedBox(height: Space.x3),
            FactRow(label: k, value: v),
          ],
        ],
      ),
    );
  }
}
