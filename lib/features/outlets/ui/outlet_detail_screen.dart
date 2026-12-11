import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/router.dart';
import '../../../core/db/app_database.dart';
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
import '../../invoices/data/invoice_models.dart';
import '../../invoices/data/order_repository.dart';
import '../../invoices/ui/invoices_screen.dart' show invoiceStatusPill;
import '../data/outlet_queries.dart';

/// One outlet, from the offline copy: details, call and map shortcuts, a
/// New Invoice for it, and its latest invoices (from the server, plus any
/// still waiting on this phone).
class OutletDetailScreen extends ConsumerWidget {
  const OutletDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outlet = ref.watch(outletProvider(id));
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Outlet'),
            Expanded(
              child: switch (outlet) {
                AsyncData(value: final o?) => _Body(outlet: o),
                AsyncData() => const _Gone(),
                AsyncError(:final error) => Center(
                  child: Text(friendlyError(error), style: AppText.caption),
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
  const _Body({required this.outlet});
  final OutletRow outlet;

  Future<void> _open(BuildContext context, Uri uri) async {
    final ok = await launchUrl(
      uri,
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
    final o = outlet;
    final session = ref.watch(sessionProvider);
    final me = session is SignedIn ? session.me : null;
    final dist = me?.distributors.where((d) => d.id == o.distributorId);
    final distName = dist == null || dist.isEmpty ? null : dist.first.name;
    // New Invoice works for the user's own distributors (the screen's
    // distributor picker); a manager covering uses the list there.
    final canInvoice =
        (me?.can('invoices.create') ?? false) && distName != null;
    final located = o.lat != null && o.lng != null;
    final hasPhone = o.phone != null && o.phone!.isNotEmpty;

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => ref.refresh(outletInvoicesProvider(o.id).future),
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        o.name,
                        style: AppText.headline.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (o.pendingSync) ...[
                      const SizedBox(width: Space.x2),
                      const StatusPill(
                        label: 'Not synced',
                        tone: StatusTone.warning,
                        icon: AppIcons.syncPending,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: Space.x4),
                for (final (k, v) in [
                  if (distName != null) ('Distributor', distName),
                  if (o.areaName != null) ('Area', o.areaName!),
                  if (o.ownerName != null) ('Owner', o.ownerName!),
                  if (hasPhone) ('Phone', o.phone!),
                  if (o.address != null) ('Address', o.address!),
                  (
                    'Location',
                    located
                        ? '${o.lat!.toStringAsFixed(5)}, ${o.lng!.toStringAsFixed(5)}'
                        : 'Not recorded',
                  ),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 104,
                          child: Text(
                            k,
                            style: AppText.caption.copyWith(
                              color: AppColors.textTertiary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            v,
                            style: AppText.body.copyWith(
                              fontFeatures: AppText.tabular,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (hasPhone || located) ...[
                  const SizedBox(height: Space.x4),
                  AdaptiveRow(
                    children: [
                      if (hasPhone)
                        _SmallAction(
                          icon: AppIcons.call,
                          label: 'Call',
                          onTap: () =>
                              _open(context, Uri(scheme: 'tel', path: o.phone)),
                        ),
                      if (located)
                        _SmallAction(
                          icon: AppIcons.field,
                          label: 'Open Map',
                          onTap: () => _open(
                            context,
                            Uri.https('www.google.com', '/maps/search/', {
                              'api': '1',
                              'query': '${o.lat},${o.lng}',
                            }),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (canInvoice) ...[
            const SizedBox(height: Space.x4),
            FilledButton.icon(
              onPressed: () => context.push(Routes.newInvoice, extra: o),
              style: FilledButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: const Size.fromHeight(Sizes.buttonLg),
              ),
              icon: const Icon(AppIcons.plus, size: Sizes.icon),
              label: const Text('New Invoice'),
            ),
          ],
          if (me?.can('invoices.view') ?? false) ...[
            const SectionHeader(title: 'Latest invoices'),
            _Invoices(outlet: o, userId: me!.id),
          ],
        ],
      ),
    );
  }
}

class _Invoices extends ConsumerWidget {
  const _Invoices({required this.outlet, required this.userId});
  final OutletRow outlet;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Unsent ones from this phone first, then the server's.
    final local = [
      for (final l in ref.watch(localInvoicesProvider).value ?? const [])
        if (l.outletId == outlet.id &&
            l.userId == userId &&
            l.syncStatus != 'synced')
          InvoiceRowView.fromLocal(l),
    ];
    if (outlet.pendingSync) {
      // The server doesn't know this outlet yet.
      return _list(context, local, null);
    }
    final remote = ref.watch(outletInvoicesProvider(outlet.id));
    return switch (remote) {
      AsyncData(:final value) => _list(context, [
        ...local,
        for (final i in value)
          if (!local.any((l) => l.id == i.id)) InvoiceRowView.fromInvoice(i),
      ], null),
      AsyncError(:final error) => _list(
        context,
        local,
        error is ApiException && error.isRetryable
            ? "You're offline. Past invoices show when you're back online."
            : friendlyError(error),
      ),
      _ => const Padding(
        padding: EdgeInsets.all(Space.x6),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      ),
    };
  }

  Widget _list(BuildContext context, List<InvoiceRowView> rows, String? note) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x3),
            child: Text(note, style: AppText.caption),
          ),
        if (rows.isEmpty && note == null)
          Text('No invoices for this outlet yet.', style: AppText.caption),
        for (final r in rows) ...[
          SoftCard(
            onTap: () => context.push(Routes.invoice(r.id)),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.x4,
              vertical: Space.x3,
            ),
            child: Flex(
              direction: isLargeText(context) ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: isLargeText(context)
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                _GrowWide(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.invoiceNo ?? 'Not synced yet',
                        style: AppText.bodyStrong.copyWith(
                          fontFeatures: AppText.tabular,
                        ),
                      ),
                      Text(
                        r.when == null
                            ? fmt.date(r.date)
                            : fmt.dateTime(r.when),
                        style: AppText.caption.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.x3, height: Space.x2),
                Wrap(
                  direction: isLargeText(context)
                      ? Axis.horizontal
                      : Axis.vertical,
                  crossAxisAlignment: isLargeText(context)
                      ? WrapCrossAlignment.center
                      : WrapCrossAlignment.end,
                  spacing: isLargeText(context) ? Space.x3 : Space.x1,
                  runSpacing: Space.x2,
                  children: [
                    Text(
                      fmt.money(r.amount),
                      style: AppText.bodyStrong.copyWith(
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                    invoiceStatusPill(r.state),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.x3),
        ],
      ],
    );
  }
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
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(0, Sizes.touchTarget),
        side: const BorderSide(color: AppColors.borderStrong),
        foregroundColor: AppColors.fg,
      ),
      icon: Icon(icon, size: Sizes.iconSm),
      label: Text(label),
    );
  }
}

class _Gone extends StatelessWidget {
  const _Gone();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(Space.x8),
      child: Column(
        children: [
          const SizedBox(height: Space.x8),
          const IconCircle(
            icon: AppIcons.outlets,
            size: 64,
            color: AppColors.mutedFg,
            background: AppColors.muted,
          ),
          const SizedBox(height: Space.x4),
          Text('Outlet not found', style: AppText.headline),
          const SizedBox(height: Space.x1),
          Text(
            'It may have been merged with another outlet or removed.',
            style: AppText.caption,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// Takes the free width in a row; its natural size when stacked.
class _GrowWide extends StatelessWidget {
  const _GrowWide({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      isLargeText(context) ? child : Expanded(child: child);
}
