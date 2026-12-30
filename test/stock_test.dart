import 'dart:convert';
import 'dart:io';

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
import 'package:velora/features/invoices/data/stock.dart';

import 'support/fake_server.dart';

const _me = 'user-1';

/// Stock kept on the phone (docs/api/stock.md "App implementation").
void main() {
  group('migration', () {
    late Directory dir;
    late File file;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('velora-db');
      file = File('${dir.path}/v.sqlite');
    });
    tearDown(() => dir.delete(recursive: true));

    /// A database as an older version left it: today's, minus what came
    /// after [version].
    Future<void> older(int version) async {
      final db = AppDatabase(NativeDatabase(file));
      await db.customStatement('DROP TABLE distributor_stock');
      await db.customStatement('ALTER TABLE outbox DROP COLUMN short_products');
      await db.customStatement(
        'ALTER TABLE local_invoices DROP COLUMN stock_short',
      );
      if (version < 3) {
        await db.customStatement('DROP TABLE tracking_alerts');
      }
      if (version < 2) {
        for (final t in ['categories', 'products', 'outlets']) {
          await db.customStatement('DROP TABLE $t');
        }
        await db.customStatement('DROP TABLE local_invoices');
        for (final c in ['last_error_message', 'user_id']) {
          await db.customStatement('ALTER TABLE outbox DROP COLUMN $c');
        }
      }
      if (version >= 2) {
        await db.customStatement(
          'INSERT INTO local_invoices (id, user_id, distributor_id, '
          'distributor_name, outlet_id, outlet_name, client_created_at, '
          "lines_json, item_count, total) VALUES ('i1', 'u', 'd1', 'ABC', "
          "'o', 'Shop', 1765000000, '[]', 1, '10.00')",
        );
      }
      await db.customStatement(
        "INSERT INTO outbox (id, kind, payload, created_at) VALUES "
        "('i1', 'invoice', '{}', 1765000000)",
      );
      await db.customStatement('PRAGMA user_version = $version');
      await db.close();
    }

    for (final version in [3, 2, 1]) {
      test('from schema $version: unsent work stays, stock is empty', () async {
        await older(version);
        final db = AppDatabase(NativeDatabase(file));
        addTearDown(db.close);
        final row = await db.select(db.outbox).getSingle();
        expect((row.id, row.shortProducts), ('i1', null));
        final invoices = await db.select(db.localInvoices).get();
        if (version >= 2) {
          expect(
            (invoices.single.id, invoices.single.stockShort),
            ('i1', false),
          );
        } else {
          expect(invoices, isEmpty);
        }
        expect(await db.select(db.distributorStock).get(), isEmpty);
        expect(await db.select(db.trackingAlerts).get(), isEmpty);
      });
    }
  });

  group('available', () {
    StockRow saved(String product, int qty) => StockRow(
      distributorId: 'd1',
      productId: product,
      qty: qty,
      readAt: DateTime(2026, 12, 30, 9),
    );
    OutboxEntry order(
      String id,
      Map<String, int> items, {
      String distributor = 'd1',
      String status = 'pending',
      String kind = 'invoice',
    }) => OutboxEntry(
      id: id,
      kind: kind,
      payload: jsonEncode({
        'distributorId': distributor,
        'items': [
          for (final e in items.entries) {'productId': e.key, 'qty': e.value},
        ],
      }),
      status: status,
      attempts: 0,
      createdAt: DateTime(2026, 12, 30),
    );

    test('never read: nothing is known', () {
      expect(AvailableStock.from([], [], 'd1'), isNull);
    });

    test("less this phone's unsent orders for that distributor", () {
      final s = AvailableStock.from(
        [saved('p1', 50), saved('p2', 5), saved('p3', -4)],
        [
          order('a', {'p1': 20}),
          order('b', {'p1': 10, 'p2': 9}, status: 'failed'),
          order('c', {'p1': 100}, distributor: 'd2'),
          order('d', {'p1': 100}, kind: 'outlet'),
        ],
        'd1',
      )!;
      expect(s.of('p1'), 20);
      expect(s.of('p2'), 0, reason: 'never below 0');
      expect(s.of('p3'), 0, reason: 'short after a late order');
      expect(s.of('new'), isNull, reason: 'not in the figures');
    });

    test("the order being edited doesn't count against itself", () {
      final orders = [
        order('a', {'p1': 30}),
        order('b', {'p1': 10}),
      ];
      expect(
        AvailableStock.from(
          [saved('p1', 50)],
          orders,
          'd1',
          editing: 'a',
        )!.of('p1'),
        40,
      );
    });
  });

  group('sync', () {
    late AppDatabase db;
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({'refresh_token': 'rt'});
      db = AppDatabase(NativeDatabase.memory());
    });
    tearDown(() => db.close());

    SyncEngine engine(FakeServer server, {List<String> stockOf = const []}) {
      final store = SecureStore();
      return SyncEngine(
        db: db,
        api: ApiClient(
          store: store,
          deviceHeaders: DeviceHeaders(store),
          dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
            ..httpClientAdapter = server,
        )..setTokens(const TokenPair('at', 'rt')),
      )..debugSetUser(_me, stockOf: stockOf);
    }

    (int, Object?) stockAnswer(Map<String, int> qty) => (
      200,
      {
        'data': [
          for (final e in qty.entries)
            {
              'product': {'id': e.key, 'name': e.key},
              'qty': e.value,
            },
        ],
      },
    );

    Future<void> queue(String id, Map<String, int> items) async {
      await db
          .into(db.localInvoices)
          .insert(
            LocalInvoicesCompanion.insert(
              id: id,
              userId: _me,
              distributorId: 'd1',
              distributorName: 'ABC',
              outletId: 'o',
              outletName: 'Shop',
              clientCreatedAt: DateTime.utc(2026, 12, 30, 5),
              linesJson: '[]',
              itemCount: 1,
              total: '10.00',
            ),
          );
      await db
          .into(db.outbox)
          .insert(
            OutboxCompanion.insert(
              id: id,
              kind: 'invoice',
              payload: jsonEncode({
                'id': id,
                'distributorId': 'd1',
                'outletId': 'o',
                'items': [
                  for (final e in items.entries)
                    {'productId': e.key, 'qty': e.value},
                ],
              }),
              createdAt: DateTime(2026, 12, 30, 11),
              userId: const Value(_me),
            ),
          );
    }

    Future<int?> available(String product) async =>
        (await AvailableStock.read(db, 'd1'))?.of(product);

    test('read again: old figures go, other distributors stay', () async {
      var answer = stockAnswer({'p1': 50, 'p2': 5});
      final server = FakeServer((_) => answer);
      final e = engine(server, stockOf: ['d1', 'd2']);
      expect(await e.refreshStock('d1'), isTrue);
      expect(await e.refreshStock('d2'), isTrue);
      expect(server.calls.first.path, '/stock/distributors/d1');
      expect(server.calls.first.queryParameters, {'limit': 0});
      answer = stockAnswer({'p1': 7});
      await e.refreshStock('d1');
      expect(await available('p1'), 7);
      expect(await available('p2'), isNull);
      expect((await AvailableStock.read(db, 'd2'))!.of('p2'), 5);
    });

    test("couldn't be read: the saved figures stay", () async {
      var answer = stockAnswer({'p1': 50});
      final e = engine(FakeServer((_) => answer), stockOf: ['d1']);
      await e.refreshStock('d1');
      answer = (503, null);
      expect(await e.refreshStock('d1'), isFalse);
      expect(await available('p1'), 50);
    });

    test('nothing is asked for someone who may not see stock', () async {
      final server = FakeServer((_) => stockAnswer({}));
      expect(await engine(server).refreshStock('d1'), isFalse);
      expect(server.calls, isEmpty);
    });

    test('a sent order stays taken off, then the server decides', () async {
      var stock = stockAnswer({'p1': 50});
      final server = FakeServer(
        (o) => o.path == '/invoices'
            ? (
                201,
                {
                  'data': {
                    'id': 'i1',
                    'invoiceNo': 'INV-1',
                    'total': '10.00',
                    'itemCount': 1,
                    'stockShort': true,
                  },
                },
              )
            : stock,
      );
      final e = engine(server, stockOf: ['d1']);
      await e.refreshStock('d1');
      await queue('i1', {'p1': 20});
      expect(await available('p1'), 30);

      // The refresh after the run fails: no 20 units coming back.
      stock = (503, null);
      await e.kick();
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(await available('p1'), 30);
      expect((await db.select(db.localInvoices).getSingle()).stockShort, true);

      stock = stockAnswer({'p1': 28});
      await queue('i2', {'p1': 1});
      await e.kick();
      expect(await available('p1'), 28);
    });

    test('refused for stock: what is short is kept, stock read again, and '
        'an edit clears it', () async {
      var stock = stockAnswer({'p1': 50});
      final server = FakeServer(
        (o) => o.path == '/invoices'
            ? (
                422,
                {
                  'error': {
                    'code': 'STOCK_INSUFFICIENT',
                    'message': 'Not enough stock',
                    'details': {
                      'holder': 'distributor',
                      'items': [
                        {
                          'productId': 'p1',
                          'productName': 'Choco Cream',
                          'available': 8,
                          'requested': 20,
                        },
                      ],
                    },
                  },
                },
              )
            : stock,
      );
      final e = engine(server, stockOf: ['d1']);
      await e.refreshStock('d1');
      await queue('i1', {'p1': 20});
      stock = stockAnswer({'p1': 8});
      await e.kick();

      final row = await db.select(db.outbox).getSingle();
      expect((row.status, row.lastErrorCode), ('failed', 'STOCK_INSUFFICIENT'));
      final short = shortProductsOf(row).single;
      expect(
        (short.productName, short.available, short.requested),
        ('Choco Cream', 8, 20),
      );
      final inv = await db.select(db.localInvoices).getSingle();
      expect(inv.syncStatus, 'failed');
      expect(inv.errorMessage, contains('Edit it to lower'));
      expect((await AvailableStock.read(db, 'd1', editing: 'i1'))!.of('p1'), 8);
    });

    test('signing in as someone else drops the stock', () async {
      final e = engine(
        FakeServer((_) => stockAnswer({'p1': 50})),
        stockOf: ['d1'],
      );
      await e.refreshStock('d1');
      await db.clearReferenceData();
      expect(await available('p1'), isNull);
    });
  });
}
