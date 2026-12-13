import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';

import '../../core/format/format.dart' as fmt;
import '../../core/network/error_messages.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/soft.dart';
import '../attendance/ui/attendance_banner.dart';
import '../auth/models/me.dart';
import '../auth/session_controller.dart';
import '../invoices/data/invoice_models.dart';
import '../invoices/data/invoice_repository.dart';
import 'home_tab.dart';
import 'so_dashboard.dart';
import '../attendance/data/attendance_models.dart' show NextMark;
import '../attendance/data/attendance_repository.dart'
    show todayAttendanceProvider;
import '../tracking/data/tracking_rules.dart';
import '../tracking/tracking_controller.dart';
import '../notifications/ui/notifications_screen.dart';
import '../push/push_controller.dart';
import '../../core/widgets/clock_warning.dart';

/// SO Home (docs/mobile/README.md "SO Home"), in the soft reference style:
/// greeting, status chips, distributor card with the New Invoice action,
/// today's figures, this month's totals and target progress.
class SoHomeScreen extends ConsumerWidget {
  const SoHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final dash = ref.watch(soDashboardProvider);
    // Something left the queue (an invoice reached the server): reload.
    ref.listen(outboxSummaryProvider, (prev, next) {
      final before = prev?.value, after = next.value;
      if (before != null &&
          after != null &&
          after.pending + after.failed < before.pending + before.failed) {
        ref.invalidate(soDashboardProvider);
      }
    });
    final bottom = MediaQuery.paddingOf(context).bottom;

    final top = MediaQuery.paddingOf(context).top;
    return WarmBackground(
      child: Stack(
        children: [
          _scroll(context, ref, me, session.offline, dash, bottom),
          // Keeps scrolled content from running under the status bar icons.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top,
            child: const ColoredBox(color: AppColors.canvasTop),
          ),
        ],
      ),
    );
  }

  Widget _scroll(
    BuildContext context,
    WidgetRef ref,
    Me me,
    bool offline,
    AsyncValue<SoDashboardResult> dash,
    double bottom,
  ) {
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => ref.refresh(soDashboardProvider.future),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          Space.x5,
          MediaQuery.paddingOf(context).top + Space.x4,
          Space.x5,
          bottom + Space.x6,
        ),
        children: [
          _Header(me: me),
          const ClockWarning(padding: EdgeInsets.only(top: Space.x4)),
          const SizedBox(height: Space.x6),
          const _Headline(),
          const SizedBox(height: Space.x4),
          _StatusChips(offline: offline, result: dash.value),
          const SizedBox(height: Space.x5),
          if (me.can('attendance.self')) ...[
            const AttendanceBanner(),
            const SizedBox(height: Space.x4),
          ],
          ...switch (dash) {
            AsyncData(:final value) => _body(context, ref, me, value),
            AsyncError(:final error) => [
              _DistributorCard(me: me, result: null),
              const SizedBox(height: Space.x4),
              _ErrorCard(
                message: friendlyError(error),
                onRetry: () => ref.invalidate(soDashboardProvider),
              ),
            ],
            _ => [
              _DistributorCard(me: me, result: null),
              const Padding(
                padding: EdgeInsets.all(Space.x12),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              ),
            ],
          },
        ],
      ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    WidgetRef ref,
    Me me,
    SoDashboardResult r,
  ) {
    final d = r.data;
    // Today's invoices on the Invoices tab, when the user has it.
    void today() {
      if (!me.can('invoices.view')) return;
      ref
          .read(invoiceFilterProvider.notifier)
          .set(const InvoiceFilter(preset: DatePreset.today));
      ref.read(homeTabProvider.notifier).select('invoices');
    }

    return [
      _DistributorCard(me: me, result: r),
      if (d.openAlerts > 0) ...[
        const SizedBox(height: Space.x4),
        _AlertsCard(count: d.openAlerts),
      ],
      SectionHeader(
        title: "Today's overview",
        action: me.can('invoices.view') ? 'See all' : null,
        onAction: today,
      ),
      AdaptiveRow(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _OverviewCard(
            icon: AppIcons.invoices,
            value: fmt.number(d.todayCount),
            label: d.todayCount == 1 ? 'Invoice' : 'Invoices',
            footer: fmt.date(d.todayDate),
            onTap: today,
          ),
          _OverviewCard(
            icon: AppIcons.collections,
            value: fmt.moneyCompact(d.todayValue),
            label: 'Sales value',
            footer: fmt.money(d.todayValue),
            onTap: today,
          ),
        ],
      ),
      SectionHeader(title: 'This month', action: fmt.month(d.month)),
      _MonthCard(
        d: d,
        onTap: me.can('targets.view')
            ? () => context.push(Routes.targets)
            : null,
      ),
    ];
  }
}

// ------------------------------------------------------------------ header

class _Header extends StatelessWidget {
  const _Header({required this.me});
  final Me me;

  (String, IconData) _greeting() {
    final h = fmt.dhakaNow().hour;
    if (h < 12) return ('Good morning', AppIcons.morning);
    if (h < 17) return ('Good afternoon', AppIcons.morning);
    if (h < 20) return ('Good evening', AppIcons.evening);
    return ('Good night', AppIcons.night);
  }

  String get _initials {
    final parts = me.name.trim().split(RegExp(r'\s+'));
    final a = parts.first.isNotEmpty ? parts.first[0] : '';
    final b = parts.length > 1 && parts.last.isNotEmpty ? parts.last[0] : '';
    return (a + b).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final (greeting, icon) = _greeting();
    return Row(
      children: [
        ExcludeSemantics(
          child: Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            child: Text(
              _initials,
              style: AppText.cardTitle.copyWith(
                color: AppColors.onPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(width: Space.x3),
        Expanded(
          child: Semantics(
            header: true,
            label: '$greeting, ${me.firstName}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 15, color: AppColors.textTertiary),
                    const SizedBox(width: Space.x1),
                    Text(
                      greeting,
                      style: AppText.caption.copyWith(
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
                Text(
                  me.firstName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.title.copyWith(fontSize: 24, height: 1.25),
                ),
              ],
            ),
          ),
        ),
        const NotificationBell(),
      ],
    );
  }
}

class _Headline extends StatelessWidget {
  const _Headline();

  @override
  Widget build(BuildContext context) {
    final style = AppText.display.copyWith(
      fontSize: 30,
      height: 1.2,
      fontWeight: FontWeight.w500,
    );
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: 'Ready to book some\n', style: style),
          TextSpan(
            text: 'orders today?',
            style: style.copyWith(color: AppColors.mutedFg),
          ),
        ],
      ),
    );
  }
}

class _StatusChips extends ConsumerWidget {
  const _StatusChips({required this.offline, required this.result});
  final bool offline;
  final SoDashboardResult? result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outbox = ref.watch(outboxSummaryProvider).value;
    final isOffline = offline || (result?.isCached ?? false);

    final StatusPill sync;
    if (outbox != null && outbox.failed > 0) {
      sync = StatusPill(
        label: '${outbox.failed} failed',
        tone: StatusTone.danger,
        icon: AppIcons.syncFailed,
      );
    } else if (outbox != null && outbox.pending > 0) {
      sync = StatusPill(
        label: '${outbox.pending} pending',
        tone: StatusTone.warning,
        icon: AppIcons.syncPending,
      );
    } else {
      sync = const StatusPill(
        label: 'All synced',
        tone: StatusTone.success,
        icon: AppIcons.syncOk,
      );
    }

    return Wrap(
      spacing: Space.x2,
      runSpacing: Space.x2,
      children: [
        Semantics(
          button: true,
          hint: 'Opens sync status',
          child: InkWell(
            onTap: () => context.push(Routes.outbox),
            borderRadius: BorderRadius.circular(Radii.pill),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: sync,
            ),
          ),
        ),
        if (isOffline)
          const StatusPill(
            label: 'Offline',
            tone: StatusTone.neutral,
            icon: AppIcons.offline,
          ),
        ?_trackingChip(context, ref),
      ],
    );
  }

  /// Field tracking at a glance (overview §5.1 "tracking status chip").
  /// Shown from check-in; tapping opens the tracking screen.
  Widget? _trackingChip(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn || !session.me.tracking.enabled) return null;
    final today = ref.watch(todayAttendanceProvider).value;
    if (today == null || today.next != NextMark.checkOut) return null;
    final t = ref.watch(trackingProvider);
    final phase = workPhase(session.me.tracking, DateTime.now());
    if (phase == WorkPhase.after || phase == WorkPhase.dayOff) return null;

    final StatusPill pill;
    if (!t.running) {
      pill = const StatusPill(
        label: 'Tracking off',
        tone: StatusTone.danger,
        icon: AppIcons.gpsOff,
      );
    } else if (!t.gpsOn) {
      pill = const StatusPill(
        label: 'GPS off',
        tone: StatusTone.danger,
        icon: AppIcons.gpsOff,
      );
    } else if (phase == WorkPhase.before) {
      pill = StatusPill(
        label: 'Tracking from ${fmt.clock(session.me.tracking.workStart)}',
        tone: StatusTone.neutral,
        icon: AppIcons.field,
      );
    } else {
      pill = const StatusPill(
        label: 'Tracking on',
        tone: StatusTone.success,
        icon: AppIcons.field,
      );
    }
    return Semantics(
      button: true,
      hint: 'Opens field tracking',
      child: InkWell(
        onTap: () => context.push(Routes.tracking),
        borderRadius: BorderRadius.circular(Radii.pill),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: pill,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ distributor

class _DistributorCard extends StatelessWidget {
  const _DistributorCard({required this.me, required this.result});
  final Me me;
  final SoDashboardResult? result;

  @override
  Widget build(BuildContext context) {
    // The dashboard's list once loaded; the profile's until then.
    final rows = result != null
        ? [
            for (final d in result!.data.distributors)
              (d.name, d.zoneName, d.code),
          ]
        : [for (final d in me.distributors) (d.name, d.zone.name, d.code)];
    final saved = result?.savedAt;

    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GoldTag(
                label: rows.length > 1
                    ? 'Your distributors'
                    : 'Your distributor',
                icon: AppIcons.distributors,
              ),
              const Spacer(),
              if (saved != null)
                Flexible(
                  child: Text(
                    'Saved ${fmt.relative(saved)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.x4),
          if (rows.isEmpty)
            Text(
              'No distributor assigned yet. Ask your manager.',
              style: AppText.body.copyWith(color: AppColors.textSecondary),
            ),
          for (final (i, (name, zone, code)) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: Space.x3),
            Text(
              name,
              style: AppText.cardTitle.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              [zone, code].where((s) => s.isNotEmpty).join(' · '),
              style: AppText.caption.copyWith(color: AppColors.textTertiary),
            ),
          ],
          const SizedBox(height: Space.x5),
          AdaptiveRow(
            flex: [
              if (me.can('invoices.create')) 3,
              if (me.can('outlets.view')) 2,
            ],
            children: [
              if (me.can('invoices.create'))
                FilledButton.icon(
                  onPressed: () => context.push(Routes.newInvoice),
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, Sizes.buttonLg),
                  ),
                  icon: const Icon(AppIcons.plus, size: Sizes.icon),
                  label: const Text(
                    'New Invoice',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              if (me.can('outlets.view'))
                OutlinedButton(
                  onPressed: () => ProviderScope.containerOf(
                    context,
                  ).read(homeTabProvider.notifier).select('outlets'),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, Sizes.buttonLg),
                    side: const BorderSide(color: AppColors.borderStrong),
                    foregroundColor: AppColors.fg,
                  ),
                  child: const Text('Outlets'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Open field alerts. The server gives the SO only the count, so a tap
/// brings back the SO's own zone-exit alert to answer when the phone still
/// has it, and otherwise says what happens with an open alert.
class _AlertsCard extends ConsumerWidget {
  const _AlertsCard({required this.count});
  final int count;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final shown = await ref.read(pushProvider.notifier).reopenOwnAlert();
    if (shown || !context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bg,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.x6, 0, Space.x6, Space.x6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                count == 1 ? 'Open field alert' : 'Open field alerts',
                style: AppText.headline,
              ),
              const SizedBox(height: Space.x3),
              Text(
                'Your manager has been told. An alert closes by itself when '
                "you're back in your area or your location reaches the "
                'server again, or when your manager answers it.',
                style: AppText.body,
              ),
              const SizedBox(height: Space.x3),
              Text(
                'If the alarm rings, answer it with I\'m working or '
                'Acknowledge. To explain, call your manager.',
                style: AppText.body,
              ),
              const SizedBox(height: Space.x6),
              FilledButton(
                onPressed: () {
                  Navigator.of(c).pop();
                  ref.invalidate(soDashboardProvider);
                },
                child: const Text('OK'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SoftCard(
      color: AppColors.dangerTint,
      padding: const EdgeInsets.all(Space.x4),
      onTap: () => _open(context, ref),
      child: Row(
        children: [
          const IconCircle(
            icon: AppIcons.alarm,
            color: AppColors.danger,
            background: AppColors.surface,
          ),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Text(
              count == 1
                  ? '1 field alert is still open'
                  : '$count field alerts are still open',
              style: AppText.bodyStrong.copyWith(color: AppColors.danger),
            ),
          ),
          const SizedBox(width: Space.x2),
          const Icon(AppIcons.chevronRight, color: AppColors.danger),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- figures

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    required this.icon,
    required this.value,
    required this.label,
    required this.footer,
    required this.onTap,
  });

  final IconData icon;
  final String value;
  final String label;
  final String footer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: onTap,
      semanticLabel: '$label today: $value',
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconCircle(icon: icon),
          const SizedBox(height: Space.x4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: AppText.figureM.copyWith(fontSize: 28),
            ),
          ),
          Text(
            label,
            style: AppText.caption.copyWith(color: AppColors.textTertiary),
          ),
          const SizedBox(height: Space.x3),
          Container(
            padding: const EdgeInsets.fromLTRB(Space.x3, 6, 6, 6),
            decoration: BoxDecoration(
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    footer,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Container(
                  width: 26,
                  height: 26,
                  decoration: const BoxDecoration(
                    color: AppColors.surface,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    AppIcons.arrowUpRight,
                    size: 14,
                    color: AppColors.fg,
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

class _MonthCard extends StatelessWidget {
  const _MonthCard({required this.d, this.onTap});
  final SoDashboard d;

  /// Opens the Targets screen.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = d.targets;
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Space.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatTileRow(
            tiles: [
              StatTile(
                label: 'Primary',
                value: fmt.moneyCompact(d.primarySales),
              ),
              StatTile(
                label: 'Secondary',
                value: fmt.moneyCompact(d.secondarySales),
                highlight: true,
              ),
              StatTile(
                label: 'Collection',
                value: fmt.moneyCompact(d.collection),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.x2,
              Space.x5,
              Space.x2,
              Space.x2,
            ),
            child: t == null || !t.isSet
                ? Text(
                    'No targets set for this month yet.',
                    style: AppText.body.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Target progress', style: AppText.cardTitle),
                      const SizedBox(height: Space.x4),
                      _TargetRow(label: 'Primary', line: t.primary),
                      const SizedBox(height: Space.x4),
                      _TargetRow(label: 'Secondary', line: t.secondary),
                      const SizedBox(height: Space.x4),
                      _TargetRow(label: 'Collection', line: t.collection),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _TargetRow extends StatelessWidget {
  const _TargetRow({required this.label, required this.line});
  final String label;
  final TargetLine line;

  @override
  Widget build(BuildContext context) {
    final pct = line.pct == null ? '—' : fmt.percent(line.pct);
    return Semantics(
      label:
          '$label target: $pct, ${fmt.money(line.achieved)} of ${fmt.money(line.target)}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: AppText.label)),
              Text(
                pct,
                style: AppText.label.copyWith(
                  color: AppColors.fg,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppText.tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.x2),
          ThinProgress(value: line.fraction),
          const SizedBox(height: 6),
          Text(
            '${fmt.money(line.achieved)} of ${fmt.money(line.target)}',
            style: AppText.caption.copyWith(
              fontSize: 12,
              fontFeatures: AppText.tabular,
            ),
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
            "Couldn't load today's figures",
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
