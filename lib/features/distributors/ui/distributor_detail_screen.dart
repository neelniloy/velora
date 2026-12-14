import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/router.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../../territory/ui/assign_so_screen.dart';
import '../data/distributors.dart';

/// One distributor (`GET /distributors/:id`): contact, place, the SOs
/// serving it now and this month's totals. With `assignments.manage`, an
/// SO can be assigned to it, or an assignment ended.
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
                // Keep the page (and its scroll) while it reloads after a
                // change.
                AsyncValue(value: final v?) => _Body(d: v.data),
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

Future<void> _assign(BuildContext context, WidgetRef ref, Distributor d) async {
  final repo = ref.read(distributorsRepositoryProvider);
  final done = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => AssignSoScreen(
        to: AssignTo.distributor,
        placeName: d.name,
        currentIds: {for (final s in d.salesOfficers) s.id},
        assign: (soId, startsOn) => repo.assignSo(d.id, soId, startsOn),
      ),
    ),
  );
  if (done != true || !context.mounted) return;
  ref.invalidate(distributorProvider(d.id));
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('SO assigned to ${d.name}')));
}

Future<void> _end(
  BuildContext context,
  WidgetRef ref,
  Distributor d,
  DistributorSo so,
) async {
  final ok =
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('End ${so.name}’s assignment?'),
          content: Text(
            '${so.name} stops serving ${d.name} today. From now on their '
            'sales for it no longer count, and it leaves their list.\n\n'
            'Their past work stays on record.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              child: const Text('End assignment'),
            ),
          ],
        ),
      ) ??
      false;
  if (!ok || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  try {
    await ref.read(distributorsRepositoryProvider).endAssignment(d.id, so.id);
    messenger.showSnackBar(
      SnackBar(content: Text('${so.name} no longer serves ${d.name}')),
    );
  } on ApiException catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          e.code == 'NOT_FOUND'
              ? '${so.name} no longer serves ${d.name}, or it left your area.'
              : 'Not ended. ${friendlyError(e)}',
        ),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Not ended. ${friendlyError(e)}')),
    );
  }
  ref.invalidate(distributorProvider(d.id));
}

class _Body extends ConsumerWidget {
  const _Body({required this.d});
  final Distributor d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final canSeeUsers = session is SignedIn && session.me.can('users.view');
    final canAssign =
        session is SignedIn && session.me.can('assignments.manage');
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
                    if (canAssign)
                      PopupMenuButton<void>(
                        tooltip: 'More for ${so.name}',
                        icon: const Icon(
                          AppIcons.more,
                          size: Sizes.iconSm,
                          color: AppColors.textSecondary,
                        ),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            onTap: () => _end(context, ref, d, so),
                            child: const Text('End assignment'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: Space.x2),
            ],
          if (canAssign && d.isActive) ...[
            const SizedBox(height: Space.x2),
            OutlinedButton.icon(
              onPressed: () => _assign(context, ref, d),
              style: OutlinedButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: const Size.fromHeight(Sizes.touchTarget),
                side: const BorderSide(color: AppColors.borderStrong),
                foregroundColor: AppColors.fg,
              ),
              icon: const Icon(AppIcons.plus, size: Sizes.iconSm),
              label: const Text('Assign SO'),
            ),
          ] else if (canAssign)
            Padding(
              padding: const EdgeInsets.only(top: Space.x2),
              child: Text(
                'Inactive: nobody can be assigned to it.',
                style: AppText.caption,
              ),
            ),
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
