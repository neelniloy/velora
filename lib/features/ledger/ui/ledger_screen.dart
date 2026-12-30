import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../attendance/data/attendance_models.dart' show shiftMonth;
import '../../auth/models/me.dart';
import '../../auth/session_controller.dart';
import '../data/ledger.dart';
import 'record_entry_screen.dart';

/// Primary Sales or Collections (docs/api/primary-sales-collections.md "App
/// implementation"): a month of entries for the distributors in scope, the
/// month's total and each distributor's outstanding balance. Record with
/// `*.create`, Void with `*.void`.
class LedgerScreen extends ConsumerStatefulWidget {
  const LedgerScreen({super.key, required this.kind});
  final LedgerKind kind;

  @override
  ConsumerState<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends ConsumerState<LedgerScreen> {
  late String _month = fmt.apiMonth(DateTime.now());
  String? _distributorId;

  // Pages after the first, for the current query only.
  final List<LedgerEntry> _more = [];
  int _nextPage = 2;
  bool _loadingMore = false;
  String? _moreError;

  LedgerQuery get _query => LedgerQuery(widget.kind, _month, _distributorId);

  void _change(VoidCallback fn) => setState(() {
    fn();
    _resetPaging();
  });

  void _resetPaging() {
    _more.clear();
    _nextPage = 2;
    _loadingMore = false;
    _moreError = null;
  }

  Future<void> _refresh() async {
    final q = _query;
    setState(_resetPaging);
    ref.invalidate(ledgerDistributorsProvider);
    ref.invalidate(totalOutstandingProvider);
    ref.invalidate(ledgerStatsProvider(q));
    await ref.refresh(ledgerFirstPageProvider(q).future).catchError((_) {
      return const Saved(LedgerPage([], 0));
    });
  }

  Future<void> _loadMore() async {
    final q = _query;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final res = await ref.read(ledgerRepositoryProvider).page(q, _nextPage);
      if (!mounted || q != _query) return;
      setState(() {
        _more.addAll(res.data.rows);
        _nextPage++;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || q != _query) return;
      setState(() {
        _loadingMore = false;
        _moreError = friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final kind = widget.kind;
    final now = fmt.apiMonth(DateTime.now());
    final q = _query;

    final dists = ref.watch(ledgerDistributorsProvider);
    final distList = dists.value?.data ?? const <LedgerDistributor>[];
    final first = ref.watch(ledgerFirstPageProvider(q));
    final stats = ref.watch(ledgerStatsProvider(q));

    // Balance: the chosen distributor's, the only one's, or the sum.
    LedgerDistributor? chosen;
    for (final d in distList) {
      if (d.id == _distributorId) chosen = d;
    }
    if (_distributorId == null && distList.length == 1) chosen = distList.first;
    final String? outstanding;
    if (chosen != null) {
      outstanding = chosen.outstanding;
    } else if (distList.length > 1) {
      outstanding = ref.watch(totalOutstandingProvider).value?.data;
    } else {
      outstanding = null;
    }

    final savedAt =
        [
          first.value?.savedAt,
          stats.value?.savedAt,
          dists.value?.savedAt,
        ].whereType<DateTime>().fold<DateTime?>(
          null,
          (a, b) => a == null || b.isBefore(a) ? b : a,
        );

    final showDistributor = _distributorId == null && distList.length != 1;

    return Scaffold(
      backgroundColor: AppColors.bg,
      floatingActionButton: me.can(kind.createPermission)
          ? FloatingActionButton.extended(
              heroTag: null,
              onPressed: () => _record(context),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              shape: const StadiumBorder(),
              icon: const Icon(AppIcons.plus),
              label: const Text('Record'),
            )
          : null,
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(title: kind.title),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: _refresh,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    MediaQuery.paddingOf(context).bottom +
                        (me.can(kind.createPermission) ? 96 : Space.x8),
                  ),
                  children: [
                    _MonthNav(
                      month: _month,
                      canGoForward: _month != now,
                      onShift: (n) =>
                          _change(() => _month = shiftMonth(_month, n)),
                    ),
                    if (distList.length > 1) ...[
                      const SizedBox(height: Space.x3),
                      _DistributorFilter(
                        all: distList,
                        selected: _distributorId,
                        onSelect: (id) => _change(() => _distributorId = id),
                      ),
                    ],
                    const SizedBox(height: Space.x4),
                    if (savedAt != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.x2),
                        child: Text(
                          'Offline · saved ${fmt.relative(savedAt)}',
                          style: AppText.caption,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    _SummaryCard(
                      kind: kind,
                      month: _month,
                      stats: stats.value?.data,
                      statsError: stats.hasError && !stats.hasValue,
                      outstanding: outstanding,
                      distributorCount: chosen == null ? distList.length : 1,
                    ),
                    SectionHeader(
                      title: 'Entries',
                      action: first.value == null
                          ? null
                          : '${first.value!.data.total}',
                    ),
                    ...switch (first) {
                      AsyncData(:final value) => _entries(
                        context,
                        me,
                        [...value.data.rows, ..._more],
                        value.data.total,
                        showDistributor,
                      ),
                      AsyncError(:final error) => [
                        _Message(
                          title: "Couldn't load ${kind.title.toLowerCase()}",
                          body: friendlyError(error),
                          onRetry: () =>
                              ref.invalidate(ledgerFirstPageProvider(q)),
                        ),
                      ],
                      _ => [
                        const Padding(
                          padding: EdgeInsets.all(Space.x12),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    },
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _entries(
    BuildContext context,
    Me me,
    List<LedgerEntry> rows,
    int total,
    bool showDistributor,
  ) {
    if (rows.isEmpty) {
      return [
        _Message(
          title: 'Nothing in ${fmt.month(_month)}',
          body: widget.kind == LedgerKind.primary
              ? 'No primary sales were recorded for this month.'
              : 'No collections were recorded for this month.',
        ),
      ];
    }
    return [
      for (final e in rows) ...[
        LedgerEntryRow(
          entry: e,
          kind: widget.kind,
          showDistributor: showDistributor,
          onTap: () => _open(context, me, e),
        ),
        const SizedBox(height: Space.x2),
      ],
      if (rows.length < total)
        Padding(
          padding: const EdgeInsets.only(top: Space.x2),
          child: Column(
            children: [
              if (_moreError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.x2),
                  child: Text(
                    _moreError!,
                    style: AppText.caption,
                    textAlign: TextAlign.center,
                  ),
                ),
              OutlinedButton(
                onPressed: _loadingMore ? null : _loadMore,
                style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                child: Text(
                  _loadingMore
                      ? 'Loading…'
                      : 'Show more (${total - rows.length} left)',
                ),
              ),
            ],
          ),
        ),
    ];
  }

  /// Record one, then show its month (and its distributor, when the list
  /// was on another one) so it's on screen.
  Future<void> _record(BuildContext context) async {
    final e = await Navigator.of(context).push<LedgerEntry>(
      MaterialPageRoute(
        builder: (_) =>
            RecordEntryScreen(kind: widget.kind, distributorId: _distributorId),
      ),
    );
    if (e == null || !mounted) return;
    final month = e.date.length >= 7 ? e.date.substring(0, 7) : _month;
    setState(() {
      _month = month;
      if (_distributorId != null) _distributorId = e.distributorId;
      _resetPaging();
    });
    await _refresh();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '${_capital(widget.kind.noun)} of ${fmt.money(e.amount)} recorded',
          ),
        ),
      );
  }

  Future<void> _open(BuildContext context, Me me, LedgerEntry e) async {
    final voided = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bg,
      builder: (_) => LedgerEntrySheet(
        entry: e,
        kind: widget.kind,
        canVoid: me.can(widget.kind.voidPermission),
      ),
    );
    if (voided != true || !mounted) return;
    await _refresh();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('${_capital(widget.kind.noun)} voided')),
      );
  }
}

String _capital(String s) => s[0].toUpperCase() + s.substring(1);

class _MonthNav extends StatelessWidget {
  const _MonthNav({
    required this.month,
    required this.canGoForward,
    required this.onShift,
  });

  final String month;
  final bool canGoForward;
  final void Function(int) onShift;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        CircleIconButton(
          icon: AppIcons.backIos,
          tooltip: 'Previous month',
          onPressed: () => onShift(-1),
        ),
        Expanded(
          child: Text(
            fmt.month(month),
            textAlign: TextAlign.center,
            style: AppText.headline,
          ),
        ),
        if (canGoForward)
          CircleIconButton(
            icon: AppIcons.chevronRight,
            tooltip: 'Next month',
            onPressed: () => onShift(1),
          )
        else
          const SizedBox(width: Sizes.circleButton),
      ],
    );
  }
}

/// Chips for a handful of distributors; a picker beyond that.
class _DistributorFilter extends StatelessWidget {
  const _DistributorFilter({
    required this.all,
    required this.selected,
    required this.onSelect,
  });

  final List<LedgerDistributor> all;
  final String? selected;
  final void Function(String?) onSelect;

  static const _chipLimit = 4;

  @override
  Widget build(BuildContext context) {
    if (all.length <= _chipLimit) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            PillChip(
              label: 'All',
              selected: selected == null,
              onTap: () => onSelect(null),
            ),
            for (final d in all) ...[
              const SizedBox(width: Space.x2),
              PillChip(
                label: d.name,
                selected: selected == d.id,
                onTap: () => onSelect(d.id),
              ),
            ],
          ],
        ),
      );
    }
    final name = selected == null
        ? 'All ${all.length} distributors'
        : all.firstWhere((d) => d.id == selected).name;
    return SoftCard(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x3,
      ),
      onTap: () async {
        final picked = await showModalBottomSheet<_Pick>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          backgroundColor: AppColors.bg,
          builder: (_) => _DistributorSheet(all: all, selected: selected),
        );
        if (picked != null) onSelect(picked.id);
      },
      semanticLabel: 'Distributor: $name. Change',
      child: Row(
        children: [
          const Icon(AppIcons.distributors, size: 20, color: AppColors.fg),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Text(
              name,
              style: AppText.bodyStrong,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Icon(AppIcons.chevronRight, size: 20, color: AppColors.mutedFg),
        ],
      ),
    );
  }
}

/// The sheet's answer: a distributor, or null for all.
class _Pick {
  const _Pick(this.id);
  final String? id;
}

class _DistributorSheet extends StatefulWidget {
  const _DistributorSheet({required this.all, required this.selected});
  final List<LedgerDistributor> all;
  final String? selected;

  @override
  State<_DistributorSheet> createState() => _DistributorSheetState();
}

class _DistributorSheetState extends State<_DistributorSheet> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final s = _search.trim().toLowerCase();
    final rows = [
      for (final d in widget.all)
        if (s.isEmpty ||
            d.name.toLowerCase().contains(s) ||
            d.code.toLowerCase().contains(s))
          d,
    ];
    Widget tile(String title, String? sub, String? id) => ListTile(
      title: Text(title, style: AppText.bodyStrong),
      subtitle: sub == null ? null : Text(sub, style: AppText.caption),
      trailing: widget.selected == id
          ? const Icon(AppIcons.check, color: AppColors.primary)
          : null,
      onTap: () => Navigator.pop(context, _Pick(id)),
    );
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.x5, 0, Space.x5, 0),
              child: Text('Distributor', style: AppText.headline),
            ),
            Padding(
              padding: const EdgeInsets.all(Space.x4),
              child: SearchPill(
                hint: 'Search name or code',
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  if (s.isEmpty) tile('All distributors', null, null),
                  for (final d in rows) tile(d.name, d.code, d.id),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.kind,
    required this.month,
    required this.stats,
    required this.statsError,
    required this.outstanding,
    required this.distributorCount,
  });

  final LedgerKind kind;
  final String month;
  final LedgerStats? stats;
  final bool statsError;
  final String? outstanding;
  final int distributorCount;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final b = outstanding == null ? null : balance(outstanding!);
    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconCircle(
                icon: kind == LedgerKind.primary
                    ? AppIcons.primarySales
                    : AppIcons.collections,
                size: 40,
              ),
              const SizedBox(width: Space.x3),
              Expanded(
                child: Text(
                  '${kind.title} · ${fmt.month(month)}',
                  style: AppText.cardTitle,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.x4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              s == null ? (statsError ? fmt.dash : '…') : fmt.money(s.amount),
              style: AppText.figureM.copyWith(fontSize: 26),
            ),
          ),
          Text(
            s == null
                ? (statsError ? "Couldn't load the total" : ' ')
                : [
                    '${s.active} ${s.active == 1 ? 'entry' : 'entries'}',
                    if (s.voided > 0) '${s.voided} void',
                  ].join(' · '),
            style: AppText.caption,
          ),
          if (b != null) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Space.x3),
              child: Divider(height: 1, color: AppColors.border),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(b.label, style: AppText.bodyStrong),
                      Text(
                        distributorCount > 1
                            ? 'All-time, across $distributorCount distributors'
                            : 'All-time balance',
                        style: AppText.caption,
                      ),
                    ],
                  ),
                ),
                Text(
                  b.amount,
                  style: AppText.bodyStrong.copyWith(
                    fontFeatures: AppText.tabular,
                    color: b.advance ? AppColors.success : AppColors.fg,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class LedgerEntryRow extends StatelessWidget {
  const LedgerEntryRow({
    super.key,
    required this.entry,
    required this.kind,
    required this.showDistributor,
    required this.onTap,
  });

  final LedgerEntry entry;
  final LedgerKind kind;
  final bool showDistributor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final title = showDistributor
        ? e.distributorName
        : (e.reference ?? _capital(kind.noun));
    final sub = [
      fmt.date(e.date),
      if (showDistributor && e.reference != null) e.reference!,
      ?e.methodLabel,
    ].join(' · ');
    final amount = fmt.money(e.amount);
    return SoftCard(
      onTap: onTap,
      semanticLabel:
          '$title, $sub, $amount${e.isVoid ? ', void' : ''}. Open details',
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x3,
      ),
      child: AdaptiveTrailing(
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
              sub,
              style: AppText.caption,
              maxLines: isLargeText(context) ? 3 : 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        trailing: Column(
          crossAxisAlignment: isLargeText(context)
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.end,
          children: [
            Text(
              amount,
              style: AppText.bodyStrong.copyWith(
                fontFeatures: AppText.tabular,
                color: e.isVoid ? AppColors.mutedFg : AppColors.fg,
                decoration: e.isVoid ? TextDecoration.lineThrough : null,
              ),
            ),
            if (e.isVoid)
              Text('Void', style: AppText.caption.copyWith(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class LedgerEntrySheet extends ConsumerWidget {
  const LedgerEntrySheet({
    super.key,
    required this.entry,
    required this.kind,
    required this.canVoid,
  });

  final LedgerEntry entry;
  final LedgerKind kind;
  final bool canVoid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = entry;
    final facts = <(String, String)>[
      ('Date', fmt.date(e.date)),
      ('Distributor', e.distributorName),
      ('Credited to', e.soName ?? 'No Sales Officer'),
      if (e.methodLabel != null) ('Method', e.methodLabel!),
      if (e.reference != null) ('Reference', e.reference!),
      if (e.recordedBy != null)
        (
          'Recorded by',
          e.createdAt == null
              ? e.recordedBy!
              : '${e.recordedBy!}, ${fmt.dateTime(e.createdAt)}',
        ),
    ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.x5, 0, Space.x5, Space.x5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(_capital(kind.noun), style: AppText.headline),
                ),
                StatusPill(
                  label: e.isVoid ? 'Void' : 'Recorded',
                  tone: e.isVoid ? StatusTone.neutral : StatusTone.success,
                ),
              ],
            ),
            const SizedBox(height: Space.x2),
            Text(
              fmt.money(e.amount),
              style: AppText.figureM.copyWith(
                fontSize: 26,
                color: e.isVoid ? AppColors.mutedFg : AppColors.fg,
                decoration: e.isVoid ? TextDecoration.lineThrough : null,
              ),
            ),
            const SizedBox(height: Space.x4),
            for (final (label, value) in facts)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.x2),
                child: FactRow(label: label, value: value, labelWidth: 110),
              ),
            if (e.items.isNotEmpty) ...[
              const SizedBox(height: Space.x2),
              Text(
                '${e.items.length} '
                '${e.items.length == 1 ? 'product' : 'products'}',
                style: AppText.caption,
              ),
              const SizedBox(height: Space.x2),
              for (final i in e.items) _ItemRow(i),
            ],
            if (e.note != null) ...[
              const SizedBox(height: Space.x2),
              Text('Note', style: AppText.caption),
              Text(e.note!, style: AppText.body),
            ],
            if (e.isVoid) ...[
              const SizedBox(height: Space.x3),
              SoftCard(
                color: AppColors.panel,
                padding: const EdgeInsets.all(Space.x4),
                child: Text(
                  e.voidReason == null
                      ? "Voided. It doesn't count in any total."
                      : "Voided: ${e.voidReason}. It doesn't count in any total.",
                  style: AppText.body.copyWith(color: AppColors.textSecondary),
                ),
              ),
            ],
            if (canVoid && !e.isVoid) ...[
              const SizedBox(height: Space.x5),
              OutlinedButton.icon(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (_) => _VoidDialog(entry: e, kind: kind),
                  );
                  if (ok == true && context.mounted) {
                    Navigator.pop(context, true);
                  }
                },
                icon: const Icon(AppIcons.cancel),
                label: Text('Void ${_capital(kind.noun)}'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  minimumSize: const Size.fromHeight(Sizes.buttonMd),
                  shape: const StadiumBorder(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A primary sale's product: `500 × ৳ 102.00` and what it came to.
class _ItemRow extends StatelessWidget {
  const _ItemRow(this.item);
  final LedgerItem item;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.x3),
    child: AdaptiveTrailing(
      crossAxisAlignment: CrossAxisAlignment.start,
      main: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.productName, style: AppText.body),
          Text(
            '${fmt.number(item.qty)} × ${fmt.money(item.unitPrice)}',
            style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
          ),
        ],
      ),
      trailing: Text(
        fmt.money(item.lineTotal),
        style: AppText.body.copyWith(fontFeatures: AppText.tabular),
      ),
    ),
  );
}

class _VoidDialog extends ConsumerStatefulWidget {
  const _VoidDialog({required this.entry, required this.kind});
  final LedgerEntry entry;
  final LedgerKind kind;

  @override
  ConsumerState<_VoidDialog> createState() => _VoidDialogState();
}

class _VoidDialogState extends ConsumerState<_VoidDialog> {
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
      setState(() => _error = 'Write why this entry is voided.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(ledgerRepositoryProvider)
          .voidEntry(widget.kind, widget.entry.id, reason);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (e) {
          ApiException(code: 'CONFLICT') => 'This entry is already void.',
          ApiException(code: 'STOCK_INSUFFICIENT') => _soldAlready(e),
          _ => friendlyError(e),
        };
      });
    }
  }

  /// The goods can't go back: the distributor doesn't hold them any more.
  String _soldAlready(ApiException e) {
    final short = [
      for (final p in e.shortProducts)
        '${p.productName} (${fmt.number(p.available)} left of '
            '${fmt.number(p.requested)})',
    ];
    return "Not voided. ${widget.entry.distributorName} has already sold "
        'some of these goods${short.isEmpty ? '' : ': ${short.join(', ')}'}. '
        "An Admin has to correct the distributor's stock first.";
  }

  @override
  Widget build(BuildContext context) {
    final noun = _capital(widget.kind.noun);
    return AlertDialog(
      scrollable: true,
      title: Text('Void this ${widget.kind.noun}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "${fmt.money(widget.entry.amount)} for ${widget.entry.distributorName}. It stays on record but no longer counts in any total or balance.${widget.entry.items.isEmpty ? '' : ' The goods go back to the company\'s stock.'} This can't be undone; enter it again if needed.",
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
              hintText: 'e.g. Duplicate entry',
              errorText: _error,
              errorMaxLines: 8,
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
          child: Text(_busy ? 'Voiding…' : 'Void $noun'),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.title, required this.body, this.onRetry});
  final String title;
  final String body;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        children: [
          Text(title, style: AppText.cardTitle, textAlign: TextAlign.center),
          const SizedBox(height: Space.x1),
          Text(body, style: AppText.caption, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: Space.x3),
            OutlinedButton(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              child: const Text('Try again'),
            ),
          ],
        ],
      ),
    );
  }
}
