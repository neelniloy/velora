import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/invoices/data/invoice_repository.dart';

import 'support/fake_server.dart';

Map<String, Object?> _row(String id) => {
  'id': id,
  'invoiceNo': 'INV-$id',
  'status': 'active',
  'invoiceDate': '2026-12-11',
  'outlet': {'id': 'o', 'name': 'Outlet $id'},
  'distributor': {'id': 'd', 'name': 'ABC Traders'},
  'total': '100.00',
  'itemCount': 1,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(fmt.initFormats);

  late FakeServer server;
  late ProviderContainer c;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    server = FakeServer((o) {
      final q = o.queryParameters['search'] as String?;
      final page = o.queryParameters['page'] as int;
      final rows = q == null
          ? [for (var i = 0; i < 20; i++) _row('p$page-$i')]
          : [_row('hit-$page')];
      return (
        200,
        {
          'data': rows,
          'meta': {'total': q == null ? 45 : 2},
        },
      );
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        currentUserIdProvider.overrideWithValue('u1'),
        apiClientProvider.overrideWithValue(
          ApiClient(
            store: store,
            deviceHeaders: DeviceHeaders(store),
            dio: dio,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
  });

  Future<InvoiceListState> settle() async {
    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final s = c.read(invoiceListProvider);
      if (!s.loading && !s.loadingMore) return s;
    }
    return c.read(invoiceListProvider);
  }

  test('a search reloads from the server, and further pages keep it', () async {
    c.listen(invoiceListProvider, (_, _) {});
    var s = await settle();
    expect(s.error, isNull);
    expect(s.rows, hasLength(20));
    expect(s.search, '');
    expect(server.calls.last.queryParameters.containsKey('search'), isFalse);

    c.read(invoiceSearchProvider.notifier).set('  Karim ');
    s = await settle();
    expect(server.calls.last.queryParameters['search'], 'Karim');
    expect(s.search, 'Karim');
    expect(s.rows!.map((r) => r.id), ['hit-1']);
    expect(s.total, 2);

    await c.read(invoiceListProvider.notifier).loadMore();
    s = c.read(invoiceListProvider);
    expect(server.calls.last.queryParameters['search'], 'Karim');
    expect(server.calls.last.queryParameters['page'], 2);
    expect(s.rows!.map((r) => r.id), ['hit-1', 'hit-2']);
    expect(s.search, 'Karim');
  });

  test('the same search, spaced differently, asks nothing new', () async {
    c.listen(invoiceListProvider, (_, _) {});
    await settle();
    c.read(invoiceSearchProvider.notifier).set('Karim');
    await settle();
    final n = server.count('/invoices');
    c.read(invoiceSearchProvider.notifier).set('Karim ');
    await settle();
    expect(server.count('/invoices'), n);
  });
}
