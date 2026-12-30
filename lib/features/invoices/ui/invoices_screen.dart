import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../auth/session_controller.dart';
import '../../home/so_dashboard.dart';
import '../data/invoice_models.dart';
import '../data/invoice_repository.dart';
import 'short_products.dart';
import '../data/order_repository.dart';

/// The Invoices tab (design guide §13.6): search, date chips, a status
/// filter, then this phone's unsent invoices followed by the server's.
class InvoicesScreen extends ConsumerStatefulWidget {
  const InvoicesScreen({super.key});

  @override
  ConsumerState<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends ConsumerState<InvoicesScreen> {
  late final TextEditingController _search;
  late String _query;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    // The search outlives the tab (the list was loaded with it).
    _query = ref.read(invoiceSearchProvider);
    _search = TextEditingController(text: _query);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Rows on screen are searched at once; the server is asked once typing
  /// pauses.
  void _onSearch(String v) {
    setState(() => _query = v);
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 400),
      () => ref.read(invoiceSearchProvider.notifier).set(v),
    );
  }

  Future<void> _pickCustom(InvoiceFilter f) async {
    final now = fmt.dhakaNow();
    final today = DateTime(now.year, now.month, now.day);
    DateTime? parse(String? s) => s == null ? null : DateTime.parse(s);
    final from = parse(f.customFrom), to = parse(f.customTo);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 2),
      lastDate: today,
      initialDateRange: from != null && to != null
          ? DateTimeRange(start: from, end: to)
          : null,
      helpText: 'Choose dates',
      saveText: 'Show',
    );
    if (picked == null) return;
    String ymd(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    ref
        .read(invoiceFilterProvider.notifier)
        .set(
          InvoiceFilter(
            preset: DatePreset.custom,
            customFrom: ymd(picked.start),
            customTo: ymd(picked.end),
            status: f.status,
          ),
        );
  }

  Future<void> _pickStatus(InvoiceFilter f) async {
    final status = await showModalBottomSheet<(String?,)>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x6,
                0,
                Space.x6,
                Space.x2,
              ),
              child: Text('Status', style: AppText.headline),
            ),
            for (final (value, label) in const [
              (null, 'All invoices'),
              ('active', 'Active'),
              ('cancelled', 'Cancelled'),
            ])
              ListTile(
                minTileHeight: Sizes.touchTarget,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: Space.x6,
                ),
                title: Text(label, style: AppText.body),
                trailing: f.status == value
                    ? const Icon(AppIcons.check, color: AppColors.primary)
                    : null,
                selected: f.status == value,
                onTap: () => Navigator.pop(c, (value,)),
              ),
            const SizedBox(height: Space.x4),
          ],
        ),
      ),
    );
    if (status == null) return;
    ref
        .read(invoiceFilterProvider.notifier)
        .set(f.copyWith(status: () => status.$1));
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final filter = ref.watch(invoiceFilterProvider);
    final list = ref.watch(invoiceListProvider);
    final local =
        ref.watch(localInvoicesProvider).value ?? const <LocalInvoiceRow>[];

    // An invoice reached the server: the server's list now has it.
    ref.listen(outboxSummaryProvider, (prev, next) {
      final before = prev?.value, after = next.value;
      if (before != null &&
          after != null &&
          after.pending + after.failed < before.pending + before.failed) {
        ref.read(invoiceListProvider.notifier).reload();
      }
    });

    final rows = mergeInvoiceRows(
      local: local,
      remote: list.rows,
      filter: filter,
      userId: me.id,
      search: _query,
      remoteSearch: list.search,
    );
    final range = filter.range(DateTime.now());
    final canCreate = me.can('invoices.create');
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          WarmBackground(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    Space.x5,
                    top + Space.x4,
                    Space.x5,
                    Space.x3,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Invoices',
                          style: AppText.title.copyWith(fontSize: 26),
                        ),
                      ),
                      const SizedBox(height: Space.x4),
                      SearchPill(
                        hint: 'Outlet or invoice number',
                        controller: _search,
                        onChanged: _onSearch,
                        onFilter: () => _pickStatus(filter),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: Sizes.touchTarget,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: Space.x5),
                    children: [
                      for (final p in DatePreset.values) ...[
                        PillChip(
                          label: p == DatePreset.custom && filter.preset == p
                              ? '${fmt.shortDate(range.from)} – ${fmt.shortDate(range.to)}'
                              : p.label,
                          selected: filter.preset == p,
                          onTap: () => p == DatePreset.custom
                              ? _pickCustom(filter)
                              : ref
                                    .read(invoiceFilterProvider.notifier)
                                    .set(
                                      InvoiceFilter(
                                        preset: p,
                                        status: filter.status,
                                      ),
                                    ),
                        ),
                        const SizedBox(width: Space.x2),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x5,
                    Space.x3,
                    Space.x5,
                    Space.x1,
                  ),
                  child: _Summary(
                    filter: filter,
                    list: list,
                    rows: rows,
                    searched: normalizeInvoiceSearch(_query) == list.search,
                    onClearStatus: () => ref
                        .read(invoiceFilterProvider.notifier)
                        .set(filter.copyWith(status: () => null)),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    color: AppColors.primary,
                    onRefresh: () =>
                        ref.read(invoiceListProvider.notifier).reload(),
                    child: _body(context, list, rows, canCreate, bottom, me.id),
                  ),
                ),
              ],
            ),
          ),
          // Placed by hand: the floating tab bar sits over a Scaffold FAB.
          // [bottom] already includes the bar's height.
          if (canCreate)
            Positioned(
              right: Space.x5,
              bottom: bottom + Space.x4,
              child: FloatingActionButton(
                heroTag: null,
                onPressed: () => context.push(Routes.newInvoice),
                tooltip: 'New Invoice',
                shape: const CircleBorder(),
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.onPrimary,
                child: const Icon(AppIcons.plus),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(
    BuildContext context,
    InvoiceListState list,
    List<InvoiceRowView> rows,
    bool canCreate,
    double bottom,
    String meId,
  ) {
    final padding = EdgeInsets.fromLTRB(
      Space.x4,
      Space.x2,
      Space.x4,
      bottom + 96, // clears the New Invoice button
    );

    // A real failure (not just offline) with nothing to show.
    if (list.rows == null &&
        list.error != null &&
        !list.offline &&
        rows.isEmpty) {
      return ListView(
        padding: padding,
        children: [
          _Message(
            icon: AppIcons.warning,
            danger: true,
            title: "Couldn't load invoices",
            body: friendlyError(list.error!),
            action: 'Try again',
            onAction: () => ref.read(invoiceListProvider.notifier).reload(),
          ),
        ],
      );
    }
    if (list.rows == null && list.loading && rows.isEmpty) {
      return ListView(
        padding: padding,
        children: const [
          SizedBox(height: Space.x12),
          Center(child: CircularProgressIndicator(color: AppColors.primary)),
        ],
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 400) {
          ref.read(invoiceListProvider.notifier).loadMore();
        }
        return false;
      },
      child: ListView(
        padding: padding,
        children: [
          if (list.offline)
            const Padding(
              padding: EdgeInsets.only(bottom: Space.x3),
              child: _OfflineStrip(),
            ),
          if (rows.isEmpty && list.loading)
            const Padding(
              padding: EdgeInsets.all(Space.x8),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            )
          else if (rows.isEmpty)
            _query.trim().isNotEmpty
                ? const _Message(
                    icon: AppIcons.search,
                    title: 'No matching invoices',
                    body:
                        'Try an outlet, distributor or SO name, or an invoice number.',
                  )
                : _Message(
                    icon: AppIcons.invoices,
                    title: 'No invoices for these dates',
                    body: canCreate
                        ? 'Invoices you take appear here.'
                        : 'Try other dates.',
                    action: canCreate ? 'New Invoice' : null,
                    onAction: canCreate
                        ? () => context.push(Routes.newInvoice)
                        : null,
                  ),
          for (final r in rows) ...[
            InvoiceRow(
              row: r,
              meId: meId,
              onTap: () => context.push(Routes.invoice(r.id)),
            ),
            const SizedBox(height: Space.x3),
          ],
          if (list.loadingMore)
            const Padding(
              padding: EdgeInsets.all(Space.x4),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            )
          else if (list.rows != null && list.error != null)
            Center(
              child: TextButton(
                onPressed: () =>
                    ref.read(invoiceListProvider.notifier).loadMore(),
                child: const Text("Couldn't load more. Try again"),
              ),
            ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.filter,
    required this.list,
    required this.rows,
    required this.searched,
    required this.onClearStatus,
  });

  final InvoiceFilter filter;
  final InvoiceListState list;
  final List<InvoiceRowView> rows;

  /// The server's rows are for the search in the box.
  final bool searched;
  final VoidCallback onClearStatus;

  @override
  Widget build(BuildContext context) {
    final r = filter.range(DateTime.now());
    final dates = r.from == r.to
        ? fmt.date(r.from)
        : '${fmt.date(r.from)} – ${fmt.date(r.to)}';
    // Unsent ones plus the server's total, which counts pages not loaded
    // yet; offline or while the server's search is on its way, just what's
    // shown.
    final count = list.rows != null && searched
        ? rows.where((r) => r.isEstimate).length + list.total
        : rows.length;
    final status = switch (filter.status) {
      'active' => 'Active',
      'cancelled' => 'Cancelled',
      _ => null,
    };
    return Row(
      children: [
        Expanded(
          child: Text(
            '${fmt.number(count)} ${count == 1 ? 'invoice' : 'invoices'} · $dates',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
          ),
        ),
        if (status != null)
          Semantics(
            button: true,
            label: 'Status: $status. Clear',
            excludeSemantics: true,
            child: InkWell(
              onTap: onClearStatus,
              borderRadius: BorderRadius.circular(Radii.pill),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.x2),
                child: StatusPill(
                  label: '$status  ✕',
                  tone: filter.status == 'cancelled'
                      ? StatusTone.danger
                      : StatusTone.success,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class InvoiceRow extends StatelessWidget {
  const InvoiceRow({
    super.key,
    required this.row,
    required this.meId,
    required this.onTap,
  });
  final InvoiceRowView row;

  /// The signed-in user: their own name isn't repeated on each row.
  final String? meId;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final number = r.invoiceNo == null || r.invoiceNo!.isEmpty
        ? 'Not synced yet'
        : r.invoiceNo!;
    final when = r.when == null
        ? fmt.date(r.date)
        : '${fmt.shortDate(r.date)}, ${fmt.time(r.when)}';
    final pill = invoiceStatusPill(r.state);
    final amount = Text(
      fmt.money(r.amount),
      style: AppText.bodyStrong.copyWith(
        fontFeatures: AppText.tabular,
        decoration: r.state == RowState.cancelled
            ? TextDecoration.lineThrough
            : null,
        color: r.state == RowState.cancelled ? AppColors.mutedFg : AppColors.fg,
      ),
    );
    final estimated = Text(
      'Estimated',
      style: AppText.caption.copyWith(fontSize: 12),
    );
    final details = <Widget>[
      Text(
        number,
        style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
      ),
      Text(
        [when, if (r.soId != meId) ?r.soName].join(' · '),
        maxLines: isLargeText(context) ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: AppText.caption.copyWith(fontSize: 12),
      ),
    ];

    if (isLargeText(context)) {
      // Large text: everything full width, amount and status on their own
      // line, so names and numbers aren't cut to a few letters.
      return SoftCard(
        onTap: onTap,
        semanticLabel:
            '${r.outletName}, $number, $when, ${r.isEstimate ? 'estimated ' : ''}${fmt.money(r.amount)}, ${pill.label}${r.stockShort ? ', short stock' : ''}',
        padding: const EdgeInsets.all(Space.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              r.outletName,
              style: AppText.bodyStrong,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            ...details,
            const SizedBox(height: Space.x2),
            Wrap(
              spacing: Space.x3,
              runSpacing: Space.x2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                amount,
                if (r.isEstimate) estimated,
                pill,
                if (r.stockShort) shortStockPill,
              ],
            ),
          ],
        ),
      );
    }

    return SoftCard(
      onTap: onTap,
      semanticLabel:
          '${r.outletName}, $number, $when, ${r.isEstimate ? 'estimated ' : ''}${fmt.money(r.amount)}, ${pill.label}${r.stockShort ? ', short stock' : ''}',
      padding: const EdgeInsets.all(Space.x4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconCircle(
            icon: AppIcons.invoices,
            size: 40,
            color: r.state == RowState.cancelled
                ? AppColors.mutedFg
                : AppColors.primary,
          ),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.outletName,
                  style: AppText.bodyStrong,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                ...details,
              ],
            ),
          ),
          const SizedBox(width: Space.x2),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              amount,
              if (r.isEstimate) estimated,
              const SizedBox(height: Space.x1),
              pill,
              if (r.stockShort) ...[
                const SizedBox(height: Space.x1),
                shortStockPill,
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// The pill for an invoice's state (design guide §14): server states and
/// the phone-only ones.
StatusPill invoiceStatusPill(RowState s) => switch (s) {
  RowState.pending => const StatusPill(
    label: 'Pending sync',
    tone: StatusTone.warning,
    icon: AppIcons.syncPending,
  ),
  RowState.failed => const StatusPill(
    label: 'Failed',
    tone: StatusTone.danger,
    icon: AppIcons.syncFailed,
  ),
  RowState.active => const StatusPill(
    label: 'Active',
    tone: StatusTone.success,
    icon: AppIcons.check,
  ),
  RowState.cancelled => const StatusPill(
    label: 'Cancelled',
    tone: StatusTone.danger,
    icon: AppIcons.cancel,
  ),
};

class _OfflineStrip extends StatelessWidget {
  const _OfflineStrip();

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      color: AppColors.panel,
      padding: const EdgeInsets.all(Space.x3),
      child: Row(
        children: [
          const IconCircle(
            icon: AppIcons.offline,
            color: AppColors.mutedFg,
            background: AppColors.surface,
            size: 44,
          ),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("You're offline", style: AppText.bodyStrong),
                Text(
                  'Showing invoices taken on this phone. Pull down to refresh.',
                  style: AppText.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x8,
      ),
      child: Column(
        children: [
          IconCircle(
            icon: icon,
            size: 64,
            color: danger ? AppColors.danger : AppColors.mutedFg,
            background: danger ? AppColors.dangerTint : AppColors.muted,
          ),
          const SizedBox(height: Space.x4),
          Text(title, style: AppText.headline, textAlign: TextAlign.center),
          const SizedBox(height: Space.x1),
          Text(body, style: AppText.caption, textAlign: TextAlign.center),
          if (action != null) ...[
            const SizedBox(height: Space.x4),
            OutlinedButton(
              onPressed: onAction,
              style: OutlinedButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: const Size(0, Sizes.touchTarget),
              ),
              child: Text(action!),
            ),
          ],
        ],
      ),
    );
  }
}
