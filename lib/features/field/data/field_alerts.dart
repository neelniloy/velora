import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../auth/session_controller.dart';

/// Field alert types (docs/api/tracking.md).
enum AlertType {
  inactivity('inactivity', 'Inactive'),
  signalLost('signal_lost', 'Signal lost'),
  zoneExit('zone_exit', 'Left zone');

  const AlertType(this.api, this.label);
  final String api;
  final String label;

  static AlertType? parse(String? s) {
    for (final t in values) {
      if (t.api == s) return t;
    }
    return null;
  }
}

class Person {
  const Person(this.id, this.name, {this.phone});
  final String id;
  final String name;
  final String? phone;

  static Person? from(Object? j) => j is Map
      ? Person(
          j['id'] as String,
          j['name'] as String? ?? '',
          phone: j['phone'] as String?,
        )
      : null;
}

class Escalation {
  const Escalation({
    required this.level,
    required this.user,
    required this.buzzer,
    required this.notifiedAt,
    required this.respondedAt,
  });
  final int level;
  final Person? user;

  /// `buzzer` rings that manager; `info` only tells them.
  final bool buzzer;
  final DateTime? notifiedAt;
  final DateTime? respondedAt;

  factory Escalation.fromJson(Map<String, dynamic> j) => Escalation(
    level: (j['level'] as num).toInt(),
    user: Person.from(j['user']),
    buzzer: j['kind'] == 'buzzer',
    notifiedAt: DateTime.tryParse(j['notifiedAt'] as String? ?? ''),
    respondedAt: DateTime.tryParse(j['respondedAt'] as String? ?? ''),
  );
}

class FieldAlert {
  const FieldAlert({
    required this.id,
    required this.typeRaw,
    required this.open,
    required this.so,
    required this.zoneName,
    required this.startedAt,
    required this.lat,
    required this.lng,
    required this.soResponse,
    required this.soRespondedAt,
    required this.currentLevel,
    required this.resolvedAt,
    required this.durationS,
    required this.resolvedBy,
    required this.note,
    required this.escalations,
  });

  final String id;
  final String typeRaw;
  final bool open;
  final Person so;
  final String? zoneName;
  final DateTime startedAt;
  final double? lat;
  final double? lng;

  /// `working` or `acknowledged` when the SO answered.
  final String? soResponse;
  final DateTime? soRespondedAt;
  final int currentLevel;
  final DateTime? resolvedAt;
  final int? durationS;

  /// Null when the server resolved it (or still open).
  final Person? resolvedBy;
  final String? note;

  /// Only in the detail.
  final List<Escalation>? escalations;

  AlertType? get type => AlertType.parse(typeRaw);
  String get typeLabel => type?.label ?? typeRaw.replaceAll('_', ' ');
  bool get located => lat != null && lng != null;

  /// How long it lasted: the server's `durationS` once resolved; while
  /// open, the time since it started (a clock reading, not a figure).
  Duration lasted(DateTime now) => durationS != null
      ? Duration(seconds: durationS!)
      : now.difference(startedAt);

  factory FieldAlert.fromJson(Map<String, dynamic> j) => FieldAlert(
    id: j['id'] as String,
    typeRaw: j['type'] as String? ?? '',
    open: j['status'] == 'open',
    so: Person.from(j['so']) ?? const Person('', 'Unknown'),
    zoneName: (j['zone'] as Map?)?['name'] as String?,
    startedAt: DateTime.parse(j['startedAt'] as String),
    lat: (j['lat'] as num?)?.toDouble(),
    lng: (j['lng'] as num?)?.toDouble(),
    soResponse: j['soResponse'] as String?,
    soRespondedAt: DateTime.tryParse(j['soRespondedAt'] as String? ?? ''),
    currentLevel: (j['currentLevel'] as num?)?.toInt() ?? 0,
    resolvedAt: DateTime.tryParse(j['resolvedAt'] as String? ?? ''),
    durationS: (j['durationS'] as num?)?.toInt(),
    resolvedBy: Person.from(j['resolvedBy']),
    note: (j['note'] as String?)?.trim().isEmpty ?? true
        ? null
        : (j['note'] as String).trim(),
    escalations: j['escalations'] is List
        ? [
            for (final e in j['escalations'] as List)
              Escalation.fromJson((e as Map).cast()),
          ]
        : null,
  );
}

/// One step of the detail's timeline, oldest first.
class TimelineStep {
  const TimelineStep(this.at, this.title, this.detail, {this.done = true});
  final DateTime? at;
  final String title;
  final String? detail;

  /// False for a manager who was notified but hasn't answered.
  final bool done;
}

String _answer(String? r) => switch (r) {
  'working' => "I'm working",
  'acknowledged' => 'Acknowledged',
  _ => r ?? '',
};

List<TimelineStep> timelineOf(FieldAlert a) {
  final steps = <TimelineStep>[
    TimelineStep(
      a.startedAt,
      'Alert started',
      [a.typeLabel, ?a.zoneName].join(' · '),
    ),
  ];
  final esc = [...?a.escalations]
    ..sort((x, y) {
      final byLevel = x.level.compareTo(y.level);
      return byLevel != 0
          ? byLevel
          : (x.notifiedAt ?? a.startedAt).compareTo(
              y.notifiedAt ?? a.startedAt,
            );
    });
  for (final e in esc) {
    final who = e.user?.name ?? 'A manager';
    steps.add(
      TimelineStep(
        e.notifiedAt,
        e.buzzer
            ? '$who buzzed (level ${e.level})'
            : '$who told (level ${e.level})',
        e.respondedAt != null ? 'Answered ${fmt.time(e.respondedAt)}' : null,
        done: !e.buzzer || e.respondedAt != null || !a.open,
      ),
    );
  }
  if (a.soResponse != null) {
    steps.add(
      TimelineStep(
        a.soRespondedAt,
        '${a.so.name} answered: ${_answer(a.soResponse)}',
        null,
      ),
    );
  }
  if (!a.open) {
    steps.add(
      TimelineStep(
        a.resolvedAt,
        a.resolvedBy != null
            ? 'Resolved by ${a.resolvedBy!.name}'
            : a.soResponse != null
            ? 'Resolved'
            : 'Resolved automatically',
        a.note,
      ),
    );
  }
  steps.sort((x, y) {
    if (x.at == null || y.at == null) return 0;
    return x.at!.compareTo(y.at!);
  });
  return steps;
}

/// The list's filters.
class AlertFilter {
  const AlertFilter({this.openOnly = true, this.days = 7, this.type});

  /// Only alerts still open.
  final bool openOnly;

  /// Today (1), the last 7 days, or the last 30.
  final int days;
  final AlertType? type;

  AlertFilter copyWith({
    bool? openOnly,
    int? days,
    AlertType? Function()? type,
  }) => AlertFilter(
    openOnly: openOnly ?? this.openOnly,
    days: days ?? this.days,
    type: type == null ? this.type : type(),
  );

  Map<String, dynamic> params(DateTime now) => {
    'from': fmt.apiDate(now.subtract(Duration(days: days - 1))),
    'to': fmt.apiDate(now),
    if (openOnly) 'status': 'open',
    'type': ?type?.api,
  };

  @override
  bool operator ==(Object other) =>
      other is AlertFilter &&
      other.openOnly == openOnly &&
      other.days == days &&
      other.type == type;

  @override
  int get hashCode => Object.hash(openOnly, days, type);
}

class AlertsPage {
  const AlertsPage(this.rows, this.total);
  final List<FieldAlert> rows;
  final int total;
}

class FieldRepository {
  FieldRepository(this._api);
  final ApiClient _api;
  static const pageSize = 50;

  Future<AlertsPage> page(AlertFilter f, int page, {DateTime? now}) async {
    final res = await _api.get<List<dynamic>>(
      '/tracking/alerts',
      query: {
        ...f.params(now ?? DateTime.now()),
        'page': page,
        'limit': pageSize,
      },
    );
    final rows = [
      for (final j in res.data) FieldAlert.fromJson((j as Map).cast()),
    ];
    return AlertsPage(
      rows,
      (res.meta?['total'] as num?)?.toInt() ?? rows.length,
    );
  }

  Future<FieldAlert> detail(String id) async => FieldAlert.fromJson(
    (await _api.get<Map<String, dynamic>>('/tracking/alerts/$id')).data,
  );

  /// A manager answers: stops the escalation and resolves the alert.
  Future<FieldAlert> acknowledge(String id, String? note) async =>
      FieldAlert.fromJson(
        (await _api.post<Map<String, dynamic>>(
          '/tracking/alerts/$id/respond',
          body: {'action': 'acknowledged', 'note': ?note},
        )).data,
      );
}

final fieldRepositoryProvider = Provider(
  (ref) => FieldRepository(ref.watch(apiClientProvider)),
);

final alertDetailProvider = FutureProvider.autoDispose
    .family<FieldAlert, String>(
      (ref, id) => ref.read(fieldRepositoryProvider).detail(id),
    );

/// The list's filter, kept while the user moves between tabs.
final alertFilterProvider =
    NotifierProvider<AlertFilterController, AlertFilter>(
      AlertFilterController.new,
    );

class AlertFilterController extends Notifier<AlertFilter> {
  @override
  AlertFilter build() {
    ref.watch(currentUserIdProvider);
    return const AlertFilter();
  }

  void set(AlertFilter f) => state = f;
}
