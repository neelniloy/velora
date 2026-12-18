import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../products/data/product_admin.dart';

/// Tracking settings (docs/api/tracking.md "Settings shape"): the global
/// ones (`/settings/tracking`) or one SO's effective ones with where each
/// field comes from (`/users/:id/tracking-settings`).
class TrackingSettings {
  const TrackingSettings({
    required this.workDays,
    required this.workStart,
    required this.workEnd,
    required this.inactivityMinutes,
    required this.radiusM,
    required this.pingIntervalS,
    this.signalLostMinutes,
    this.escalationTimeoutMinutes,
    this.source = const {},
  });

  final List<int> workDays;
  final String workStart;
  final String workEnd;
  final int inactivityMinutes;
  final int radiusM;
  final int pingIntervalS;

  /// Global only.
  final int? signalLostMinutes;
  final int? escalationTimeoutMinutes;

  /// Per-SO only: field → `override` or `global`.
  final Map<String, String> source;

  bool isOwn(String field) => source[field] == 'override';
  bool get hasOwn => source.values.contains('override');

  factory TrackingSettings.fromJson(Map<String, dynamic> j) {
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return TrackingSettings(
      workDays: [
        for (final d in j['workDays'] as List? ?? const [])
          if (d is num) d.toInt(),
      ],
      workStart: j['workStart'] as String? ?? '09:00',
      workEnd: j['workEnd'] as String? ?? '18:00',
      inactivityMinutes: n('inactivityMinutes'),
      radiusM: n('radiusM'),
      pingIntervalS: n('pingIntervalS'),
      signalLostMinutes: (j['signalLostMinutes'] as num?)?.toInt(),
      escalationTimeoutMinutes: (j['escalationTimeoutMinutes'] as num?)
          ?.toInt(),
      source: {
        for (final e in ((j['source'] as Map?) ?? const {}).entries)
          '${e.key}': '${e.value}',
      },
    );
  }

  /// The value of [field] as sent to the API.
  Object? operator [](String field) => switch (field) {
    'workDays' => workDays,
    'workStart' => workStart,
    'workEnd' => workEnd,
    'inactivityMinutes' => inactivityMinutes,
    'radiusM' => radiusM,
    'pingIntervalS' => pingIntervalS,
    'signalLostMinutes' => signalLostMinutes,
    'escalationTimeoutMinutes' => escalationTimeoutMinutes,
    _ => null,
  };
}

/// Where the settings forms read and save (`tracking.settings`,
/// `pricing.manage`; D-075: edited in the app by those who hold them).
class SettingsEditRepository {
  SettingsEditRepository(this._api);
  final ApiClient _api;

  static String _so(String id) =>
      '/users/${Uri.encodeComponent(id)}/tracking-settings';

  Future<TrackingSettings> tracking() async => TrackingSettings.fromJson(
    (await _api.get<Map<String, dynamic>>('/settings/tracking')).data,
  );

  /// Any subset of the fields → the full new settings.
  Future<TrackingSettings> saveTracking(Map<String, Object?> changes) async =>
      TrackingSettings.fromJson(
        (await _api.put<Map<String, dynamic>>(
          '/settings/tracking',
          body: changes,
        )).data,
      );

  Future<TrackingSettings> soTracking(String userId) async =>
      TrackingSettings.fromJson(
        (await _api.get<Map<String, dynamic>>(_so(userId))).data,
      );

  /// A `null` puts that field back on the company value.
  Future<TrackingSettings> saveSoTracking(
    String userId,
    Map<String, Object?> changes,
  ) async => TrackingSettings.fromJson(
    (await _api.put<Map<String, dynamic>>(_so(userId), body: changes)).data,
  );

  /// Every field back on the company value.
  Future<TrackingSettings> clearSoTracking(String userId) async =>
      TrackingSettings.fromJson(
        (await _api.delete<Map<String, dynamic>>(_so(userId))).data,
      );

  /// `PUT /settings/pricing`: percentages as strings.
  Future<PricingSettings> savePricing(Map<String, Object?> changes) async =>
      PricingSettings.fromJson(
        (await _api.put<Map<String, dynamic>>(
          '/settings/pricing',
          body: changes,
        )).data,
      );
}

final settingsEditRepositoryProvider = Provider(
  (ref) => SettingsEditRepository(ref.watch(apiClientProvider)),
);

final globalTrackingProvider = FutureProvider.autoDispose<TrackingSettings>(
  (ref) => ref.watch(settingsEditRepositoryProvider).tracking(),
);

final soTrackingProvider = FutureProvider.autoDispose
    .family<TrackingSettings, String>(
      (ref, id) => ref.watch(settingsEditRepositoryProvider).soTracking(id),
    );
