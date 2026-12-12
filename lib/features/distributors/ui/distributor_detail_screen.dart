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
import '../data/distributors.dart';

/// One distributor (`GET /distributors/:id`), read-only: contact, place,
/// the SOs serving it now and this month's totals.
class DistributorDetailScreen extends ConsumerWidget {
  const DistributorDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(distributorProvider(id));
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Distributor'),
            Expanded(
              child: switch (d) {
                AsyncData(:final value) => _Body(d: value.data),
                AsyncError(:final error) => _Failed(
                  message: friendlyError(error),
                  onRetry: () => ref.invalidate(distributorProvider(id)),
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

Future<void> _call(BuildContext context, String phone) async {
  final ok = await launchUrl(
    Uri(scheme: 'tel', path: phone),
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

class _Body extends ConsumerWidget {
  const _Body({required this.d});
  final Distributor d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final canSeeUsers = session is SignedIn && session.me.can('users.view');
    final summary = ref.watch(distributorSummaryProvider(d.id));
    final s = summary.value?.data;

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () async {
        ref.invalidate(distributorSummaryProvider(d.id));
        await ref
            .refresh(distributorProvider(d.id).future)
            .then((_) {}, onError: (_) {});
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
                Wrap(
                  spacing: Space.x2,
                  runSpacing: Space.x2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      d.name,
                      style: AppText.headline.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!d.isActive)
                      const StatusPill(
                        label: 'Inactive',
                        tone: StatusTone.neutral,
                      ),
                  ],
                ),
                if (d.place.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(d.place, style: AppText.caption),
                ],
                const SizedBox(height: Space.x4),
                for (final (k, v) in [
                  if (d.code != null) ('Code', d.code!),
                  ('Owner', d.ownerName ?? '—'),
                  ('Phone', d.phone ?? '—'),
                  if (d.address != null) ('Address', d.address!),
                ])
                  _Fact(label: k, value: v),
                if (d.phone != null && d.phone!.isNotEmpty) ...[
                  const SizedBox(height: Space.x4),
                  OutlinedButton.icon(
                    onPressed: () => _call(context, d.phone!),
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size(0, Sizes.touchTarget),
                      side: const BorderSide(color: AppColors.borderStrong),
                      foregroundColor: AppColors.fg,
                    ),
                    icon: const Icon(AppIcons.call, size: Sizes.iconSm),
                    label: const Text('Call'),
                  ),
                ],
              ],
            ),
          ),
          SectionHeader(title: fmt.month(fmt.apiMonth(DateTime.now()))),
          switch (summary) {
            AsyncError(:final error) when s == null => SoftCard(
              child: Text(friendlyError(error), style: AppText.caption),
            ),
            _ when s == null => const Padding(
              padding: EdgeInsets.all(Space.x6),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            ),
            _ => Column(
              children: [
                StatTileRow(
                  tiles: [
                    StatTile(
                      label: 'Primary sales',
                      value: fmt.money(s.primarySales),
                    ),
                    StatTile(
                      label: 'Secondary sales',
                      value: fmt.money(s.secondarySales),
                    ),
                  ],
                ),
                const SizedBox(height: Space.x2),
                StatTileRow(
                  tiles: [
                    StatTile(
                      label: 'Collection',
                      value: fmt.money(s.collection),
                    ),
                    StatTile(
                      label: 'Outstanding',
                      value: fmt.money(s.outstanding),
                      highlight: true,
                    ),
                  ],
                ),
              ],
            ),
          },
          const SectionHeader(title: 'Sales officers'),
          if (d.salesOfficers.isEmpty)
            SoftCard(
              child: Text(
                'No SO serves this distributor now.',
                style: AppText.caption,
              ),
            )
          else
            for (final so in d.salesOfficers) ...[
              SoftCard(
                onTap: canSeeUsers
                    ? () => context.push(Routes.user(so.id))
                    : null,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(so.name, style: AppText.bodyStrong),
                          Text(
                            [
                              if (so.phone != null) so.phone!,
                              if (so.startsOn != null)
                                'since ${fmt.date(so.startsOn)}',
                            ].join(' · '),
                            style: AppText.caption.copyWith(
                              fontFeatures: AppText.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (so.phone != null && so.phone!.isNotEmpty)
                      IconButton(
                        tooltip: 'Call ${so.name}',
                        onPressed: () => _call(context, so.phone!),
                        icon: const Icon(
                          AppIcons.call,
                          size: Sizes.iconSm,
                          color: AppColors.primary,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: Space.x2),
            ],
        ],
      ),
    );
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
      labelWidth: 100,
      labelStyle: AppText.caption.copyWith(color: AppColors.textTertiary),
      valueStyle: AppText.body.copyWith(fontFeatures: AppText.tabular),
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
