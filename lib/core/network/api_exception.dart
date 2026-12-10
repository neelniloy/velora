import 'package:dio/dio.dart';

/// One field error from the API's `error.details`.
class FieldError {
  const FieldError(this.field, this.message);
  final String field;
  final String message;
}

/// Every failed API call becomes this. Screens switch on [code], never on
/// the server's message (overview §6.5).
class ApiException implements Exception {
  const ApiException({
    required this.code,
    this.message,
    this.statusCode,
    this.details = const [],
    this.requestId,
    this.method,
    this.path,
    this.retryAfterSeconds,
  });

  /// Network unreachable: keep offline work queued and retry later.
  static const network = 'NETWORK_ERROR';
  static const timeout = 'TIMEOUT';
  static const unknown = 'UNKNOWN';

  final String code;
  final String? message;
  final int? statusCode;
  final List<FieldError> details;

  /// The server's `X-Request-Id` for this call (the one we sent when no
  /// response came back). Attached to error reports so the matching server
  /// log can be found.
  final String? requestId;

  /// The call that failed: method and path without the query string.
  final String? method;
  final String? path;

  /// From `details.retryAfterSeconds` on `429 TOO_MANY_REQUESTS`: wait this
  /// long before the user may try again. Never retry on your own.
  final int? retryAfterSeconds;

  /// No answer from the server (offline, timeout or 5xx): safe to retry.
  bool get isRetryable =>
      code == network ||
      code == timeout ||
      statusCode == 429 ||
      (statusCode != null && statusCode! >= 500);

  /// A fault on the server or in the contract, worth an error report.
  /// Business errors (4xx with a code) and offline drops are expected and
  /// aren't reported.
  bool get shouldReport =>
      (statusCode != null && statusCode! >= 500) ||
      (statusCode != null && code == unknown);

  /// Field errors keyed by field name, for showing under each input.
  Map<String, String> get fieldErrors => {
    for (final d in details) d.field: d.message,
  };

  factory ApiException.fromDio(DioException e) {
    final o = e.requestOptions;
    final res = e.response;
    final requestId =
        res?.headers.value('X-Request-Id') ??
        o.headers['X-Request-Id'] as String?;
    final method = o.method;
    final path = o.uri.path;
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return ApiException(
          code: timeout,
          requestId: requestId,
          method: method,
          path: path,
        );
      case DioExceptionType.connectionError:
        return ApiException(
          code: network,
          requestId: requestId,
          method: method,
          path: path,
        );
      default:
        break;
    }
    if (res == null) {
      return ApiException(
        code: network,
        requestId: requestId,
        method: method,
        path: path,
      );
    }
    final body = res.data;
    final err = body is Map ? body['error'] : null;
    if (err is Map) {
      final details = <FieldError>[];
      final raw = err['details'];
      int? retryAfter;
      if (raw is Map && raw['retryAfterSeconds'] is num) {
        retryAfter = (raw['retryAfterSeconds'] as num).toInt();
      }
      if (raw is List) {
        for (final d in raw) {
          if (d is Map && d['field'] is String) {
            // Keep the first message per field: it's the most relevant one.
            if (details.any((x) => x.field == d['field'])) continue;
            details.add(FieldError(d['field'] as String, '${d['message']}'));
          }
        }
      }
      return ApiException(
        code: '${err['code'] ?? unknown}',
        message: err['message'] as String?,
        statusCode: res.statusCode,
        details: details,
        requestId: requestId,
        method: method,
        path: path,
        retryAfterSeconds: retryAfter,
      );
    }
    return ApiException(
      code: unknown,
      statusCode: res.statusCode,
      requestId: requestId,
      method: method,
      path: path,
    );
  }

  @override
  String toString() => 'ApiException($code, $statusCode, $requestId)';
}
