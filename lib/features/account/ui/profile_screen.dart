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

/// More → Profile: who the server says this user is (`GET /auth/me`), read
/// only. Changes are made by an admin on the web. Shows when this sign-in
/// ends (`sessionExpiresAt`, auth.md asks for it here).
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
                    _Identity(me),
                    const SizedBox(height: Space.x3),
                    _Facts(
                      title: 'Contact',
                      rows: [
                        ('Mobile', me.phone),
                        ('Email', me.email ?? fmt.dash),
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
                            '${me.tracking.workStart}–${me.tracking.workEnd}',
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
                    const SizedBox(height: Space.x4),
                    Text(
                      'To change these details, ask your admin.',
                      style: AppText.caption,
                      textAlign: TextAlign.center,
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

  /// Long scopes (an Admin gets every zone) are cut to a count.
  static String _names(List<Ref> refs) {
    const show = 6;
    final names = refs.map((r) => r.name).toList();
    if (names.length <= show) return names.join(', ');
    return '${names.take(show).join(', ')} and ${names.length - show} more';
  }
}

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// ISO weekdays as short names in the given order: `Sat, Sun, Mon, …`.
String workDaysLabel(List<int> days) => days.isEmpty
    ? fmt.dash
    : days
          .where((d) => d >= 1 && d <= 7)
          .map((d) => _dayNames[d - 1])
          .join(', ');

class _Identity extends StatelessWidget {
  const _Identity(this.me);
  final Me me;

  String get _initials {
    final parts = me.name.trim().split(RegExp(r'\s+'));
    final first = parts.first.isEmpty ? '' : parts.first[0];
    final last = parts.length > 1 ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.all(Space.x5),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2,
                child: Text(
                  _initials,
                  style: AppText.cardTitle.copyWith(color: Colors.white),
                ),
              ),
            ),
          ),
          const SizedBox(width: Space.x4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(me.name, style: AppText.headline),
                const SizedBox(height: Space.x1),
                Text(me.role.name, style: AppText.caption),
              ],
            ),
          ),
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
