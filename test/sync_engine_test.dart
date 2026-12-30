import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/api_exception.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/core/sync/sync_engine.dart';

import 'support/fake_server.dart';

const _me = 'user-1';
const _dist = 'dist-1';

Map<String, Object?> _err(String code) => {
  'error': {'code': code, 'message': 'Server says no'},
};

Map<String, Object?> _outletJson(String id) => {
  'data': {
    'id': id,
    'name': 'Mayer Doa Store',
    'ownerName': null,
    'phone': null,
    'address': null,
    'lat': null,
    'lng': null,
    'distributor': {'id': _dist, 'name': 'ABC'},
    'area': {'id': 'a', 'name': 'Mirpur'},
    'isActive': true,
  },
};

Map<String, Object?> _invoiceJson(String id) => {
  'data': {
    'id': id,
    'invoiceNo': 'INV-2612-000001',
    'total': '1620.00',
    'itemCount': 2,
  },
};

void main() {
  late AppDatabase db;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'refresh_token': 'rt'});
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  SyncEngine engine(FakeServer server) {
    final store = SecureStore();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    final api = ApiClient(
      store: store,
      deviceHeaders: DeviceHeaders(store),
      dio: dio,
    )..setTokens(const TokenPair('at', 'rt'));
    final e = SyncEngine(db: db, api: api)..debugSetUser(_me);
    // Its retry timer (5 s) must not fire once the database is closed.
    addTearDown(e.stop);
    return e;
  }

  Future<void> queueOutlet(String id, {String user = _me}) async {
    await db
        .into(db.outlets)
        .insert(
          OutletsCompanion.insert(
            id: id,
            distributorId: _dist,
            name: 'Mayer Doa Store',
            pendingSync: const Value(true),
          ),
        );
    await db
        .into(db.outbox)
        .insert(
          OutboxCompanion.insert(
            id: id,
            kind: 'outlet',
            payload: jsonEncode({
              'id': id,
              'distributorId': _dist,
              'name': 'Mayer Doa Store',
            }),
            createdAt: DateTime(2026, 12, 10, 10),
            userId: Value(user),
          ),
        );
  }

  Future<void> queueInvoice(
    String id,
    String outletId, {
    String user = _me,
  }) async {
    await db
        .into(db.localInvoices)
        .insert(
          LocalInvoicesCompanion.insert(
            id: id,
            userId: user,
            distributorId: _dist,
            distributorName: 'ABC',
            outletId: outletId,
            outletName: 'Mayer Doa Store',
            clientCreatedAt: DateTime.utc(2026, 12, 10, 5),
            linesJson: '[]',
            itemCount: 2,
            total: '1600.00',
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
              'distributorId': _dist,
              'outletId': outletId,
              'clientCreatedAt': '2026-12-10T05:00:00.000Z',
              'items': [
                {'productId': 'p1', 'qty': 12},
              ],
            }),
            // Saved before the outlet row: order must still be outlet first.
            createdAt: DateTime(2026, 12, 10, 9),
            userId: Value(user),
          ),
        );
  }

  test(
    'sends the outlet before the invoice and stores the server copies',
    () async {
      final server = FakeServer((o) {
        final id = (o.data as Map)['id'] as String;
        return o.path == '/outlets'
            ? (201, _outletJson(id))
            : (201, _invoiceJson(id));
      });
      await queueOutlet('o-1');
      await queueInvoice('i-1', 'o-1');

      await engine(server).kick();

      expect(server.calls.map((c) => c.path), ['/outlets', '/invoices']);
      expect(await db.select(db.outbox).get(), isEmpty);
      final inv = await db.select(db.localInvoices).getSingle();
      expect(inv.syncStatus, 'synced');
      expect(inv.invoiceNo, 'INV-2612-000001');
      expect(inv.total, '1620.00'); // the server's total replaces the estimate
      final outlet = await db.select(db.outlets).getSingle();
      expect(outlet.pendingSync, isFalse);
      expect(outlet.areaName, 'Mirpur');
    },
  );

  test('a server fault keeps the row pending with a retry time', () async {
    final server = FakeServer((_) => (503, _err('INTERNAL_ERROR')));
    await queueInvoice('i-1', 'known-outlet');

    await engine(server).kick();

    final row = await db.select(db.outbox).getSingle();
    expect(row.status, 'pending');
    expect(row.attempts, 1);
    expect(row.nextAttemptAt, isNotNull);
    // Not due yet: another run doesn't resend.
    await engine(server).kick();
    expect(server.count('/invoices'), 1);
  });

  test('a business error marks the invoice failed with the reason', () async {
    final server = FakeServer((_) => (422, _err('PRODUCT_INACTIVE')));
    await queueInvoice('i-1', 'known-outlet');

    await engine(server).kick();

    final row = await db.select(db.outbox).getSingle();
    expect(row.status, 'failed');
    expect(row.lastErrorCode, 'PRODUCT_INACTIVE');
    expect(row.lastErrorMessage, isNotEmpty);
    expect(
      (await db.select(db.localInvoices).getSingle()).syncStatus,
      'failed',
    );
  });

  test('a refused field is kept with the reason', () async {
    final server = FakeServer(
      (_) => (
        400,
        {
          'error': {
            'code': 'VALIDATION_ERROR',
            'message': 'Validation failed',
            'details': [
              {'field': 'date', 'message': 'date must be a valid ISO 8601'},
            ],
          },
        },
      ),
    );
    await queueInvoice('i-1', 'known-outlet');

    await engine(server).kick();

    final row = await db.select(db.outbox).getSingle();
    expect(row.status, 'failed');
    expect(
      row.lastErrorMessage,
      endsWith('(date: date must be a valid ISO 8601)'),
    );
  });

  test('an invoice waits while its new outlet has not synced', () async {
    final server = FakeServer(
      (o) => o.path == '/outlets'
          ? (409, _err('CONFLICT'))
          : (201, _invoiceJson('i-1')),
    );
    await queueOutlet('o-1');
    await queueInvoice('i-1', 'o-1');

    await engine(server).kick();

    expect(server.count('/invoices'), 0);
    final inv = await (db.select(
      db.outbox,
    )..where((o) => o.id.equals('i-1'))).getSingle();
    expect(inv.status, 'pending');
  });

  test("another user's queued work is never sent", () async {
    final server = FakeServer((o) => (201, _invoiceJson('i-1')));
    await queueInvoice('i-1', 'known-outlet', user: 'someone-else');

    await engine(server).kick();

    expect(server.calls, isEmpty);
  });

  test('retry puts a failed row back and sends it', () async {
    var reject = true;
    final server = FakeServer(
      (o) => reject
          ? (422, _err('DISTRIBUTOR_NOT_ASSIGNED'))
          : (200, _invoiceJson('i-1')),
    );
    await queueInvoice('i-1', 'known-outlet');
    final e = engine(server);
    await e.kick();
    reject = false;

    await e.retry('i-1');

    expect(await db.select(db.outbox).get(), isEmpty);
    expect(
      (await db.select(db.localInvoices).getSingle()).syncStatus,
      'synced',
    );
  });

  test('a row being sent cannot be deleted; a pending one can', () async {
    final server = FakeServer((o) => (201, _invoiceJson('i-1')));
    await queueInvoice('i-1', 'known-outlet');
    final e = engine(server);
    await (db.update(db.outbox)..where((o) => o.id.equals('i-1'))).write(
      const OutboxCompanion(status: Value('sending')),
    );

    expect(await e.discard('i-1'), isFalse);
    expect(await db.select(db.localInvoices).get(), hasLength(1));

    await (db.update(db.outbox)..where((o) => o.id.equals('i-1'))).write(
      const OutboxCompanion(status: Value('pending')),
    );
    expect(await e.discard('i-1'), isTrue);
    expect(await db.select(db.outbox).get(), isEmpty);
    expect(await db.select(db.localInvoices).get(), isEmpty);
  });

  Future<File> queueMark(String id, String kind, {DateTime? created}) async {
    final f = File('${Directory.systemTemp.path}/velora-test-$id.jpg')
      ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
    await db
        .into(db.outbox)
        .insert(
          OutboxCompanion.insert(
            id: id,
            kind: kind,
            payload: jsonEncode({
              'id': id,
              'recordedAt': '2026-12-10T03:00:00.000Z',
              'lat': 23.78,
              'lng': 90.40,
              'accuracyM': 8,
              'isMocked': false,
              'selfiePath': f.path,
            }),
            createdAt: created ?? DateTime(2026, 12, 10, 9),
            userId: const Value(_me),
          ),
        );
    return f;
  }

  test(
    'sends a check-in as multipart with the selfie, then deletes it',
    () async {
      final server = FakeServer(
        (o) => (
          201,
          {
            'data': {'id': 'c1'},
          },
        ),
      );
      final f = await queueMark('c1', 'check_in');
      await engine(server).kick();

      final call = server.calls.single;
      expect(call.path, '/attendance/check-in');
      final form = call.data as FormData;
      expect(form.files.single.key, 'selfie');
      final fields = {for (final e in form.fields) e.key: e.value};
      expect(fields, containsPair('accuracyM', '8'));
      // 03:00 UTC is 9:00 am in Dhaka, the same day.
      expect(fields, containsPair('date', '2026-12-10'));
      expect(fields, containsPair('recordedAt', '2026-12-10T03:00:00.000Z'));
      expect(form.fields.any((e) => e.key == 'selfiePath'), isFalse);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(f.existsSync(), isFalse);
    },
  );

  test('a check-out waits while the check-in is still on the phone', () async {
    final server = FakeServer((o) => (503, _err('SERVER_ERROR')));
    await queueMark('in', 'check_in', created: DateTime(2026, 12, 10, 9));
    await queueMark('out', 'check_out', created: DateTime(2026, 12, 10, 18));
    await engine(server).kick();
    expect(server.count('/attendance/check-in'), 1);
    expect(server.count('/attendance/check-out'), 0);
  });

  test('already checked in counts as done', () async {
    final server = FakeServer((o) => (409, _err('ALREADY_CHECKED_IN')));
    final f = await queueMark('c1', 'check_in');
    await engine(server).kick();
    expect(await db.select(db.outbox).get(), isEmpty);
    expect(f.existsSync(), isFalse);
  });

  test('a lost selfie marks the check-in failed with a reason', () async {
    final server = FakeServer((o) => (201, {'data': {}}));
    final f = await queueMark('c1', 'check_in');
    f.deleteSync();
    await engine(server).kick();
    final row = await db.select(db.outbox).getSingle();
    expect(row.status, 'failed');
    expect(row.lastErrorCode, 'SELFIE_MISSING');
    expect(server.calls, isEmpty);
  });

  test('network back: rows that waited for it go now, others wait', () async {
    final server = FakeServer((_) => (201, _invoiceJson('i-1')));
    await queueInvoice('i-1', 'known-outlet'); // no network, tried 4 times
    await queueInvoice('i-2', 'known-outlet'); // the server had a fault
    final later = DateTime.now().add(const Duration(minutes: 10));
    for (final (id, code) in [
      ('i-1', ApiException.network),
      ('i-2', 'INTERNAL_ERROR'),
    ]) {
      await (db.update(db.outbox)..where((o) => o.id.equals(id))).write(
        OutboxCompanion(
          attempts: const Value(4),
          lastErrorCode: Value(code),
          nextAttemptAt: Value(later),
        ),
      );
    }
    final e = engine(server);
    await e.kick();
    expect(server.calls, isEmpty);

    await e.resumeSending();
    expect(server.count('/invoices'), 1);
    final left = await db.select(db.outbox).getSingle();
    expect(left.id, 'i-2');
    expect(left.attempts, 4);
  });

  group('background pass', () {
    test('hasDue: only this user, pending, due now, kinds it sends', () async {
      final e = engine(FakeServer((_) => (200, null)));
      expect(await e.hasDue(_me), isFalse);
      await queueOutlet('o-other', user: 'user-2');
      expect(await e.hasDue(_me), isFalse);
      await queueOutlet('o1');
      expect(await e.hasDue(_me), isTrue);
      // Waiting on its retry timer: not due yet.
      await (db.update(db.outbox)..where((o) => o.id.equals('o1'))).write(
        OutboxCompanion(
          nextAttemptAt: Value(DateTime.now().add(const Duration(minutes: 5))),
        ),
      );
      expect(await e.hasDue(_me), isFalse);
    });

    test('drainOnce sends what is due, outlet before invoice', () async {
      final server = FakeServer(
        (o) => o.path == '/outlets'
            ? (201, _outletJson('o1'))
            : (201, _invoiceJson('i1')),
      );
      final e = engine(server);
      await queueOutlet('o1');
      await queueInvoice('i1', 'o1');
      await e.drainOnce(_me);
      expect(server.calls.map((c) => c.path), ['/outlets', '/invoices']);
      expect(await db.select(db.outbox).get(), isEmpty);
    });

    test('drainOnce with a limit puts the row being sent back', () async {
      final server = FakeServer((_) => (201, _outletJson('o1')))
        ..delay = const Duration(milliseconds: 400);
      final e = engine(server);
      await queueOutlet('o1');
      await queueOutlet('o2');
      await e.drainOnce(_me, limit: const Duration(milliseconds: 150));
      var rows = await db.select(db.outbox).get();
      expect(rows.map((r) => r.status), ['pending', 'pending']);
      // The late answer still counts, and no other row is started.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(server.calls, hasLength(1));
      rows = await db.select(db.outbox).get();
      expect(rows.map((r) => (r.id, r.status)), [('o2', 'pending')]);
    });

    test('a row another connection is already sending is left alone', () async {
      final server = FakeServer((_) => (201, _outletJson('o1')));
      final e = engine(server);
      await queueOutlet('o1');
      await (db.update(db.outbox)..where((o) => o.id.equals('o1'))).write(
        const OutboxCompanion(status: Value('sending')),
      );
      await e.drainOnce(_me);
      expect(server.calls, isEmpty);
    });
  });
}
