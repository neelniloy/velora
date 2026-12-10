import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/data/auth_repository.dart';
import 'db/app_database.dart';
import 'network/api_client.dart';
import 'network/device_headers.dart';
import 'storage/secure_store.dart';
import 'sync/sync_engine.dart';

/// Created once in `main()` (they need async setup) and injected with
/// `ProviderScope(overrides: …)`.
final secureStoreProvider = Provider<SecureStore>(
  (_) => throw UnimplementedError('overridden in main()'),
);
final deviceHeadersProvider = Provider<DeviceHeaders>(
  (_) => throw UnimplementedError('overridden in main()'),
);
final databaseProvider = Provider<AppDatabase>(
  (_) => throw UnimplementedError('overridden in main()'),
);

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    store: ref.watch(secureStoreProvider),
    deviceHeaders: ref.watch(deviceHeadersProvider),
  ),
);

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(apiClientProvider)),
);

/// One sync engine for the app's life; started by the home shell for the
/// signed-in user and stopped on sign-out.
final syncEngineProvider = Provider<SyncEngine>((ref) {
  final engine = SyncEngine(
    db: ref.watch(databaseProvider),
    api: ref.watch(apiClientProvider),
  );
  ref.onDispose(engine.stop);
  return engine;
});
