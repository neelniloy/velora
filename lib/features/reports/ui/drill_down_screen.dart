import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../invoices/data/invoice_models.dart';
import '../../invoices/ui/invoices_screen.dart' show InvoiceRow;
import '../../ledger/ui/ledger_screen.dart'
    show LedgerEntryRow, LedgerEntrySheet;
import '../data/drill_down.dart';

/// The one drill-down (design guide §13.13): zone › distributor › SO ›
/// records, for secondary, primary or collection over a period. The metric
/// and period stay as the user goes deeper; every figure is the server's.
class DrillDownScreen extends ConsumerStatefulWidget {
  const DrillDownScreen({
    super.key,
    this.metric = Metric.secondary,
    this.period,
    this.embedded = false,
  });

  final Metric metric;

  /// Defaults to this month so far.
  final Period? period;

  /// Shown as a tab (no back button) rather than a pushed screen.
  final bool embedded;

  @override
  ConsumerState<DrillDownScreen> createState() => _State();
}

enum _Preset { today, month, lastMonth, custom }

class _State extends ConsumerState<DrillDownScreen> {
  late Metric _metric = widget.metric;
  late Period _period =
      widget.period ?? monthPeriod(fmt.apiMonth(DateTime.now()));
  final _crumbs = <Crumb>[];

  DrillKey get _key => DrillKey(_metric, _period, List.of(_crumbs));
  Level get _level => levelAfter(_crumbs);

  _Preset get _preset {
    final now = DateTime.now();
    final today = fmt.apiDate(now);
    if (_period.from == today && _period.to == today) return _Preset.today;
    final month = fmt.apiMonth(now);
    if (_period == monthPeriod(month)) return _Preset.month;
    final last = monthPeriod(_shift(month, -1));
    if (_period == last) return _Preset.lastMonth;
    return _Preset.custom;
  }

  static String _shift(String month, int n) {
    final y = int.parse(month.substring(0, 4));
    final m = int.parse(month.substring(5, 7)) - 1 + n;
    final yy = y + (m < 0 ? (m - 11) ~/ 12 : m ~/ 12);
    final mm = m % 12 + 1;
    return '$yy-${mm.toString().padLeft(2, '0')}';
  }

  void _setPreset(_Preset p) async {
    final now = DateTime.now();
    switch (p) {
      case _Preset.today:
        final t = fmt.apiDate(now);
        setState(() => _period = (from: t, to: t));
      case _Preset.month:
        setState(() => _period = monthPeriod(fmt.apiMonth(now)));
      case _Preset.lastMonth:
        setState(() => _period = monthPeriod(_shift(fmt.apiMonth(now), -1)));
      case _Preset.custom:
        final today = fmt.dhakaNow();
        final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2020),
          lastDate: DateTime(today.year, today.month, today.day),
          initialDateRange: DateTimeRange(
            start: DateTime.parse(_period.from),
            end: DateTime.parse(_period.to),
          ),
          helpText: 'Up to 366 days',
        );
        if (picked == null || !mounted) return;
        if (picked.end.difference(picked.start).inDays > 365) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(content: Text('Pick a range of up to 366 days.')),
            );
          return;
        }
        String d(DateTime x) =>
            '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
        setState(() => _period = (from: d(picked.start), to: d(picked.end)));
    }
  }

  void _open(DrillRow r) {
    if (r.id == null) return;
    setState(() => _crumbs.add(Crumb(_level, r.id!, r.name ?? '')));
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return PopScope(
      // Back steps up one level before it leaves the screen.
      canPop: _crumbs.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _crumbs.isNotEmpty) {
          setState(_crumbs.removeLast);
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: WarmBackground(
          child: Column(
            children: [
              SizedBox(height: pad.top + Space.x2),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                child: Row(
                  children: [
                    if (!widget.embedded || _crumbs.isNotEmpty)
                      CircleIconButton(
                        icon: AppIcons.backAndroid,
                        tooltip: 'Back',
                        onPressed: () => _crumbs.isNotEmpty
                            ? setState(_crumbs.removeLast)
                            : context.pop(),
                      ),
                    const SizedBox(width: Space.x3),
                    Expanded(
                      child: Text(
                        'Sales drill-down',
                        style: AppText.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.x3),
              _MetricSwitch(
                value: _metric,
                onChanged: (m) => setState(() => _metric = m),
              ),
              const SizedBox(height: Space.x3),
              _PeriodChips(
                preset: _preset,
                period: _period,
                onPick: _setPreset,
              ),
              const SizedBox(height: Space.x2),
              _Breadcrumb(
                crumbs: _crumbs,
                onTap: (n) =>
                    setState(() => _crumbs.removeRange(n, _crumbs.length)),
              ),
              Expanded(
                child: _level == Level.records
                    ? _RecordsList(
                        key: ValueKey('${_key.query}'),
                        drill: _key,
                        soId: _crumbs.last.id,
                        bottom: pad.bottom,
                      )
                    : _Rows(drill: _key, onOpen: _open, bottom: pad.bottom),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- controls

class _MetricSwitch extends StatelessWidget {
  const _MetricSwitch({required this.value, required this.onChanged});
  final Metric value;
  final ValueChanged<Metric> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.x4),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<Metric>(
          segments: [
            for (final m in Metric.values)
              ButtonSegment(
                value: m,
                // Three fixed segments: at large text a label shrinks to
                // fit whole rather than break mid-word.
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(m.label, maxLines: 1, softWrap: false),
                ),
              ),
          ],
          selected: {value},
          showSelectedIcon: false,
          onSelectionChanged: (s) => onChanged(s.single),
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: AppColors.primary,
            selectedForegroundColor: AppColors.onPrimary,
            backgroundColor: AppColors.surface,
            foregroundColor: AppColors.fg,
            side: const BorderSide(color: AppColors.hairline),
            minimumSize: const Size(0, Sizes.touchTarget),
            textStyle: AppText.label,
            padding: isLargeText(context)
                ? const EdgeInsets.symmetric(horizontal: Space.x2)
                : null,
          ),
        ),
      ),
    );
  }
}

class _PeriodChips extends StatelessWidget {
  const _PeriodChips({
    required this.preset,
    required this.period,
    required this.onPick,
  });
  final _Preset preset;
  final Period period;
  final ValueChanged<_Preset> onPick;

  @override
  Widget build(BuildContext context) {
    final range = period.from == period.to
        ? fmt.date(period.from)
        : '${fmt.date(period.from)} – ${fmt.date(period.to)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: Sizes.touchTarget,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Space.x4),
            children: [
              for (final (p, label) in [
                (_Preset.today, 'Today'),
                (_Preset.month, 'This month'),
                (_Preset.lastMonth, 'Last month'),
                (_Preset.custom, 'Custom'),
              ]) ...[
                PillChip(
                  label: label,
                  selected: preset == p,
                  onTap: () => onPick(p),
                ),
                const SizedBox(width: Space.x2),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.x5, Space.x2, Space.x5, 0),
          child: Row(
            children: [
              const Icon(
                AppIcons.calendar,
                size: Sizes.iconSm,
                color: AppColors.textTertiary,
              ),
              const SizedBox(width: Space.x2),
              Flexible(child: Text(range, style: AppText.caption)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb({required this.crumbs, required this.onTap});
  final List<Crumb> crumbs;

  /// Keeps the first n crumbs (0 = back to all zones).
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final items = [
      'All zones',
      for (final c in crumbs) c.name.isEmpty ? '—' : c.name,
    ];
    return SizedBox(
      height: Sizes.touchTarget,
      child: ListView(
        scrollDirection: Axis.horizontal,
        reverse: true, // the deepest crumb stays in view
        padding: const EdgeInsets.symmetric(horizontal: Space.x3),
        children: [
          Row(
            children: [
              for (final (i, name) in items.indexed) ...[
                if (i > 0)
                  const Icon(
                    AppIcons.chevronRight,
                    size: Sizes.iconSm,
                    color: AppColors.mutedFg,
                  ),
                Semantics(
                  button: i < items.length - 1,
                  label: i < items.length - 1 ? 'Back to $name' : name,
                  excludeSemantics: true,
                  child: TextButton(
                    onPressed: i < items.length - 1 ? () => onTap(i) : null,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      disabledForegroundColor: AppColors.fg,
                      padding: const EdgeInsets.symmetric(horizontal: Space.x2),
                      minimumSize: const Size(0, Sizes.touchTarget),
                      textStyle: AppText.label,
                    ),
                    child: Text(name),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- rows

class _Rows extends ConsumerWidget {
  const _Rows({
    required this.drill,
    required this.onOpen,
    required this.bottom,
  });
  final DrillKey drill;
  final ValueChanged<DrillRow> onOpen;
  final double bottom;

  static const _levelName = {
    Level.zone: ('zone', 'zones'),
    Level.distributor: ('distributor', 'distributors'),
    Level.so: ('sales officer', 'sales officers'),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(drillRowsProvider(drill));
    final level = levelAfter(drill.crumbs);
    final data = res.value;
    final pad = EdgeInsets.fromLTRB(
      Space.x4,
      Space.x2,
      Space.x4,
      bottom + Space.x6,
    );

    Future<void> refresh() async {
      ref.invalidate(drillRowsProvider(drill));
      try {
        await ref.read(drillRowsProvider(drill).future);
      } catch (_) {}
    }

    if (data == null) {
      return res.hasError
          ? ListView(
              padding: pad,
              children: [
                _Message(
                  icon: AppIcons.warning,
                  title: "Couldn't load the figures",
                  body: friendlyError(res.error!),
                  onRetry: () => ref.invalidate(drillRowsProvider(drill)),
                ),
              ],
            )
          : const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            );
    }

    final names = _levelName[level]!;
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: refresh,
      child: ListView(
        padding: pad,
        children: [
          _TotalCard(
            amount: data.totalAmount,
            count: data.totalCount,
            noun: drill.metric == Metric.secondary ? 'invoice' : 'entry',
            loading: res.isLoading,
          ),
          const SizedBox(height: Space.x3),
          if (data.rows.isEmpty)
            _Message(
              icon: AppIcons.reports,
              title: 'Nothing in this period',
              body:
                  'No ${names.$2} have ${drill.metric.label.toLowerCase()} figures between these dates.',
            )
          else
            SoftCard(
              padding: const EdgeInsets.symmetric(vertical: Space.x1),
              child: Column(
                children: [
                  for (final (i, r) in data.rows.indexed) ...[
                    if (i > 0)
                      const Divider(
                        height: 1,
                        indent: Space.x4,
                        endIndent: Space.x4,
                        color: AppColors.hairline,
                      ),
                    _RowTile(
                      row: r,
                      total: data.totalAmount,
                      noun: drill.metric == Metric.secondary
                          ? ('invoice', 'invoices')
                          : ('entry', 'entries'),
                      onTap: r.id == null ? null : () => onOpen(r),
                    ),
                  ],
                ],
              ),
            ),
          if (data.rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(Space.x3),
              child: Text(
                data.rows.length == 1
                    ? '1 ${names.$1}, highest first. Tap to go deeper.'
                    : '${data.rows.length} ${names.$2}, highest first. Tap to go deeper.',
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

class _TotalCard extends StatelessWidget {
  const _TotalCard({
    required this.amount,
    required this.count,
    required this.noun,
    required this.loading,
  });
  final String amount;
  final int count;
  final String noun;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final plural = noun == 'entry' ? 'entries' : '${noun}s';
    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      semanticLabel:
          'Total ${fmt.money(amount)}, $count ${count == 1 ? noun : plural}',
      child: AdaptiveTrailing(
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Total', style: AppText.caption),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                fmt.money(amount),
                style: AppText.figureM.copyWith(fontSize: 24),
              ),
            ),
          ],
        ),
        trailing: loading
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.primary,
                ),
              )
            : StatusPill(
                label: '${fmt.number(count)} ${count == 1 ? noun : plural}',
                tone: StatusTone.neutral,
              ),
      ),
    );
  }
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    required this.row,
    required this.total,
    required this.noun,
    required this.onTap,
  });
  final DrillRow row;
  final String total;
  final (String, String) noun;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final share = shareOf(row.amount, total);
    final name = row.name ?? 'Not credited to a sales officer';
    final count =
        '${fmt.number(row.count)} ${row.count == 1 ? noun.$1 : noun.$2}';
    return Semantics(
      button: onTap != null,
      label:
          '$name, ${fmt.money(row.amount)}, $count${share == null ? '' : ', ${share.pct}% of total'}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.x4,
            vertical: Space.x3,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AdaptiveTrailing(
                      main: Text(
                        name,
                        maxLines: isLargeText(context) ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodyStrong.copyWith(
                          color: row.name == null
                              ? AppColors.textSecondary
                              : AppColors.fg,
                        ),
                      ),
                      trailing: Text(
                        fmt.money(row.amount),
                        style: AppText.label.copyWith(
                          color: AppColors.fg,
                          fontFeatures: AppText.tabular,
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.x2),
                    Row(
                      children: [
                        Expanded(
                          child: ThinProgress(
                            value: share?.fraction ?? 0,
                            height: 4,
                          ),
                        ),
                        const SizedBox(width: Space.x3),
                        Text(
                          share == null ? count : '${share.pct}% · $count',
                          style: AppText.caption.copyWith(
                            fontSize: 12,
                            fontFeatures: AppText.tabular,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.x2),
              Icon(
                AppIcons.chevronRight,
                size: Sizes.icon,
                color: onTap == null ? Colors.transparent : AppColors.mutedFg,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------- records

class _RecordsList extends ConsumerStatefulWidget {
  const _RecordsList({
    super.key,
    required this.drill,
    required this.soId,
    required this.bottom,
  });
  final DrillKey drill;
  final String soId;
  final double bottom;

  @override
  ConsumerState<_RecordsList> createState() => _RecordsState();
}

class _RecordsState extends ConsumerState<_RecordsList> {
  final _pages = <RecordsPage>[];
  bool _loading = false;
  Object? _error;

  int get _shown => _pages.fold(0, (n, p) => n + p.length);
  int get _total => _pages.isEmpty ? 0 : _pages.last.total;

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) _pages.clear();
    });
    try {
      final p = await fetchRecords(
        ref.read(apiClientProvider),
        widget.drill,
        _pages.length + 1,
      );
      if (!mounted) return;
      setState(() => _pages.add(p));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.drill.metric.ledger;
    final invoices = [for (final p in _pages) ...p.invoices];
    final entries = [for (final p in _pages) ...p.entries];
    final pad = EdgeInsets.fromLTRB(
      Space.x4,
      Space.x2,
      Space.x4,
      widget.bottom + Space.x6,
    );
    if (_pages.isEmpty) {
      return _error != null
          ? ListView(
              padding: pad,
              children: [
                _Message(
                  icon: AppIcons.warning,
                  title: "Couldn't load the list",
                  body: friendlyError(_error!),
                  onRetry: _more,
                ),
              ],
            )
          : const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            );
    }
    final noun = kind == null ? 'invoices' : 'entries';
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _more(reset: true),
      child: ListView(
        padding: pad,
        children: [
          if (_total == 0)
            _Message(
              icon: AppIcons.invoices,
              title: 'Nothing in this period',
              body: 'No $noun between these dates.',
            ),
          for (final i in invoices) ...[
            InvoiceRow(
              row: InvoiceRowView.fromInvoice(i),
              meId: widget.soId, // the SO's name is in the breadcrumb
              onTap: () => context.push(Routes.invoice(i.id)),
            ),
            const SizedBox(height: Space.x3),
          ],
          if (entries.isNotEmpty)
            SoftCard(
              padding: const EdgeInsets.symmetric(vertical: Space.x1),
              child: Column(
                children: [
                  for (final (n, e) in entries.indexed) ...[
                    if (n > 0)
                      const Divider(height: 1, color: AppColors.hairline),
                    LedgerEntryRow(
                      entry: e,
                      kind: kind!,
                      showDistributor: true,
                      onTap: () => showModalBottomSheet<bool>(
                        context: context,
                        showDragHandle: true,
                        isScrollControlled: true,
                        backgroundColor: AppColors.bg,
                        builder: (_) => LedgerEntrySheet(
                          entry: e,
                          kind: kind,
                          canVoid: false, // voiding stays on its own screen
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (_total > 0)
            Padding(
              padding: const EdgeInsets.all(Space.x3),
              child: Column(
                children: [
                  Text(
                    'Showing ${fmt.number(_shown)} of ${fmt.number(_total)} $noun',
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(fontSize: 12),
                  ),
                  if (_shown < _total) ...[
                    const SizedBox(height: Space.x2),
                    OutlinedButton(
                      onPressed: _loading ? null : _more,
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      child: Text(_loading ? 'Loading…' : 'Load more'),
                    ),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.x2),
                      child: Text(
                        friendlyError(_error!),
                        style: AppText.caption.copyWith(
                          color: AppColors.danger,
                        ),
                      ),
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
    this.onRetry,
  });
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        children: [
          IconCircle(
            icon: icon,
            color: onRetry != null ? AppColors.danger : AppColors.mutedFg,
            background: onRetry != null
                ? AppColors.dangerTint
                : AppColors.muted,
          ),
          const SizedBox(height: Space.x3),
          Text(title, style: AppText.cardTitle, textAlign: TextAlign.center),
          const SizedBox(height: Space.x1),
          Text(body, style: AppText.caption, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: Space.x4),
            OutlinedButton.icon(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              icon: const Icon(AppIcons.refresh, size: Sizes.icon),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    );
  }
}
