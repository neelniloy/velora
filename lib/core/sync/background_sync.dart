import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../db/app_database.dart';
import '../../features/push/push_token.dart';
import '../format/format.dart' as fmt;
import '../network/api_client.dart';
import '../network/device_headers.dart';
import '../storage/secure_store.dart';
import 'sync_engine.dart';

/// Sends the outbox while the app is closed (docs/mobile/offline-sync.md:
/// "a periodic background task, every ~15 minutes, best effort"). Android
/// WorkManager runs it when the phone has a network; Android decides the
/// exact time and may delay it on low battery. On iOS it is a
/// `BGAppRefreshTask`: iOS picks the time from how often Velora is used, and
/// never runs it after Velora is closed from the app switcher (until it's
/// opened again).
///
/// It shares the session with the app and the tracking service: tokens
/// come from secure storage, and a refresh goes through the same
/// cross-isolate lock, so a rotated refresh token is never sent twice.
abstract final class BackgroundSync {
  /// On iOS also in `Info.plist` (BGTaskSchedulerPermittedIdentifiers) and
  /// `AppDelegate.swift`.
  static const task = 'velora.outbox';

  /// iOS stops the job after about 30 s; end before that.
  static const _iosLimit = Duration(seconds: 20);

  /// Called once at app start.
  static Future<void> register() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      await Workmanager().initialize(backgroundSyncDispatcher);
      await Workmanager().registerPeriodicTask(
        task,
        task,
        frequency: const Duration(minutes: 15),
        // iOS has no frequency: this is the least time between two runs.
        initialDelay: Platform.isIOS ? const Duration(minutes: 15) : null,
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } catch (e) {
      // Never block the app's start on this.
      debugPrint('Background sync not registered: $e');
    }
  }

  /// One pass. Does nothing when nothing is due. Signed out, it only makes
  /// sure that this phone gets no more pushes (a sign-out without network).
  static Future<void> run() async {
    final store = SecureStore();
    if (await store.readRefreshToken() == null) {
      await PushToken.device().drop(signedOut: () => nobodySignedIn(store));
      return;
    }
    final cached = await store.readCachedMe();
    if (cached == null) return;
    final userId = (jsonDecode(cached) as Map<String, dynamic>)['id'];
    if (userId is! String) return;

    final db = AppDatabase.background();
    try {
      final headers = DeviceHeaders(store);
      final api = ApiClient(store: store, deviceHeaders: headers);
      final engine = SyncEngine(db: db, api: api);
      // Checked before any network call: most runs have nothing to send.
      if (!await engine.hasDue(userId)) return;
      await headers.init();
      await api.adoptStoredAccessToken();
      await engine.drainOnce(userId, limit: Platform.isIOS ? _iosLimit : null);
    } finally {
      await db.close();
    }
  }
}

/// The job's entry point, in its own isolate.
@pragma('vm:entry-point')
void backgroundSyncDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      fmt.initFormats(); // attendance marks carry their Dhaka date
      await BackgroundSync.run();
    } catch (e) {
      debugPrint('Background sync failed: $e');
    }
    // Always "done": the outbox keeps its own retry schedule.
    return true;
  });
}
