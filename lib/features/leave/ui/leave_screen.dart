import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/retry_message.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../data/leave.dart';

/// `4/3/2027`, or `4/3/2027 – 5/3/2027`.
String leaveDates(String start, String end) =>
    start == end ? fmt.date(start) : '${fmt.date(start)} – ${fmt.date(end)}';

/// Own leave (docs/api/leave.md "App implementation"): balances for a
/// year, the counts, and the requests. The year at the top is for the
/// whole screen; with "All years" the balances are this year's.
class LeaveScreen extends ConsumerStatefulWidget {
  const LeaveScreen({super.key});

  @override
  ConsumerState<LeaveScreen> createState() => _LeaveScreenState();
}

class _LeaveScreenState extends ConsumerState<LeaveScreen> {
  final int _thisYear = fmt.dhakaNow().year;

  /// Null: all years.
  late int? _year = _thisYear;
  LeaveStatus? _status;

  final List<LeaveApplication> _more = [];
  int _nextPage = 2;
  bool _loadingMore = false;
  String? _moreError;

  String get _yearKey => _year == null ? 'all' : '$_year';
  LeaveFilter get _filter => (year: _yearKey, status: _status);

  void _reset() {
    _more.clear();
    _nextPage = 2;
    _loadingMore = false;
    _moreError = null;
  }

  Future<void> _refresh() async {
    setState(_reset);
    refreshLeave(ref);
    try {
      await ref.read(leaveFirstPageProvider(_filter).future);
    } catch (_) {
      // Shown by the error state below.
    }
  }

  Future<void> _loadMore() async {
    final filter = _filter;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final res = await ref
          .read(leaveRepositoryProvider)
          .mine(filter.year, filter.status, page: _nextPage);
      // Another tab was picked meanwhile: not its rows.
      if (!mounted || filter != _filter) return;
      setState(() {
        _more.addAll(res.data.rows);
        _nextPage++;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || filter != _filter) return;
      setState(() {
        _loadingMore = false;
        _moreError = friendlyError(e);
      });
    }
  }

  Future<void> _open(String route) async {
    await context.push(route);
    // Sent, changed or cancelled there: the older pages may have moved.
    if (mounted) setState(_reset);
  }

  Future<void> _pickYear() async {
    // The app went live in 2026; next year's leave is planned ahead.
    final years = [for (var y = _thisYear + 1; y >= 2026; y--) y];
    final picked = await showModalBottomSheet<(int?,)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bg,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final y in [...years, null])
                ListTile(
                  title: Text(y == null ? 'All years' : '$y'),
                  trailing: y == _year
                      ? const Icon(AppIcons.check, color: AppColors.primary)
                      : null,
                  onTap: () => Navigator.pop(c, (y,)),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _year = picked.$1;
      _reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    final balanceYear = _year ?? _thisYear;
    final balances = ref.watch(leaveBalanceProvider(balanceYear));
    final stats = ref.watch(leaveStatsProvider(_yearKey)).value?.data;
    final first = ref.watch(leaveFirstPageProvider(_filter));
    final savedAt = balances.value?.savedAt ?? first.value?.savedAt;
    final types = balances.value?.data;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Leave'),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: _refresh,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    MediaQuery.paddingOf(context).bottom + Space.x8,
                  ),
                  children: [
                    if (savedAt != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.x2),
                        child: Text(
                          'Offline · saved ${fmt.relative(savedAt)}',
                          style: AppText.caption,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _pickYear,
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, Sizes.touchTarget),
                        ),
                        icon: const Icon(AppIcons.calendar, size: Sizes.icon),
                        label: Text(_year == null ? 'All years' : '$_year'),
                      ),
                    ),
                    const SizedBox(height: Space.x3),
                    ...switch (balances) {
                      AsyncValue(hasValue: true, :final value!) =>
                        value.data.isEmpty
                            ? const [
                                SoftCard(
                                  child: RetryMessage(
                                    message:
                                        "HR hasn't set up any leave types.",
                                  ),
                                ),
                              ]
                            : [
                                _Stats(balances: value.data, stats: stats),
                                const SizedBox(height: Space.x3),
                                for (final b in value.data) ...[
                                  _BalanceCard(
                                    b: b,
                                    onApply: () =>
                                        _open(Routes.newLeave(b.typeId)),
                                  ),
                                  const SizedBox(height: Space.x3),
                                ],
                                if (_year == null)
                                  Text(
                                    'Days are for $_thisYear.',
                                    style: AppText.caption,
                                  ),
                              ],
                      AsyncError(:final error) => [
                        SoftCard(
                          child: RetryMessage(
                            title: "Couldn't load your leave days",
                            message: friendlyError(error),
                            onRetry: () => ref.invalidate(leaveBalanceProvider),
                          ),
                        ),
                      ],
                      _ => const [LoadingBlock()],
                    },
                    const SectionHeader(title: 'My requests'),
                    SizedBox(
                      height: Sizes.touchTarget,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final s in [null, ...LeaveStatus.values]) ...[
                            PillChip(
                              label: s?.label ?? 'All',
                              selected: _status == s,
                              onTap: () => setState(() {
                                _status = s;
                                _reset();
                              }),
                            ),
                            const SizedBox(width: Space.x2),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x3),
                    ...switch (first) {
                      AsyncValue(hasValue: true, :final value!) => _rows(
                        value.data,
                      ),
                      AsyncError(:final error) => [
                        RetryMessage(
                          title: "Couldn't load your requests",
                          message: friendlyError(error),
                          onRetry: () => ref.invalidate(leaveFirstPageProvider),
                        ),
                      ],
                      _ => const [LoadingBlock()],
                    },
                  ],
                ),
              ),
            ),
            if (types != null && types.isNotEmpty)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    Space.x3,
                  ),
                  child: AppButton(
                    label: 'Apply for leave',
                    icon: AppIcons.plus,
                    onPressed: () => _open(Routes.newLeave()),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _rows(LeavePage page) {
    final rows = [...page.rows, ..._more];
    if (rows.isEmpty) {
      return [
        RetryMessage(
          message: _status == null
              ? 'No leave requests${_year == null ? '' : ' in $_year'}.'
              : 'No ${_status!.label.toLowerCase()} requests'
                    '${_year == null ? '' : ' in $_year'}.',
        ),
      ];
    }
    return [
      for (final a in rows) ...[
        _RequestRow(a: a, onTap: () => _open(Routes.leaveRequest(a.id))),
        const SizedBox(height: Space.x3),
      ],
      if (_moreError != null)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.x2),
          child: Text(
            _moreError!,
            style: AppText.caption,
            textAlign: TextAlign.center,
          ),
        ),
      if (rows.length < page.total)
        Center(
          child: OutlinedButton(
            onPressed: _loadingMore ? null : _loadMore,
            style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
            child: Text(_loadingMore ? 'Loading…' : 'Show older requests'),
          ),
        ),
    ];
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.balances, required this.stats});
  final List<LeaveBalance> balances;
  final LeaveStats? stats;

  @override
  Widget build(BuildContext context) {
    int sum(int Function(LeaveBalance) f) =>
        balances.fold(0, (a, b) => a + f(b));
    String n(int? v) => v == null ? fmt.dash : '$v';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatTileRow(
          tiles: [
            StatTile(
              label: 'Days left',
              value: n(sum((b) => b.available)),
              highlight: true,
            ),
            StatTile(label: 'Days used', value: n(sum((b) => b.used))),
          ],
        ),
        const SizedBox(height: Space.x2),
        StatTileRow(
          tiles: [
            StatTile(label: 'Waiting', value: n(stats?.pending)),
            StatTile(label: 'Coming up', value: n(stats?.upcoming)),
          ],
        ),
      ],
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.b, required this.onApply});
  final LeaveBalance b;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final none = b.available <= 0;
    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdaptiveTrailing(
            main: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.typeName, style: AppText.cardTitle),
                Text(
                  '${b.available} left',
                  style: AppText.bodyStrong.copyWith(
                    color: none ? AppColors.danger : AppColors.success,
                    fontFeatures: AppText.tabular,
                  ),
                ),
              ],
            ),
            trailing: OutlinedButton(
              onPressed: none ? null : onApply,
              style: OutlinedButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: const Size(0, Sizes.touchTarget),
              ),
              child: Text('Apply', semanticsLabel: 'Apply for ${b.typeName}'),
            ),
          ),
          const SizedBox(height: Space.x3),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.pill),
              child: LinearProgressIndicator(
                value: b.total <= 0 ? 0 : (b.used / b.total).clamp(0, 1),
                minHeight: 8,
                color: AppColors.primary,
                backgroundColor: AppColors.muted,
              ),
            ),
          ),
          const SizedBox(height: Space.x2),
          Text(
            [
              '${b.used} of ${daysText(b.total)} used',
              if (b.pending > 0) '${b.pending} waiting for approval',
            ].join(' · '),
            style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
          ),
        ],
      ),
    );
  }
}

class _RequestRow extends StatelessWidget {
  const _RequestRow({required this.a, required this.onTap});
  final LeaveApplication a;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dates = leaveDates(a.startDate, a.endDate);
    return SoftCard(
      onTap: onTap,
      semanticLabel:
          '${a.typeName}, $dates, ${daysText(a.days)}, ${a.status.label}. '
          'Open request',
      padding: const EdgeInsets.all(Space.x4),
      child: AdaptiveTrailing(
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(a.typeName, style: AppText.bodyStrong),
            Text(
              '$dates · ${daysText(a.days)}',
              style: AppText.caption.copyWith(
                color: AppColors.textSecondary,
                fontFeatures: AppText.tabular,
              ),
            ),
            Text(
              'Applied ${fmt.date(a.createdAt)}',
              style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
            ),
          ],
        ),
        trailing: StatusPill(label: a.status.label, tone: a.status.tone),
      ),
    );
  }
}
