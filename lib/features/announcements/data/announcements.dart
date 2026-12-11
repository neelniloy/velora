import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

/// An id and a name (a sender, role or zone).
class Named {
  const Named(this.id, this.name);
  final String id;
  final String name;

  factory Named.fromJson(Map<String, dynamic> j) =>
      Named(j['id'] as String, j['name'] as String? ?? '');
}

/// Who an announcement went to. `all`, or roles and/or zones (a user with
/// any listed role and, when zones are given, in any listed zone).
class Audience {
  const Audience({
    this.all = false,
    this.roleIds = const [],
    this.zoneIds = const [],
  });
  final bool all;
  final List<String> roleIds;
  final List<String> zoneIds;

  bool get valid => all || roleIds.isNotEmpty || zoneIds.isNotEmpty;

  Map<String, Object?> toJson() => {
    'all': all,
    // "all" must not list roles or zones.
    'roleIds': all ? <String>[] : roleIds,
    'zoneIds': all ? <String>[] : zoneIds,
  };

  factory Audience.fromJson(Map<String, dynamic>? j) => Audience(
    all: j?['all'] as bool? ?? false,
    roleIds: [for (final r in (j?['roleIds'] as List? ?? const [])) '$r'],
    zoneIds: [for (final z in (j?['zoneIds'] as List? ?? const [])) '$z'],
  );
}

/// One announcement (docs/api/notifications.md#announcements).
class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    required this.audience,
    required this.sentBy,
    required this.createdAt,
  });

  final String id;
  final String title;

  /// Plain text; shown with its line breaks, never as HTML.
  final String body;
  final Audience audience;
  final Named? sentBy;
  final DateTime createdAt;

  bool sentByMe(String meId) => sentBy?.id == meId;

  factory Announcement.fromJson(Map<String, dynamic> j) => Announcement(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    body: j['body'] as String? ?? '',
    audience: Audience.fromJson((j['audience'] as Map?)?.cast()),
    sentBy: j['sentBy'] is Map
        ? Named.fromJson((j['sentBy'] as Map).cast())
        : null,
    createdAt: DateTime.parse(j['createdAt'] as String),
  );
}

/// "Everyone", or e.g. "Sales Officer, ASM · Dhaka" from the names the
/// app knows; ids it can't name are counted.
String audienceLabel(
  Audience a, {
  required Map<String, String> roleNames,
  required Map<String, String> zoneNames,
}) {
  if (a.all) return 'Everyone';
  String names(List<String> ids, Map<String, String> known, String noun) {
    final named = [for (final id in ids) ?known[id]];
    final rest = ids.length - named.length;
    if (rest == 0) return named.join(', ');
    if (named.isEmpty) return '$rest $noun${rest == 1 ? '' : 's'}';
    return '${named.join(', ')} +$rest';
  }

  final roles = names(a.roleIds, roleNames, 'role');
  final zones = names(a.zoneIds, zoneNames, 'zone');
  if (a.roleIds.isEmpty) return 'Everyone in $zones';
  if (a.zoneIds.isEmpty) return roles;
  return '$roles · $zones';
}

class AnnouncementsPage {
  const AnnouncementsPage(this.rows, this.total);
  final List<Announcement> rows;
  final int total;
}

class AnnouncementsRepository {
  AnnouncementsRepository(this._api);
  final ApiClient _api;
  static const pageSize = 20;

  Future<AnnouncementsPage> page(int page) async {
    final res = await _api.get<List<dynamic>>(
      '/announcements',
      query: {'page': page, 'limit': pageSize},
    );
    final rows = [
      for (final j in res.data) Announcement.fromJson((j as Map).cast()),
    ];
    return AnnouncementsPage(
      rows,
      (res.meta?['total'] as num?)?.toInt() ?? rows.length,
    );
  }

  Future<Announcement> detail(String id) async {
    final res = await _api.get<Map<String, dynamic>>('/announcements/$id');
    return Announcement.fromJson(res.data);
  }

  /// Returns the announcement and how many people got it.
  Future<(Announcement, int)> send({
    required String title,
    required String body,
    required Audience audience,
  }) async {
    final res = await _api.post<Map<String, dynamic>>(
      '/announcements',
      body: {'title': title, 'body': body, 'audience': audience.toJson()},
    );
    return (
      Announcement.fromJson(res.data),
      (res.data['recipientCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// Every role, highest level first (`users.view`).
  Future<List<Named>> roles() async {
    final res = await _api.get<List<dynamic>>('/roles');
    return [for (final j in res.data) Named.fromJson((j as Map).cast())];
  }

  /// Zones in the caller's scope (any user).
  Future<List<Named>> zones() async {
    final res = await _api.get<List<dynamic>>('/zones');
    return [for (final j in res.data) Named.fromJson((j as Map).cast())];
  }
}

final announcementsRepositoryProvider = Provider(
  (ref) => AnnouncementsRepository(ref.watch(apiClientProvider)),
);

final announcementProvider = FutureProvider.autoDispose
    .family<Announcement, String>(
      (ref, id) => ref.read(announcementsRepositoryProvider).detail(id),
    );

final announcementRolesProvider = FutureProvider.autoDispose<List<Named>>(
  (ref) => ref.read(announcementsRepositoryProvider).roles(),
);

final announcementZonesProvider = FutureProvider.autoDispose<List<Named>>(
  (ref) => ref.read(announcementsRepositoryProvider).zones(),
);
