import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/retry_message.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/settings.dart';

/// The company settings this user may read, one card per group
/// (settings-audit.md), read-only.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final groups = session is SignedIn
        ? visibleGroups(session.me)
        : const <SettingsGroup>[];

    Future<void> refresh() async {
      await Future.wait([
        for (final g in groups)
          ref
              .refresh(settingsGroupProvider(g.key).future)
              .then((_) {}, onError: (_) {}),
      ]);
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Settings'),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: refresh,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    0,
                    Space.x4,
                    MediaQuery.paddingOf(context).bottom + Space.x8,
                  ),
                  children: [
                    if (groups.isEmpty)
                      const RetryMessage(
                        message: 'There are no settings you can see.',
                      ),
                    for (final g in groups) _GroupCard(g: g),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupCard extends ConsumerWidget {
  const _GroupCard({required this.g});
  final SettingsGroup g;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(settingsGroupProvider(g.key));
    final v = rows.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: g.title),
        SoftCard(
          child: switch (v) {
            final v? => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (label, value) in v.data)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: FactRow(
                      label: label,
                      value: value,
                      labelWidth: 150,
                      labelStyle: AppText.caption.copyWith(
                        color: AppColors.textTertiary,
                      ),
                      valueStyle: AppText.body.copyWith(
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                  ),
                if (v.savedAt != null) ...[
                  const SizedBox(height: Space.x2),
                  Text(
                    'Offline · saved ${fmt.relative(v.savedAt)}',
                    style: AppText.caption,
                  ),
                ],
              ],
            ),
            null when rows.hasError => RetryMessage(
              message: friendlyError(rows.error!),
              onRetry: () => ref.invalidate(settingsGroupProvider(g.key)),
            ),
            null => const Padding(
              padding: EdgeInsets.all(Space.x4),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            ),
          },
        ),
      ],
    );
  }
}
