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
import '../../../core/widgets/area_map.dart';
import '../../../core/widgets/retry_message.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../../distributors/data/distributors.dart' show DistributorSo;
import '../../territory/ui/assign_so_screen.dart';
import '../data/zones.dart';
import 'zone_edit.dart';

String _plural(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : (many ?? '${one}s')}';

/// "3 areas · 5 distributors".
String zoneFacts(Zone z) => [
  _plural(z.areas.length, 'area'),
  _plural(z.distributorCount, 'distributor'),
].join(' · ');

/// "2 SOs · Boundary drawn".
String areaFacts(Area a) => [
  _plural(a.salesOfficerCount, 'SO'),
  a.hasBoundary ? 'Boundary drawn' : 'No boundary',
].join(' · ');

/// Zones with their areas (`GET /zones?includeInactive=true`): search
/// zones and areas, Active / Inactive / All, a zone opens to its areas, an
/// area opens its boundary and SOs. With `zones.manage` (and a live list):
/// add a zone, and each zone's ⋮ (zone_edit.dart).
class ZonesScreen extends ConsumerStatefulWidget {
  const ZonesScreen({super.key});

  @override
  ConsumerState<ZonesScreen> createState() => _ZonesState();
}

class _ZonesState extends ConsumerState<ZonesScreen> {
  final _searchText = TextEditingController();
  String _search = '';
  bool? _active = true;
  final _open = <String>{};

  @override
  void dispose() {
    _searchText.dispose();
    super.dispose();
  }

  /// The zone with only the areas the search finds: all of them when the
  /// zone itself matches; null when nothing in it does.
  Zone? _filtered(Zone z) {
    if (_active != null && z.isActive != _active) return null;
    if (_search.isEmpty) return z;
    final s = _search.toLowerCase();
    if (z.name.toLowerCase().contains(s) ||
        (z.code ?? '').toLowerCase().contains(s)) {
      return z;
    }
    final areas = [
      for (final a in z.areas)
        if (a.name.toLowerCase().contains(s)) a,
    ];
    if (areas.isEmpty) return null;
    return Zone(
      id: z.id,
      name: z.name,
      code: z.code,
      isActive: z.isActive,
      areas: areas,
      distributorCount: z.distributorCount,
    );
  }

  @override
  Widget build(BuildContext context) {
    final zones = ref.watch(zonesProvider);
    final all = zones.value?.data ?? const <Zone>[];
    final savedAt = zones.value?.savedAt;
    final count = <bool?, int>{
      null: all.length,
      true: all.where((z) => z.isActive).length,
      false: all.where((z) => !z.isActive).length,
    };
    final shown = [for (final z in all) ?_filtered(z)];
    final session = ref.watch(sessionProvider);
    final canManage =
        session is SignedIn &&
        session.me.can('zones.manage') &&
        zones.hasValue &&
        savedAt == null;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(
              title: 'Zones & Areas',
              trailing: canManage ? const AddZoneButton() : null,
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () => ref
                    .refresh(zonesProvider.future)
                    .then((_) {}, onError: (_) {}),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    MediaQuery.paddingOf(context).bottom + Space.x8,
                  ),
                  children: [
                    SearchPill(
                      hint: 'Zone or area',
                      controller: _searchText,
                      onChanged: (t) => setState(() => _search = t.trim()),
                    ),
                    const SizedBox(height: Space.x3),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (v, label) in [
                            (true, 'Active'),
                            (false, 'Inactive'),
                            (null, 'All'),
                          ]) ...[
                            PillChip(
                              label: label,
                              count: zones.hasValue ? count[v] : null,
                              selected: _active == v,
                              onTap: () => setState(() => _active = v),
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
                    if (zones.value == null && zones.hasError)
                      RetryMessage(
                        message: friendlyError(zones.error!),
                        onRetry: () => ref.invalidate(zonesProvider),
                      )
                    else if (zones.value == null)
                      const LoadingBlock()
                    else if (shown.isEmpty)
                      RetryMessage(
                        title: all.isEmpty ? 'No zones yet' : 'No zones found',
                        message: _search.isNotEmpty
                            ? 'Nothing matches "$_search".'
                            : all.isEmpty
                            ? 'No zones have been set up yet.'
                            : 'No ${_active == true ? 'active' : 'inactive'} '
                                  'zones.',
                      )
                    else
                      for (final z in shown) ...[
                        _ZoneCard(
                          z: z,
                          menu: canManage
                              ? ZoneMenu(
                                  zone: all.firstWhere((x) => x.id == z.id),
                                  all: all,
                                )
                              : null,
                          // Searching opens every zone it finds.
                          open: _search.isNotEmpty || _open.contains(z.id),
                          onToggle: () => setState(
                            () => _open.contains(z.id)
                                ? _open.remove(z.id)
                                : _open.add(z.id),
                          ),
                        ),
                        const SizedBox(height: Space.x2),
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

class _ZoneCard extends StatelessWidget {
  const _ZoneCard({
    required this.z,
    required this.open,
    required this.onToggle,
    this.menu,
  });
  final Zone z;
  final Widget? menu;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              onTap: z.areas.isEmpty ? null : onToggle,
              child: Padding(
                padding: const EdgeInsets.all(Space.x5),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: Space.x2,
                            runSpacing: Space.x1,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(z.name, style: AppText.bodyStrong),
                              if (!z.isActive)
                                const StatusPill(
                                  label: 'Inactive',
                                  tone: StatusTone.neutral,
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (z.code != null && z.code!.isNotEmpty) z.code!,
                              zoneFacts(z),
                            ].join(' · '),
                            style: AppText.caption.copyWith(
                              fontFeatures: AppText.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ?menu,
                    if (z.areas.isNotEmpty)
                      AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: reduce
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        child: const Icon(
                          AppIcons.chevronDown,
                          color: AppColors.mutedFg,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (open)
            for (final a in z.areas) ...[
              const Divider(height: 1, indent: Space.x5, endIndent: Space.x5),
              _AreaLine(a: a),
            ],
        ],
      ),
    );
  }
}

class _AreaLine extends StatelessWidget {
  const _AreaLine({required this.a});
  final Area a;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => context.push(Routes.area(a.id)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Sizes.touchTarget),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.x5,
          Space.x3,
          Space.x4,
          Space.x3,
        ),
        child: Row(
          children: [
            Icon(
              a.hasBoundary ? AppIcons.zones : AppIcons.field,
              size: Sizes.iconSm,
              color: AppColors.textTertiary,
            ),
            const SizedBox(width: Space.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: Space.x2,
                    runSpacing: Space.x1,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(a.name, style: AppText.body),
                      if (!a.isActive)
                        const StatusPill(
                          label: 'Inactive',
                          tone: StatusTone.neutral,
                        ),
                    ],
                  ),
                  Text(areaFacts(a), style: AppText.caption),
                ],
              ),
            ),
            const Icon(AppIcons.chevronRight, color: AppColors.mutedFg),
          ],
        ),
      ),
    ),
  );
}

/// One area, from the zones list: its zone, boundary on a map, and the SOs
/// posted to it (`GET /areas/:id/sales-officers`, with
/// `assignments.manage`).
class AreaDetailScreen extends ConsumerWidget {
  const AreaDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zones = ref.watch(zonesProvider);
    Zone? zone;
    Area? area;
    for (final z in zones.value?.data ?? const <Zone>[]) {
      for (final a in z.areas) {
        if (a.id == id) (zone, area) = (z, a);
      }
    }
    final session = ref.watch(sessionProvider);
    final canPostings =
        session is SignedIn && session.me.can('assignments.manage');
    final canManage =
        session is SignedIn &&
        session.me.can('zones.manage') &&
        zones.value?.savedAt == null;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(
              title: 'Area',
              trailing: switch ((zone, area)) {
                (final z?, final a?) when canManage => AreaMenu(
                  zone: z,
                  area: a,
                  all: zones.value!.data,
                ),
                _ => null,
              },
            ),
            Expanded(
              child: switch ((zone, area)) {
                (final z?, final a?) => RefreshIndicator(
                  color: AppColors.primary,
                  onRefresh: () async {
                    if (canPostings) {
                      ref.invalidate(areaSalesOfficersProvider(id));
                    }
                    await ref
                        .refresh(zonesProvider.future)
                        .then((_) {}, onError: (_) {});
                  },
                  child: _AreaBody(z: z, a: a, canPostings: canPostings),
                ),
                _ when zones.value == null && zones.hasError => Center(
                  child: RetryMessage(
                    message: friendlyError(zones.error!),
                    onRetry: () => ref.invalidate(zonesProvider),
                  ),
                ),
                _ when zones.value == null => const LoadingBlock(),
                _ => const Center(
                  child: RetryMessage(
                    message: 'This area is no longer listed.',
                  ),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AreaBody extends ConsumerWidget {
  const _AreaBody({
    required this.z,
    required this.a,
    required this.canPostings,
  });
  final Zone z;
  final Area a;
  final bool canPostings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sos = canPostings ? ref.watch(areaSalesOfficersProvider(a.id)) : null;
    final session = ref.watch(sessionProvider);
    final canSeeUsers = session is SignedIn && session.me.can('users.view');
    return ListView(
      padding: EdgeInsets.fromLTRB(
        Space.x4,
        Space.x2,
        Space.x4,
        MediaQuery.paddingOf(context).bottom + Space.x8,
      ),
      children: [
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: Space.x2,
                runSpacing: Space.x2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    a.name,
                    style: AppText.headline.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (!a.isActive)
                    const StatusPill(
                      label: 'Inactive',
                      tone: StatusTone.neutral,
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                ['Zone ${z.name}', if (!z.isActive) 'inactive'].join(' · '),
                style: AppText.caption,
              ),
              const SizedBox(height: 2),
              Text(
                areaFacts(a),
                style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
              ),
            ],
          ),
        ),
        const SectionHeader(title: 'Boundary'),
        if (a.hasBoundary)
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.cardLg),
            child: SizedBox(
              height: 240,
              child: AreaMap(
                points: a.boundary,
                semanticLabel: 'Map of the ${a.name} boundary',
              ),
            ),
          )
        else
          SoftCard(
            child: Text(
              'No boundary drawn for this area.',
              style: AppText.caption,
            ),
          ),
        if (canPostings) ...[
          const SectionHeader(title: 'Sales officers posted here'),
          ...switch (sos) {
            AsyncValue(value: final v?) when v.data.isEmpty => [
              SoftCard(
                child: Text(
                  'No SO is posted to this area now.',
                  style: AppText.caption,
                ),
              ),
              _PostButton(z: z, a: a, current: v.data),
            ],
            AsyncValue(value: final v?) => [
              if (v.savedAt != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.x2),
                  child: Text(
                    'Offline · saved ${fmt.relative(v.savedAt)}',
                    style: AppText.caption,
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final so in v.data) ...[
                SoftCard(
                  onTap: canSeeUsers
                      ? () => context.push(Routes.user(so.id))
                      : null,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(so.name, style: AppText.bodyStrong),
                            Text(
                              [
                                if (so.phone != null) so.phone!,
                                if (so.startsOn != null)
                                  'since ${fmt.date(so.startsOn)}',
                              ].join(' · '),
                              style: AppText.caption.copyWith(
                                fontFeatures: AppText.tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (v.savedAt == null)
                        PopupMenuButton<void>(
                          tooltip: 'More for ${so.name}',
                          icon: const Icon(
                            AppIcons.more,
                            size: Sizes.iconSm,
                            color: AppColors.textSecondary,
                          ),
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              onTap: () => _endPosting(context, ref, a, so),
                              child: const Text('End posting'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.x2),
              ],
              if (v.savedAt == null) _PostButton(z: z, a: a, current: v.data),
            ],
            AsyncValue(:final error?) => [
              RetryMessage(
                message: friendlyError(error),
                onRetry: () => ref.invalidate(areaSalesOfficersProvider(a.id)),
              ),
            ],
            _ => [const LoadingBlock()],
          },
        ],
      ],
    );
  }
}

/// Post an SO to the area: only while the area and its zone are active.
class _PostButton extends ConsumerWidget {
  const _PostButton({required this.z, required this.a, required this.current});
  final Zone z;
  final Area a;
  final List<DistributorSo> current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!a.isActive || !z.isActive) {
      return Padding(
        padding: const EdgeInsets.only(top: Space.x2),
        child: Text(
          'Inactive: nobody can be posted here.',
          style: AppText.caption,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: Space.x2),
      child: OutlinedButton.icon(
        onPressed: () async {
          final repo = ref.read(zonesRepositoryProvider);
          final done = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => AssignSoScreen(
                to: AssignTo.area,
                placeName: a.name,
                currentIds: {for (final s in current) s.id},
                assign: (soId, startsOn) => repo.postSo(a.id, soId, startsOn),
              ),
            ),
          );
          if (done != true || !context.mounted) return;
          ref
            ..invalidate(areaSalesOfficersProvider(a.id))
            ..invalidate(zonesProvider);
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text('SO posted to ${a.name}')));
        },
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          minimumSize: const Size.fromHeight(Sizes.touchTarget),
          side: const BorderSide(color: AppColors.borderStrong),
          foregroundColor: AppColors.fg,
        ),
        icon: const Icon(AppIcons.plus, size: Sizes.iconSm),
        label: const Text('Post SO'),
      ),
    );
  }
}

Future<void> _endPosting(
  BuildContext context,
  WidgetRef ref,
  Area a,
  DistributorSo so,
) async {
  final ok =
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('End ${so.name}’s posting?'),
          content: Text(
            '${so.name} is no longer posted to ${a.name} from today: leaving '
            'it no longer raises a zone-exit alert, unless it is one of their '
            'other areas.\n\nThe history is kept.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              child: const Text('End posting'),
            ),
          ],
        ),
      ) ??
      false;
  if (!ok || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  try {
    await ref.read(zonesRepositoryProvider).endPosting(a.id, so.id);
    messenger.showSnackBar(
      SnackBar(content: Text('${so.name} is no longer posted to ${a.name}')),
    );
  } on ApiException catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          e.code == 'NOT_FOUND'
              ? '${so.name} is no longer posted to ${a.name}.'
              : 'Not ended. ${friendlyError(e)}',
        ),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Not ended. ${friendlyError(e)}')),
    );
  }
  ref
    ..invalidate(areaSalesOfficersProvider(a.id))
    ..invalidate(zonesProvider);
}
