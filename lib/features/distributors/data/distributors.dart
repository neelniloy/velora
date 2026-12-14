import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/saved.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

/// An SO currently serving a distributor.
class DistributorSo {
  const DistributorSo(this.id, this.name, this.phone, this.startsOn);
  final String id;
  final String name;
  final String? phone;
  final String? startsOn;

  factory DistributorSo.fromJson(Map<String, dynamic> j) => DistributorSo(
    j['id'] as String,
    j['name'] as String? ?? '',
    j['phone'] as String?,
    j['startsOn'] as String?,
  );
}

/// `GET /distributors` row and `GET /distributors/:id`. `outstanding` comes
/// with list rows only.
class Distributor {
  const Distributor({
    required this.id,
    required this.name,
    required this.code,
    required this.zone,
    required this.area,
    required this.ownerName,
    required this.phone,
    required this.address,
    required this.isActive,
    required this.salesOfficers,
    required this.outstanding,
  });

  final String id;
  final String name;
  final String? code;
  final String? zone;
  final String? area;
  final String? ownerName;
  final String? phone;
  final String? address;
  final bool isActive;
  final List<DistributorSo> salesOfficers;
  final String? outstanding;

  /// "Dhaka · Mirpur", or whichever is known.
  String get place =>
      [zone, area].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

  factory Distributor.fromJson(Map<String, dynamic> j) {
    String? nameOf(Object? o) => (o as Map?)?['name'] as String?;
    return Distributor(
      id: j['id'] as String,
      name: j['name'] as String? ?? '',
      code: j['code'] as String?,
      zone: nameOf(j['zone']),
      area: nameOf(j['area']),
      ownerName: j['ownerName'] as String?,
      phone: j['phone'] as String?,
      address: j['address'] as String?,
      isActive: j['isActive'] as bool? ?? true,
      salesOfficers: [
        for (final s in j['salesOfficers'] as List? ?? const [])
          DistributorSo.fromJson((s as Map).cast()),
      ],
      outstanding: j['outstanding']?.toString(),
    );
  }
}

/// `GET /distributors/:id/summary`: one month's totals plus the all-time
/// outstanding balance (money strings).
class DistributorSummary {
  const DistributorSummary({
    required this.month,
    required this.primarySales,
    required this.secondarySales,
    required this.collection,
    required this.outstanding,
  });

  final String month;
  final String primarySales;
  final String secondarySales;
  final String collection;
  final String outstanding;

  factory DistributorSummary.fromJson(Map<String, dynamic> j) =>
      DistributorSummary(
        month: j['month'] as String? ?? '',
        primarySales: '${j['primarySales'] ?? '0.00'}',
        secondarySales: '${j['secondarySales'] ?? '0.00'}',
        collection: '${j['collection'] ?? '0.00'}',
        outstanding: '${j['outstanding'] ?? '0.00'}',
      );
}

/// Active / inactive / everyone (`null`), plus a search over name, code and
/// owner.
typedef DistributorsQuery = ({bool? active, String search});

class DistributorsPage {
  const DistributorsPage(this.rows, this.total);
  final List<Distributor> rows;
  final int total;
}

class DistributorCounts {
  const DistributorCounts(this.all, this.active, this.inactive);
  final int all;
  final int active;
  final int inactive;

  int of(bool? active) => switch (active) {
    true => this.active,
    false => inactive,
    null => all,
  };
}

/// Distributors in the viewer's scope (BR-2.6: everyone for Admins, those
/// served by an SO below a manager, an SO's own). Read-only.
class DistributorsRepository {
  DistributorsRepository(this._api, this._db);
  final ApiClient _api;
  final AppDatabase _db;

  static const pageSize = 50;

  Map<String, Object> _filters(DistributorsQuery q) => {
    if (q.active != null) 'isActive': q.active!,
    if (q.search.isNotEmpty) 'search': q.search,
  };

  String _key(bool? active) => switch (active) {
    true => 'active',
    false => 'inactive',
    null => 'all',
  };

  Future<Saved<DistributorsPage>> page(DistributorsQuery q, int page) async {
    Future<Map<String, dynamic>> fetch() async {
      final res = await _api.get<List<dynamic>>(
        '/distributors',
        query: {..._filters(q), 'page': page, 'limit': pageSize},
      );
      return {'rows': res.data, 'total': res.meta?['total']};
    }

    DistributorsPage parse(Object? j) {
      final m = j as Map<String, dynamic>;
      final rows = [
        for (final r in m['rows'] as List)
          Distributor.fromJson((r as Map).cast()),
      ];
      return DistributorsPage(
        rows,
        (m['total'] as num?)?.toInt() ?? rows.length,
      );
    }

    // Only the first page of an unsearched list is kept for offline use.
    if (page > 1 || q.search.isNotEmpty) return Saved(parse(await fetch()));
    return cachedFetch(
      _db,
      'distributors.list.${_key(q.active)}',
      fetch,
      parse,
    );
  }

  Future<Saved<DistributorCounts>> counts(String search) async {
    Future<Object?> fetch() async => (await _api.get<Map<String, dynamic>>(
      '/distributors/stats',
      query: {if (search.isNotEmpty) 'search': search},
    )).data;
    DistributorCounts parse(Object? j) {
      final m = j as Map<String, dynamic>;
      int n(String k) => (m[k] as num?)?.toInt() ?? 0;
      return DistributorCounts(n('count'), n('active'), n('inactive'));
    }

    if (search.isNotEmpty) return Saved(parse(await fetch()));
    return cachedFetch(_db, 'distributors.stats', fetch, parse);
  }

  Future<Saved<Distributor>> detail(String id) => cachedFetch(
    _db,
    'distributors.detail.$id',
    () async =>
        (await _api.get<Map<String, dynamic>>('/distributors/$id')).data,
    (j) => Distributor.fromJson(j as Map<String, dynamic>),
  );

  Future<Saved<DistributorSummary>> summary(String id, String month) =>
      cachedFetch(
        _db,
        'distributors.summary.$id.$month',
        () async => (await _api.get<Map<String, dynamic>>(
          '/distributors/$id/summary',
          query: {'month': month},
        )).data,
        (j) => DistributorSummary.fromJson(j as Map<String, dynamic>),
      );

  /// `POST /distributors/:id/sales-officers` (`assignments.manage`): the
  /// SO serves the distributor from [startsOn] (`YYYY-MM-DD`, not later
  /// than today). Returns the distributor.
  Future<Distributor> assignSo(String id, String soId, String startsOn) async =>
      Distributor.fromJson(
        (await _api.post<Map<String, dynamic>>(
          '/distributors/$id/sales-officers',
          body: {'soId': soId, 'startsOn': startsOn},
        )).data,
      );

  /// `DELETE /distributors/:id/sales-officers/:soId`: the assignment ends
  /// today and stops counting at once; the history is kept.
  Future<Distributor> endAssignment(String id, String soId) async =>
      Distributor.fromJson(
        (await _api.delete<Map<String, dynamic>>(
          '/distributors/$id/sales-officers/$soId',
        )).data,
      );
}

final distributorsRepositoryProvider = Provider(
  (ref) => DistributorsRepository(
    ref.watch(apiClientProvider),
    ref.watch(databaseProvider),
  ),
);

final distributorsFirstPageProvider = FutureProvider.autoDispose
    .family<Saved<DistributorsPage>, DistributorsQuery>(
      (ref, q) => ref.watch(distributorsRepositoryProvider).page(q, 1),
    );

final distributorCountsProvider = FutureProvider.autoDispose
    .family<Saved<DistributorCounts>, String>(
      (ref, search) => ref.watch(distributorsRepositoryProvider).counts(search),
    );

final distributorProvider = FutureProvider.autoDispose
    .family<Saved<Distributor>, String>(
      (ref, id) => ref.watch(distributorsRepositoryProvider).detail(id),
    );

/// This month's totals for one distributor.
final distributorSummaryProvider = FutureProvider.autoDispose
    .family<Saved<DistributorSummary>, String>(
      (ref, id) => ref
          .watch(distributorsRepositoryProvider)
          .summary(id, fmt.apiMonth(DateTime.now())),
    );
