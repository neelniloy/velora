import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/order_repository.dart';
import 'add_outlet_screen.dart';

/// Choose the outlet for an order from the offline list of the chosen
/// distributor, or add a new one. Pops with the chosen [OutletRow].
class OutletPickerScreen extends ConsumerStatefulWidget {
  const OutletPickerScreen({super.key, required this.distributorId});
  final String distributorId;

  @override
  ConsumerState<OutletPickerScreen> createState() => _OutletPickerState();
}

class _OutletPickerState extends ConsumerState<OutletPickerScreen> {
  String _search = '';

  Future<void> _add() async {
    final row = await Navigator.of(context).push<OutletRow>(
      MaterialPageRoute(
        builder: (_) => AddOutletScreen(
          distributorId: widget.distributorId,
          initialName: _search.trim(),
        ),
      ),
    );
    if (row != null && mounted) Navigator.of(context).pop(row);
  }

  @override
  Widget build(BuildContext context) {
    final all =
        ref.watch(outletsProvider(widget.distributorId)).value ?? const [];
    final q = _search.trim().toLowerCase();
    final list = q.isEmpty
        ? all
        : all
              .where(
                (o) =>
                    o.name.toLowerCase().contains(q) ||
                    (o.ownerName?.toLowerCase().contains(q) ?? false) ||
                    (o.phone?.contains(q) ?? false) ||
                    (o.address?.toLowerCase().contains(q) ?? false),
              )
              .toList();
    final bottom = MediaQuery.paddingOf(context).bottom;
    final session = ref.watch(sessionProvider);
    final canAdd = session is SignedIn && session.me.can('outlets.create');

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Choose outlet'),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x4,
                Space.x2,
                Space.x4,
                Space.x3,
              ),
              child: SearchPill(
                hint: 'Name, owner or phone',
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(Space.x8),
                      child: Column(
                        children: [
                          const IconCircle(
                            icon: AppIcons.outlets,
                            color: AppColors.mutedFg,
                            background: AppColors.panel,
                            size: 56,
                          ),
                          const SizedBox(height: Space.x3),
                          Text(
                            all.isEmpty
                                ? 'No outlets yet'
                                : 'No outlet matches',
                            style: AppText.cardTitle,
                          ),
                          const SizedBox(height: Space.x1),
                          Text(
                            all.isEmpty
                                ? (canAdd
                                      ? 'Add the first outlet for this distributor below.'
                                      : 'Outlets for this distributor will appear here.')
                                : 'Check the spelling, or add it as a new outlet.',
                            style: AppText.caption,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        Space.x4,
                        0,
                        Space.x4,
                        bottom + 100,
                      ),
                      itemCount: list.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: Space.x3),
                      itemBuilder: (_, i) => _OutletTile(
                        outlet: list[i],
                        onTap: () => Navigator.of(context).pop(list[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: !canAdd
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.x4),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _add,
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size.fromHeight(56),
                  ),
                  icon: const Icon(AppIcons.plus, size: Sizes.icon),
                  label: const Text('Add new outlet'),
                ),
              ),
            ),
    );
  }
}

class _OutletTile extends StatelessWidget {
  const _OutletTile({required this.outlet, required this.onTap});
  final OutletRow outlet;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final o = outlet;
    final sub = [
      o.areaName,
      o.ownerName,
      o.phone,
    ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    return SoftCard(
      onTap: onTap,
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
          ],
        ],
      ),
    );
  }
}
