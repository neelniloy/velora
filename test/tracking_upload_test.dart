import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/core/sync/sync_engine.dart';
import 'package:velora/features/invoices/ui/outbox_screen.dart';
import 'package:velora/features/tracking/data/tracking_upload.dart';

import 'support/fake_server.dart';

const _me = 'user-1';

Map<String, Object?> _err(String code) => {
  'error': {'code': code, 'message': 'Server says no'},
};

void main() {
  late AppDatabase db;

  setUpAll(fmt.initFormats);
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'refresh_token': 'rt'});
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  ApiClient api(FakeServer server) {
    final store = SecureStore();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    return ApiClient(
      store: store,
      deviceHeaders: DeviceHeaders(store),
      dio: dio,
    )..setTokens(const TokenPair('at', 'rt'));
  }

  final t0 = DateTime.utc(2026, 12, 12, 3, 10); // 9:10 am in Dhaka

  Future<void> ping(int minute, {double? battery}) => db
      .into(db.pingBuffer)
      .insert(
        PingBufferCompanion.insert(
          lat: 23.7656,
          lng: 90.3589,
          accuracyM: const Value(12.5),
          battery: Value(battery),
          recordedAt: t0.add(Duration(minutes: minute)),
        ),
      );

  Future<void> alert(
    String id, {
    String user = _me,
    bool raisedSent = false,
    String? response,
    bool responseSent = false,
  }) => db
      .into(db.trackingAlerts)
      .insert(
        TrackingAlertsCompanion.insert(
          id: id,
          userId: user,
          startedAt: t0,
          raisedSent: Value(raisedSent),
          response: Value(response),
          respondedAt: Value(response == null ? null : t0),
          responseSent: Value(responseSent),
        ),
      );

  test('pings: sent oldest first with battery as a whole 0–100, then '
      'removed', () async {
    await ping(2, battery: 63.6);
    await ping(1);
    await ping(3, battery: 140);
    final server = FakeServer((_) => (200, {'data': {}}));
    await TrackingUploader(db, api(server)).sendAll(userId: _me);

    final sent = (server.calls.single.data as Map)['pings'] as List;
    expect(
      [for (final p in sent) p['recordedAt']],
      [
        '2026-12-12T03:11:00.000Z',
        '2026-12-12T03:12:00.000Z',
        '2026-12-12T03:13:00.000Z',
      ],
    );
    expect(sent[0], isNot(contains('battery')));
    expect(sent[1]['battery'], 64);
    expect(sent[2]['battery'], 100);
    expect(sent[1]['accuracyM'], 12.5);
    expect(await db.select(db.pingBuffer).get(), isEmpty);
  });

  test('pings: offline keeps them; a refused batch is dropped', () async {
    await ping(1);
    final offline = FakeServer((_) => (503, _err('SERVICE_UNAVAILABLE')));
    await TrackingUploader(db, api(offline)).sendAll(userId: _me);
    expect(await db.select(db.pingBuffer).get(), hasLength(1));

    final refused = FakeServer((_) => (400, _err('VALIDATION_ERROR')));
    await TrackingUploader(db, api(refused)).sendAll(userId: _me);
    expect(await db.select(db.pingBuffer).get(), isEmpty);
  });

  test('alerts: tells the app when an alert or answer reached the server, '
      'not when nothing went', () async {
    var told = 0;
    await alert('a1', raisedSent: true, response: 'working');
    final server = FakeServer((_) => (200, {'data': {}}));
    final up = TrackingUploader(db, api(server))..onAlertsSent = () => told++;
    await up.sendAlerts(_me);
    expect(told, 1);
    await up.sendAlerts(_me); // nothing left
    expect(told, 1);

    await alert('a2');
    final offline = FakeServer((_) => (503, _err('SERVICE_UNAVAILABLE')));
    final down = TrackingUploader(db, api(offline))
      ..onAlertsSent = () => told++;
    await down.sendAlerts(_me);
    expect(told, 1);
  });

  test(
    'alerts: raised, then the answer; done ones removed; only mine',
    () async {
      await alert('a1', response: 'working');
      await alert('a2', raisedSent: true); // ringing, unanswered: kept
      await alert('a3', user: 'user-2');
      final server = FakeServer((_) => (200, {'data': {}}));
      await TrackingUploader(db, api(server)).sendAll(userId: _me);

      expect(server.calls.map((c) => c.path), [
        '/tracking/alerts',
        '/tracking/alerts/a1/so-response',
      ]);
      expect(server.calls.first.data['id'], 'a1');
      expect(server.calls.last.data['response'], 'working');
      final left = await db.select(db.trackingAlerts).get();
      expect(left.map((a) => a.id), unorderedEquals(['a2', 'a3']));
    },
  );

  test('waiting: pings with the oldest time; alerts and answers', () async {
    expect((await TrackingUploader.waiting(db, _me)).isEmpty, isTrue);
    await ping(5);
    await ping(1);
    await alert('a1'); // not reported
    await alert('a2', raisedSent: true, response: 'acknowledged'); // answer
    await alert('a3', raisedSent: true); // ringing: nothing to send
    await alert('a4', user: 'user-2');
    final w = await TrackingUploader.waiting(db, _me);
    expect(w.pings, 2);
    expect(
      w.oldestPing!.isAtSameMomentAs(t0.add(const Duration(minutes: 1))),
      isTrue,
    );
    expect(w.alerts, 1);
    expect(w.answers, 1);
  });

  test('sync engine: a background pass sends tracking data left behind '
      '(service stopped offline)', () async {
    await ping(1);
    await alert('a1', response: 'working');
    final server = FakeServer((_) => (200, {'data': {}}));
    final engine = SyncEngine(db: db, api: api(server));
    expect(await engine.hasDue(_me), isTrue);
    await engine.drainOnce(_me);
    expect(server.count('/tracking/pings'), 1);
    expect(server.count('/tracking/alerts'), 1);
    expect(await engine.hasDue(_me), isFalse);
  });

  testWidgets('Sync status card: counts, since when, no Delete', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrackingWaitingCard(
            TrackingWaiting(pings: 1234, oldestPing: t0, alerts: 1, answers: 2),
            now: t0.add(const Duration(hours: 2)),
          ),
        ),
      ),
    );
    expect(find.text('1,234 locations since 9:10 am'), findsOneWidget);
    expect(find.text('1 alarm not yet reported'), findsOneWidget);
    expect(find.text('2 alarm answers not yet sent'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);

    // From another day: with the date.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrackingWaitingCard(
            TrackingWaiting(pings: 1, oldestPing: t0),
            now: t0.add(const Duration(days: 1)),
          ),
        ),
      ),
    );
    expect(find.text('1 location since 12/12/2026, 9:10 am'), findsOneWidget);
  });

  testWidgets('Sync status card fits at 1.4× on a 360 dp phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 740),
            textScaler: TextScaler.linear(1.4),
          ),
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: TrackingWaitingCard(
                TrackingWaiting(pings: 12345, oldestPing: t0, answers: 2),
                now: t0.add(const Duration(days: 1)),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Pending sync'), findsOneWidget);
  });
}
