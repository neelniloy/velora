import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/tracking/data/attendance_check.dart';

import 'support/fake_server.dart';

void main() {
  const day = '2026-12-19';
  final start = DateTime.utc(2026, 12, 19, 4);
  final due = start.add(AttendanceCheck.every);

  setUp(
    () => FlutterSecureStorage.setMockInitialValues({'refresh_token': 'rt'}),
  );

  (AttendanceCheck, FakeServer) make(
    (int, Object?) Function(RequestOptions) h,
  ) {
    final server = FakeServer(h);
    final store = SecureStore();
    final api = ApiClient(
      store: store,
      deviceHeaders: DeviceHeaders(store),
      dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = server,
    )..setTokens(const TokenPair('at', 'rt'));
    return (AttendanceCheck(api, day: day, startedAt: start), server);
  }

  (int, Object?) days(List<Map<String, Object?>> d) => (
    200,
    {
      'data': d,
      'meta': {'page': 1, 'limit': 1, 'total': d.length},
    },
  );
  Map<String, Object?> row(String status, {bool out = false, String? date}) => {
    'id': 'd1',
    'date': date ?? day,
    'status': status,
    'checkIn': status == 'not_checked_in'
        ? null
        : {'at': '${day}T03:00:00.000Z'},
    'checkOut': out ? {'at': '${day}T04:01:00.000Z'} : null,
  };

  test('checked out elsewhere: over; asks for today only', () async {
    final (check, server) = make((_) => days([row('checked_out', out: true)]));
    expect(await check.ended(due), isTrue);
    expect(server.calls.single.path, '/attendance/me');
    expect(server.calls.single.queryParameters, {
      'from': day,
      'to': day,
      'limit': 1,
    });
  });

  test('a check-in an admin cleared: over', () async {
    final (check, _) = make((_) => days([row('not_checked_in')]));
    expect(await check.ended(due), isTrue);
  });

  test('still checked in, no record, another day: goes on', () async {
    for (final d in [
      [row('checked_in')],
      <Map<String, Object?>>[],
      [row('checked_out', out: true, date: '2026-12-18')],
    ]) {
      final (check, _) = make((_) => days(d));
      expect(await check.ended(due), isFalse, reason: '$d');
    }
  });

  test('no connection, a server fault or a refusal never stops it', () async {
    for (final h in <(int, Object?) Function(RequestOptions)>[
      (o) => throw DioException.connectionError(
        requestOptions: o,
        reason: 'offline',
      ),
      (_) => (
        500,
        {
          'error': {'code': 'INTERNAL', 'message': 'x'},
        },
      ),
      (_) => (
        403,
        {
          'error': {'code': 'FORBIDDEN', 'message': 'x'},
        },
      ),
    ]) {
      final (check, _) = make(h);
      expect(await check.ended(due), isFalse);
    }
  });

  test('asks every 5 minutes, not on every tick', () async {
    var out = false;
    final (check, server) = make(
      (_) => days([row(out ? 'checked_out' : 'checked_in', out: out)]),
    );
    for (var s = 0; s <= 10 * 60; s += 15) {
      await check.ended(start.add(Duration(seconds: s)));
    }
    expect(server.calls, hasLength(2));
    out = true;
    expect(
      await check.ended(start.add(const Duration(minutes: 14, seconds: 45))),
      isFalse,
    );
    expect(await check.ended(start.add(const Duration(minutes: 15))), isTrue);
    expect(server.calls, hasLength(3));
  });
}
