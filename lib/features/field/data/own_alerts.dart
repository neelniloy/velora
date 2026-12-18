import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../auth/session_controller.dart';
import 'field_alerts.dart';

/// The signed-in SO's own open alerts (`GET /tracking/alerts/mine
/// ?status=open`, `tracking.ping`, docs/api/tracking.md), newest first:
/// what they can still answer with I'm working or Acknowledge after the
/// buzzer is gone. Re-read on app start and on every foreground (Home),
/// and after an answer. Empty for users who aren't tracked.
final myOpenAlertsProvider = FutureProvider.autoDispose<List<FieldAlert>>((
  ref,
) async {
  final session = ref.read(sessionProvider);
  if (session is! SignedIn || !session.me.can('tracking.ping')) return const [];
  final res = await ref
      .read(apiClientProvider)
      .get<List<dynamic>>(
        '/tracking/alerts/mine',
        query: {'status': 'open', 'limit': 100},
      );
  return [
    for (final r in res.data)
      if (r is Map) FieldAlert.fromJson(r.cast()),
  ];
});

/// How an SO reads their own alert's type.
String ownAlertTitle(FieldAlert a) => switch (a.type) {
  AlertType.zoneExit => 'You left your area',
  AlertType.inactivity => 'You stayed in one place',
  AlertType.signalLost => 'Your location stopped reaching us',
  null => a.typeLabel,
};
