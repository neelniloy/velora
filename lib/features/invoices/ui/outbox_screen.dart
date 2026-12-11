import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../data/order_repository.dart';

/// Work saved on this phone that hasn't reached the server
/// (offline-sync.md "Showing state to the SO"): failed items first with the
/// reason, then what is waiting, and a Sync now button.
class OutboxScreen extends ConsumerStatefulWidget {
  const OutboxScreen({super.key});

  @override
  ConsumerState<OutboxScreen> createState() => _OutboxScreenState();
}

class _OutboxScreenState extends ConsumerState<OutboxScreen> {
  bool _syncing = false;

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    await ref.read(syncEngineProvider).syncNow();
    if (mounted) setState(() => _syncing = false);
  }

  Future<void> _discard(OutboxEntry e, String what) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete this $what?'),
        content: const Text(
          "It hasn't reached the server, so it will be gone for good.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final done = await ref.read(syncEngineProvider).discard(e.id);
    if (!done && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('This $what is being sent right now.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = ref.watch(unsentProvider).value ?? const <OutboxEntry>[];
    final invoices = {
      for (final i
          in ref.watch(localInvoicesProvider).value ??
              const <LocalInvoiceRow>[])
        i.id: i,
    };
    final failed = rows.where((r) => r.status == 'failed').toList();
    final waiting = rows.where((r) => r.status != 'failed').toList();
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Sync status'),
            Expanded(
              child: rows.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(Space.x8),
                      child: Column(
                        children: [
                          const SizedBox(height: Space.x8),
                          const IconCircle(
                            icon: AppIcons.syncOk,
                            color: AppColors.success,
                            background: AppColors.successTint,
                            size: 64,
                          ),
                          const SizedBox(height: Space.x4),
                          Text('Everything is synced', style: AppText.headline),
                          const SizedBox(height: Space.x1),
                          Text(
                            'Invoices, outlets and check-ins you save on this phone appear here until they reach the server.',
                            style: AppText.caption,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    )
                  : ListView(
                      padding: EdgeInsets.fromLTRB(
                        Space.x4,
                        Space.x2,
                        Space.x4,
                        bottom + 100,
                      ),
                      children: [
                        if (failed.isNotEmpty) ...[
                          const SectionHeader(title: 'Needs attention'),
                          for (final e in failed) ...[
                            _EntryCard(
                              entry: e,
                              invoice: invoices[e.id],
                              onRetry: () =>
                                  ref.read(syncEngineProvider).retry(e.id),
                              onDelete: (what) => _discard(e, what),
                              onEdit: e.kind == 'invoice'
                                  ? () => context.push(Routes.editInvoice(e.id))
                                  : null,
                            ),
                            const SizedBox(height: Space.x3),
                          ],
                        ],
                        if (waiting.isNotEmpty) ...[
                          const SectionHeader(title: 'Waiting to send'),
                          for (final e in waiting) ...[
                            _EntryCard(
                              entry: e,
                              invoice: invoices[e.id],
                              // Not while it's on its way to the server.
                              onDelete: e.status == 'pending'
                                  ? (what) => _discard(e, what)
                                  : null,
                            ),
                            const SizedBox(height: Space.x3),
                          ],
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: waiting.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.x4),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _syncing ? null : _syncNow,
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size.fromHeight(56),
                  ),
                  icon: _syncing
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.onPrimary,
                          ),
                        )
                      : const Icon(AppIcons.refresh, size: Sizes.icon),
                  label: const Text('Sync now'),
                ),
              ),
            ),
    );
  }
}

/// Refusals that only an edited order can get past.
const _editOnly = {'PRODUCT_INACTIVE', 'VALIDATION_ERROR'};

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.invoice,
    this.onRetry,
    this.onDelete,
    this.onEdit,
  });

  final OutboxEntry entry;
  final LocalInvoiceRow? invoice;
  final VoidCallback? onRetry;
  final ValueChanged<String>? onDelete;

  /// Failed invoices: change the order, then it is sent again.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final isInvoice = e.kind == 'invoice';
    final isMark = e.kind == 'check_in' || e.kind == 'check_out';
    final body = jsonDecode(e.payload) as Map<String, dynamic>;
    final title = isInvoice
        ? (invoice?.outletName ?? 'Invoice')
        : isMark
        ? (e.kind == 'check_in' ? 'Check In' : 'Check Out')
        : (body['name'] as String? ?? 'Outlet');
    final what = isInvoice
        ? 'invoice'
        : isMark
        ? (e.kind == 'check_in' ? 'check-in' : 'check-out')
        : 'outlet';
    final failed = e.status == 'failed';
    // Sending it unchanged would fail the same way.
    final mustEdit = failed && _editOnly.contains(e.lastErrorCode);

    final details = isInvoice && invoice != null
        ? '${invoice!.itemCount} ${invoice!.itemCount == 1 ? 'product' : 'products'} · Estimated ${fmt.money(invoice!.total)}'
        : isMark
        ? 'Selfie and location saved'
        : 'New outlet';
    final when = fmt.dateTime(
      isInvoice && invoice != null
          ? invoice!.clientCreatedAt
          : isMark
          ? DateTime.parse(body['recordedAt'] as String)
          : e.createdAt,
    );

    final StatusPill pill;
    if (failed) {
      pill = const StatusPill(
        label: 'Failed',
        tone: StatusTone.danger,
        icon: AppIcons.syncFailed,
      );
    } else if (e.status == 'sending') {
      pill = const StatusPill(
        label: 'Sending',
        tone: StatusTone.info,
        icon: AppIcons.syncPending,
      );
    } else {
      pill = const StatusPill(
        label: 'Pending sync',
        tone: StatusTone.warning,
        icon: AppIcons.syncPending,
      );
    }

    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isLargeText(context)) ...[
                IconCircle(
                  icon: isInvoice
                      ? AppIcons.invoices
                      : isMark
                      ? AppIcons.attendance
                      : AppIcons.outlets,
                  size: 40,
                ),
                const SizedBox(width: Space.x3),
              ],
              Expanded(
                child: AdaptiveTrailing(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  main: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: AppText.bodyStrong,
                        maxLines: isLargeText(context) ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        details,
                        style: AppText.caption.copyWith(
                          fontFeatures: AppText.tabular,
                        ),
                      ),
                      Text(when, style: AppText.caption.copyWith(fontSize: 12)),
                    ],
                  ),
                  trailing: pill,
                ),
              ),
            ],
          ),
          if (failed && e.lastErrorMessage != null) ...[
            const SizedBox(height: Space.x3),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Space.x3),
              decoration: BoxDecoration(
                color: AppColors.dangerTint,
                borderRadius: BorderRadius.circular(Radii.tile),
              ),
              child: Text(
                e.lastErrorMessage!,
                style: AppText.caption.copyWith(color: AppColors.danger),
              ),
            ),
          ],
          if (!failed && onDelete != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => onDelete!(what),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  minimumSize: const Size(48, 48),
                ),
                child: const Text('Delete'),
              ),
            ),
          if (failed) ...[
            const SizedBox(height: Space.x3),
            AdaptiveRow(
              children: [
                OutlinedButton(
                  onPressed: () => onDelete?.call(what),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    foregroundColor: AppColors.danger,
                    side: const BorderSide(color: AppColors.borderStrong),
                    minimumSize: const Size(0, 48),
                  ),
                  child: const Text('Delete'),
                ),
                if (onEdit != null && mustEdit)
                  FilledButton(
                    onPressed: onEdit,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('Edit'),
                  )
                else
                  FilledButton(
                    onPressed: onRetry,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('Try again'),
                  ),
              ],
            ),
            // Other refusals may pass unchanged (try again) or after an
            // edit: offer both.
            if (onEdit != null && !mustEdit)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: onEdit,
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: const Text('Edit order'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
