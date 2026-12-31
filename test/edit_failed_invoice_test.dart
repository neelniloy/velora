import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/core/sync/sync_engine.dart';
import 'package:velora/features/invoices/data/order_repository.dart';

import 'support/fake_server.dart';

const _me = 'user-1';
const _dist = 'dist-1';

ProductRow _product(String id, String price) => ProductRow(
  id: id,
  name: 'Product $id',
  brand: null,
  sku: null,
  unit: 'pcs',
  categoryId: 'c',
  categoryName: 'Biscuits',
  mrp: price,
  invoicePrice: price,
);

/// Editing an invoice the server turned down (offline-sync.md: "Product
/// deactivated while offline → the SO edits the order").
void main() {
  /// Waits for [done], however busy the PC is.
  Future<void> until(FutureOr<bool> Function() done) async {
    for (var i = 0; i < 1500; i++) {
      if (await done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('waited too long');
  }

  late AppDatabase db;
  late FakeServer server;
  late OrderRepository repo;
  late SyncEngine engine;
  var reply = (422, <String, Object?>{});

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({'refresh_token': 'rt'});
    db = AppDatabase(NativeDatabase.memory());
    reply = (
      201,
      {
        'data': {
          'id': 'i-1',
          'invoiceNo': 'INV-2612-000009',
          'total': '216.00',
          'itemCount': 1,
        },
      },
    );
    server = FakeServer((_) => reply);
    final store = SecureStore();
    final api = ApiClient(
      store: store,
      deviceHeaders: DeviceHeaders(store),
      dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = server,
    )..setTokens(const TokenPair('at', 'rt'));
    engine = SyncEngine(db: db, api: api)..debugSetUser(_me);
    repo = OrderRepository(db, engine);

    await db
        .into(db.localInvoices)
        .insert(
          LocalInvoicesCompanion.insert(
            id: 'i-1',
            userId: _me,
            distributorId: _dist,
            distributorName: 'ABC',
            outletId: 'o-1',
            outletName: 'Mayer Doa Store',
            clientCreatedAt: DateTime.utc(2026, 12, 10, 5),
            note: const Value('Deliver tomorrow'),
            linesJson: '[]',
            itemCount: 2,
            total: '1600.00',
            syncStatus: const Value('failed'),
            errorMessage: const Value('A product is no longer sold.'),
          ),
        );
    await db
        .into(db.outbox)
        .insert(
          OutboxCompanion.insert(
            id: 'i-1',
            kind: 'invoice',
            payload: jsonEncode({
              'id': 'i-1',
              'distributorId': _dist,
              'outletId': 'o-1',
              'clientCreatedAt': '2026-12-10T05:00:00.000Z',
              'note': 'Deliver tomorrow',
              'lat': 23.75,
              'lng': 90.39,
              'items': [
                {'productId': 'gone', 'qty': 5},
                {'productId': 'p1', 'qty': 12},
              ],
            }),
            createdAt: DateTime(2026, 12, 10, 11),
            userId: const Value(_me),
            status: const Value('failed'),
            attempts: const Value(1),
            lastErrorCode: const Value('PRODUCT_INACTIVE'),
            lastErrorMessage: const Value('A product is no longer sold.'),
          ),
        );
  });
  tearDown(() async {
    // Let the send the edit started finish before the database closes.
    engine.stop();
    await until(() => !engine.debugRunning);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await db.close();
  });

  Future<void> sent() =>
      until(() async => (await db.select(db.outbox).get()).isEmpty);

  test('a failed invoice can be loaded for editing', () async {
    final found = await repo.failedInvoice('i-1');
    expect(found?.$1.outletName, 'Mayer Doa Store');
    expect(found?.$2, isNull); // outlet not cached: the screen uses the name
  });

  test('the edited order is sent with the same id, time and place', () async {
    final ok = await repo.resendEdited(
      id: 'i-1',
      lines: [OrderLine(_product('p1', '108.00'), 2)],
      note: '  Call first ',
    );
    expect(ok, isTrue);
    await sent();

    expect(server.count('/invoices'), 1);
    final body = server.calls.single.data as Map;
    expect(body['id'], 'i-1');
    expect(body['outletId'], 'o-1');
    expect(body['clientCreatedAt'], '2026-12-10T05:00:00.000Z');
    expect(body['lat'], 23.75);
    expect(body['note'], 'Call first');
    expect(body['items'], [
      {'productId': 'p1', 'qty': 2},
    ]);
    final inv = await db.select(db.localInvoices).getSingle();
    expect(inv.syncStatus, 'synced');
    expect(inv.invoiceNo, 'INV-2612-000009');
    expect(inv.errorMessage, isNull);
  });

  test('refused for stock: the edit is sent as taken now, same id', () async {
    await (db.update(db.outbox)..where((o) => o.id.equals('i-1'))).write(
      const OutboxCompanion(lastErrorCode: Value('STOCK_INSUFFICIENT')),
    );
    // The first send meets a busy server, so there is an automatic retry.
    final accepted = reply;
    reply = (
      503,
      {
        'error': <String, Object?>{'code': 'INTERNAL_ERROR'},
      },
    );
    final before = DateTime.now().toUtc();
    await repo.resendEdited(
      id: 'i-1',
      lines: [OrderLine(_product('p1', '108.00'), 2)],
    );
    final after = DateTime.now().toUtc();
    await until(
      () async => (await db.select(db.outbox).getSingle()).attempts > 0,
    );
    final first = Map.of(server.calls.first.data as Map);
    expect(first['id'], 'i-1');
    expect(first['lat'], 23.75);
    final taken = DateTime.parse(first['clientCreatedAt'] as String);
    expect(taken.isBefore(before), isFalse);
    expect(taken.isAfter(after), isFalse);

    // The list shows (and sorts by) the new time.
    final inv = await db.select(db.localInvoices).getSingle();
    expect(inv.clientCreatedAt.difference(taken).inSeconds.abs(), lessThan(2));

    // The retry keeps the time of the edit.
    reply = accepted;
    await engine.syncNow();
    await sent();
    expect(server.count('/invoices'), greaterThan(1));
    expect(
      server.calls.map((c) => (c.data as Map)['clientCreatedAt']).toSet(),
      {first['clientCreatedAt']},
    );
  });

  test('the local copy shows the edit while it waits', () async {
    reply = (
      503,
      {
        'error': <String, Object?>{'code': 'INTERNAL_ERROR'},
      },
    );
    await repo.resendEdited(
      id: 'i-1',
      lines: [OrderLine(_product('p1', '108.00'), 3)],
      note: '',
    );

    final inv = await db.select(db.localInvoices).getSingle();
    expect(inv.itemCount, 1);
    expect(inv.total, '324.00');
    expect(inv.note, isNull);
    expect(jsonDecode(inv.linesJson), [
      {
        'productId': 'p1',
        'name': 'Product p1',
        'unit': 'pcs',
        'price': '108.00',
        'qty': 3,
      },
    ]);
    // An emptied note is left out of what is sent.
    final row = await db.select(db.outbox).getSingle();
    expect((jsonDecode(row.payload) as Map).containsKey('note'), isFalse);
    expect(row.lastErrorCode, isNot('PRODUCT_INACTIVE'));
  });

  test('only a failed invoice can be edited', () async {
    await (db.update(db.outbox)..where((o) => o.id.equals('i-1'))).write(
      const OutboxCompanion(status: Value('sending')),
    );

    expect(await repo.failedInvoice('i-1'), isNull);
    final ok = await repo.resendEdited(
      id: 'i-1',
      lines: [OrderLine(_product('p1', '108.00'), 2)],
    );
    expect(ok, isFalse);
    final row = await db.select(db.outbox).getSingle();
    expect(row.status, 'sending');
    expect(jsonDecode(row.payload)['items'], hasLength(2));
  });

  test('an order with no lines left is not sent', () async {
    expect(await repo.resendEdited(id: 'i-1', lines: const []), isFalse);
    expect((await db.select(db.outbox).getSingle()).status, 'failed');
  });
}
