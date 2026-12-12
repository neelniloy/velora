import 'dart:convert';

import '../notifications/data/notifications.dart';

/// One FCM message (docs/mobile/push-notifications.md): every `data` value
/// is a string, with `type`, `notificationId`, `title` and `body` among them.
class PushMessage {
  const PushMessage(this.data);
  final Map<String, String> data;

  factory PushMessage.from(Map<String, dynamic> raw) =>
      PushMessage({for (final e in raw.entries) e.key: '${e.value}'});

  String get type => data['type'] ?? '';
  String? get notificationId => data['notificationId'];
  String get title => data['title'] ?? '';
  String get body => data['body'] ?? '';
  String? get alertId => data['alertId'];

  /// The escalation level of a buzzer; 0 is the SO's own zone-exit alarm.
  int get level => int.tryParse(data['level'] ?? '') ?? 1;

  /// As an inbox item, so a tap goes where the inbox row would.
  AppNotification asNotification(DateTime now) => AppNotification(
    id: notificationId ?? '',
    type: type,
    title: title,
    body: body,
    data: data,
    readAt: null,
    createdAt: now,
  );

  /// For a local notification's payload, and back.
  String encode() => jsonEncode({'kind': 'push', 'data': data});

  static PushMessage? decode(String? payload) {
    if (payload == null) return null;
    try {
      final m = jsonDecode(payload);
      if (m is! Map || m['kind'] != 'push' || m['data'] is! Map) return null;
      return PushMessage.from((m['data'] as Map).cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }
}

/// What the app does with a push.
enum PushAction {
  /// A manager is buzzed: the alarm until they acknowledge.
  buzzManager,

  /// The SO's own zone-exit alert (level 0): the alarm with their answers.
  buzzSo,

  /// The alert was resolved: stop its alarm if it's ringing.
  stopBuzzer,

  /// Silent: re-read the tracking settings.
  refreshConfig,

  /// Everything else: a normal notification (the app shows it itself while
  /// open; the system shows it otherwise).
  show,
}

PushAction actionFor(PushMessage m) => switch (m.type) {
  'field_alert_buzzer' when m.alertId == null => PushAction.show,
  'field_alert_buzzer' =>
    m.level == 0 ? PushAction.buzzSo : PushAction.buzzManager,
  'field_alert_resolved' => PushAction.stopBuzzer,
  'tracking_config_changed' => PushAction.refreshConfig,
  _ => PushAction.show,
};

/// A push may arrive twice (a retried send): the ids seen lately.
class PushDedupe {
  PushDedupe({this.keep = 50});
  final int keep;
  final _seen = <String>[];

  /// False when [m] was already handled.
  bool first(PushMessage m) {
    final id = m.notificationId;
    if (id == null || id.isEmpty) return true;
    if (_seen.contains(id)) return false;
    _seen.add(id);
    if (_seen.length > keep) _seen.removeAt(0);
    return true;
  }
}
