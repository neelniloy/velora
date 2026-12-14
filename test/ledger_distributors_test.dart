import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/ledger/data/ledger.dart';

import 'support/fake_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('distributors: every page, not only the first 100', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final all = [
      for (var i = 0; i < 150; i++)
        {
          'id': 'd$i',
          'name': 'Distributor ${i.toString().padLeft(3, '0')}',
          'code': 'D-$i',
          'isActive': true,
          'salesOfficers': [],
          'outstanding': '0.00',
        },
    ];
    final server = FakeServer((o) {
      final page = o.queryParameters['page'] as int;
      final limit = o.queryParameters['limit'] as int;
      return (
        200,
        {
          'data': all.skip((page - 1) * limit).take(limit).toList(),
          'meta': {'page': page, 'limit': limit, 'total': all.length},
        },
      );
    });
    final store = SecureStore();
    final api = ApiClient(
      store: store,
      deviceHeaders: DeviceHeaders(store),
      dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = server,
    );
    final list = (await LedgerRepository(api, db).distributors()).data;
    expect(list, hasLength(150));
    expect(list.last.name, 'Distributor 149');
    expect(server.count('/distributors'), 2);
  });
}
