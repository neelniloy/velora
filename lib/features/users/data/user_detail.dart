import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';

/// `GET /users/:id` (users-roles.md, "User object").
class UserDetail {
  const UserDetail({
    required this.id,
    required this.name,
    required this.phone,
    required this.roleName,
    required this.roleLevel,
    required this.status,
    this.email,
    this.employeeCode,
    this.tracked = false,
    this.twoFactorEnabled = false,
    this.reportsToId,
    this.reportsTo,
    this.createdBy,
    this.approvedAt,
    this.lastLoginAt,
    this.createdAt,
    this.roleId,
    this.avatarUrl,
  });

  final String id;
  final String name;
  final String phone;
  final String? email;
  final String? employeeCode;
  final String? roleId;
  final String roleName;
  final int roleLevel;

  /// Path under the API base; null: initials.
  final String? avatarUrl;

  /// `active`, `pending`, `inactive` or `rejected`.
  final String status;
  final bool tracked;
  final bool twoFactorEnabled;
  final String? reportsToId;
  final String? reportsTo;
  final String? createdBy;
  final DateTime? approvedAt;
  final DateTime? lastLoginAt;
  final DateTime? createdAt;

  factory UserDetail.fromJson(Map<String, dynamic> j) {
    final role = (j['role'] as Map?) ?? const {};
    final boss = j['reportsTo'] as Map?;
    final maker = j['createdBy'] as Map?;
    DateTime? at(String k) => DateTime.tryParse(j[k] as String? ?? '');
    String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
    return UserDetail(
      id: j['id'] as String,
      name: j['name'] as String? ?? '',
      phone: j['phone'] as String? ?? '',
      email: text(j['email']),
      employeeCode: text(j['employeeCode']),
      roleId: text(role['id']),
      roleName: role['name'] as String? ?? '',
      avatarUrl: text(j['avatarUrl']),
      roleLevel: (role['level'] as num?)?.toInt() ?? 0,
      status: j['status'] as String? ?? '',
      tracked: j['tracked'] == true,
      twoFactorEnabled: j['twoFactorEnabled'] == true,
      reportsToId: text(boss?['id']),
      reportsTo: text(boss?['name']),
      createdBy: text(maker?['name']),
      approvedAt: at('approvedAt'),
      lastLoginAt: at('lastLoginAt'),
      createdAt: at('createdAt'),
    );
  }
}

final userDetailProvider = FutureProvider.autoDispose
    .family<UserDetail, String>((ref, id) async {
      final res = await ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>('/users/${Uri.encodeComponent(id)}');
      return UserDetail.fromJson(res.data);
    });

/// Who reports to [id] directly (`GET /users?reportsTo=`), any status, by
/// name. One page of 100: a manager's direct reports.
final directReportsProvider = FutureProvider.autoDispose
    .family<List<UserDetail>, String>((ref, id) async {
      final res = await ref
          .read(apiClientProvider)
          .get<List<dynamic>>('/users', query: {'reportsTo': id, 'limit': 100});
      return [
        for (final r in res.data)
          if (r is Map) UserDetail.fromJson(r.cast()),
      ];
    });
