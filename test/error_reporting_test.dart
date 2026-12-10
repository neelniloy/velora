import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:velora/core/errors/error_reporting.dart';
import 'package:velora/core/network/api_exception.dart';

DioException _dioError({
  int status = 500,
  Object? body,
  String? responseRequestId = 'server-req-id',
}) {
  final o = RequestOptions(
    path: '/invoices',
    baseUrl: 'https://api.example/api/v1',
    method: 'POST',
    queryParameters: {'phone': '01711000000'},
    headers: {'X-Request-Id': 'client-req-id'},
  );
  return DioException(
    requestOptions: o,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: o,
      statusCode: status,
      data: body,
      headers: Headers.fromMap({
        if (responseRequestId != null) 'x-request-id': [responseRequestId],
      }),
    ),
  );
}

void main() {
  group('ApiException.fromDio', () {
    test('takes the request ID from the response', () {
      final e = ApiException.fromDio(
        _dioError(
          body: {
            'error': {'code': 'INTERNAL', 'message': 'boom'},
          },
        ),
      );
      expect(e.requestId, 'server-req-id');
      expect(e.method, 'POST');
      expect(e.path, '/api/v1/invoices'); // no query string
      expect(e.shouldReport, isTrue);
    });

    test('falls back to the ID we sent', () {
      final e = ApiException.fromDio(_dioError(responseRequestId: null));
      expect(e.requestId, 'client-req-id');
    });

    test('business errors and offline drops are not reported', () {
      final business = ApiException.fromDio(
        _dioError(
          status: 422,
          body: {
            'error': {'code': 'PRODUCT_INACTIVE', 'message': 'x'},
          },
        ),
      );
      expect(business.shouldReport, isFalse);

      final offline = ApiException.fromDio(
        DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        ),
      );
      expect(offline.code, ApiException.network);
      expect(offline.shouldReport, isFalse);
    });
  });

  test('error reports keep only the user ID and add the request ID', () {
    final ex = ApiException.fromDio(
      _dioError(
        body: {
          'error': {'code': 'INTERNAL'},
        },
      ),
    );
    final event = SentryEvent(
      throwable: ex,
      user: SentryUser(
        id: 'u1',
        name: 'Rahim',
        email: 'r@example.com',
        ipAddress: '1.2.3.4',
      ),
      request: SentryRequest(
        url: 'https://api.example/api/v1/invoices',
        data: {'secret': 'body'},
        headers: {'Authorization': 'Bearer token'},
      ),
    );

    final out = ErrorReporting.scrubEvent(event, Hint())!;
    expect(out.user!.id, 'u1');
    expect(out.user!.name, isNull);
    expect(out.user!.email, isNull);
    expect(out.user!.ipAddress, isNull);
    expect(out.request, isNull);
    expect(out.tags!['request_id'], 'server-req-id');
    expect(out.tags!['api.status'], '500');
  });
}
