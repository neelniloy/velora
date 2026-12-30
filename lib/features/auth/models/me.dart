/// `GET /auth/me` (`MeResponse`). The app decides what to show from
/// [permissions], never from the role name (overview §6.1).
class Me {
  const Me({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.role,
    required this.permissions,
    required this.reportsTo,
    required this.zones,
    required this.areas,
    required this.distributors,
    required this.tracking,
    required this.mustChangePassword,
    required this.twoFactor,
    required this.sessionExpiresAt,
    required this.serverTime,
    required this.raw,
    this.employeeCode,
    this.avatarUrl,
    this.company,
    this.workHours,
  });

  final String id;
  final String name;
  final String phone;
  final String? email;
  final String? employeeCode;

  /// The profile photo's path under the API base (users-roles.md
  /// "Profile photo"); null: show initials.
  final String? avatarUrl;

  /// The group company that employs them, and the hours that apply to them.
  /// Null on a profile saved before the server sent them.
  final CompanyRef? company;
  final WorkHours? workHours;
  final RoleRef role;
  final Set<String> permissions;
  final Ref? reportsTo;
  final List<Ref> zones;
  final List<Ref> areas;
  final List<DistributorRef> distributors;
  final TrackingConfig tracking;
  final bool mustChangePassword;
  final TwoFactorStatus twoFactor;
  final DateTime? sessionExpiresAt;
  final DateTime? serverTime;

  /// The JSON this was read from, cached so the app opens offline.
  final Map<String, dynamic> raw;

  bool can(String permission) => permissions.contains(permission);
  bool canAny(Iterable<String> ps) => ps.any(permissions.contains);

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  /// Two-factor setup must be shown before Home: always while required and
  /// off, and once (with "Skip for now") while optional and not skipped.
  bool get needsTwoFactorSetup =>
      !twoFactor.enabled && (twoFactor.required || !twoFactor.skipped);

  factory Me.fromJson(Map<String, dynamic> j) {
    final scope = (j['scope'] as Map?)?.cast<String, dynamic>() ?? const {};
    return Me(
      id: j['id'] as String,
      name: j['name'] as String,
      phone: j['phone'] as String,
      email: j['email'] as String?,
      employeeCode: j['employeeCode'] as String?,
      avatarUrl: j['avatarUrl'] as String?,
      company: CompanyRef.tryParse(j['company']),
      workHours: WorkHours.tryParse(j['workHours']),
      role: RoleRef.fromJson((j['role'] as Map).cast()),
      permissions: {...(j['permissions'] as List? ?? const []).cast<String>()},
      reportsTo: j['reportsTo'] == null
          ? null
          : Ref.fromJson((j['reportsTo'] as Map).cast()),
      zones: Ref.list(scope['zones']),
      areas: Ref.list(scope['areas']),
      distributors: [
        for (final d in (j['distributors'] as List? ?? const []))
          DistributorRef.fromJson((d as Map).cast()),
      ],
      tracking: TrackingConfig.fromJson((j['tracking'] as Map).cast()),
      mustChangePassword: j['mustChangePassword'] as bool? ?? false,
      twoFactor: TwoFactorStatus.fromJson((j['twoFactor'] as Map).cast()),
      sessionExpiresAt: DateTime.tryParse('${j['sessionExpiresAt']}'),
      serverTime: DateTime.tryParse('${j['serverTime']}'),
      raw: j,
    );
  }
}

class Ref {
  const Ref(this.id, this.name);
  final String id;
  final String name;

  factory Ref.fromJson(Map<String, dynamic> j) =>
      Ref(j['id'] as String, j['name'] as String);

  static List<Ref> list(Object? v) => [
    for (final r in (v as List? ?? const [])) Ref.fromJson((r as Map).cast()),
  ];
}

class CompanyRef {
  const CompanyRef(this.id, this.name, this.logoUrl);
  final String id;
  final String name;

  /// A path under the API base; null: show the name only.
  final String? logoUrl;

  static CompanyRef? tryParse(Object? j) => j is! Map || j['name'] is! String
      ? null
      : CompanyRef(
          j['id'] as String? ?? '',
          j['name'] as String,
          j['logoUrl'] as String?,
        );
}

/// The hours a person is judged by: their shift's, or the office's
/// (BR-11.15). All `HH:mm`, Asia/Dhaka.
class WorkHours {
  const WorkHours({
    required this.shiftName,
    required this.officeStart,
    required this.lateThreshold,
    required this.officeClose,
  });

  /// Null: office hours.
  final String? shiftName;
  final String officeStart;
  final String lateThreshold;
  final String officeClose;

  static WorkHours? tryParse(Object? j) {
    if (j is! Map ||
        j['officeStart'] is! String ||
        j['lateThreshold'] is! String ||
        j['officeClose'] is! String) {
      return null;
    }
    return WorkHours(
      shiftName: (j['shift'] as Map?)?['name'] as String?,
      officeStart: j['officeStart'] as String,
      lateThreshold: j['lateThreshold'] as String,
      officeClose: j['officeClose'] as String,
    );
  }
}

class RoleRef {
  const RoleRef(this.id, this.name, this.level);
  final String id;
  final String name;

  /// Super Admin 100, Admin 90, RMM 70, ASM 50, SO 10. Custom roles set
  /// their own. For display and ordering only, not for permissions.
  final int level;

  factory RoleRef.fromJson(Map<String, dynamic> j) => RoleRef(
    j['id'] as String,
    j['name'] as String,
    (j['level'] as num).toInt(),
  );
}

class DistributorRef {
  const DistributorRef(this.id, this.name, this.code, this.zone);
  final String id;
  final String name;
  final String code;
  final Ref zone;

  factory DistributorRef.fromJson(Map<String, dynamic> j) => DistributorRef(
    j['id'] as String,
    j['name'] as String,
    j['code'] as String,
    Ref.fromJson((j['zone'] as Map).cast()),
  );
}

class TrackingConfig {
  const TrackingConfig({
    required this.enabled,
    required this.workDays,
    required this.workStart,
    required this.workEnd,
    required this.inactivityMinutes,
    required this.radiusM,
    required this.pingIntervalS,
  });

  /// True only for field staff who send pings.
  final bool enabled;

  /// ISO weekdays, 1 = Monday … 7 = Sunday.
  final List<int> workDays;

  /// `HH:mm`, Asia/Dhaka.
  final String workStart;
  final String workEnd;
  final int inactivityMinutes;
  final int radiusM;
  final int pingIntervalS;

  factory TrackingConfig.fromJson(Map<String, dynamic> j) => TrackingConfig(
    enabled: j['enabled'] as bool,
    workDays: [for (final d in j['workDays'] as List) (d as num).toInt()],
    workStart: j['workStart'] as String,
    workEnd: j['workEnd'] as String,
    inactivityMinutes: (j['inactivityMinutes'] as num).toInt(),
    radiusM: (j['radiusM'] as num).toInt(),
    pingIntervalS: (j['pingIntervalS'] as num).toInt(),
  );
}

class TwoFactorStatus {
  const TwoFactorStatus({
    required this.required,
    required this.enabled,
    required this.skipped,
    required this.recoveryCodesLeft,
  });

  final bool required;
  final bool enabled;
  final bool skipped;
  final int recoveryCodesLeft;

  factory TwoFactorStatus.fromJson(Map<String, dynamic> j) => TwoFactorStatus(
    required: j['required'] as bool,
    enabled: j['enabled'] as bool,
    skipped: j['skipped'] as bool,
    recoveryCodesLeft: (j['recoveryCodesLeft'] as num).toInt(),
  );
}
