import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../attendance/data/attendance_models.dart' show shiftMonth;
import '../../auth/session_controller.dart';
import '../../home/so_dashboard.dart' show TargetLine, outboxSummaryProvider;
import '../data/targets.dart';

/// Targets (docs/api/targets.md "App implementation"): read-only, never an
/// edit control. An SO sees their own three targets; a manager sees the
/// team's sum and each SO below them, lowest secondary % first.
class TargetsScreen extends ConsumerStatefulWidget {
  const TargetsScreen({super.key, this.month});

  /// YYYY-MM to open at (e.g. from a "Targets set" notification); the
  /// current month when null, malformed or past next month.
  final String? month;

  @override
  ConsumerState<TargetsScreen> createState() => _TargetsScreenState();
}

class _TargetsScreenState extends ConsumerState<TargetsScreen> {
  late String _month = _start();

  String _start() {
    final now = fmt.apiMonth(DateTime.now());
    final m = widget.month;
    if (m == null || !RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(m)) {
      return now;
    }
    // Same-width YYYY-MM strings compare as dates.
    return m.compareTo(shiftMonth(now, 1)) > 0 ? now : m;
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final now = fmt.apiMonth(DateTime.now());
    // Targets are often set ahead: one month forward is allowed.
    final last = shiftMonth(now, 1);

    // An invoice reached the server: achievement moved.
    ref.listen(outboxSummaryProvider, (prev, next) {
      final a = prev?.value, b = next.value;
      if (a != null &&
          b != null &&
          b.pending + b.failed < a.pending + a.failed) {
        ref.invalidate(myTargetsProvider(_month));
        ref.invalidate(teamTargetsProvider(_month));
      }
    });

    final mine = ref.watch(myTargetsProvider(_month));
    final team = ref.watch(teamTargetsProvider(_month));
    final others = [
      for (final t in team.value?.data ?? const <Targets>[])
        if (t.soId != me.id) t,
    ];
    final isManager = others.isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Targets'),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () {
                  ref.invalidate(teamTargetsProvider(_month));
                  return ref.refresh(myTargetsProvider(_month).future);
                },
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    MediaQuery.paddingOf(context).bottom + Space.x8,
                  ),
                  children: [
                    Row(
                      children: [
                        CircleIconButton(
                          icon: AppIcons.backIos,
                          tooltip: 'Previous month',
                          onPressed: () =>
                              setState(() => _month = shiftMonth(_month, -1)),
                        ),
                        Expanded(
                          child: Text(
                            fmt.month(_month),
                            textAlign: TextAlign.center,
                            style: AppText.headline,
                          ),
                        ),
                        if (_month == last)
                          const SizedBox(width: Sizes.circleButton)
                        else
                          CircleIconButton(
                            icon: AppIcons.chevronRight,
                            tooltip: 'Next month',
                            onPressed: () =>
                                setState(() => _month = shiftMonth(_month, 1)),
                          ),
                      ],
                    ),
                    const SizedBox(height: Space.x4),
                    switch (mine) {
                      AsyncData(:final value) => _Mine(
                        saved: value,
                        title: isManager
                            ? "Your team's targets"
                            : 'Your targets',
                        teamSize: isManager ? others.length : null,
                      ),
                      AsyncError(:final error) => _Error(
                        message: friendlyError(error),
                        onRetry: () =>
                            ref.invalidate(myTargetsProvider(_month)),
                      ),
                      _ => const Padding(
                        padding: EdgeInsets.all(Space.x12),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    },
                    if (isManager) ...[
                      SectionHeader(
                        title: 'Sales Officers',
                        action: 'Lowest secondary first',
                      ),
                      for (final t in sortTeam(others)) ...[
                        _SoRow(t: t),
                        const SizedBox(height: Space.x3),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Mine extends StatelessWidget {
  const _Mine({required this.saved, required this.title, this.teamSize});
  final Saved<Targets> saved;
  final String title;
  final int? teamSize;

  @override
  Widget build(BuildContext context) {
    final t = saved.data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (saved.savedAt != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x2),
            child: Text(
              'Offline · saved ${fmt.relative(saved.savedAt)}',
              style: AppText.caption,
              textAlign: TextAlign.center,
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(left: Space.x1, bottom: Space.x2),
          child: Text(title, style: AppText.cardTitle),
        ),
        if (!t.isSet)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x3),
            child: SoftCard(
              color: AppColors.panel,
              padding: const EdgeInsets.all(Space.x4),
              child: Text(
                'No targets set for ${fmt.month(t.month)} yet. What you have achieved so far is below.',
                style: AppText.body.copyWith(color: AppColors.textSecondary),
              ),
            ),
          ),
        _TargetCard(
          label: 'Primary',
          line: t.primary,
          icon: AppIcons.primarySales,
        ),
        const SizedBox(height: Space.x3),
        _TargetCard(
          label: 'Secondary',
          line: t.secondary,
          icon: AppIcons.invoices,
        ),
        const SizedBox(height: Space.x3),
        _TargetCard(
          label: 'Collection',
          line: t.collection,
          icon: AppIcons.collections,
        ),
        if (t.updatedAt != null || teamSize != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.x3),
            child: Text(
              [
                if (teamSize != null)
                  'Sum of $teamSize Sales Officer${teamSize == 1 ? '' : 's'}',
                if (t.updatedAt != null) 'Last set ${fmt.date(t.updatedAt)}',
              ].join(' · '),
              style: AppText.caption,
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}

class _TargetCard extends StatelessWidget {
  const _TargetCard({
    required this.label,
    required this.line,
    required this.icon,
  });

  final String label;
  final TargetLine line;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tone = targetTone(line.pct);
    final pct = line.pct == null ? '—' : fmt.percent(line.pct);
    final over =
        (double.tryParse(line.remaining) ?? 0) <= 0 && line.pct != null;
    return Semantics(
      label:
          '$label: $pct, ${fmt.money(line.achieved)} of ${fmt.money(line.target)}, ${fmt.money(line.remaining)} to go',
      excludeSemantics: true,
      child: SoftCard(
        padding: const EdgeInsets.all(Space.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconCircle(icon: icon, size: 40),
                const SizedBox(width: Space.x3),
                Expanded(child: Text(label, style: AppText.cardTitle)),
                StatusPill(label: pct, tone: tone),
              ],
            ),
            const SizedBox(height: Space.x4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                fmt.money(line.achieved),
                style: AppText.figureM.copyWith(fontSize: 26),
              ),
            ),
            if (line.pct != null)
              Text(
                'of ${fmt.money(line.target)}',
                style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
              ),
            const SizedBox(height: Space.x3),
            ThinProgress(value: line.fraction, color: tone.fg, height: 8),
            const SizedBox(height: Space.x2),
            Text(
              line.pct == null
                  ? 'No target'
                  : over
                  ? 'Target reached'
                  : '${fmt.money(line.remaining)} to go',
              style: AppText.caption.copyWith(
                fontFeatures: AppText.tabular,
                color: over ? AppColors.success : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One SO in a manager's list: the secondary bar, and all three on tap.
class _SoRow extends StatelessWidget {
  const _SoRow({required this.t});
  final Targets t;

  @override
  Widget build(BuildContext context) {
    final tone = targetTone(t.secondary.pct);
    return SoftCard(
      onTap: () => _showSo(context, t),
      semanticLabel:
          '${t.soName}, secondary ${t.secondary.pct == null ? 'no target' : fmt.percent(t.secondary.pct)}',
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t.soName,
                  style: AppText.bodyStrong,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!t.isSet)
                const StatusPill(label: 'Not set', tone: StatusTone.neutral)
              else
                StatusPill(
                  label: t.secondary.pct == null
                      ? '—'
                      : fmt.percent(t.secondary.pct),
                  tone: tone,
                ),
            ],
          ),
          const SizedBox(height: Space.x2),
          ThinProgress(value: t.secondary.fraction, color: tone.fg),
          const SizedBox(height: 6),
          Text(
            'Secondary ${fmt.money(t.secondary.achieved)} of ${fmt.money(t.secondary.target)}',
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

Future<void> _showSo(BuildContext context, Targets t) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bg,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t.soName, style: AppText.headline),
              Text(fmt.month(t.month), style: AppText.caption),
              const SizedBox(height: Space.x4),
              _TargetCard(
                label: 'Primary',
                line: t.primary,
                icon: AppIcons.primarySales,
              ),
              const SizedBox(height: Space.x3),
              _TargetCard(
                label: 'Secondary',
                line: t.secondary,
                icon: AppIcons.invoices,
              ),
              const SizedBox(height: Space.x3),
              _TargetCard(
                label: 'Collection',
                line: t.collection,
                icon: AppIcons.collections,
              ),
            ],
          ),
        ),
      ),
    );

class _Error extends StatelessWidget {
  const _Error({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        children: [
          Text(
            "Couldn't load targets",
            style: AppText.cardTitle,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Space.x1),
          Text(message, style: AppText.caption, textAlign: TextAlign.center),
          const SizedBox(height: Space.x3),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}
