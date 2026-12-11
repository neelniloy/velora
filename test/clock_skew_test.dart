import 'dart:io' show HttpDate;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/clock_skew.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/core/widgets/clock_warning.dart';

/// Answers every request with [status] and a `Date` header [offset] from
/// the phone's clock (negative: the server is behind, so the phone is ahead).
class _DateServer implements HttpClientAdapter {
  _DateServer(this.offset, {this.status = 200});
  final Duration offset;
  final int status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    status == 200
        ? '{"data":{}}'
        : '{"error":{"code":"NOT_FOUND","message":"x"}}',
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      'date': [HttpDate.format(DateTime.now().toUtc().add(offset))],
    },
  );

  @override
  void close({bool force = false}) {}
}

ApiClient _client(Duration offset, {int status = 200}) {
  FlutterSecureStorage.setMockInitialValues({});
  final store = SecureStore();
  return ApiClient(
    store: store,
    deviceHeaders: DeviceHeaders(store),
    dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = _DateServer(offset, status: status),
  );
}

void main() {
  test('skewFrom and the 5-minute line', () {
    final phone = DateTime.utc(2026, 12, 11, 7, 45);
    final skew = skewFrom('Fri, 11 Dec 2026 07:33:00 GMT', phone)!;
    expect(skew, const Duration(minutes: 12));
    expect(clockIsOff(skew), isTrue);
    expect(clockIsOff(const Duration(minutes: 4, seconds: 59)), isFalse);
    expect(clockIsOff(const Duration(minutes: -6)), isTrue);
    expect(clockIsOff(null), isFalse);
    expect(skewFrom(null, phone), isNull);
    expect(skewFrom('yesterday', phone), isNull);
  });

  test('describeSkew', () {
    expect(describeSkew(const Duration(minutes: 12)), '12 min ahead');
    expect(describeSkew(const Duration(minutes: -65)), '1 h 5 min behind');
    expect(describeSkew(const Duration(hours: -2)), '2 h behind');
  });

  test('every response, errors too, updates the skew', () async {
    final ok = _client(const Duration(minutes: -12));
    await ok.get<Object?>('/x');
    expect(ok.clockSkew.value!.inMinutes, 12);

    final err = _client(const Duration(minutes: 30), status: 404);
    await expectLater(err.get<Object?>('/x'), throwsA(anything));
    expect(err.clockSkew.value!.inMinutes, inInclusiveRange(-30, -29));
  });

  testWidgets('the warning shows only when the clock is off', (tester) async {
    final api = _client(Duration.zero);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: Scaffold(body: ClockWarning())),
      ),
    );
    expect(find.textContaining("phone's clock"), findsNothing);

    api.clockSkew.value = const Duration(minutes: 12);
    await tester.pump();
    expect(find.text("Your phone's clock is 12 min ahead"), findsOneWidget);

    // Fixed in Settings: the next response clears it.
    api.clockSkew.value = const Duration(seconds: 2);
    await tester.pump();
    expect(find.textContaining("phone's clock"), findsNothing);
  });
}
