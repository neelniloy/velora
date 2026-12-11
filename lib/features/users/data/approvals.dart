import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

/// A user waiting for approval (`GET /users?status=pending`,
/// docs/api/users-roles.md).
class PendingUser {
  const PendingUser({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.employeeCode,
    required this.roleName,
    required this.roleLevel,
    required this.reportsTo,
    required this.createdBy,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String phone;
  final String? email;
  final String? employeeCode;
  final String roleName;
  final int roleLevel;
  final String? reportsTo;
  final String? createdBy;
  final DateTime? createdAt;

  factory PendingUser.fromJson(Map<String, dynamic> j) {
    String? name(String k) => (j[k] as Map?)?['name'] as String?;
    final role = (j['role'] as Map?) ?? const {};
    return PendingUser(
      id: j['id'] as String,
      name: j['name'] as String? ?? '',
      phone: j['phone'] as String? ?? '',
      email: j['email'] as String?,
      employeeCode: j['employeeCode'] as String?,
      roleName: role['name'] as String? ?? '',
      roleLevel: (role['level'] as num?)?.toInt() ?? 0,
      reportsTo: name('reportsTo'),
      createdBy: name('createdBy'),
      createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
    );
  }
}

class ApprovalsPage {
  const ApprovalsPage(this.rows, this.total);
  final List<PendingUser> rows;
  final int total;
}

class ApprovalsRepository {
  ApprovalsRepository(this._api);
  final ApiClient _api;
  static const pageSize = 50;

  Future<ApprovalsPage> page(int page) async {
    final res = await _api.get<List<dynamic>>(
      '/users',
      query: {'status': 'pending', 'page': page, 'limit': pageSize},
    );
    final rows = [
      for (final j in res.data) PendingUser.fromJson((j as Map).cast()),
    ];
    return ApprovalsPage(
      rows,
      (res.meta?['total'] as num?)?.toInt() ?? rows.length,
    );
  }

  /// The badge: the same call with `limit=1`, reading `meta.total`.
  Future<int> count() async {
    final res = await _api.get<List<dynamic>>(
      '/users',
      query: {'status': 'pending', 'page': 1, 'limit': 1},
    );
    return (res.meta?['total'] as num?)?.toInt() ?? res.data.length;
  }

  Future<void> approve(String id) => _api.post<Object?>('/users/$id/approve');

  Future<void> reject(String id, String reason) =>
      _api.post<Object?>('/users/$id/reject', body: {'reason': reason});
}

final approvalsRepositoryProvider = Provider(
  (ref) => ApprovalsRepository(ref.watch(apiClientProvider)),
);

/// Pending approvals for the More badge; invalidated after each decision.
final pendingCountProvider = FutureProvider.autoDispose<int>(
  (ref) => ref.read(approvalsRepositoryProvider).count(),
);
