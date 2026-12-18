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
import '../../auth/session_controller.dart';
import '../data/approvals.dart';
import '../data/user_detail.dart';
import '../data/users_list.dart';
import 'user_photo.dart';
import 'add_user_screen.dart';
import 'user_detail_screen.dart' show userStatus;

/// Everyone the viewer can see (`GET /users`): search by name, phone or
/// employee code, filter by status, tap for details. Read-only; adding and
/// editing people is on the web.
class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

/// Sales Officers: nobody reports to them.
const _lowestLevel = 10;

class _UsersScreenState extends ConsumerState<UsersScreen> {
  final _searchText = TextEditingController();
  Timer? _debounce;
  // Opens on Active: the server keeps many inactive accounts.
  String? _status = 'active';
  String _search = '';

  // Pages after the first, for the current query only.
  final List<UserDetail> _more = [];
  int _nextPage = 2;
  bool _loadingMore = false;
  String? _moreError;

  UsersQuery get _query => (status: _status, search: _search);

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
    ref.invalidate(userCountsProvider(q.search));
    ref.invalidate(pendingCountProvider);
    await ref
        .refresh(usersFirstPageProvider(q).future)
        .then((_) {}, onError: (_) {});
  }

  Future<void> _loadMore() async {
    final q = _query;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final res = await ref.read(usersRepositoryProvider).page(q, _nextPage);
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

  Future<void> _add() async {
    final user = await Navigator.of(context).push<UserDetail>(
      MaterialPageRoute(builder: (_) => const AddUserScreen()),
    );
    if (user == null || !mounted) return;
    if (user.status == 'pending') ref.invalidate(pendingCountProvider);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final q = _query;
    final first = ref.watch(usersFirstPageProvider(q));
    final counts = ref.watch(userCountsProvider(q.search)).value?.data;
    final canApprove = me.can('users.approve');
    final waiting = canApprove ? ref.watch(pendingCountProvider).value : null;
    final savedAt = first.value?.savedAt;

    final chips = <(String?, String)>[
      (null, 'All'),
      ('active', 'Active'),
      ('pending', 'Pending'),
      ('inactive', 'Inactive'),
      if ((counts?.rejected ?? 0) > 0 || _status == 'rejected')
        ('rejected', 'Rejected'),
    ];

    return Scaffold(
      backgroundColor: AppColors.bg,
      floatingActionButton: me.can('users.create')
          ? FloatingActionButton.extended(
              heroTag: null,
              onPressed: _add,
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              shape: const StadiumBorder(),
              icon: const Icon(AppIcons.plus),
              label: const Text('Add'),
            )
          : null,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Users'),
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
                      hint: 'Name, phone or code',
                      controller: _searchText,
                      onChanged: _onSearch,
                    ),
                    const SizedBox(height: Space.x3),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (status, label) in chips) ...[
                            PillChip(
                              label: label,
                              count: counts?.of(status),
                              selected: _status == status,
                              onTap: () => setState(() {
                                _status = status;
                                _resetPaging();
                              }),
                            ),
                            const SizedBox(width: Space.x2),
                          ],
                        ],
                      ),
                    ),
                    if (me.role.level > _lowestLevel) ...[
                      const SizedBox(height: Space.x3),
                      SoftCard(
                        onTap: () => context.push(Routes.user(me.id)),
                        child: Row(
                          children: [
                            const IconCircle(icon: AppIcons.users, size: 40),
                            const SizedBox(width: Space.x3),
                            Expanded(
                              child: Text('My team', style: AppText.body),
                            ),
                            const Icon(
                              AppIcons.chevronRight,
                              size: Sizes.iconSm,
                              color: AppColors.textTertiary,
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (waiting != null && waiting > 0) ...[
                      const SizedBox(height: Space.x3),
                      SoftCard(
                        onTap: () => context.push(Routes.approvals),
                        child: Row(
                          children: [
                            const IconCircle(
                              icon: AppIcons.check,
                              background: AppColors.warningTint,
                              size: 40,
                            ),
                            const SizedBox(width: Space.x3),
                            Expanded(
                              child: Text(
                                waiting == 1
                                    ? '1 person waiting for approval'
                                    : '$waiting people waiting for approval',
                                style: AppText.body,
                              ),
                            ),
                            const Icon(
                              AppIcons.chevronRight,
                              size: Sizes.iconSm,
                              color: AppColors.textTertiary,
                            ),
                          ],
                        ),
                      ),
                    ],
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
                          title: "Couldn't load people",
                          body: friendlyError(error),
                          onRetry: () =>
                              ref.invalidate(usersFirstPageProvider(q)),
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

  List<Widget> _rows(BuildContext context, List<UserDetail> rows, int total) {
    if (rows.isEmpty) {
      return [
        _Message(
          title: 'No one found',
          body: _search.isNotEmpty
              ? 'No one matches "$_search".'
              : 'No one has this status.',
        ),
      ];
    }
    return [
      for (final u in rows) ...[
        _UserRow(user: u, onTap: () => context.push(Routes.user(u.id))),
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

class _UserRow extends StatelessWidget {
  const _UserRow({required this.user, required this.onTap});
  final UserDetail user;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = user;
    final (label, tone) = userStatus(u.status);
    return SoftCard(
      onTap: onTap,
      child: Row(
        children: [
          UserAvatar(name: u.name, avatarUrl: u.avatarUrl, size: 40),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  u.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
                const SizedBox(height: 2),
                Text(
                  [u.roleName, u.phone].where((s) => s.isNotEmpty).join(' · '),
                  style: AppText.caption.copyWith(
                    fontFeatures: AppText.tabular,
                  ),
                ),
                // Active is the usual case; only the others get a pill,
                // under the name so it fits at large text sizes.
                if (u.status != 'active') ...[
                  const SizedBox(height: Space.x1),
                  StatusPill(label: label, tone: tone),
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
        Text(title, style: AppText.headline, textAlign: TextAlign.center),
        const SizedBox(height: Space.x2),
        Text(body, style: AppText.caption, textAlign: TextAlign.center),
        if (onRetry != null) ...[
          const SizedBox(height: Space.x4),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size(0, Sizes.touchTarget),
            ),
            child: const Text('Try again'),
          ),
        ],
      ],
    ),
  );
}
