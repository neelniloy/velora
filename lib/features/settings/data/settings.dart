import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/saved.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../auth/models/me.dart';

/// One label and its value, as shown.
typedef SettingRow = (String label, String value);

/// A settings group the app can show: where it lives on the server, who
/// may read it, who may edit it in the app (D-075: pricing and tracking),
/// and how its fields read.
class SettingsGroup {
  const SettingsGroup({
    required this.key,
    required this.title,
    required this.path,
    required this.readPermission,
    required this.rows,
    this.editPermission,
    this.query,
  });

  final String key;
  final String title;
  final String path;
  final String readPermission;

  /// Null: read-only in the app.
  final String? editPermission;
  final List<SettingRow> Function(Map<String, dynamic> json) rows;
  final Map<String, Object> Function()? query;
}

String _minutes(Object? v) => v is num ? '${v.toInt()} min' : fmt.dash;

String _pct(Object? v) {
  final n = num.tryParse('${v ?? ''}');
  if (n == null) return fmt.dash;
  return '${n == n.roundToDouble() ? n.toInt() : n}%';
}

List<int> _days(Object? v) => [
  for (final d in v as List? ?? const [])
    if (d is num) d.toInt(),
];

List<SettingRow> trackingRows(Map<String, dynamic> j) {
  final ping = j['pingIntervalS'];
  return [
    ('Work days', fmt.weekdays(_days(j['workDays']))),
    (
      'Work hours',
      '${fmt.clock(j['workStart'] as String?)} – '
          '${fmt.clock(j['workEnd'] as String?)}',
    ),
    ('Alarm when still for', _minutes(j['inactivityMinutes'])),
    (
      'Counts as still within',
      j['radiusM'] is num ? '${(j['radiusM'] as num).toInt()} m' : fmt.dash,
    ),
    (
      'Location every',
      ping is num
          ? (ping % 60 == 0 ? _minutes(ping ~/ 60) : '${ping.toInt()} seconds')
          : fmt.dash,
    ),
    ('Signal lost after', _minutes(j['signalLostMinutes'])),
    (
      'Escalation wait',
      j['escalationTimeoutMinutes'] is num
          ? '${_minutes(j['escalationTimeoutMinutes'])} per level'
          : fmt.dash,
    ),
  ];
}

List<SettingRow> pricingRows(Map<String, dynamic> j) => [
  ('Invoices use', '${j['invoicePriceType'] ?? fmt.dash}'),
  ('TP', '${_pct(j['tpPct'])} below MRP'),
  ('DP', '${_pct(j['dpPct'])} below MRP'),
];

List<SettingRow> attendanceRows(Map<String, dynamic> j) => [
  ('Office starts', fmt.clock(j['officeStart'] as String?)),
  ('Late after', fmt.clock(j['lateThreshold'] as String?)),
  ('Early check-out before', fmt.clock(j['earlyCheckOutThreshold'] as String?)),
  ('Office closes', fmt.clock(j['officeClose'] as String?)),
  (
    'One day\'s pay off for every',
    j['lateRuleDays'] is num
        ? '${(j['lateRuleDays'] as num).toInt()} late days'
        : fmt.dash,
  ),
];

List<SettingRow> calendarRows(Map<String, dynamic> j) {
  final off = _days(j['weeklyOffDays']);
  final holidays = j['holidays'] as List? ?? const [];
  return [
    ('Weekly off days', off.isEmpty ? 'None' : fmt.weekdays(off)),
    if (holidays.isEmpty) ('Holidays', 'None this year'),
    for (final h in holidays)
      if (h is Map) (fmt.date(h['date']), '${h['name'] ?? ''}'),
  ];
}

List<SettingRow> payrollRows(Map<String, dynamic> j) {
  final split = j['allowanceSplit'] as List? ?? const [];
  return [
    (
      'Day rate',
      switch (j['dayRateBasis']) {
        'calendar_30' => 'Monthly pay ÷ 30',
        'working_days' => 'Monthly pay ÷ working days',
        final v => '${v ?? fmt.dash}',
      },
    ),
    (
      'Day rate from',
      switch (j['dayRateBase']) {
        'gross' => 'Gross salary',
        'basic' => 'Basic salary',
        final v => '${v ?? fmt.dash}',
      },
    ),
    ('Basic', _pct(j['basicPercent'])),
    for (final a in split)
      if (a is Map) ('${a['name'] ?? ''}', _pct(a['percent'])),
  ];
}

List<SettingRow> securityRows(Map<String, dynamic> j) => [
  (
    'Two-factor login',
    j['require2fa'] == true ? 'Required for everyone' : 'Each user chooses',
  ),
];

/// The groups in the order shown (settings-audit.md).
final settingsGroups = <SettingsGroup>[
  const SettingsGroup(
    key: 'tracking',
    title: 'Field tracking',
    path: '/settings/tracking',
    readPermission: 'tracking.settings',
    editPermission: 'tracking.settings',
    rows: trackingRows,
  ),
  const SettingsGroup(
    key: 'pricing',
    title: 'Pricing',
    path: '/settings/pricing',
    // Only those who manage it see it (D-075); the order screen reads the
    // price type on its own.
    readPermission: 'pricing.manage',
    editPermission: 'pricing.manage',
    rows: pricingRows,
  ),
  const SettingsGroup(
    key: 'attendance',
    title: 'Attendance rules',
    path: '/settings/attendance',
    readPermission: 'attendance.self',
    rows: attendanceRows,
  ),
  SettingsGroup(
    key: 'calendar',
    title: 'Work calendar ${fmt.toDhaka(DateTime.now()).year}',
    path: '/settings/calendar',
    readPermission: 'attendance.view',
    rows: calendarRows,
    query: () => {'year': fmt.toDhaka(DateTime.now()).year},
  ),
  const SettingsGroup(
    key: 'payroll',
    title: 'Payroll',
    path: '/settings/payroll',
    readPermission: 'payroll.view',
    rows: payrollRows,
  ),
  const SettingsGroup(
    key: 'security',
    title: 'Security',
    path: '/settings/security',
    readPermission: 'security.manage',
    rows: securityRows,
  ),
];

/// The groups this user may read.
List<SettingsGroup> visibleGroups(Me me) => [
  for (final g in settingsGroups)
    if (me.can(g.readPermission)) g,
];

class SettingsRepository {
  SettingsRepository(this._api, this._db);
  final ApiClient _api;
  final AppDatabase _db;

  Future<Saved<List<SettingRow>>> read(SettingsGroup g) => cachedFetch(
    _db,
    'settings.${g.key}',
    () async => (await _api.get<Map<String, dynamic>>(
      g.path,
      query: g.query?.call(),
    )).data,
    (j) => g.rows(j as Map<String, dynamic>),
  );
}

final settingsRepositoryProvider = Provider(
  (ref) => SettingsRepository(
    ref.watch(apiClientProvider),
    ref.watch(databaseProvider),
  ),
);

final settingsGroupProvider = FutureProvider.autoDispose
    .family<Saved<List<SettingRow>>, String>((ref, key) {
      final g = settingsGroups.firstWhere((g) => g.key == key);
      return ref.watch(settingsRepositoryProvider).read(g);
    });
