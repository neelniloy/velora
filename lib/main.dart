import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'app/app.dart';
import 'core/errors/error_reporting.dart';
import 'core/db/app_database.dart';
import 'core/format/format.dart';
import 'core/network/device_headers.dart';
import 'core/providers.dart';
import 'core/storage/secure_store.dart';
import 'core/sync/background_sync.dart';
import 'features/push/push_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Messages from the field-tracking service (its own isolate).
  FlutterForegroundTask.initCommunicationPort();
  LucideIcons.forceCompileTimeTreeShaking();
  initFormats();
  await initPush(); // before the app: the background handler is set here
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final store = SecureStore();
  final headers = DeviceHeaders(store);
  await headers.init();
  final db = AppDatabase();

  final app = ProviderScope(
    // Riverpod 3 retries a failed provider for up to ~30 s by default, so a
    // 404 or being offline showed a spinner that long. The API client
    // already retries network failures once; screens offer Try again.
    retry: (_, _) => null,
    overrides: [
      secureStoreProvider.overrideWithValue(store),
      deviceHeadersProvider.overrideWithValue(headers),
      databaseProvider.overrideWithValue(db),
    ],
    child: const VeloraApp(),
  );

  // After the first frame, so it never delays the app's start.
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => BackgroundSync.register(),
  );

  if (!ErrorReporting.enabled) {
    runApp(app);
    return;
  }
  await SentryFlutter.init(
    ErrorReporting.configure,
    appRunner: () => runApp(SentryWidget(child: app)),
  );
}
