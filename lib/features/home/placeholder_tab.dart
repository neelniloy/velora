import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/format.dart' as fmt;
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text.dart';
import '../auth/session_controller.dart';

/// Stand-in for a tab that isn't built yet. Home shows who is signed in, so
/// the sign-in flow and permissions can be checked against the live API.
class PlaceholderTab extends ConsumerWidget {
  const PlaceholderTab({super.key, required this.title, this.isHome = false});

  final String title;
  final bool isHome;

  String _greeting() {
    final h = fmt.dhakaNow().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final me = session is SignedIn ? session.me : null;
    final offline = session is SignedIn && session.offline;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isHome && me != null ? '${_greeting()}, ${me.firstName}' : title,
          style: AppText.title,
        ),
        actions: [
          if (isHome)
            IconButton(
              tooltip: 'Notifications',
              onPressed: () {},
              icon: const Icon(AppIcons.notifications),
            ),
        ],
      ),
      body: ListView(
        padding: Space.screen,
        children: [
          if (offline)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.x4),
              child: Row(
                children: [
                  const Icon(
                    AppIcons.offline,
                    size: Sizes.iconSm,
                    color: AppColors.mutedFg,
                  ),
                  const SizedBox(width: Space.x2),
                  Text(
                    'Offline · showing your saved profile',
                    style: AppText.caption,
                  ),
                ],
              ),
            ),
          if (isHome && me != null) ...[
            Text(fmt.date(DateTime.now()), style: AppText.caption),
            const SizedBox(height: Space.x4),
            _InfoCard(
              rows: [
                ('Role', me.role.name),
                ('Phone', me.phone),
                if (me.distributors.isNotEmpty)
                  (
                    'Distributor',
                    me.distributors
                        .map((d) => '${d.name} (${d.zone.name})')
                        .join(', '),
                  ),
                if (me.zones.isNotEmpty)
                  ('Zones', me.zones.map((z) => z.name).join(', ')),
                ('Tracking', me.tracking.enabled ? 'On (field staff)' : 'Off'),
                ('Permissions', '${me.permissions.length}'),
              ],
            ),
          ],
          const SizedBox(height: Space.x12),
          Center(
            child: Column(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                    color: AppColors.muted,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    AppIcons.settings,
                    color: AppColors.mutedFg,
                  ),
                ),
                const SizedBox(height: Space.x3),
                Text('$title is coming next', style: AppText.cardTitle),
                const SizedBox(height: Space.x1),
                Text('This screen is being built.', style: AppText.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.rows});
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.x4),
        child: Column(
          children: [
            for (final (k, v) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.x1),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 110,
                      child: Text(
                        k,
                        style: AppText.body.copyWith(
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ),
                    Expanded(child: Text(v, style: AppText.bodyStrong)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
