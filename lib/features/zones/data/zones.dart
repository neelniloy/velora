import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/saved.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../distributors/data/distributors.dart' show DistributorSo;

/// A point of an area's boundary.
typedef GeoPoint = ({double lat, double lng});

/// An area inside a zone: the belt SOs are posted to (F-34). [boundary] is
/// the outline's corners (the closing point dropped), empty when none is
/// drawn.
class Area {
  const Area({
    required this.id,
    required this.zoneId,
    required this.name,
    required this.isActive,
    required this.boundary,
    required this.salesOfficerCount,
  });

  final String id;
  final String zoneId;
  final String name;
  final bool isActive;
  final List<GeoPoint> boundary;
  final int salesOfficerCount;

  bool get hasBoundary => boundary.length >= 3;

  factory Area.fromJson(Map<String, dynamic> j) => Area(
    id: j['id'] as String,
    zoneId: j['zoneId'] as String? ?? '',
    name: j['name'] as String? ?? '',
    isActive: j['isActive'] as bool? ?? true,
    boundary: parseBoundary(j['boundary']),
    salesOfficerCount: (j['salesOfficerCount'] as num?)?.toInt() ?? 0,
  );
}

/// A GeoJSON Polygon's outer ring (`[lng, lat]` pairs, closed) as points,
/// the repeated closing point dropped. Anything else gives no points.
List<GeoPoint> parseBoundary(Object? geo) {
  if (geo is! Map || geo['type'] != 'Polygon') return const [];
  final rings = geo['coordinates'];
  if (rings is! List || rings.isEmpty || rings.first is! List) return const [];
  final pts = <GeoPoint>[];
  for (final c in rings.first as List) {
    if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
      pts.add((lat: (c[1] as num).toDouble(), lng: (c[0] as num).toDouble()));
    }
  }
  if (pts.length > 1 && pts.first == pts.last) pts.removeLast();
  return pts;
}

/// `GET /zones` item with its areas.
class Zone {
  const Zone({
    required this.id,
    required this.name,
    required this.code,
    required this.isActive,
    required this.areas,
    required this.distributorCount,
  });

  final String id;
  final String name;
  final String? code;
  final bool isActive;
  final List<Area> areas;

  /// Active distributors in the viewer's scope.
  final int distributorCount;

  factory Zone.fromJson(Map<String, dynamic> j) => Zone(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    code: j['code'] as String?,
    isActive: j['isActive'] as bool? ?? true,
    areas: [
      for (final a in j['areas'] as List? ?? const [])
        Area.fromJson((a as Map).cast()),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
    distributorCount: (j['distributorCount'] as num?)?.toInt() ?? 0,
  );
}

/// Zones and their areas (`zones.manage`), read-only. Inactive ones are
/// loaded too and filtered on the phone.
class ZonesRepository {
  ZonesRepository(this._api, this._db);
  final ApiClient _api;
  final AppDatabase _db;

  Future<Saved<List<Zone>>> list() => cachedFetch(
    _db,
    'zones.all',
    () async => (await _api.get<List<dynamic>>(
      '/zones',
      query: {'includeInactive': true},
    )).data,
    (j) => [for (final z in j as List) Zone.fromJson((z as Map).cast())]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
  );

  /// SOs posted to an area now (`assignments.manage`).
  Future<Saved<List<DistributorSo>>> areaSalesOfficers(String areaId) =>
      cachedFetch(
        _db,
        'zones.area.$areaId.sos',
        () async => (await _api.get<List<dynamic>>(
          '/areas/$areaId/sales-officers',
        )).data,
        (j) => [
          for (final s in j as List) DistributorSo.fromJson((s as Map).cast()),
        ],
      );

  /// `POST /areas/:id/sales-officers`: posts an SO to the area from
  /// [startsOn] (not later than today). Returns the area's SOs now.
  Future<List<DistributorSo>> postSo(
    String areaId,
    String soId,
    String startsOn,
  ) async => _sos(
    (await _api.post<List<dynamic>>(
      '/areas/$areaId/sales-officers',
      body: {'soId': soId, 'startsOn': startsOn},
    )).data,
  );

  /// `DELETE /areas/:id/sales-officers/:soId`: the posting ends today;
  /// the history is kept.
  Future<List<DistributorSo>> endPosting(String areaId, String soId) async =>
      _sos(
        (await _api.delete<List<dynamic>>(
          '/areas/$areaId/sales-officers/$soId',
        )).data,
      );

  List<DistributorSo> _sos(List<dynamic> j) => [
    for (final s in j) DistributorSo.fromJson((s as Map).cast()),
  ];
}

final zonesRepositoryProvider = Provider(
  (ref) => ZonesRepository(
    ref.watch(apiClientProvider),
    ref.watch(databaseProvider),
  ),
);

final zonesProvider = FutureProvider.autoDispose<Saved<List<Zone>>>(
  (ref) => ref.watch(zonesRepositoryProvider).list(),
);

final areaSalesOfficersProvider = FutureProvider.autoDispose
    .family<Saved<List<DistributorSo>>, String>(
      (ref, id) => ref.watch(zonesRepositoryProvider).areaSalesOfficers(id),
    );
