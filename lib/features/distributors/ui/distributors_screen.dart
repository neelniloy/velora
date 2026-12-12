import 'dart:async';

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
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../data/distributors.dart';

/// Distributors in the viewer's scope (`GET /distributors`): search by name,
/// code or owner, filter active / inactive, tap for details. Read-only.
class DistributorsScreen extends ConsumerStatefulWidget {
  const DistributorsScreen({super.key});

  @override
  ConsumerState<DistributorsScreen> createState() => _DistributorsState();
}

class _DistributorsState extends ConsumerState<DistributorsScreen> {
  final _searchText = TextEditingController();
  Timer? _debounce;
  bool? _active = true;
  String _search = '';

  final List<Distributor> _more = [];
  int _nextPage = 2;
  bool _loadingMore = false;
  String? _moreError;

  DistributorsQuery get _query => (active: _active, search: _search);

  @override
  void dispose() {
    _debounce?.cancel();
    _searchText.dispose();
    super.dispose();
  }

  void _resetPaging() {
    _more.clear();
    _nextPage = 2;
    _loadingMore = false;
    _moreError = null;
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      final s = text.trim();
      if (!mounted || s == _search) return;
      setState(() {
        _search = s;
        _resetPaging();
      });
    });
  }

  Future<void> _refresh() async {
    final q = _query;
    setState(_resetPaging);
    ref.invalidate(distributorCountsProvider(q.search));
    await ref
        .refresh(distributorsFirstPageProvider(q).future)
        .then((_) {}, onError: (_) {});
  }

  Future<void> _loadMore() async {
    final q = _query;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final res = await ref
          .read(distributorsRepositoryProvider)
          .page(q, _nextPage);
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
    final q = _query;
    final first = ref.watch(distributorsFirstPageProvider(q));
    final counts = ref.watch(distributorCountsProvider(q.search)).value?.data;
    final savedAt = first.value?.savedAt;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Distributors'),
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
                    SearchPill(
                      hint: 'Name, code or owner',
                      controller: _searchText,
                      onChanged: _onSearch,
                    ),
                    const SizedBox(height: Space.x3),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (active, label) in const [
                            (true, 'Active'),
                            (false, 'Inactive'),
                            (null, 'All'),
                          ]) ...[
                            PillChip(
                              label: label,
                              count: counts?.of(active),
                              selected: _active == active,
                              onTap: () => setState(() {
                                _active = active;
                                _resetPaging();
                              }),
                            ),
                            const SizedBox(width: Space.x2),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x3),
                    if (savedAt != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.x2),
                        child: Text(
                          'Offline · saved ${fmt.relative(savedAt)}',
                          style: AppText.caption,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ...switch (first) {
                      AsyncData(:final value) => _rows(context, [
                        ...value.data.rows,
                        ..._more,
                      ], value.data.total),
                      AsyncError(:final error) => [
                        _Message(
                          title: "Couldn't load distributors",
                          body: friendlyError(error),
                          onRetry: () =>
                              ref.invalidate(distributorsFirstPageProvider(q)),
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

  List<Widget> _rows(BuildContext context, List<Distributor> rows, int total) {
    if (rows.isEmpty) {
      return [
        _Message(
          title: 'No distributors found',
          body: _search.isNotEmpty
              ? 'Nothing matches "$_search".'
              : 'No distributors here.',
        ),
      ];
    }
    return [
      for (final d in rows) ...[
        _DistributorRow(
          d: d,
          onTap: () => context.push(Routes.distributor(d.id)),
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
}

class _DistributorRow extends StatelessWidget {
  const _DistributorRow({required this.d, required this.onTap});
  final Distributor d;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sub = [
      d.code,
      d.place,
    ].whereType<String>().where((s) => s.isNotEmpty);
    return SoftCard(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(sub.join(' · '), style: AppText.caption),
                ],
                if (d.outstanding != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Outstanding ${fmt.money(d.outstanding)}',
                    style: AppText.caption.copyWith(
                      fontFeatures: AppText.tabular,
                    ),
                  ),
                ],
                if (!d.isActive) ...[
                  const SizedBox(height: Space.x1),
                  const StatusPill(label: 'Inactive', tone: StatusTone.neutral),
                ],
              ],
            ),
          ),
          const SizedBox(width: Space.x1),
          const Icon(
            AppIcons.chevronRight,
            size: Sizes.iconSm,
            color: AppColors.textTertiary,
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.title, required this.body, this.onRetry});
  final String title;
  final String body;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Space.x8),
    child: Column(
      children: [
        Text(title, style: AppText.bodyStrong, textAlign: TextAlign.center),
        const SizedBox(height: Space.x1),
        Text(body, style: AppText.caption, textAlign: TextAlign.center),
        if (onRetry != null) ...[
          const SizedBox(height: Space.x4),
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
