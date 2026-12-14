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
import '../../../core/widgets/retry_message.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/roles.dart';
import 'edit_permissions_screen.dart';

/// "Level 90 · 3 users".
String roleFacts(Role r) =>
    'Level ${r.level} · ${r.userCount} ${r.userCount == 1 ? 'user' : 'users'}';

/// Every role, highest level first (`GET /roles`), read-only. A role opens
/// its permissions.
class RolesScreen extends ConsumerWidget {
  const RolesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roles = ref.watch(rolesProvider);
    final savedAt = roles.value?.savedAt;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Roles'),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () => ref
                    .refresh(rolesProvider.future)
                    .then((_) {}, onError: (_) {}),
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
                    ...switch (roles) {
                      AsyncData(:final value) when value.data.isEmpty => [
                        const RetryMessage(message: 'No roles yet.'),
                      ],
                      AsyncData(:final value) => [
                        for (final r in value.data) ...[
                          _RoleRow(r: r),
                          const SizedBox(height: Space.x2),
                        ],
                      ],
                      AsyncError(:final error) => [
                        RetryMessage(
                          message: friendlyError(error),
                          onRetry: () => ref.invalidate(rolesProvider),
                        ),
                      ],
                      _ => [const LoadingBlock()],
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
}

class _RoleRow extends StatelessWidget {
  const _RoleRow({required this.r});
  final Role r;

  @override
  Widget build(BuildContext context) => SoftCard(
    onTap: () => context.push(Routes.role(r.id)),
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
                  Text(r.name, style: AppText.bodyStrong),
                  if (r.isSystem)
                    const StatusPill(label: 'System', tone: StatusTone.neutral),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                roleFacts(r),
                style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
              ),
              if (r.description != null && r.description!.isNotEmpty)
                Text(r.description!, style: AppText.caption),
            ],
          ),
        ),
        const Icon(AppIcons.chevronRight, color: AppColors.mutedFg),
      ],
    ),
  );
}

/// One role (`GET /roles/:id`) with its permissions as the catalog groups
/// them (`GET /permissions`): what it holds, marked, and what it doesn't.
/// A role below mine has Edit permissions (`roles.manage`).
class RoleDetailScreen extends ConsumerWidget {
  const RoleDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(roleProvider(id));
    final catalog = ref.watch(permissionCatalogProvider);
    final savedAt = role.value?.savedAt ?? catalog.value?.savedAt;

    Future<void> refresh() async {
      ref.invalidate(permissionCatalogProvider);
      await ref.refresh(roleProvider(id).future).then((_) {}, onError: (_) {});
    }

    final session = ref.watch(sessionProvider);
    final me = session is SignedIn ? session.me : null;

    // Only roles below mine (docs/api/users-roles.md "Rules").
    bool canEdit(Role r) =>
        me != null && me.can('roles.manage') && r.level < me.role.level;

    Future<void> edit(RoleDetail d, List<Permission> catalog) async {
      final saved = await Navigator.of(context).push<RoleDetail>(
        MaterialPageRoute(
          builder: (_) => EditPermissionsScreen(
            role: d,
            catalog: catalog,
            mine: me!.permissions.toSet(),
          ),
        ),
      );
      if (saved != null && context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('${saved.role.name} permissions saved')),
          );
      }
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Role'),
            Expanded(
              child: switch ((role.value, catalog.value)) {
                (final r?, final c?) => Column(
                  children: [
                    Expanded(
                      child: RefreshIndicator(
                        color: AppColors.primary,
                        onRefresh: refresh,
                        child: _RoleBody(
                          d: r.data,
                          groups: groupPermissions(r.data.permissions, c.data),
                          savedAt: savedAt,
                        ),
                      ),
                    ),
                    if (canEdit(r.data.role) && savedAt == null)
                      SafeArea(
                        top: false,
                        minimum: const EdgeInsets.only(bottom: Space.x4),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            Space.x4,
                            Space.x2,
                            Space.x4,
                            0,
                          ),
                          child: FilledButton(
                            onPressed: () => edit(r.data, c.data),
                            style: FilledButton.styleFrom(
                              shape: const StadiumBorder(),
                              minimumSize: const Size.fromHeight(56),
                            ),
                            child: const Text('Edit permissions'),
                          ),
                        ),
                      ),
                  ],
                ),
                _ when (role.error ?? catalog.error) != null => Center(
                  child: RetryMessage(
                    message: friendlyError(role.error ?? catalog.error!),
                    onRetry: refresh,
                  ),
                ),
                _ => const LoadingBlock(),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// "Invoices", "Primary sales" from the catalog's group key.
String groupLabel(String group) {
  final s = group.replaceAll(RegExp(r'[_.\-]+'), ' ').trim();
  return s.isEmpty ? group : s[0].toUpperCase() + s.substring(1);
}

class _RoleBody extends StatelessWidget {
  const _RoleBody({required this.d, required this.groups, this.savedAt});
  final RoleDetail d;
  final List<PermissionGroup> groups;
  final DateTime? savedAt;

  @override
  Widget build(BuildContext context) {
    final r = d.role;
    final held = d.permissions.toSet().length;
    return ListView(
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
                    r.name,
                    style: AppText.headline.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  StatusPill(
                    label: r.isSystem ? 'System' : 'Custom',
                    tone: r.isSystem ? StatusTone.neutral : StatusTone.info,
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${roleFacts(r)} · $held '
                '${held == 1 ? 'permission' : 'permissions'}',
                style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
              ),
              if (r.description != null && r.description!.isNotEmpty) ...[
                const SizedBox(height: Space.x3),
                Text(r.description!, style: AppText.body),
              ],
            ],
          ),
        ),
        for (final g in groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.x1,
              Space.x5,
              Space.x1,
              Space.x2,
            ),
            child: Semantics(
              header: true,
              child: Text(
                '${groupLabel(g.name).toUpperCase()} · '
                '${g.held.length} OF ${g.all.length}',
                style: AppText.overline,
              ),
            ),
          ),
          SoftCard(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.x4,
              vertical: Space.x2,
            ),
            child: Column(
              children: [
                for (final p in g.all)
                  _PermissionLine(p: p, held: g.held.contains(p)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _PermissionLine extends StatelessWidget {
  const _PermissionLine({required this.p, required this.held});
  final Permission p;
  final bool held;

  @override
  Widget build(BuildContext context) {
    final desc = p.description;
    return Semantics(
      container: true,
      label: '${desc ?? p.code}, ${held ? 'allowed' : 'not allowed'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.x2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                held ? AppIcons.check : AppIcons.minus,
                size: Sizes.iconSm,
                color: held ? AppColors.success : AppColors.neutralDot,
              ),
            ),
            const SizedBox(width: Space.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    desc == null || desc.isEmpty ? p.code : desc,
                    style: AppText.body.copyWith(
                      color: held ? AppColors.fg : AppColors.mutedFg,
                    ),
                  ),
                  if (desc != null && desc.isNotEmpty)
                    Text(
                      p.code,
                      style: AppText.caption.copyWith(
                        fontSize: 12,
                        color: AppColors.mutedFg,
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
