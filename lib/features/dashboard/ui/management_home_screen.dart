import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/db/saved.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../attendance/data/attendance_models.dart' show shiftMonth;
import '../../attendance/ui/attendance_actions.dart';
import '../../attendance/ui/attendance_banner.dart';
import '../../reports/data/drill_down.dart' show monthPeriod;
import '../../field/data/field_alerts.dart'
    show alertFilterProvider, AlertFilter;
import '../../home/home_tab.dart';
import '../../auth/models/me.dart' hide Ref;
import '../../auth/models/me.dart' as me_model show Ref;
import '../../auth/session_controller.dart';
import '../../targets/data/targets.dart' show targetTone;
import '../data/management_dashboard.dart';
import '../../notifications/ui/notifications_screen.dart';
import '../../../core/widgets/clock_warning.dart';
import '../../../core/widgets/company_brand.dart';

/// Management Home (design guide §13.12): hero with this month's sales and
/// target, period and zone filters, KPIs, field, approvals, sales by day,
/// people and products. Every figure is the server's.
class ManagementHomeScreen extends ConsumerStatefulWidget {
  const ManagementHomeScreen({super.key});

  @override
  ConsumerState<ManagementHomeScreen> createState() => _State();
}

class _State extends ConsumerState<ManagementHomeScreen> {
  late final String _thisMonth = fmt.apiMonth(DateTime.now());
  late String _month = _thisMonth;
  String? _zoneId;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  DashQuery get _q => (month: _month, zoneId: _zoneId);

  Future<void> _refresh() async {
    refreshAttendance(ref);
    ref.invalidate(managementTrendProvider(_q));
    ref.invalidate(managementDashboardProvider(_q));
    try {
      await ref.read(managementDashboardProvider(_q).future);
    } catch (_) {
      // Shown on the screen.
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final dash = ref.watch(managementDashboardProvider(_q));
    final trend = ref.watch(managementTrendProvider(_q));
    final pad = MediaQuery.paddingOf(context);
    // Last good figures stay on screen while a new month or zone loads.
    final data = dash.value;

    return ColoredBox(
      color: AppColors.bg,
      child: _UnderStatusBar(
        scroll: _scroll,
        height: pad.top,
        child: RefreshIndicator(
          color: AppColors.primary,
          edgeOffset: pad.top,
          onRefresh: _refresh,
          child: ListView(
            controller: _scroll,
            padding: EdgeInsets.only(bottom: pad.bottom + Space.x6),
            children: [
              _Hero(me: me, month: _month, d: data?.data),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.x5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MonthNav(
                      month: _month,
                      canForward: _month != _thisMonth,
                      onShift: (n) =>
                          setState(() => _month = shiftMonth(_month, n)),
                    ),
                    if (me.zones.length > 1) ...[
                      const SizedBox(height: Space.x3),
                      _ZoneChips(
                        zones: me.zones,
                        selected: _zoneId,
                        onSelect: (id) => setState(() => _zoneId = id),
                      ),
                    ],
                    // Managers check in too (overview.md §5.9). Below the
                    // month bar, which is pulled up over the hero.
                    // The cards below are pulled up by Space.x6; so is this.
                    if (me.can('attendance.self'))
                      Transform.translate(
                        offset: const Offset(0, -Space.x6),
                        child: const Padding(
                          padding: EdgeInsets.only(
                            top: Space.x2,
                            bottom: Space.x4,
                          ),
                          child: AttendanceBanner(),
                        ),
                      ),
                    _Saved(saved: data, loading: dash.isLoading),
                    ...switch (dash) {
                      AsyncValue(:final value?) => _body(
                        context,
                        me,
                        value,
                        trend,
                      ),
                      AsyncError(:final error) => [
                        _ErrorCard(
                          message: friendlyError(error),
                          onRetry: () =>
                              ref.invalidate(managementDashboardProvider(_q)),
                        ),
                      ],
                      _ => const [
                        Padding(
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
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    Me me,
    Saved<ManagementDashboard> s,
    AsyncValue<Saved<List<TrendDay>>> trend,
  ) {
    final d = s.data;
    final prev = d.previous;
    final prevLabel = prev == null
        ? null
        : _prevLabel(prev, _month, _thisMonth);
    void targets() => context.push(Routes.targets);
    // Each month figure opens the drill-down for that month (reports.view).
    final period = monthPeriod(_month);
    final drill = me.can('reports.view')
        ? (String metric) =>
              () =>
                  context.push(Routes.drillDown(metric, period.from, period.to))
        : null;

    return [
      const ClockWarning(padding: EdgeInsets.only(top: Space.x4)),
      const SizedBox(height: Space.x4),
      _TodayCard(
        today: d.today,
        yesterday: d.yesterday,
        onTap: drill == null
            ? null
            : () => context.push(
                Routes.drillDown('secondary', d.today.date, d.today.date),
              ),
      ),
      SectionHeader(title: 'This month', action: fmt.month(d.month)),
      AdaptiveRow(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Kpi(
            icon: AppIcons.invoices,
            label: 'Secondary sales',
            value: d.secondarySales,
            before: prev?.secondary,
            beforeLabel: prevLabel,
            highlight: true,
            onTap: drill?.call('secondary'),
          ),
          _Kpi(
            icon: AppIcons.primarySales,
            label: 'Primary sales',
            value: d.primarySales,
            before: prev?.primary,
            beforeLabel: prevLabel,
            onTap: drill?.call('primary'),
          ),
        ],
      ),
      const SizedBox(height: Space.x3),
      AdaptiveRow(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Kpi(
            icon: AppIcons.collections,
            label: 'Collection',
            value: d.collection,
            before: prev?.collection,
            beforeLabel: prevLabel,
            onTap: drill?.call('collection'),
          ),
          _TargetKpi(d: d, onTap: me.can('targets.view') ? targets : null),
        ],
      ),
      if (me.can('tracking.view')) ...[
        const SectionHeader(title: 'In the field'),
        _FieldCard(
          f: d.field,
          onTap: () {
            ref
                .read(alertFilterProvider.notifier)
                .set(const AlertFilter(openOnly: true, days: 30));
            ref.read(homeTabProvider.notifier).select('field');
          },
        ),
      ],
      if (me.can('users.approve') && d.pendingApprovals > 0) ...[
        const SizedBox(height: Space.x4),
        _ApprovalsRow(
          count: d.pendingApprovals,
          onTap: me.can('users.view')
              ? () => context.push(Routes.approvals)
              : null,
        ),
      ],
      const SectionHeader(title: 'Sales by day'),
      _TrendCard(
        trend: trend,
        month: _month,
        onRetry: () => ref.invalidate(managementTrendProvider(_q)),
      ),
      if (d.topSOs.isNotEmpty) ...[
        const SectionHeader(title: 'Top sales officers'),
        _RankCard(
          rows: [
            for (final s in d.topSOs)
              (
                s.name,
                s.invoiceCount == 1
                    ? '1 invoice'
                    : '${fmt.number(s.invoiceCount)} invoices',
                fmt.money(s.secondarySales),
              ),
          ],
        ),
      ],
      if (d.bottomSOs.isNotEmpty) ...[
        const SectionHeader(title: 'Needs attention'),
        _LaggingCard(rows: d.bottomSOs),
      ],
      if (_zoneId == null && d.topZones.length > 1) ...[
        const SectionHeader(title: 'Top zones'),
        _RankCard(
          rows: [
            for (final z in d.topZones)
              (z.name, null, fmt.money(z.secondarySales)),
          ],
        ),
      ],
      if (d.topProducts.isNotEmpty || d.bottomProducts.isNotEmpty) ...[
        const SectionHeader(title: 'Products'),
        _ProductsCard(d: d),
      ],
    ];
  }
}

/// "same days of November" for the running month, else "November".
String _prevLabel(PeriodTotals p, String month, String thisMonth) {
  final name = fmt.month(p.from).split(' ').first;
  return month == thisMonth
      ? 'vs 1–${int.parse(p.to.substring(8))} $name'
      : 'vs $name';
}

// ----------------------------------------------------------------- hero

const _heroGradient = [
  Color(0xFF02231B),
  Color(0xFF064E3B),
  Color(0xFF13664D),
  Color(0xFF4F8A6E),
  Color(0xFFA9C7B2),
  Color(0xFFDDE8DF),
  Color(0xFFFCFBF8),
];

/// Light status bar icons over the emerald hero, and once scrolled an
/// emerald strip behind them, so content never runs under the clock.
class _UnderStatusBar extends StatelessWidget {
  const _UnderStatusBar({
    required this.scroll,
    required this.height,
    required this.child,
  });
  final ScrollController scroll;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: height,
          child: IgnorePointer(
            // Only this strip: the navigation bar below keeps its dark icons.
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle.light.copyWith(
                statusBarColor: Colors.transparent,
              ),
              child: ListenableBuilder(
                listenable: scroll,
                builder: (_, _) => ColoredBox(
                  key: const Key('status-strip'),
                  color: scroll.hasClients && scroll.offset != 0
                      ? _heroGradient.first
                      : Colors.transparent,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.me, required this.month, required this.d});
  final Me me;
  final String month;
  final ManagementDashboard? d;

  String get _greeting {
    final h = fmt.dhakaNow().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    if (h < 20) return 'Good evening';
    return 'Good night';
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    const white70 = Color(0xB3FFFFFF);
    final pct = d?.pctSecondary;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: _heroGradient,
          stops: [0, 0.22, 0.42, 0.62, 0.8, 0.92, 1],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Space.x5,
          top + Space.x4,
          Space.x5,
          Space.x12 + Space.x6,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (me.company case final c?) ...[
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: CompanyBrand(
                        name: c.name,
                        logoUrl: c.logoUrl,
                        light: true,
                        height: 32,
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.x3),
                  const NotificationBell(),
                ],
              ),
              const SizedBox(height: Space.x5),
            ],
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    label: '$_greeting, ${me.firstName}',
                    excludeSemantics: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$_greeting · ${fmt.date(fmt.dhakaNow())}',
                          style: AppText.caption.copyWith(color: white70),
                        ),
                        Text(
                          me.firstName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.title.copyWith(
                            color: Colors.white,
                            fontSize: 24,
                          ),
                        ),
                        // Without a logo the name is at the top already.
                        if (me.company case final c?
                            when CompanyBrand.has(c.logoUrl))
                          Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.label.copyWith(color: white70),
                          ),
                      ],
                    ),
                  ),
                ),
                if (me.company == null) const NotificationBell(),
              ],
            ),
            const SizedBox(height: Space.x8),
            Text(
              'Secondary sales · ${fmt.month(month)}',
              style: AppText.label.copyWith(color: white70),
            ),
            const SizedBox(height: Space.x1),
            SizedBox(
              height: 44,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  d == null ? '৳ —' : fmt.money(d!.secondarySales),
                  style: AppText.display.copyWith(
                    color: Colors.white,
                    fontSize: 34,
                    height: 1.2,
                    fontFeatures: AppText.tabular,
                  ),
                ),
              ),
            ),
            const SizedBox(height: Space.x4),
            Semantics(
              label: pct == null
                  ? 'No secondary target set'
                  : 'Target achievement ${fmt.percent(pct)}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.pill),
                    child: SizedBox(
                      height: 8,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const ColoredBox(color: Color(0x33FFFFFF)),
                          FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor:
                                ((double.tryParse(pct ?? '') ?? 0) / 100).clamp(
                                  0,
                                  1,
                                ),
                            child: const ColoredBox(color: AppColors.secondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.x2),
                  Text(
                    d == null
                        ? ' '
                        : pct == null
                        ? 'No secondary target set'
                        : '${fmt.percent(pct)} of target',
                    style: AppText.label.copyWith(color: Colors.white),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------- filters

class _MonthNav extends StatelessWidget {
  const _MonthNav({
    required this.month,
    required this.canForward,
    required this.onShift,
  });
  final String month;
  final bool canForward;
  final void Function(int) onShift;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(0, -Space.x8),
      child: SoftCard(
        padding: const EdgeInsets.all(Space.x1),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(AppIcons.backIos),
              tooltip: 'Previous month',
              onPressed: () => onShift(-1),
            ),
            Expanded(
              child: Text(
                fmt.month(month),
                textAlign: TextAlign.center,
                style: AppText.cardTitle,
              ),
            ),
            IconButton(
              icon: const Icon(AppIcons.chevronRight),
              tooltip: 'Next month',
              onPressed: canForward ? () => onShift(1) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoneChips extends StatelessWidget {
  const _ZoneChips({
    required this.zones,
    required this.selected,
    required this.onSelect,
  });
  final List<me_model.Ref> zones;
  final String? selected;
  final void Function(String?) onSelect;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(0, -Space.x8),
      child: SizedBox(
        height: Sizes.touchTarget,
        child: ListView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          children: [
            PillChip(
              label: 'All zones',
              selected: selected == null,
              onTap: () => onSelect(null),
            ),
            for (final z in zones) ...[
              const SizedBox(width: Space.x2),
              PillChip(
                label: z.name,
                selected: selected == z.id,
                onTap: () => onSelect(z.id),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Saved extends StatelessWidget {
  const _Saved({required this.saved, required this.loading});
  final Saved<ManagementDashboard>? saved;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final at = saved?.savedAt;
    final String? text = at != null
        ? 'Offline · saved ${fmt.relative(at)}'
        : loading && saved != null
        ? 'Updating…'
        : null;
    if (text == null) return const SizedBox(height: Space.x1);
    return Transform.translate(
      offset: const Offset(0, -Space.x6),
      child: Row(
        children: [
          Icon(
            at != null ? AppIcons.offline : AppIcons.refresh,
            size: Sizes.iconSm,
            color: AppColors.textTertiary,
          ),
          const SizedBox(width: Space.x2),
          Text(text, style: AppText.caption),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- today

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.today, required this.yesterday, this.onTap});
  final DayFigures today;
  final DayFigures? yesterday;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final y = yesterday;
    return Transform.translate(
      offset: const Offset(0, -Space.x6),
      child: SoftCard(
        onTap: onTap,
        padding: const EdgeInsets.all(Space.x3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x2,
                Space.x1,
                Space.x2,
                Space.x3,
              ),
              child: Row(
                children: [
                  Text('Today', style: AppText.cardTitle),
                  const Spacer(),
                  Text(fmt.date(today.date), style: AppText.caption),
                ],
              ),
            ),
            StatTileRow(
              flex: const [5, 4, 4],
              tiles: [
                StatTile(
                  label: 'Sales',
                  value: fmt.moneyCompact(today.invoiceValue),
                  highlight: true,
                ),
                StatTile(
                  label: 'Invoices',
                  value: fmt.number(today.invoiceCount),
                ),
                StatTile(
                  label: 'Active SOs',
                  value: fmt.number(today.activeSOs),
                ),
              ],
            ),
            if (y != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.x2,
                  Space.x3,
                  Space.x2,
                  Space.x1,
                ),
                child: _Compare(
                  trend: trendOf(today.invoiceValue, y.invoiceValue),
                  text:
                      'Yesterday ${fmt.money(y.invoiceValue)} · ${fmt.number(y.invoiceCount)} invoice${y.invoiceCount == 1 ? '' : 's'}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Compare extends StatelessWidget {
  const _Compare({required this.trend, required this.text});
  final Trend trend;
  final String text;

  @override
  Widget build(BuildContext context) {
    final (icon, color, word) = switch (trend) {
      Trend.up => (Icons.arrow_drop_up, AppColors.success, 'Up'),
      Trend.down => (Icons.arrow_drop_down, AppColors.danger, 'Down'),
      Trend.level => (Icons.remove, AppColors.mutedFg, 'Level'),
    };
    return Semantics(
      label: '$word. $text',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 2),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                text,
                style: AppText.caption.copyWith(
                  fontSize: 12,
                  fontFeatures: AppText.tabular,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- KPIs

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.icon,
    required this.label,
    required this.value,
    this.before,
    this.beforeLabel,
    this.highlight = false,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? before;
  final String? beforeLabel;
  final bool highlight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final b = before;
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Space.x4),
      semanticLabel:
          '$label: ${fmt.money(value)}${b == null ? '' : ', $beforeLabel ${fmt.money(b)}'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconCircle(
            icon: icon,
            size: 40,
            background: highlight ? AppColors.secondarySubtle : AppColors.panel,
          ),
          const SizedBox(height: Space.x3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              fmt.moneyCompact(value),
              maxLines: 1,
              style: AppText.figureM.copyWith(fontSize: 26),
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(color: AppColors.textTertiary),
          ),
          const SizedBox(height: Space.x1),
          Text(
            fmt.money(value),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(
              fontSize: 12,
              color: AppColors.textSecondary,
              fontFeatures: AppText.tabular,
            ),
          ),
          if (b != null) ...[
            const SizedBox(height: Space.x2),
            _Compare(
              trend: trendOf(value, b),
              text: '$beforeLabel ${fmt.moneyCompact(b)}',
            ),
          ],
        ],
      ),
    );
  }
}

class _TargetKpi extends StatelessWidget {
  const _TargetKpi({required this.d, this.onTap});
  final ManagementDashboard d;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget line(String label, String? pct) => Padding(
      padding: const EdgeInsets.only(top: Space.x2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: AppText.caption.copyWith(fontSize: 12),
                ),
              ),
              Text(
                pct == null ? '—' : fmt.percent(pct),
                style: AppText.caption.copyWith(
                  fontSize: 12,
                  color: AppColors.fg,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppText.tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ThinProgress(
            value: (double.tryParse(pct ?? '') ?? 0) / 100,
            color: switch (targetTone(pct)) {
              StatusTone.success => AppColors.success,
              StatusTone.warning => AppColors.warning,
              StatusTone.danger => AppColors.danger,
              _ => AppColors.neutralDot,
            },
            height: 5,
          ),
        ],
      ),
    );

    String say(String? p) => p == null ? 'no target' : fmt.percent(p);
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Space.x4),
      semanticLabel:
          'Target achievement: secondary ${say(d.pctSecondary)}, primary ${say(d.pctPrimary)}, collection ${say(d.pctCollection)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const IconCircle(
            icon: AppIcons.targets,
            size: 40,
            background: AppColors.panel,
          ),
          const SizedBox(height: Space.x3),
          Text('Targets', style: AppText.label),
          line('Secondary', d.pctSecondary),
          line('Primary', d.pctPrimary),
          line('Collection', d.pctCollection),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- field

class _FieldCard extends StatelessWidget {
  const _FieldCard({required this.f, this.onTap});
  final FieldCounts f;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final alarm = f.openAlerts > 0;
    Widget tile(String label, int n, {bool strong = false}) => Expanded(
      child: Semantics(
        label: '$label: $n',
        excludeSemantics: true,
        child: Column(
          children: [
            Text(
              fmt.number(n),
              style: AppText.figureM.copyWith(
                fontSize: 24,
                color: strong && n > 0 ? AppColors.danger : AppColors.fg,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: AppText.caption.copyWith(fontSize: 12),
            ),
          ],
        ),
      ),
    );
    return SoftCard(
      onTap: onTap,
      color: alarm ? AppColors.dangerTint : AppColors.surface,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x2,
        vertical: Space.x4,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            child: Row(
              children: [
                IconCircle(
                  icon: alarm ? AppIcons.alarm : AppIcons.field,
                  color: alarm ? AppColors.danger : AppColors.success,
                  background: AppColors.surface,
                  size: 40,
                ),
                const SizedBox(width: Space.x3),
                Expanded(
                  child: Text(
                    alarm
                        ? (f.openAlerts == 1
                              ? '1 field alert is open'
                              : '${f.openAlerts} field alerts are open')
                        : 'No open field alerts',
                    style: AppText.bodyStrong.copyWith(
                      color: alarm ? AppColors.danger : AppColors.fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.x4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              tile('Inactive now', f.inactiveNow, strong: true),
              tile('Signal lost', f.signalLost, strong: true),
              tile('Left zone', f.zoneExit, strong: true),
            ],
          ),
        ],
      ),
    );
  }
}

class _ApprovalsRow extends StatelessWidget {
  const _ApprovalsRow({required this.count, this.onTap});
  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Space.x4),
      child: Row(
        children: [
          const IconCircle(
            icon: AppIcons.users,
            size: 40,
            background: AppColors.secondarySubtle,
          ),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Text(
              count == 1
                  ? '1 user waiting for approval'
                  : '$count users waiting for approval',
              style: AppText.bodyStrong,
            ),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 28),
            height: 28,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            decoration: BoxDecoration(
              color: AppColors.alert,
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
            child: Text(
              '$count',
              style: AppText.caption.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- trend

class _TrendCard extends StatefulWidget {
  const _TrendCard({
    required this.trend,
    required this.month,
    required this.onRetry,
  });
  final AsyncValue<Saved<List<TrendDay>>> trend;
  final String month;
  final VoidCallback onRetry;

  @override
  State<_TrendCard> createState() => _TrendCardState();
}

class _TrendCardState extends State<_TrendCard> {
  int? _picked;

  @override
  void didUpdateWidget(_TrendCard old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.trend.value?.data;
    if (days == null) {
      return SoftCard(
        child: widget.trend.hasError
            ? Column(
                children: [
                  Text(
                    "Couldn't load the chart.",
                    style: AppText.body,
                    textAlign: TextAlign.center,
                  ),
                  TextButton(
                    onPressed: widget.onRetry,
                    child: const Text('Try again'),
                  ),
                ],
              )
            : const SizedBox(
                height: 160,
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              ),
      );
    }
    // Bar heights only (display); the figures shown are the server's.
    final values = [for (final d in days) double.tryParse(d.secondary) ?? 0];
    final max = values.fold<double>(0, (a, b) => b > a ? b : a);
    final today = fmt.apiDate(DateTime.now());
    final todayIx = days.indexWhere((d) => d.date == today);
    var best = 0;
    for (var i = 1; i < values.length; i++) {
      if (values[i] > values[best]) best = i;
    }
    final picked = _picked ?? (todayIx >= 0 ? todayIx : best);
    final day = days[picked];

    return SoftCard(
      padding: const EdgeInsets.fromLTRB(
        Space.x4,
        Space.x4,
        Space.x4,
        Space.x3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(fmt.shortDate(day.date, withYear: true), style: AppText.caption),
          Text(
            fmt.money(day.secondary),
            style: AppText.headline.copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: AppText.tabular,
            ),
          ),
          const SizedBox(height: Space.x3),
          SizedBox(
            height: 140,
            child: max == 0
                ? Center(
                    child: Text(
                      'No sales this month yet.',
                      style: AppText.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, c) {
                      final slot = c.maxWidth / days.length;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (e) => setState(
                          () => _picked = (e.localPosition.dx / slot)
                              .floor()
                              .clamp(0, days.length - 1),
                        ),
                        onHorizontalDragUpdate: (e) => setState(
                          () => _picked = (e.localPosition.dx / slot)
                              .floor()
                              .clamp(0, days.length - 1),
                        ),
                        child: Semantics(
                          label:
                              'Secondary sales by day. Highest: ${fmt.shortDate(days[best].date)}, ${fmt.money(days[best].secondary)}',
                          excludeSemantics: true,
                          child: CustomPaint(
                            size: Size(c.maxWidth, c.maxHeight),
                            painter: _BarsPainter(
                              values: values,
                              max: max,
                              selected: picked,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: Space.x2),
          Row(
            children: [
              Text('1', style: AppText.caption.copyWith(fontSize: 11)),
              const Spacer(),
              Text(
                '${days.length}',
                style: AppText.caption.copyWith(fontSize: 11),
              ),
            ],
          ),
          if (max > 0)
            Padding(
              padding: const EdgeInsets.only(top: Space.x2),
              child: Text(
                'Best day: ${fmt.shortDate(days[best].date)}, ${fmt.money(days[best].secondary)}',
                style: AppText.caption.copyWith(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.values,
    required this.max,
    required this.selected,
  });
  final List<double> values;
  final double max;
  final int selected;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0xFFEBF0EC)
      ..strokeWidth = 1;
    for (final f in [0.25, 0.5, 0.75]) {
      final y = size.height * f;
      for (var x = 0.0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(x + 4, y), grid);
      }
    }
    final slot = size.width / values.length;
    final w = (slot * 0.6).clamp(2.0, 10.0);
    for (var i = 0; i < values.length; i++) {
      final h = values[i] <= 0
          ? 0.0
          : (values[i] / max * size.height).clamp(3.0, size.height);
      if (h == 0) continue;
      final x = slot * i + (slot - w) / 2;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, size.height - h, w, h),
          topLeft: Radius.circular(w / 2),
          topRight: Radius.circular(w / 2),
        ),
        Paint()
          ..color = i == selected ? AppColors.primary : const Color(0xFFD8E3DC),
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.values != values || old.selected != selected || old.max != max;
}

// ---------------------------------------------------------------- lists

class _RankCard extends StatelessWidget {
  const _RankCard({required this.rows});
  final List<(String, String?, String)> rows;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x2,
      ),
      child: Column(
        children: [
          for (final (i, (name, sub, amount)) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.hairline),
            _RankRow(rank: i + 1, name: name, sub: sub, amount: amount),
          ],
        ],
      ),
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.rank,
    required this.name,
    required this.sub,
    required this.amount,
  });

  final int rank;
  final String name;
  final String? sub;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final first = rank == 1;
    // Large text: the amount goes under the name, which keeps the width.
    final large = isLargeText(context);
    final amountText = Text(
      amount,
      style: AppText.label.copyWith(
        color: AppColors.fg,
        fontFeatures: AppText.tabular,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.x3),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: first ? AppColors.secondarySubtle : AppColors.panel,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$rank',
              style: AppText.caption.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: first
                    ? AppColors.secondaryStrong
                    : AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: large ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
                if (sub != null)
                  Text(sub!, style: AppText.caption.copyWith(fontSize: 12)),
                if (large) amountText,
              ],
            ),
          ),
          if (!large) ...[const SizedBox(width: Space.x2), amountText],
        ],
      ),
    );
  }
}

class _LaggingCard extends StatelessWidget {
  const _LaggingCard({required this.rows});
  final List<LaggingSo> rows;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x2,
      ),
      child: Column(
        children: [
          for (final (i, s) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.name,
                      maxLines: isLargeText(context) ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong,
                    ),
                  ),
                  StatusPill(
                    label: s.secondaryPct == null
                        ? 'No target'
                        : fmt.percent(s.secondaryPct),
                    tone: targetTone(s.secondaryPct),
                  ),
                ],
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x2),
            child: Text(
              'Lowest secondary target achievement this month.',
              style: AppText.caption.copyWith(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductsCard extends StatefulWidget {
  const _ProductsCard({required this.d});
  final ManagementDashboard d;

  @override
  State<_ProductsCard> createState() => _ProductsCardState();
}

class _ProductsCardState extends State<_ProductsCard> {
  bool _slow = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final rows = _slow ? d.bottomProducts : d.topProducts;
    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: Space.x2,
            runSpacing: Space.x2,
            children: [
              PillChip(
                label: 'Best sellers',
                selected: !_slow,
                onTap: () => setState(() => _slow = false),
              ),
              PillChip(
                label: 'Slow movers',
                selected: _slow,
                onTap: () => setState(() => _slow = true),
              ),
            ],
          ),
          const SizedBox(height: Space.x2),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x4),
              child: Text(
                'Nothing to show for this month.',
                style: AppText.body.copyWith(color: AppColors.textSecondary),
              ),
            ),
          for (final (i, p) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.x3),
              child: AdaptiveTrailing(
                main: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: isLargeText(context) ? 3 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong,
                    ),
                    Text(
                      [
                        '${fmt.number(p.unitsSold)} ${p.unit}'.trim(),
                        ?p.category,
                      ].join(' · '),
                      maxLines: isLargeText(context) ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(fontSize: 12),
                    ),
                  ],
                ),
                trailing: Text(
                  fmt.money(p.salesValue),
                  style: AppText.label.copyWith(
                    color: AppColors.fg,
                    fontFeatures: AppText.tabular,
                  ),
                ),
              ),
            ),
          ],
          if (_slow && d.unsoldProducts > 0)
            Text(
              d.unsoldProducts == 1
                  ? '1 active product has no sales this month.'
                  : '${fmt.number(d.unsoldProducts)} active products have no sales this month.',
              style: AppText.caption.copyWith(fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        children: [
          const IconCircle(
            icon: AppIcons.warning,
            color: AppColors.danger,
            background: AppColors.dangerTint,
          ),
          const SizedBox(height: Space.x3),
          Text(
            "Couldn't load the dashboard",
            style: AppText.cardTitle,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Space.x1),
          Text(message, style: AppText.caption, textAlign: TextAlign.center),
          const SizedBox(height: Space.x4),
          OutlinedButton.icon(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
            icon: const Icon(AppIcons.refresh, size: Sizes.icon),
            label: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}
