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
import 'set_targets_screen.dart';

/// Targets (docs/api/targets.md "App implementation"). An SO sees their own
/// three targets, read-only, with no edit control ever; a manager sees the
/// team's sum and each SO below them, lowest secondary % first. With
/// `targets.manage` there's Set targets, and each SO's sheet shows the
/// month's changes and Change targets.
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
    final canSet = me.can('targets.manage') && isManager;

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
                      if (canSet) ...[
                        FilledButton.tonal(
                          onPressed: () => _set(context),
                          style: FilledButton.styleFrom(
                            shape: const StadiumBorder(),
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: Text('Set targets for ${fmt.month(_month)}'),
                        ),
                        const SizedBox(height: Space.x3),
                      ],
                      for (final t in sortTeam(others)) ...[
                        _SoRow(
                          t: t,
                          onTap: () => _showSo(
                            context,
                            t,
                            onChange: canSet
                                ? () => _set(context, soId: t.soId)
                                : null,
                          ),
                        ),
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

extension on _TargetsScreenState {
  Future<void> _set(BuildContext context, {String? soId}) async {
    final month = _month;
    final saved = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => SetTargetsScreen(month: month, soId: soId),
      ),
    );
    if (saved == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved == 1
              ? 'Targets saved for ${fmt.month(month)}'
              : 'Targets saved for $saved Sales Officers',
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
  const _SoRow({required this.t, required this.onTap});
  final Targets t;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = targetTone(t.secondary.pct);
    return SoftCard(
      onTap: onTap,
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

/// [onChange] (with `targets.manage`) adds the month's changes and a
/// Change targets button.
Future<void> _showSo(
  BuildContext context,
  Targets t, {
  VoidCallback? onChange,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: AppColors.bg,
  builder: (sheet) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.soName, style: AppText.headline),
          Text(fmt.month(t.month), style: AppText.caption),
          const SizedBox(height: Space.x4),
          if (onChange != null) ...[
            FilledButton(
              onPressed: () {
                Navigator.pop(sheet);
                onChange();
              },
              style: FilledButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: const Size.fromHeight(48),
              ),
              child: Text(t.isSet ? 'Change targets' : 'Set targets'),
            ),
            const SizedBox(height: Space.x4),
          ],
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
          if (onChange != null) _History(soId: t.soId, month: t.month),
        ],
      ),
    ),
  ),
);

/// Who the SO reports to and every change to this month's targets
/// (`GET /targets/:soId/:month`), newest first.
class _History extends ConsumerWidget {
  const _History({required this.soId, required this.month});
  final String soId;
  final String month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(targetDetailProvider((soId, month)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Changes this month'),
        switch (detail) {
          AsyncData(:final value) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (value.history.isEmpty)
                Text(
                  'No changes made in the app or on the web for this month.',
                  style: AppText.caption,
                ),
              for (final h in value.history) ...[
                _ChangeCard(h: h),
                const SizedBox(height: Space.x3),
              ],
              if (value.chain.isNotEmpty) ...[
                const SizedBox(height: Space.x3),
                Text('Reports to ${value.chain.first}', style: AppText.caption),
              ],
              if (value.distributors.isNotEmpty)
                Text(
                  'Distributors: ${value.distributors.join(', ')}',
                  style: AppText.caption,
                ),
            ],
          ),
          AsyncError(:final error) => Row(
            children: [
              Expanded(
                child: Text(friendlyError(error), style: AppText.caption),
              ),
              TextButton(
                onPressed: () =>
                    ref.invalidate(targetDetailProvider((soId, month))),
                child: const Text('Try again'),
              ),
            ],
          ),
          _ => const LinearProgressIndicator(color: AppColors.primary),
        },
      ],
    );
  }
}

class _ChangeCard extends StatelessWidget {
  const _ChangeCard({required this.h});
  final TargetChange h;

  @override
  Widget build(BuildContext context) {
    final b = h.before, a = h.after;
    final lines = [
      ('Primary', b?.primary, a?.primary),
      ('Secondary', b?.secondary, a?.secondary),
      ('Collection', b?.collection, a?.collection),
    ];
    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            b == null ? 'Set by ${h.actorName}' : 'Changed by ${h.actorName}',
            style: AppText.bodyStrong,
          ),
          Text(fmt.dateTime(h.at), style: AppText.caption),
          const SizedBox(height: Space.x2),
          for (final (label, was, now) in lines)
            // A first set shows all three; a revision only what moved.
            if (b == null ||
                normalizeAmount(was ?? '') != normalizeAmount(now ?? ''))
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  b == null
                      ? '$label ${fmt.money(now)}'
                      : '$label ${fmt.money(was)} → ${fmt.money(now)}',
                  style: AppText.caption.copyWith(
                    color: AppColors.text,
                    fontFeatures: AppText.tabular,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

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
