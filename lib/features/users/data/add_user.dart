import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import 'user_detail.dart';

/// What `POST /users` takes (docs/api/users-roles.md).
class NewUser {
  const NewUser({
    required this.name,
    required this.phone,
    required this.password,
    required this.roleId,
    required this.reportsTo,
    this.email,
    this.employeeCode,
  });

  final String name;
  final String phone;
  final String password;
  final String roleId;
  final String reportsTo;
  final String? email;
  final String? employeeCode;

  Map<String, Object?> toJson() => {
    'name': name,
    'phone': phone,
    'email': email,
    'password': password,
    'roleId': roleId,
    'reportsTo': reportsTo,
    if (employeeCode != null) 'employeeCode': employeeCode,
  };
}

/// Someone a new user can report to: active, in scope, any level (the
/// screen keeps those above the chosen role).
class Manager {
  const Manager(this.id, this.name, this.roleName, this.level);
  final String id;
  final String name;
  final String roleName;
  final int level;
}

class AddUserRepository {
  AddUserRepository(this._api);
  final ApiClient _api;

  /// `POST /users` → the user: `active` when an Admin made it, otherwise
  /// `pending` until someone with `users.approve` approves it.
  Future<UserDetail> create(NewUser u) async => UserDetail.fromJson(
    (await _api.post<Map<String, dynamic>>('/users', body: u.toJson())).data,
  );

  /// Active people in scope, highest level first then by name. One page
  /// of 100 covers a manager's tree; an Admin can search.
  Future<List<Manager>> managers({String search = ''}) async {
    final res = await _api.get<List<dynamic>>(
      '/users',
      query: {
        'status': 'active',
        'limit': 100,
        if (search.isNotEmpty) 'search': search,
      },
    );
    final list = [
      for (final r in res.data)
        if (r is Map)
          () {
            final u = UserDetail.fromJson(r.cast());
            return Manager(u.id, u.name, u.roleName, u.roleLevel);
          }(),
    ];
    list.sort((a, b) {
      final c = b.level.compareTo(a.level);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    return list;
  }
}

final addUserRepositoryProvider = Provider(
  (ref) => AddUserRepository(ref.watch(apiClientProvider)),
);

final managersProvider = FutureProvider.autoDispose<List<Manager>>(
  (ref) => ref.watch(addUserRepositoryProvider).managers(),
);

/// A temporary password that's easy to read out and type: two groups of
/// letters and digits without look-alikes (0/O, 1/l/I), e.g. `Kq7m-Tx4p`.
String makeTempPassword([Random? random]) {
  final r = random ?? Random.secure();
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
  String group() =>
      List.generate(4, (_) => chars[r.nextInt(chars.length)]).join();
  // At least one digit, one upper and one lower case letter in each.
  String strong() {
    while (true) {
      final g = group();
      if (g.contains(RegExp(r'\d')) &&
          g.contains(RegExp('[A-Z]')) &&
          g.contains(RegExp('[a-z]'))) {
        return g;
      }
    }
  }

  return '${strong()}-${strong()}';
}
