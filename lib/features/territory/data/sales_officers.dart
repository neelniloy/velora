import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../roles/data/roles.dart';
import '../../users/data/user_detail.dart';

/// An active Sales Officer who can be assigned to a distributor or posted
/// to an area.
class SalesOfficer {
  const SalesOfficer(this.id, this.name, this.phone);
  final String id;
  final String name;
  final String phone;
}

/// The SO system role: name and level are fixed (level 10,
/// docs/api/users-roles.md). Picked by level so a renamed description or
/// a custom role at another level doesn't matter.
Role? soRole(List<Role> roles) =>
    roles.where((r) => r.isSystem && r.level == 10).firstOrNull;

class SalesOfficersRepository {
  SalesOfficersRepository(this._api, this._roles);
  final ApiClient _api;
  final RolesRepository _roles;

  /// Active SOs in scope (`GET /users?roleId=…&status=active`, needs
  /// `users.view`), by name. One page of 100: an Admin can search past it.
  Future<List<SalesOfficer>> active({String search = ''}) async {
    final role = soRole((await _roles.list()).data);
    if (role == null) return const [];
    final res = await _api.get<List<dynamic>>(
      '/users',
      query: {
        'status': 'active',
        'roleId': role.id,
        'limit': 100,
        if (search.isNotEmpty) 'search': search,
      },
    );
    return [
      for (final r in res.data)
        if (r is Map)
          () {
            final u = UserDetail.fromJson(r.cast());
            return SalesOfficer(u.id, u.name, u.phone);
          }(),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }
}

final salesOfficersRepositoryProvider = Provider(
  (ref) => SalesOfficersRepository(
    ref.watch(apiClientProvider),
    ref.watch(rolesRepositoryProvider),
  ),
);

/// Active SOs for a search ('' for the first 100).
final activeSalesOfficersProvider = FutureProvider.autoDispose
    .family<List<SalesOfficer>, String>(
      (ref, search) =>
          ref.watch(salesOfficersRepositoryProvider).active(search: search),
    );
