import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/saved.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import 'user_detail.dart';

/// What the list shows: a status (`null` is everyone) and a search over
/// name, phone and employee code. A record, so equal queries are equal.
typedef UsersQuery = ({String? status, String search});

class UsersPage {
  const UsersPage(this.rows, this.total);
  final List<UserDetail> rows;
  final int total;
}

/// `/users/stats` for the chips: counts for the current search.
class UserCounts {
  const UserCounts({
    required this.all,
    required this.active,
    required this.pending,
    required this.inactive,
    required this.rejected,
  });

  final int all;
  final int active;
  final int pending;
  final int inactive;
  final int rejected;

  factory UserCounts.fromJson(Map<String, dynamic> j) {
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return UserCounts(
      all: n('count'),
      active: n('active'),
      pending: n('pending'),
      inactive: n('inactive'),
      rejected: n('rejected'),
    );
  }

  int of(String? status) => switch (status) {
    'active' => active,
    'pending' => pending,
    'inactive' => inactive,
    'rejected' => rejected,
    _ => all,
  };
}

/// People in the viewer's scope (`GET /users`, `users.view`): the viewer
/// and everyone below them; everyone for Admins. Read-only.
class UsersRepository {
  UsersRepository(this._api, this._db);
  final ApiClient _api;
  final AppDatabase _db;

  static const pageSize = 50;

  Map<String, Object> _filters(UsersQuery q) => {
    if (q.status != null) 'status': q.status!,
    if (q.search.isNotEmpty) 'search': q.search,
  };

  Future<Saved<UsersPage>> page(UsersQuery q, int page) async {
    Future<Map<String, dynamic>> fetch() async {
      final res = await _api.get<List<dynamic>>(
        '/users',
        query: {..._filters(q), 'page': page, 'limit': pageSize},
      );
      return {'rows': res.data, 'total': res.meta?['total']};
    }

    UsersPage parse(Object? j) {
      final m = j as Map<String, dynamic>;
      final rows = [
        for (final r in m['rows'] as List)
          UserDetail.fromJson((r as Map).cast()),
      ];
      return UsersPage(rows, (m['total'] as num?)?.toInt() ?? rows.length);
    }

    // Only the first page of an unsearched list is kept for offline use.
    if (page > 1 || q.search.isNotEmpty) return Saved(parse(await fetch()));
    return cachedFetch(_db, 'users.list.${q.status ?? 'all'}', fetch, parse);
  }

  Future<Saved<UserCounts>> counts(String search) async {
    Future<Object?> fetch() async => (await _api.get<Map<String, dynamic>>(
      '/users/stats',
      query: {if (search.isNotEmpty) 'search': search},
    )).data;
    UserCounts parse(Object? j) =>
        UserCounts.fromJson(j as Map<String, dynamic>);
    if (search.isNotEmpty) return Saved(parse(await fetch()));
    return cachedFetch(_db, 'users.stats', fetch, parse);
  }
}

final usersRepositoryProvider = Provider(
  (ref) => UsersRepository(
    ref.watch(apiClientProvider),
    ref.watch(databaseProvider),
  ),
);

final usersFirstPageProvider = FutureProvider.autoDispose
    .family<Saved<UsersPage>, UsersQuery>(
      (ref, q) => ref.watch(usersRepositoryProvider).page(q, 1),
    );

final userCountsProvider = FutureProvider.autoDispose
    .family<Saved<UserCounts>, String>(
      (ref, search) => ref.watch(usersRepositoryProvider).counts(search),
    );
