import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:uuid/uuid.dart';

import '../config/env.dart';
import '../errors/error_reporting.dart';
import '../storage/secure_store.dart';
import 'api_exception.dart';
import 'isolate_lock.dart';
import 'clock_skew.dart';
import 'device_headers.dart';

/// A successful response: the API wraps everything in `{ data, meta? }`.
class ApiResponse<T> {
  const ApiResponse(this.data, this.meta);
  final T data;
  final Map<String, dynamic>? meta;
}

/// Tokens from login, 2FA verify or refresh (`TokenResponse`).
class TokenPair {
  const TokenPair(this.accessToken, this.refreshToken);
  final String accessToken;
  final String? refreshToken;
}

/// The one HTTP client. Adds the bearer token, a request ID and the device
/// headers to every call, refreshes the access token once on a 401 and
/// turns every failure into an [ApiException].
class ApiClient {
  ApiClient({
    required SecureStore store,
    required DeviceHeaders deviceHeaders,
    Dio? dio,
  }) : _store = store,
       _headers = deviceHeaders,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: Env.apiBaseUrl,
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 30),
               sendTimeout: const Duration(seconds: 30),
               contentType: Headers.jsonContentType,
               responseType: ResponseType.json,
             ),
           ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: _onRequest,
        onResponse: (r, h) {
          _noteServerDate(r);
          h.next(r);
        },
        onError: (e, h) {
          if (e.response != null) _noteServerDate(e.response!);
          unawaited(_onError(e, h));
        },
      ),
    );
  }

  final Dio _dio;
  final SecureStore _store;
  final DeviceHeaders _headers;
  static const _uuid = Uuid();

  String? _accessToken;

  /// When [_accessToken] was obtained (here or by the other isolate).
  DateTime? _accessAt;
  Future<bool>? _refreshing;

  /// An access token lives 15 minutes; one obtained by the other isolate
  /// is used only while it has a comfortable margin left.
  static const _adoptWithin = Duration(minutes: 12);

  /// Called with the full `TokenResponse` JSON after a refresh, so the
  /// session can update the user (permissions may have changed).
  void Function(Map<String, dynamic> tokenResponse)? onRefreshed;

  /// Called when the session is over (refresh rejected, or the server says
  /// `UNAUTHENTICATED`: logged out elsewhere, password changed on another
  /// device, 7 days passed): back to login.
  void Function()? onSessionEnded;

  /// Called on `403 PASSWORD_CHANGE_REQUIRED` or `TWO_FACTOR_SETUP_REQUIRED`
  /// from any route: the session must re-read `/auth/me` so the router
  /// shows the change-password or two-factor setup screen.
  void Function()? onAccessRestricted;

  bool get hasAccessToken => _accessToken != null;

  /// The phone's clock minus the server's, from the latest response's
  /// `Date` header (null until a response arrives). Drives the clock
  /// warning: invoices and check-ins carry the phone's time.
  final clockSkew = ValueNotifier<Duration?>(null);

  void _noteServerDate(Response<dynamic> r) {
    final skew = skewFrom(r.headers.value('date'), DateTime.now());
    if (skew != null) clockSkew.value = skew;
  }

  /// Stores tokens from login, 2FA verify or refresh. The refresh token goes
  /// to secure storage at once: it rotates, and losing the new one ends the
  /// session.
  Future<void> setTokens(TokenPair t) async {
    final now = DateTime.now().toUtc();
    _accessToken = t.accessToken;
    _accessAt = now;
    if (t.refreshToken != null) await _store.writeRefreshToken(t.refreshToken!);
    await _store.writeAccessToken(t.accessToken, now);
  }

  /// Starts from the access token the other isolate saved, if it's fresh:
  /// the tracking service uses this instead of refreshing on start.
  Future<bool> adoptStoredAccessToken() async {
    final saved = await _store.readAccessToken();
    if (saved == null) return false;
    final (token, at) = saved;
    if (DateTime.now().toUtc().difference(at) > _adoptWithin) return false;
    _accessToken = token;
    _accessAt = at;
    return true;
  }

  Future<void> clearTokens() async {
    _accessToken = null;
    _accessAt = null;
    await _store.clearSession();
  }

  // ------------------------------------------------------------ requests

  Future<ApiResponse<T>> get<T>(String path, {Map<String, dynamic>? query}) =>
      _send<T>(() => _dio.get(path, queryParameters: _clean(query)));

  Future<ApiResponse<T>> post<T>(
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    Duration? sendTimeout,
  }) => _send<T>(
    () => _dio.post(
      path,
      data: body,
      queryParameters: _clean(query),
      options: _upload(sendTimeout),
    ),
  );

  Future<ApiResponse<T>> put<T>(String path, {Object? body}) =>
      _send<T>(() => _dio.put(path, data: body));

  Future<ApiResponse<T>> patch<T>(
    String path, {
    Object? body,
    Duration? sendTimeout,
  }) => _send<T>(
    () => _dio.patch(path, data: body, options: _upload(sendTimeout)),
  );

  /// The usual 30 s to send everything is too short for big files.
  static Options? _upload(Duration? sendTimeout) =>
      sendTimeout == null ? null : Options(sendTimeout: sendTimeout);

  Future<ApiResponse<T>> delete<T>(String path, {Object? body}) =>
      _send<T>(() => _dio.delete(path, data: body));

  /// Raw bytes (invoice PDFs, selfies).
  Future<List<int>> bytes(String path, {Map<String, dynamic>? query}) async {
    try {
      final r = await _dio.get<List<int>>(
        path,
        queryParameters: _clean(query),
        options: Options(responseType: ResponseType.bytes),
      );
      return r.data ?? const [];
    } on DioException catch (e) {
      throw reportApiFailure(ApiException.fromDio(e));
    }
  }

  static Map<String, dynamic>? _clean(Map<String, dynamic>? q) =>
      q == null ? null : (Map.of(q)..removeWhere((_, v) => v == null));

  Future<ApiResponse<T>> _send<T>(
    Future<Response<dynamic>> Function() call,
  ) async {
    try {
      final r = await call();
      final body = r.data;
      if (body is Map<String, dynamic>) {
        return ApiResponse<T>(
          body['data'] as T,
          body['meta'] as Map<String, dynamic>?,
        );
      }
      return ApiResponse<T>(null as T, null); // 204 No Content
    } on DioException catch (e) {
      throw reportApiFailure(ApiException.fromDio(e));
    }
  }

  // ------------------------------------------------------------ interceptors

  static const _noAuthPaths = {
    '/auth/login',
    '/auth/2fa/verify',
    '/auth/refresh',
  };

  Future<void> _onRequest(RequestOptions o, RequestInterceptorHandler h) async {
    o.headers['X-Request-Id'] = _uuid.v4();
    o.headers.addAll(_headers.values);
    if (!_noAuthPaths.contains(o.path)) {
      // Queue behind a running refresh rather than send a stale token.
      if (_refreshing != null) await _refreshing;
      if (_accessToken != null) {
        o.headers['Authorization'] = 'Bearer $_accessToken';
      }
    }
    h.next(o);
  }

  static String? _codeOf(DioException e) {
    final body = e.response?.data;
    final err = body is Map ? body['error'] : null;
    return err is Map ? err['code'] as String? : null;
  }

  /// docs/api/auth.md "App implementation" 5: refresh **only** on
  /// `TOKEN_EXPIRED` (or when no access token was sent, e.g. after an
  /// offline start), then retry once. `UNAUTHENTICATED` means the session
  /// was ended. Any other 401 (`INVALID_CREDENTIALS` on change password,
  /// `INVALID_TWO_FACTOR_CODE`…) is an answer for the screen: retrying it
  /// would count twice toward the login lockout.
  Future<void> _onError(DioException e, ErrorInterceptorHandler h) async {
    final o = e.requestOptions;
    final status = e.response?.statusCode;
    final code = _codeOf(e);
    if (_noAuthPaths.contains(o.path)) return h.next(e);

    if (status == 403 &&
        (code == 'PASSWORD_CHANGE_REQUIRED' ||
            code == 'TWO_FACTOR_SETUP_REQUIRED')) {
      onAccessRestricted?.call();
      return h.next(e);
    }
    if (status != 401) return h.next(e);

    final sentToken = o.headers.containsKey('Authorization');
    final expired = code == 'TOKEN_EXPIRED' || !sentToken;
    if (!expired) {
      if (code == 'UNAUTHENTICATED' && o.path != '/auth/logout') {
        _accessToken = null;
        await _store.clearSession();
        onSessionEnded?.call();
      }
      return h.next(e);
    }
    if (o.extra['retried'] == true) return h.next(e);

    final ok = await refresh();
    if (!ok) return h.next(e);
    try {
      o.extra['retried'] = true;
      o.headers['Authorization'] = 'Bearer $_accessToken';
      // A multipart body (attendance selfie) can only be sent once.
      if (o.data is FormData) o.data = (o.data as FormData).clone();
      h.resolve(await _dio.fetch(o));
    } on DioException catch (e2) {
      h.next(e2);
    }
  }

  /// Gets a new access token with the stored refresh token. Only one refresh
  /// runs at a time: sending a rotated refresh token twice counts as token
  /// reuse on the server and ends the session.
  ///
  /// True on success. A network failure returns false but keeps the session
  /// (the app works offline); a rejection ends it.
  Future<bool> refresh() => _refreshing ??= _doRefresh().whenComplete(() {
    _refreshing = null;
  });

  Future<bool> _doRefresh() async {
    // The tracking service refreshes too; both read the refresh token only
    // while holding this lock, so a rotated one is never sent twice.
    final release = await IsolateLock.acquire('velora.auth.refresh');
    try {
      return await _refreshLocked();
    } finally {
      release();
    }
  }

  Future<bool> _refreshLocked() async {
    // The other isolate may have refreshed while this one waited: use its
    // token rather than rotating again.
    final saved = await _store.readAccessToken();
    if (saved != null) {
      final (token, at) = saved;
      final newer = _accessAt == null || at.isAfter(_accessAt!);
      final fresh = DateTime.now().toUtc().difference(at) < _adoptWithin;
      if (newer && fresh && token != _accessToken) {
        _accessToken = token;
        _accessAt = at;
        return true;
      }
    }
    final rt = await _store.readRefreshToken();
    if (rt == null) {
      onSessionEnded?.call();
      return false;
    }
    try {
      final r = await _dio.post('/auth/refresh', data: {'refreshToken': rt});
      final data =
          (r.data as Map<String, dynamic>)['data'] as Map<String, dynamic>;
      await setTokens(
        TokenPair(
          data['accessToken'] as String,
          data['refreshToken'] as String?,
        ),
      );
      onRefreshed?.call(data);
      return true;
    } on DioException catch (e) {
      final ex = ApiException.fromDio(e);
      if (!ex.isRetryable) {
        _accessToken = null;
        await _store.clearSession();
        onSessionEnded?.call();
      }
      return false;
    }
  }
}
