import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/saved.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

/// `GET /roles` item: highest level first.
class Role {
  const Role({
    required this.id,
    required this.name,
    required this.level,
    required this.isSystem,
    required this.description,
    required this.userCount,
  });

  final String id;
  final String name;
  final int level;

  /// Super Admin, Admin, RMM, ASM, SO: name and level fixed, never deleted.
  final bool isSystem;
  final String? description;
  final int userCount;

  factory Role.fromJson(Map<String, dynamic> j) => Role(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    level: (j['level'] as num?)?.toInt() ?? 0,
    isSystem: j['isSystem'] as bool? ?? false,
    description: j['description'] as String?,
    userCount: (j['userCount'] as num?)?.toInt() ?? 0,
  );
}

/// `GET /roles/:id`: the role plus its permission codes.
class RoleDetail {
  const RoleDetail(this.role, this.permissions);
  final Role role;
  final List<String> permissions;

  factory RoleDetail.fromJson(Map<String, dynamic> j) => RoleDetail(
    Role.fromJson(j),
    [for (final p in j['permissions'] as List? ?? const []) '$p'],
  );
}

/// `GET /permissions` item, sorted by group then code.
class Permission {
  const Permission(this.code, this.group, this.description);
  final String code;
  final String group;
  final String? description;

  factory Permission.fromJson(Map<String, dynamic> j) => Permission(
    j['code'] as String,
    j['group'] as String? ?? 'other',
    j['description'] as String?,
  );
}

/// One group of the catalog and which of its permissions a role holds.
class PermissionGroup {
  const PermissionGroup(this.name, this.all, this.held);
  final String name;
  final List<Permission> all;
  final List<Permission> held;
}

/// The role's permissions grouped the catalog's way, in the catalog's
/// order. Codes the catalog doesn't know (it may be older than the role)
/// go last under "Other", so nothing the role holds is hidden.
List<PermissionGroup> groupPermissions(
  List<String> held,
  List<Permission> catalog,
) {
  final has = held.toSet();
  final groups = <String, List<Permission>>{};
  for (final p in catalog) {
    (groups[p.group] ??= []).add(p);
  }
  final known = catalog.map((p) => p.code).toSet();
  final unknown = [
    for (final c in held)
      if (!known.contains(c)) Permission(c, 'Other', null),
  ];
  return [
    for (final MapEntry(:key, :value) in groups.entries)
      PermissionGroup(key, value, [
        for (final p in value)
          if (has.contains(p.code)) p,
      ]),
    if (unknown.isNotEmpty) PermissionGroup('Other', unknown, unknown),
  ];
}

/// Roles and the permission catalog (`roles.manage`).
class RolesRepository {
  RolesRepository(this._api, this._db);
  final ApiClient _api;
  final AppDatabase _db;

  Future<Saved<List<Role>>> list() => cachedFetch(
    _db,
    'roles.list',
    () async => (await _api.get<List<dynamic>>('/roles')).data,
    (j) =>
        [for (final r in j as List) Role.fromJson((r as Map).cast())]
          ..sort((a, b) => b.level.compareTo(a.level)),
  );

  Future<Saved<RoleDetail>> detail(String id) => cachedFetch(
    _db,
    'roles.detail.$id',
    () async => (await _api.get<Map<String, dynamic>>('/roles/$id')).data,
    (j) => RoleDetail.fromJson(j as Map<String, dynamic>),
  );

  /// `PUT /roles/:id/permissions`: replaces the role's whole list. Only
  /// roles below mine; I can add only what I hold, remove anything.
  Future<RoleDetail> setPermissions(String id, List<String> codes) async =>
      RoleDetail.fromJson(
        (await _api.put<Map<String, dynamic>>(
          '/roles/$id/permissions',
          body: {'permissions': codes},
        )).data,
      );

  Future<Saved<List<Permission>>> catalog() => cachedFetch(
    _db,
    'permissions.catalog',
    () async => (await _api.get<List<dynamic>>('/permissions')).data,
    (j) => [for (final p in j as List) Permission.fromJson((p as Map).cast())],
  );
}

final rolesRepositoryProvider = Provider(
  (ref) => RolesRepository(
    ref.watch(apiClientProvider),
    ref.watch(databaseProvider),
  ),
);

final rolesProvider = FutureProvider.autoDispose<Saved<List<Role>>>(
  (ref) => ref.watch(rolesRepositoryProvider).list(),
);

final roleProvider = FutureProvider.autoDispose
    .family<Saved<RoleDetail>, String>(
      (ref, id) => ref.watch(rolesRepositoryProvider).detail(id),
    );

final permissionCatalogProvider =
    FutureProvider.autoDispose<Saved<List<Permission>>>(
      (ref) => ref.watch(rolesRepositoryProvider).catalog(),
    );
