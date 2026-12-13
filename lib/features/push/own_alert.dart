import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../tracking/service/buzzer_store.dart';
import 'push_message.dart';

/// The SO's own zone-exit alert (a level-0 buzzer), kept after its buzzer
/// has gone from the shade (a restart, the app's data cleared, a swipe on
/// a phone that allows it), until it's answered or resolved. The server
/// gives the SO only a count of open alerts (`openAlerts`), so this is the
/// only way the Home card can bring the alert back to answer it.
class OwnAlert {
  OwnAlert(this._store, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final BuzzerStore _store;
  final DateTime Function() _now;

  /// Older than this, it's from another work day: dropped.
  static const keepFor = Duration(hours: 12);

  @visibleForTesting
  static OwnAlert instanceForTest = OwnAlert(
    FileBuzzerStore(name: 'own_alert.json'),
  );
  static OwnAlert get instance => instanceForTest;

  /// Keeps a level-0 buzzer; a resolved push for it forgets it.
  Future<void> onPush(PushMessage m) async {
    switch (actionFor(m)) {
      case PushAction.buzzSo:
        await _store.write(
          jsonEncode({
            'keptAt': _now().toUtc().toIso8601String(),
            'payload': m.encode(),
          }),
        );
      case PushAction.stopBuzzer:
        final kept = await _read();
        if (kept != null && kept.alertId == m.alertId) await clear();
      case _:
        break;
    }
  }

  /// The kept alert, if it's [userId]'s and from today's work.
  Future<PushMessage?> read(String userId) async {
    final m = await _read();
    if (m == null) return null;
    final so = m.data['soId'];
    if (so != null && so.isNotEmpty && so != userId) {
      await clear();
      return null;
    }
    return m;
  }

  Future<PushMessage?> _read() async {
    final raw = await _store.read();
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final at = DateTime.parse(j['keptAt'] as String);
      final m = PushMessage.decode(j['payload'] as String?);
      if (m != null && _now().difference(at) <= keepFor) return m;
    } catch (_) {}
    await clear();
    return null;
  }

  Future<void> clear() => _store.clear();
}
