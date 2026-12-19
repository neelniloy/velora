import 'dart:ui' show IsolateNameServer;

/// Messages to the tracking service, from any isolate of the app's process:
/// the app, or the notification-action isolate. All values are plain
/// (String, num, bool, Map, List) so they cross isolates as-is.
abstract final class TrackingBus {
  /// Why the service stopped: the server has a check-out made by a manager or
  /// on another phone. The app re-reads today's attendance on it.
  static const checkedOutElsewhere = 'Checked out elsewhere';

  static const servicePort = 'velora.tracking.service';

  /// False when the service isn't running.
  static bool send(Map<String, Object?> message) {
    final port = IsolateNameServer.lookupPortByName(servicePort);
    if (port == null) return false;
    port.send(message);
    return true;
  }

  /// The SO did something (invoice, outlet, used the app): the inactivity
  /// timer starts again (BR-7.2). Safe to call when nothing is running.
  static void activity() => send({'type': 'activity'});

  /// The tracking settings changed (`tracking_config_changed`): the running
  /// service fetches them again now, not at its next 30-minute refresh.
  static bool refreshConfig() => send({'type': 'refreshConfig'});

  static bool answer(String alertId, String response, DateTime at) => send({
    'type': 'answer',
    'alertId': alertId,
    'response': response,
    'at': at.toUtc().toIso8601String(),
  });
}

/// The SO's two answers (docs/api/tracking.md `so-response`).
abstract final class AlarmAnswer {
  static const working = 'working';
  static const acknowledged = 'acknowledged';
}
