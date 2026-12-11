import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/announcements.dart';

/// Announcements I received or sent, newest first (design guide §13.15).
/// People with `announcements.send` get a New button.
class AnnouncementsScreen extends ConsumerStatefulWidget {
  const AnnouncementsScreen({super.key});

  @override
  ConsumerState<AnnouncementsScreen> createState() => _State();
}

class _State extends ConsumerState<AnnouncementsScreen> {
  final _rows = <Announcement>[];
  int _total = 0;
  bool _loaded = false;
  bool _loading = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = reset
          ? 1
          : _rows.length ~/ AnnouncementsRepository.pageSize + 1;
      final p = await ref.read(announcementsRepositoryProvider).page(page);
      if (!mounted) return;
      setState(() {
        if (reset) _rows.clear();
        _rows.addAll(p.rows);
        _total = p.total;
        _loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _compose() async {
    final sent = await context.push<int>(Routes.newAnnouncement);
    if (sent == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            sent == 1 ? 'Sent to 1 person' : 'Sent to $sent people',
          ),
        ),
      );
    _loading = false;
    await _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final canSend = me.can('announcements.send');
    final pad = MediaQuery.paddingOf(context);

    return Scaffold(
      backgroundColor: AppColors.bg,
      floatingActionButton: canSend
          ? FloatingActionButton.extended(
              heroTag: null,
              onPressed: _compose,
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              shape: const StadiumBorder(),
              icon: const Icon(AppIcons.plus),
              label: const Text('New'),
            )
          : null,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Announcements'),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () => _load(reset: true),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    pad.bottom + (canSend ? 96 : Space.x8),
                  ),
                  children: [
                    if (!_loaded && _error != null)
                      _Message(
                        icon: AppIcons.warning,
                        title: "Couldn't load announcements",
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
                      const _Message(
                        icon: AppIcons.announcements,
                        title: 'No announcements yet',
                        body: 'Messages from the office appear here.',
                      )
                    else
                      for (final a in _rows) ...[
                        _Row(
                          a: a,
                          mine: a.sentByMe(me.id),
                          onTap: () => context.push(Routes.announcement(a.id)),
                        ),
                        const SizedBox(height: Space.x3),
                      ],
                    if (_loaded && _rows.length < _total)
                      Center(
                        child: OutlinedButton(
                          onPressed: _loading ? null : _load,
                          style: OutlinedButton.styleFrom(
                            shape: const StadiumBorder(),
                          ),
                          child: Text(_loading ? 'Loading…' : 'Load more'),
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

class _Row extends StatelessWidget {
  const _Row({required this.a, required this.mine, required this.onTap});
  final Announcement a;
  final bool mine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final from = mine ? 'Sent by you' : (a.sentBy?.name ?? 'Office');
    return SoftCard(
      onTap: onTap,
      semanticLabel: '${a.title}. $from, ${fmt.relative(a.createdAt)}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const IconCircle(icon: AppIcons.announcements, size: 40),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
                const SizedBox(height: Space.x1),
                Text(
                  a.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption,
                ),
                const SizedBox(height: Space.x2),
                Row(
                  children: [
                    if (mine) ...[
                      const GoldTag(label: 'Sent'),
                      const SizedBox(width: Space.x2),
                    ],
                    Expanded(
                      child: Text(
                        mine
                            ? fmt.relative(a.createdAt)
                            : '$from · ${fmt.relative(a.createdAt)}',
                        maxLines: isLargeText(context) ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(fontSize: 12),
                      ),
                    ),
                  ],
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

/// One announcement: title, sender and date, then the message as plain
/// text with its line breaks kept. Opened from the list or a notification.
class AnnouncementDetailScreen extends ConsumerWidget {
  const AnnouncementDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final async = ref.watch(announcementProvider(id));
    final pad = MediaQuery.paddingOf(context);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Announcement'),
            Expanded(
              child: switch (async) {
                AsyncData(:final value) => ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    pad.bottom + Space.x8,
                  ),
                  children: [_Detail(a: value, mine: value.sentByMe(me.id))],
                ),
                AsyncError(:final error)
                    when error is ApiException && error.statusCode == 404 =>
                  ListView(
                    padding: const EdgeInsets.all(Space.x4),
                    children: const [
                      // Deleted, or never meant for me: trying again won't help.
                      _Message(
                        icon: AppIcons.announcements,
                        title: "This announcement isn't available",
                        body: 'It may have been removed.',
                      ),
                    ],
                  ),
                AsyncError(:final error) => ListView(
                  padding: const EdgeInsets.all(Space.x4),
                  children: [
                    _Message(
                      icon: AppIcons.warning,
                      title: "Couldn't open this announcement",
                      body: friendlyError(error),
                      onRetry: () => ref.invalidate(announcementProvider(id)),
                    ),
                  ],
                ),
                _ => const Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({required this.a, required this.mine});
  final Announcement a;
  final bool mine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(a.title, style: AppText.headline),
          const SizedBox(height: Space.x2),
          Text(
            mine
                ? 'Sent by you · ${fmt.dateTime(a.createdAt)}'
                : '${a.sentBy?.name ?? 'Office'} · ${fmt.dateTime(a.createdAt)}',
            style: AppText.caption,
          ),
          if (mine) ...[
            const SizedBox(height: Space.x1),
            _AudienceLine(audience: a.audience),
          ],
          const Divider(height: Space.x8, color: AppColors.hairline),
          // Plain text with its line breaks (never HTML).
          SelectableText(a.body, style: AppText.body),
        ],
      ),
    );
  }
}

/// "To: Sales Officer · Dhaka", naming roles and zones the app can load.
class _AudienceLine extends ConsumerWidget {
  const _AudienceLine({required this.audience});
  final Audience audience;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final canRoles = session is SignedIn && session.me.can('users.view');
    final roles = audience.roleIds.isNotEmpty && canRoles
        ? ref.watch(announcementRolesProvider).value ?? const <Named>[]
        : const <Named>[];
    final zones = audience.zoneIds.isNotEmpty
        ? ref.watch(announcementZonesProvider).value ?? const <Named>[]
        : const <Named>[];
    final label = audienceLabel(
      audience,
      roleNames: {for (final r in roles) r.id: r.name},
      zoneNames: {for (final z in zones) z.id: z.name},
    );
    return Text('To: $label', style: AppText.caption);
  }
}
