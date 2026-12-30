import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/router.dart';
import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/invoice_models.dart';
import '../data/invoice_repository.dart';
import '../data/order_repository.dart' show unsentProvider;
import '../data/stock.dart';
import 'invoices_screen.dart' show invoiceStatusPill;
import 'short_products.dart';

/// One invoice (design guide §13.6): header, lines, totals and actions.
/// An invoice this phone hasn't sent yet shows its local copy with an
/// estimated total; a synced one comes from the server, or from the local
/// copy when offline.
class InvoiceDetailScreen extends ConsumerWidget {
  const InvoiceDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = ref.watch(localInvoiceProvider(id));

    Widget body;
    if (!local.hasValue) {
      body = const _Loading();
    } else if (local.value != null && local.value!.syncStatus != 'synced') {
      body = _LocalBody(row: local.value!);
    } else {
      final remote = ref.watch(invoiceDetailProvider(id));
      body = switch (remote) {
        AsyncData(:final value) => _ServerBody(invoice: value),
        AsyncError(:final error) =>
          local.value != null && error is ApiException && error.isRetryable
              ? _LocalBody(row: local.value!, offline: true)
              : _ErrorBody(
                  message: friendlyError(error),
                  onRetry: () => ref.invalidate(invoiceDetailProvider(id)),
                ),
        _ => const _Loading(),
      };
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Invoice'),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------- server version

class _ServerBody extends ConsumerStatefulWidget {
  const _ServerBody({required this.invoice});
  final Invoice invoice;

  @override
  ConsumerState<_ServerBody> createState() => _ServerBodyState();
}

class _ServerBodyState extends ConsumerState<_ServerBody> {
  bool _sharing = false;

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _share() async {
    final inv = widget.invoice;
    setState(() => _sharing = true);
    try {
      final file = await ref.read(invoiceRepositoryProvider).downloadPdf(inv);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/pdf')],
          subject: inv.invoiceNo,
          title: inv.invoiceNo,
        ),
      );
    } catch (e) {
      if (mounted) _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _cancel() async {
    final inv = widget.invoice;
    final cancelled = await showDialog<bool>(
      context: context,
      builder: (_) => _CancelDialog(invoice: inv),
    );
    if (cancelled != true || !mounted) return;
    ref.invalidate(invoiceDetailProvider(inv.id));
    ref.read(invoiceListProvider.notifier).reload();
    // Its quantities are back with the distributor.
    if (inv.distributorId case final d?) {
      ref.read(syncEngineProvider).refreshStock(d);
    }
    _toast('Invoice cancelled');
  }

  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    final session = ref.watch(sessionProvider);
    final me = session is SignedIn ? session.me : null;
    final canCancel = !inv.isCancelled && (me?.can('invoices.cancel') ?? false);

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => ref.refresh(invoiceDetailProvider(inv.id).future),
      child: ListView(
        padding: _listPadding(context),
        children: [
          _HeaderCard(
            outlet: inv.outletName,
            number: inv.invoiceNo,
            pill: invoiceStatusPill(
              inv.isCancelled ? RowState.cancelled : RowState.active,
            ),
            facts: [
              (
                'Date',
                inv.clientCreatedAt == null
                    ? fmt.date(inv.invoiceDate)
                    : '${fmt.date(inv.invoiceDate)}, ${fmt.time(inv.clientCreatedAt)}',
              ),
              ('Distributor', inv.distributorName),
              if (inv.areaName != null) ('Area', inv.areaName!),
              if (inv.soName != null && inv.soId != me?.id)
                ('Sales Officer', inv.soName!),
              if (inv.takenByOther) ('Taken by', inv.takenByName!),
            ],
          ),
          if (inv.isCancelled) ...[
            const SizedBox(height: Space.x3),
            _CancelledBox(invoice: inv),
          ],
          if (inv.stockShort && !inv.isCancelled) ...[
            const SizedBox(height: Space.x3),
            const _ShortStockCard(),
          ],
          const SizedBox(height: Space.x3),
          _LinesCard(items: inv.items ?? const [], count: inv.itemCount),
          const SizedBox(height: Space.x3),
          _TotalsCard(
            rows: [if (inv.subtotal != inv.total) ('Subtotal', inv.subtotal)],
            totalLabel: 'Total',
            total: inv.total,
            note: inv.priceType == null ? null : '${inv.priceType} prices',
          ),
          if (inv.note != null && inv.note!.isNotEmpty) ...[
            const SizedBox(height: Space.x3),
            _NoteCard(note: inv.note!),
          ],
          const SizedBox(height: Space.x5),
          FilledButton.icon(
            onPressed: _sharing ? null : _share,
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size.fromHeight(Sizes.buttonLg),
            ),
            icon: _sharing
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.onPrimary,
                    ),
                  )
                : const Icon(AppIcons.share, size: Sizes.icon),
            label: Text(_sharing ? 'Preparing PDF…' : 'Share PDF'),
          ),
          if (canCancel) ...[
            const SizedBox(height: Space.x3),
            FilledButton(
              onPressed: _cancel,
              style: FilledButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: const Size.fromHeight(Sizes.buttonLg),
                backgroundColor: AppColors.dangerTint,
                foregroundColor: AppColors.danger,
              ),
              child: const Text('Cancel Invoice'),
            ),
          ],
        ],
      ),
    );
  }
}

class _CancelDialog extends ConsumerStatefulWidget {
  const _CancelDialog({required this.invoice});
  final Invoice invoice;

  @override
  ConsumerState<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends ConsumerState<_CancelDialog> {
  final _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'Write why this invoice is cancelled.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(invoiceRepositoryProvider)
          .cancel(widget.invoice.id, reason);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ApiException && e.code == 'CONFLICT'
            ? 'This invoice is already cancelled.'
            : friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Cancel ${widget.invoice.invoiceNo}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "It stays on record but no longer counts in any total. This can't be undone.",
            style: AppText.body,
          ),
          const SizedBox(height: Space.x4),
          TextField(
            controller: _reason,
            enabled: !_busy,
            autofocus: true,
            maxLength: 300,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Reason',
              hintText: 'e.g. Wrong outlet',
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Keep'),
        ),
        TextButton(
          onPressed: _busy ? null : _submit,
          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          child: Text(_busy ? 'Cancelling…' : 'Cancel Invoice'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------- local version

class _LocalBody extends ConsumerWidget {
  const _LocalBody({required this.row, this.offline = false});
  final LocalInvoiceRow row;

  /// Synced, but the server can't be reached: this is the saved copy.
  final bool offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final short = shortProductsOf(
      ref
          .watch(unsentProvider)
          .value
          ?.where((o) => o.id == row.id && o.status == 'failed')
          .firstOrNull,
    );
    final state = InvoiceRowView.fromLocal(row).state;
    final estimate = state != RowState.active;
    return ListView(
      padding: _listPadding(context),
      children: [
        if (offline) ...[
          _Banner(
            icon: AppIcons.offline,
            text:
                "You're offline. This is the copy saved on this phone; prices are the ones shown when it was taken.",
          ),
          const SizedBox(height: Space.x3),
        ],
        _HeaderCard(
          outlet: row.outletName,
          number: row.invoiceNo,
          pill: invoiceStatusPill(state),
          facts: [
            ('Date', fmt.dateTime(row.clientCreatedAt)),
            ('Distributor', row.distributorName),
          ],
        ),
        if (state == RowState.failed) ...[
          const SizedBox(height: Space.x3),
          _Banner(
            icon: AppIcons.syncFailed,
            danger: true,
            text: row.errorMessage ?? "This invoice couldn't be sent.",
          ),
        ],
        if (short.isNotEmpty) ...[
          const SizedBox(height: Space.x3),
          SoftCard(
            padding: const EdgeInsets.all(Space.x4),
            child: ShortProductsList(short),
          ),
        ],
        if (state == RowState.active && row.stockShort) ...[
          const SizedBox(height: Space.x3),
          const _ShortStockCard(),
        ],
        const SizedBox(height: Space.x3),
        _LinesCard(
          items: localItems(row),
          count: row.itemCount,
          estimated: true,
        ),
        const SizedBox(height: Space.x3),
        _TotalsCard(
          rows: const [],
          totalLabel: estimate ? 'Estimated total' : 'Total',
          total: row.total,
          note: estimate
              ? 'The server sets the final total when this invoice syncs.'
              : null,
        ),
        if (row.note != null && row.note!.isNotEmpty) ...[
          const SizedBox(height: Space.x3),
          _NoteCard(note: row.note!),
        ],
        if (state == RowState.failed) ...[
          const SizedBox(height: Space.x5),
          FilledButton.icon(
            onPressed: () => context.push(Routes.editInvoice(row.id)),
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size.fromHeight(Sizes.buttonLg),
            ),
            icon: const Icon(AppIcons.note, size: Sizes.icon),
            label: const Text('Edit Invoice'),
          ),
        ],
        if (estimate) ...[
          SizedBox(height: state == RowState.failed ? Space.x3 : Space.x5),
          OutlinedButton.icon(
            onPressed: () => context.push(Routes.outbox),
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size.fromHeight(Sizes.buttonLg),
              side: const BorderSide(color: AppColors.borderStrong),
              foregroundColor: AppColors.fg,
            ),
            icon: const Icon(AppIcons.syncPending, size: Sizes.icon),
            label: const Text('Open Sync Status'),
          ),
          const SizedBox(height: Space.x2),
          Text(
            'The PDF is ready once the invoice reaches the server.',
            style: AppText.caption,
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

// ----------------------------------------------------------------- pieces

class _ShortStockCard extends StatelessWidget {
  const _ShortStockCard();

  @override
  Widget build(BuildContext context) => SoftCard(
    padding: const EdgeInsets.all(Space.x4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        shortStockPill,
        const SizedBox(height: Space.x2),
        Text(
          'The distributor held less than this order when it reached the '
          'server. The invoice stands; the office follows it up.',
          style: AppText.caption,
        ),
      ],
    ),
  );
}

EdgeInsets _listPadding(BuildContext context) => EdgeInsets.fromLTRB(
  Space.x4,
  Space.x2,
  Space.x4,
  MediaQuery.paddingOf(context).bottom + Space.x8,
);

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.outlet,
    required this.number,
    required this.pill,
    required this.facts,
  });

  final String outlet;
  final String? number;
  final StatusPill pill;
  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    final hasNumber = number != null && number!.isNotEmpty;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdaptiveTrailing(
            crossAxisAlignment: CrossAxisAlignment.start,
            main: Text(
              outlet,
              style: AppText.headline.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
            trailing: pill,
          ),
          const SizedBox(height: Space.x3),
          if (hasNumber)
            Semantics(
              button: true,
              label: 'Invoice number $number. Copy',
              excludeSemantics: true,
              child: Material(
                color: AppColors.panel,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: number!));
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(content: Text('Copied $number')));
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.x3,
                      vertical: Space.x2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          number!,
                          style: AppText.label.copyWith(
                            color: AppColors.fg,
                            fontFeatures: AppText.tabular,
                          ),
                        ),
                        const SizedBox(width: Space.x2),
                        const Icon(
                          AppIcons.copy,
                          size: 14,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            Text('Invoice number comes after sync', style: AppText.caption),
          const SizedBox(height: Space.x4),
          for (final (k, v) in facts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: FactRow(
                label: k,
                value: v,
                labelStyle: AppText.caption.copyWith(
                  color: AppColors.textTertiary,
                ),
                valueStyle: AppText.body.copyWith(
                  fontFeatures: AppText.tabular,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LinesCard extends StatelessWidget {
  const _LinesCard({
    required this.items,
    required this.count,
    this.estimated = false,
  });

  final List<InvoiceItem> items;
  final int count;
  final bool estimated;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(
        Space.x4,
        Space.x4,
        Space.x4,
        Space.x2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            count == 1 ? '1 product' : '$count products',
            style: AppText.cardTitle,
          ),
          const SizedBox(height: Space.x2),
          for (final (i, it) in items.indexed) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x3),
              child: AdaptiveTrailing(
                crossAxisAlignment: CrossAxisAlignment.start,
                main: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(it.name, style: AppText.bodyStrong),
                    Text(
                      '${fmt.number(it.qty)}${it.unit == null ? '' : ' ${it.unit}'} × ${fmt.money(it.unitPrice)}',
                      style: AppText.caption.copyWith(
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                  ],
                ),
                trailing: Text(
                  fmt.money(it.lineTotal),
                  style: AppText.bodyStrong.copyWith(
                    fontFeatures: AppText.tabular,
                  ),
                ),
              ),
            ),
          ],
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.x3),
              child: Text('No lines to show.', style: AppText.caption),
            ),
          if (estimated && items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.x2),
              child: Text(
                'Prices from the catalogue on this phone.',
                style: AppText.caption.copyWith(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({
    required this.rows,
    required this.totalLabel,
    required this.total,
    this.note,
  });

  final List<(String, String)> rows;
  final String totalLabel;
  final String total;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      color: AppColors.panel,
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.x2),
              child: Row(
                children: [
                  Expanded(child: Text(k, style: AppText.body)),
                  Text(
                    fmt.money(v),
                    style: AppText.body.copyWith(fontFeatures: AppText.tabular),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(child: Text(totalLabel, style: AppText.cardTitle)),
              Text(
                fmt.money(total),
                style: AppText.figureM.copyWith(fontSize: 24),
              ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: Space.x1),
            Text(note!, style: AppText.caption.copyWith(fontSize: 12)),
          ],
        ],
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.note});
  final String note;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(AppIcons.note, size: Sizes.icon, color: AppColors.mutedFg),
          const SizedBox(width: Space.x3),
          Expanded(child: Text(note, style: AppText.body)),
        ],
      ),
    );
  }
}

class _CancelledBox extends StatelessWidget {
  const _CancelledBox({required this.invoice});
  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    final by = [
      if (invoice.cancelledByName != null) invoice.cancelledByName!,
      if (invoice.cancelledAt != null) fmt.dateTime(invoice.cancelledAt),
    ].join(' · ');
    return _Banner(
      icon: AppIcons.cancel,
      danger: true,
      text: [
        'Cancelled: ${invoice.cancelReason ?? 'no reason given'}',
        if (by.isNotEmpty) by,
      ].join('\n'),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, this.danger = false});
  final IconData icon;
  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final fg = danger ? AppColors.danger : AppColors.textSecondary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Space.x3),
      decoration: BoxDecoration(
        color: danger ? AppColors.dangerTint : AppColors.panel,
        borderRadius: BorderRadius.circular(Radii.tile),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: Sizes.icon, color: fg),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Text(text, style: AppText.caption.copyWith(color: fg)),
          ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator(color: AppColors.primary));
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(Space.x8),
      children: [
        const SizedBox(height: Space.x8),
        const Center(
          child: IconCircle(
            icon: AppIcons.warning,
            color: AppColors.danger,
            background: AppColors.dangerTint,
            size: 64,
          ),
        ),
        const SizedBox(height: Space.x4),
        Text(
          "Couldn't load this invoice",
          style: AppText.headline,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Space.x1),
        Text(message, style: AppText.caption, textAlign: TextAlign.center),
        const SizedBox(height: Space.x4),
        Center(
          child: OutlinedButton.icon(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
            icon: const Icon(AppIcons.refresh, size: Sizes.icon),
            label: const Text('Try again'),
          ),
        ),
      ],
    );
  }
}
