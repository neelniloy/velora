import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/error_messages.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../auth/models/me.dart';
import '../../auth/session_controller.dart';
import '../../invoices/ui/add_outlet_screen.dart';
import '../data/outlet_queries.dart';

/// The Outlets tab (design guide §13.8): the offline list of outlets with
/// search and, for several distributors, a chip per distributor. Works with
/// no network; pull down to fetch changes.
class OutletsScreen extends ConsumerStatefulWidget {
  const OutletsScreen({super.key});

  @override
  ConsumerState<OutletsScreen> createState() => _OutletsScreenState();
}

class _OutletsScreenState extends ConsumerState<OutletsScreen> {
  String _query = '';
  String? _distributorId; // null = all

  Future<void> _refresh() async {
    try {
      await ref.read(syncEngineProvider).reference.outlets();
      ref.invalidate(outletsUpdatedAtProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final all = ref.watch(allOutletsProvider);
    final outlets = all.value ?? const <OutletRow>[];
    final updatedAt = ref.watch(outletsUpdatedAtProvider).value;

    // Chips only for distributors that have outlets here, when there are
    // several of them.
    final counts = <String, int>{};
    for (final o in outlets) {
      counts[o.distributorId] = (counts[o.distributorId] ?? 0) + 1;
    }
    final chips = [
      for (final d in me.distributors)
        if (counts.containsKey(d.id)) d,
    ];
    if (_distributorId != null && !counts.containsKey(_distributorId)) {
      _distributorId = null;
    }

    final rows = filterOutlets(
      outlets,
      query: _query,
      distributorId: _distributorId,
    );
    final unsynced = rows.where((o) => o.pendingSync).length;
    final canAdd = me.can('outlets.create') && me.distributors.isNotEmpty;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          WarmBackground(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    Space.x5,
                    top + Space.x4,
                    Space.x5,
                    Space.x3,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Outlets',
                          style: AppText.title.copyWith(fontSize: 26),
                        ),
                      ),
                      const SizedBox(height: Space.x4),
                      SearchPill(
                        hint: 'Name, owner, phone or area',
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ],
                  ),
                ),
                if (chips.length > 1)
                  SizedBox(
                    height: Sizes.touchTarget,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: Space.x5),
                      children: [
                        PillChip(
                          label: 'All',
                          count: outlets.length,
                          selected: _distributorId == null,
                          onTap: () => setState(() => _distributorId = null),
                        ),
                        for (final d in chips) ...[
                          const SizedBox(width: Space.x2),
                          PillChip(
                            label: d.name,
                            count: counts[d.id],
                            selected: _distributorId == d.id,
                            onTap: () => setState(() => _distributorId = d.id),
                          ),
                        ],
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x5,
                    Space.x3,
                    Space.x5,
                    Space.x1,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            '${fmt.number(rows.length)} ${rows.length == 1 ? 'outlet' : 'outlets'}',
                            if (unsynced > 0) '$unsynced not synced',
                          ].join(' · '),
                          style: AppText.caption.copyWith(
                            fontFeatures: AppText.tabular,
                          ),
                        ),
                      ),
                      if (updatedAt != null)
                        Text(
                          'Updated ${fmt.relative(updatedAt)}',
                          style: AppText.caption.copyWith(fontSize: 12),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    color: AppColors.primary,
                    onRefresh: _refresh,
                    child: ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        Space.x4,
                        Space.x2,
                        Space.x4,
                        bottom + 96, // clears the add button
                      ),
                      children: [
                        if (!all.hasValue)
                          const Padding(
                            padding: EdgeInsets.all(Space.x12),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: AppColors.primary,
                              ),
                            ),
                          )
                        else if (rows.isEmpty)
                          _Empty(
                            searching: _query.trim().isNotEmpty,
                            neverLoaded: updatedAt == null && outlets.isEmpty,
                            canAdd: canAdd,
                            onAdd: () => addOutletFlow(
                              context,
                              me,
                              distributorId: _distributorId,
                            ),
                          ),
                        for (final o in rows) ...[
                          OutletTile(
                            outlet: o,
                            onTap: () => context.push(Routes.outlet(o.id)),
                          ),
                          const SizedBox(height: Space.x3),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Placed by hand: the floating tab bar sits over a Scaffold FAB.
          if (canAdd)
            Positioned(
              right: Space.x5,
              bottom: bottom + Space.x4,
              child: FloatingActionButton(
                heroTag: null,
                onPressed: () =>
                    addOutletFlow(context, me, distributorId: _distributorId),
                tooltip: 'Add outlet',
                shape: const CircleBorder(),
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.onPrimary,
                child: const Icon(AppIcons.plus),
              ),
            ),
        ],
      ),
    );
  }
}

/// Add an outlet: choose the distributor first when there are several (and
/// none is given), then the add screen. Shows "Outlet added · ABC Traders".
Future<void> addOutletFlow(
  BuildContext context,
  Me me, {
  String? distributorId,
}) async {
  final dists = me.distributors;
  if (dists.isEmpty) return;
  var dist = distributorId == null
      ? null
      : dists.where((d) => d.id == distributorId).firstOrNull;
  if (dist == null && dists.length == 1) dist = dists.single;
  dist ??= await showModalBottomSheet<DistributorRef>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.x6, 0, Space.x6, Space.x2),
            child: Text('Which distributor?', style: AppText.headline),
          ),
          for (final d in dists)
            ListTile(
              minTileHeight: 56,
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.x6),
              leading: const Icon(AppIcons.distributors),
              title: Text(d.name, style: AppText.bodyStrong),
              subtitle: Text(
                [d.zone.name, d.code].where((s) => s.isNotEmpty).join(' · '),
                style: AppText.caption,
              ),
              onTap: () => Navigator.pop(c, d),
            ),
          const SizedBox(height: Space.x4),
        ],
      ),
    ),
  );
  if (dist == null || !context.mounted) return;
  final row = await Navigator.of(context).push<OutletRow>(
    MaterialPageRoute(builder: (_) => AddOutletScreen(distributorId: dist!.id)),
  );
  if (row == null || !context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Outlet added · ${dist.name}')));
}

/// An outlet row: name, area and owner, address, a pin when it has a
/// location, and "Not synced" for one added offline.
class OutletTile extends StatelessWidget {
  const OutletTile({super.key, required this.outlet, required this.onTap});
  final OutletRow outlet;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final o = outlet;
    final sub = [
      o.areaName,
      o.ownerName,
    ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    final located = o.lat != null && o.lng != null;
    return SoftCard(
      onTap: onTap,
      semanticLabel: [
        o.name,
        if (sub.isNotEmpty) sub,
        if (located) 'has a location',
        if (o.pendingSync) 'not synced',
      ].join(', '),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x3,
      ),
      child: Row(
        children: [
          if (!isLargeText(context)) ...[
            const IconCircle(icon: AppIcons.outlets, size: 40),
            const SizedBox(width: Space.x3),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  o.name,
                  maxLines: isLargeText(context) ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    maxLines: isLargeText(context) ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption,
                  ),
                if (o.address != null && o.address!.isNotEmpty)
                  Text(
                    o.address!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(fontSize: 12),
                  ),
              ],
            ),
          ),
          if (o.pendingSync) ...[
            const SizedBox(width: Space.x2),
            const StatusPill(
              label: 'Not synced',
              tone: StatusTone.warning,
              icon: AppIcons.syncPending,
            ),
          ] else if (located) ...[
            const SizedBox(width: Space.x2),
            const Icon(
              AppIcons.field,
              size: Sizes.iconSm,
              color: AppColors.primary,
            ),
          ],
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.searching,
    required this.neverLoaded,
    required this.canAdd,
    required this.onAdd,
  });

  final bool searching;
  final bool neverLoaded;
  final bool canAdd;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final (title, body) = searching
        ? (
            'No outlet matches',
            'Check the spelling, or add it as a new outlet.',
          )
        : neverLoaded
        ? (
            'Outlets not downloaded yet',
            'Connect to the internet and pull down to load them.',
          )
        : ('No outlets yet', 'Outlets you add appear here.');
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x8,
      ),
      child: Column(
        children: [
          const IconCircle(
            icon: AppIcons.outlets,
            size: 64,
            color: AppColors.mutedFg,
            background: AppColors.muted,
          ),
          const SizedBox(height: Space.x4),
          Text(title, style: AppText.headline, textAlign: TextAlign.center),
          const SizedBox(height: Space.x1),
          Text(body, style: AppText.caption, textAlign: TextAlign.center),
          if (canAdd) ...[
            const SizedBox(height: Space.x4),
            OutlinedButton(
              onPressed: onAdd,
              style: OutlinedButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: const Size(0, Sizes.touchTarget),
              ),
              child: const Text('Add Outlet'),
            ),
          ],
        ],
      ),
    );
  }
}
