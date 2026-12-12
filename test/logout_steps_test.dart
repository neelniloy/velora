import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/auth/data/auth_repository.dart';
import 'package:velora/features/auth/session_controller.dart';

import 'support/fake_server.dart';

class _Auth extends Fake implements AuthRepository {
  _Auth(this.calls);
  final List<String> calls;

  @override
  Future<void> logout() async => calls.add('server logout');
}

void main() {
  test('logout runs the steps of features that watch the session '
      '(push unregisters) first, without a dependency cycle', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = FakeServer((_) => (204, null));
    final calls = <String>[];
    final db = AppDatabase(NativeDatabase.memory());

    // Like the push controller: depends on the session, adds a step.
    final watcher = Provider<void>((ref) {
      ref.watch(sessionProvider);
      Future<void> step() async => calls.add('unregister');
      final steps = ref.read(beforeLogoutProvider)..add(step);
      ref.onDispose(() => steps.remove(step));
    });

    final c = ProviderContainer(
      overrides: [
        secureStoreProvider.overrideWithValue(store),
        apiClientProvider.overrideWithValue(
          ApiClient(
            store: store,
            deviceHeaders: DeviceHeaders(store),
            dio: dio,
          ),
        ),
        authRepositoryProvider.overrideWithValue(_Auth(calls)),
        databaseProvider.overrideWithValue(db),
      ],
    );
    addTearDown(() async {
      c.dispose();
      await db.close();
    });

    c.listen(watcher, (_, _) {});
    await c.read(sessionProvider.notifier).logout();

    expect(calls, ['unregister', 'server logout']);
    expect(c.read(sessionProvider), isA<SignedOut>());
  });
}
