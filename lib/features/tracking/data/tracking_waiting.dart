import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../auth/session_controller.dart';
import 'tracking_upload.dart';

/// What field-tracking data is still on the phone, for Sync status. The
/// tracking service writes from its own isolate, which the app's live
/// queries don't see, so this also re-reads every few seconds.
final trackingWaitingProvider = StreamProvider.autoDispose<TrackingWaiting>((
  ref,
) {
  final session = ref.watch(sessionProvider);
  if (session is! SignedIn) return Stream.value(const TrackingWaiting());
  final db = ref.watch(databaseProvider);
  final userId = session.me.id;
  final changes = db.tableUpdates(
    TableUpdateQuery.onAllTables([db.pingBuffer, db.trackingAlerts]),
  );
  final ticks = Stream<void>.periodic(const Duration(seconds: 5));
  late final StreamController<TrackingWaiting> out;
  final subs = <StreamSubscription<void>>[];
  Future<void> read() async {
    try {
      final w = await TrackingUploader.waiting(db, userId);
      if (!out.isClosed) out.add(w);
    } catch (_) {
      // Database closing (sign-out): keep the last value.
    }
  }

  out = StreamController<TrackingWaiting>(
    onListen: () {
      unawaited(read());
      subs
        ..add(changes.listen((_) => unawaited(read())))
        ..add(ticks.listen((_) => unawaited(read())));
    },
    onCancel: () async {
      for (final s in subs) {
        await s.cancel();
      }
      await out.close();
    },
  );
  return out.stream;
});
