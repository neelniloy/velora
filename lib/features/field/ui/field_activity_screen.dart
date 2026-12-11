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
import '../data/field_alerts.dart';

/// Field Activity (design guide §13.14, `tracking.view`): the field alerts
/// of the user's team, newest first, with Open / period / type filters.
class FieldActivityScreen extends ConsumerStatefulWidget {
  const FieldActivityScreen({super.key});

  @override
  ConsumerState<FieldActivityScreen> createState() => _State();
}

class _State extends ConsumerState<FieldActivityScreen>
    with WidgetsBindingObserver {
  final _rows = <FieldAlert>[];
  int _total = 0;
  bool _loading = false;
  Object? _error;
  AlertFilter? _loaded;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Open alerts' running times move; re-read now and then.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) _reload(quiet: true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _reload(quiet: true);
  }

  Future<void> _reload({bool quiet = false}) =>
      _load(ref.read(alertFilterProvider), reset: true, quiet: quiet);

  Future<void> _load(
    AlertFilter f, {
    bool reset = false,
    bool quiet = false,
  }) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (!quiet) _error = null;
      if (reset && !quiet) _rows.clear();
    });
    try {
      final page = reset ? 1 : _rows.length ~/ FieldRepository.pageSize + 1;
      final p = await ref.read(fieldRepositoryProvider).page(f, page);
      if (!mounted || ref.read(alertFilterProvider) != f) return;
      setState(() {
        if (reset) _rows.clear();
        _rows.addAll(p.rows);
        _total = p.total;
        _loaded = f;
        _error = null;
      });
    } catch (e) {
      if (mounted && !quiet) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _set(AlertFilter f) {
    ref.read(alertFilterProvider.notifier).set(f);
    _loading = false;
    _load(f, reset: true);
  }

  Future<void> _pickType(AlertFilter f) async {
    final picked = await showModalBottomSheet<(AlertType?,)>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x6,
                0,
                Space.x6,
                Space.x2,
              ),
              child: Text('Alert type', style: AppText.headline),
            ),
            for (final (value, label) in [
              (null, 'All types'),
              for (final t in AlertType.values) (t, t.label),
            ])
              ListTile(
                minTileHeight: Sizes.touchTarget,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: Space.x6,
                ),
                title: Text(label, style: AppText.body),
                trailing: f.type == value
                    ? const Icon(AppIcons.check, color: AppColors.primary)
                    : null,
                selected: f.type == value,
                onTap: () => Navigator.pop(c, (value,)),
              ),
            const SizedBox(height: Space.x4),
          ],
        ),
      ),
    );
    if (picked != null) _set(f.copyWith(type: () => picked.$1));
  }

  @override
  Widget build(BuildContext context) {
    final f = ref.watch(alertFilterProvider);
    if (_loaded != f && !_loading && _error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load(f, reset: true);
      });
    }
    final pad = MediaQuery.paddingOf(context);
    final now = DateTime.now();

    return WarmBackground(
      child: RefreshIndicator(
        color: AppColors.primary,
        edgeOffset: pad.top,
        onRefresh: _reload,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            0,
            pad.top + Space.x4,
            0,
            pad.bottom + Space.x6,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.x5),
              child: Text('Field Activity', style: AppText.display),
            ),
            const SizedBox(height: Space.x4),
            SizedBox(
              height: Sizes.touchTarget,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                children: [
                  PillChip(
                    label: 'Open',
                    selected: f.openOnly,
                    onTap: () => _set(f.copyWith(openOnly: !f.openOnly)),
                  ),
                  const SizedBox(width: Space.x2),
                  for (final (d, label) in const [
                    (1, 'Today'),
                    (7, '7 days'),
                    (30, '30 days'),
                  ]) ...[
                    PillChip(
                      label: label,
                      selected: f.days == d,
                      onTap: () => _set(f.copyWith(days: d)),
                    ),
                    const SizedBox(width: Space.x2),
                  ],
                  PillChip(
                    label: f.type == null ? 'All types' : f.type!.label,
                    selected: f.type != null,
                    onTap: () => _pickType(f),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x5,
                Space.x3,
                Space.x5,
                Space.x3,
              ),
              child: Text(
                _loaded == null
                    ? ' '
                    : '${_total == 1 ? '1 alert' : '${fmt.number(_total)} alerts'}'
                          '${f.openOnly ? ' open' : ''} · '
                          '${f.days == 1 ? 'today' : 'last ${f.days} days'}',
                style: AppText.caption,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.x4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_rows.isEmpty && _error != null)
                    _Message(
                      title: "Couldn't load field alerts",
                      body: friendlyError(_error!),
                      onRetry: _reload,
                    )
                  else if (_rows.isEmpty && _loaded == f && !_loading)
                    _Message(
                      title: f.openOnly
                          ? 'No open field alerts'
                          : 'No field alerts',
                      body: f.openOnly
                          ? 'Everyone in your team is answering or moving.'
                          : 'Nothing in this period.',
                    )
                  else if (_rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(Space.x12),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  for (final a in _rows) ...[
                    AlertRow(
                      alert: a,
                      now: now,
                      onTap: () async {
                        await context.push(Routes.fieldAlert(a.id));
                        if (mounted) _reload(quiet: true);
                      },
                    ),
                    const SizedBox(height: Space.x3),
                  ],
                  if (_rows.isNotEmpty && _rows.length < _total)
                    Center(
                      child: OutlinedButton(
                        onPressed: _loading ? null : () => _load(f),
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                        ),
                        child: Text(_loading ? 'Loading…' : 'Load more'),
                      ),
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

IconData alertIcon(AlertType? t) => switch (t) {
  AlertType.signalLost => AppIcons.gpsOff,
  AlertType.zoneExit => AppIcons.zones,
  _ => AppIcons.alarm,
};

class AlertRow extends StatelessWidget {
  const AlertRow({
    super.key,
    required this.alert,
    required this.now,
    required this.onTap,
  });
  final FieldAlert alert;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = alert;
    final lasted = fmt.duration(a.lasted(now));
    final when = fmt.apiDate(a.startedAt) == fmt.apiDate(now)
        ? fmt.time(a.startedAt)
        : '${fmt.shortDate(a.startedAt)}, ${fmt.time(a.startedAt)}';
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(Space.x4),
      semanticLabel:
          '${a.so.name}, ${a.typeLabel}, ${a.open ? 'open for $lasted' : 'lasted $lasted'}, started $when'
          '${a.open && a.currentLevel > 0 ? ', escalated to level ${a.currentLevel}' : ''}',
      child: Row(
        children: [
          if (!isLargeText(context)) ...[
            IconCircle(
              icon: alertIcon(a.type),
              color: a.open ? AppColors.danger : AppColors.textTertiary,
              background: a.open ? AppColors.dangerTint : AppColors.panel,
            ),
            const SizedBox(width: Space.x3),
          ],
          Expanded(
            child: AdaptiveTrailing(
              crossAxisAlignment: CrossAxisAlignment.start,
              main: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.so.name,
                    maxLines: isLargeText(context) ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong,
                  ),
                  Text(
                    [a.typeLabel, ?a.zoneName].join(' · '),
                    maxLines: isLargeText(context) ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    '$when · ${a.open ? 'for' : 'lasted'} $lasted',
                    style: AppText.caption.copyWith(fontSize: 12),
                  ),
                ],
              ),
              trailing: Wrap(
                spacing: Space.x2,
                crossAxisAlignment: isLargeText(context)
                    ? WrapCrossAlignment.center
                    : WrapCrossAlignment.end,
                direction: isLargeText(context)
                    ? Axis.horizontal
                    : Axis.vertical,
                children: [
                  StatusPill(
                    label: a.open ? 'Open' : 'Resolved',
                    tone: a.open ? StatusTone.danger : StatusTone.success,
                  ),
                  if (a.open && a.currentLevel > 0)
                    Text(
                      'Level ${a.currentLevel}',
                      style: AppText.caption.copyWith(
                        fontSize: 12,
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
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
  Widget build(BuildContext context) {
    final bad = onRetry != null;
    return SoftCard(
      child: Column(
        children: [
          IconCircle(
            icon: bad ? AppIcons.warning : AppIcons.field,
            color: bad ? AppColors.danger : AppColors.success,
            background: bad ? AppColors.dangerTint : AppColors.successTint,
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
