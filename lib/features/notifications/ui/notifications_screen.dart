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
import '../data/notifications.dart';

/// The in-app inbox (design guide §13.15): unread rows have a red dot and
/// a white background; tapping marks one read and opens what it's about.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _State();
}

class _State extends ConsumerState<NotificationsScreen> {
  final _rows = <AppNotification>[];
  int _total = 0;
  bool _loaded = false;
  bool _loading = false;
  bool _unreadOnly = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  NotificationsRepository get _repo =>
      ref.read(notificationsRepositoryProvider);

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = reset
          ? 1
          : _rows.length ~/ NotificationsRepository.pageSize + 1;
      final p = await _repo.page(page, unreadOnly: _unreadOnly);
      if (!mounted) return;
      setState(() {
        if (reset) _rows.clear();
        _rows.addAll(p.rows);
        _total = p.total;
        _loaded = true;
      });
      // The list is fresh: bring the bell's count in line with it.
      if (reset) ref.invalidate(unreadCountProvider);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _markAll() async {
    try {
      final n = await _repo.markAllRead();
      if (!mounted) return;
      final now = DateTime.now().toUtc();
      setState(() {
        for (var i = 0; i < _rows.length; i++) {
          _rows[i] = _rows[i].read(now);
        }
        if (_unreadOnly) {
          _rows.clear();
          _total = 0;
        }
      });
      ref.invalidate(unreadCountProvider);
      _toast(n == 1 ? '1 marked as read' : '$n marked as read');
    } catch (e) {
      if (mounted) _toast(friendlyError(e));
    }
  }

  Future<void> _open(AppNotification n) async {
    if (n.unread) {
      final i = _rows.indexWhere((r) => r.id == n.id);
      if (i >= 0) setState(() => _rows[i] = n.read(DateTime.now().toUtc()));
      // Not waited on: opening shouldn't hang on the network. A failure
      // leaves it unread on the server, and the next load shows that.
      _repo
          .markRead(n.id)
          .then((_) => ref.invalidate(unreadCountProvider), onError: (_) {});
    }
    final session = ref.read(sessionProvider);
    if (session is! SignedIn) return;
    final target = targetOf(
      n,
      can: session.me.can,
      targets: (m) => m == null ? Routes.targets : Routes.targetsFor(m),
      approvals: Routes.approvals,
      fieldAlert: Routes.fieldAlert,
      announcement: Routes.announcement,
      attendance: Routes.attendanceOn,
      user: Routes.user,
      leave: Routes.leaveRequest,
    );
    switch (target) {
      case OpenRoute(:final path):
        await context.push(path);
      case ShowText():
        await showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          backgroundColor: AppColors.bg,
          builder: (c) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x6,
                0,
                Space.x6,
                Space.x6,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(n.title, style: AppText.headline),
                  const SizedBox(height: Space.x1),
                  Text(fmt.dateTime(n.createdAt), style: AppText.caption),
                  const SizedBox(height: Space.x4),
                  // Plain text with its line breaks (never HTML).
                  Text(n.body, style: AppText.body),
                ],
              ),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final anyUnread = _rows.any((r) => r.unread);
    final markAll = TextButton(
      onPressed: anyUnread ? _markAll : null,
      child: const Text('Mark all read'),
    );
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(
              title: 'Notifications',
              // At large text the title needs the room: the button moves
              // to the chips row.
              trailing: isLargeText(context) ? null : markAll,
            ),
            SizedBox(
              height: Sizes.touchTarget,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                children: [
                  PillChip(
                    label: 'All',
                    selected: !_unreadOnly,
                    onTap: () {
                      if (!_unreadOnly) return;
                      setState(() => _unreadOnly = false);
                      _loading = false;
                      _load(reset: true);
                    },
                  ),
                  const SizedBox(width: Space.x2),
                  PillChip(
                    label: 'Unread',
                    selected: _unreadOnly,
                    onTap: () {
                      if (_unreadOnly) return;
                      setState(() => _unreadOnly = true);
                      _loading = false;
                      _load(reset: true);
                    },
                  ),
                  if (isLargeText(context)) ...[
                    const SizedBox(width: Space.x2),
                    markAll,
                  ],
                ],
              ),
            ),
            const SizedBox(height: Space.x2),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () => _load(reset: true),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    pad.bottom + Space.x8,
                  ),
                  children: [
                    if (!_loaded && _error != null)
                      _Message(
                        icon: AppIcons.warning,
                        title: "Couldn't load notifications",
                        body: friendlyError(_error!),
                        onRetry: () => _load(reset: true),
                      )
                    else if (!_loaded)
                      const Padding(
                        padding: EdgeInsets.all(Space.x12),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: AppColors.primary,
                          ),
                        ),
                      )
                    else if (_rows.isEmpty)
                      _Message(
                        icon: AppIcons.notifications,
                        title: _unreadOnly
                            ? 'All caught up'
                            : 'No notifications yet',
                        body: _unreadOnly
                            ? 'You have read everything.'
                            : 'New targets, announcements and alerts appear here.',
                      )
                    else
                      SoftCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (final (i, n) in _rows.indexed) ...[
                              if (i > 0)
                                const Divider(
                                  height: 1,
                                  color: AppColors.hairline,
                                ),
                              _Row(n: n, onTap: () => _open(n)),
                            ],
                          ],
                        ),
                      ),
                    if (_loaded && _rows.length < _total)
                      Padding(
                        padding: const EdgeInsets.only(top: Space.x4),
                        child: Center(
                          child: OutlinedButton(
                            onPressed: _loading ? null : _load,
                            style: OutlinedButton.styleFrom(
                              shape: const StadiumBorder(),
                            ),
                            child: Text(_loading ? 'Loading…' : 'Load more'),
                          ),
                        ),
                      ),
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

IconData _iconFor(String type) => switch (type) {
  'target_assigned' => AppIcons.targets,
  'announcement' => AppIcons.announcements,
  'user_pending_approval' ||
  'user_approved' ||
  'super_admin_created' => AppIcons.users,
  'field_alert_buzzer' || 'field_alert_info' => AppIcons.alarm,
  'field_alert_resolved' => AppIcons.check,
  'checkout_request_submitted' ||
  'checkout_request_approved' ||
  'checkout_request_rejected' => AppIcons.attendance,
  'leave_submitted' ||
  'leave_approved' ||
  'leave_rejected' => AppIcons.leave,
  _ => AppIcons.notifications,
};

class _Row extends StatelessWidget {
  const _Row({required this.n, required this.onTap});
  final AppNotification n;
  final VoidCallback onTap;

  TextStyle get _titleStyle => n.unread
      ? AppText.bodyStrong
      : AppText.body.copyWith(color: AppColors.text);

  /// Large text: full width, date under the text, unread dot by the title.
  Widget _large(Widget dot, Widget when) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          if (n.unread) ...[dot, const SizedBox(width: Space.x2)],
          Expanded(
            child: Text(
              n.title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: _titleStyle,
            ),
          ),
        ],
      ),
      if (n.body.isNotEmpty)
        Text(
          n.body,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: AppText.caption,
        ),
      const SizedBox(height: Space.x1),
      when,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final when = Text(
      fmt.relative(n.createdAt),
      style: AppText.caption.copyWith(fontSize: 12),
    );
    final dot = Container(
      width: 8,
      height: 8,
      decoration: const BoxDecoration(
        color: AppColors.alert,
        shape: BoxShape.circle,
      ),
    );
    return Semantics(
      button: true,
      label:
          '${n.unread ? 'Unread. ' : ''}${n.title}. ${n.body}. ${fmt.relative(n.createdAt)}',
      excludeSemantics: true,
      child: Material(
        color: n.unread ? AppColors.surface : AppColors.panel,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Space.x4),
            child: isLargeText(context)
                ? _large(dot, when)
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconCircle(
                        icon: _iconFor(n.type),
                        size: 40,
                        background: n.unread
                            ? AppColors.secondarySubtle
                            : AppColors.surface,
                      ),
                      const SizedBox(width: Space.x3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              n.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: _titleStyle,
                            ),
                            if (n.body.isNotEmpty)
                              Text(
                                n.body,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.caption,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.x2),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          when,
                          if (n.unread) ...[
                            const SizedBox(height: Space.x2),
                            dot,
                          ],
                        ],
                      ),
                    ],
                  ),
          ),
        ),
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
    final bad = onRetry != null;
    return SoftCard(
      child: Column(
        children: [
          IconCircle(
            icon: icon,
            color: bad ? AppColors.danger : AppColors.mutedFg,
            background: bad ? AppColors.dangerTint : AppColors.muted,
          ),
          const SizedBox(height: Space.x3),
          Text(title, style: AppText.cardTitle, textAlign: TextAlign.center),
          const SizedBox(height: Space.x1),
          Text(body, style: AppText.caption, textAlign: TextAlign.center),
          if (bad) ...[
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

/// The bell for the Home headers: a red dot when something is unread.
/// Re-reads the count when the app comes back and after the inbox closes.
class NotificationBell extends ConsumerStatefulWidget {
  const NotificationBell({super.key});

  @override
  ConsumerState<NotificationBell> createState() => _BellState();
}

class _BellState extends ConsumerState<NotificationBell>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) ref.invalidate(unreadCountProvider);
  }

  @override
  Widget build(BuildContext context) {
    final count = ref.watch(unreadCountProvider).value ?? 0;
    return CircleIconButton(
      icon: AppIcons.notifications,
      tooltip: count == 0
          ? 'Notifications'
          : count == 1
          ? 'Notifications, 1 unread'
          : 'Notifications, $count unread',
      dot: count > 0,
      onPressed: () async {
        await context.push(Routes.notifications);
        ref.invalidate(unreadCountProvider);
      },
    );
  }
}
