import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/api_exception.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/storage/secure_store.dart';

import 'support/fake_server.dart';

Map<String, Object> _err(String code) => {
  'error': {'code': code, 'message': 'x'},
};

Map<String, Object> _tokens(String access, String refresh) => {
  'data': {
    'accessToken': access,
    'refreshToken': refresh,
    'accessTokenExpiresIn': 900,
    'mustChangePassword': false,
    'user': {},
  },
};

void main() {
  late SecureStore store;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'refresh_token': 'rt-1'});
    store = SecureStore();
  });

  ApiClient client(FakeServer server) {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    final api = ApiClient(
      store: store,
      deviceHeaders: DeviceHeaders(store),
      dio: dio,
    );
    return api;
  }

  test(
    'a wrong current password is not retried (lockout counts once)',
    () async {
      final server = FakeServer((o) => (401, _err('INVALID_CREDENTIALS')));
      final api = client(server);
      await api.setTokens(const TokenPair('at-1', null));

      await expectLater(
        api.post<void>('/auth/change-password', body: {}),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'INVALID_CREDENTIALS',
          ),
        ),
      );
      expect(server.count('/auth/change-password'), 1);
      expect(server.count('/auth/refresh'), 0);
    },
  );

  test(
    'TOKEN_EXPIRED refreshes once, then retries with the new token',
    () async {
      final server = FakeServer((o) {
        if (o.path == '/auth/refresh') return (200, _tokens('at-2', 'rt-2'));
        final auth = o.headers['Authorization'];
        return auth == 'Bearer at-2'
            ? (
                200,
                {
                  'data': {'ok': true},
                },
              )
            : (401, _err('TOKEN_EXPIRED'));
      });
      final api = client(server);
      await api.setTokens(const TokenPair('at-1', null));

      final r = await api.get<Map<String, dynamic>>('/thing');
      expect(r.data['ok'], isTrue);
      expect(server.count('/auth/refresh'), 1);
      expect(await store.readRefreshToken(), 'rt-2'); // rotated at once
    },
  );

  test(
    'parallel expired requests share one refresh (no token reuse)',
    () async {
      final server = FakeServer((o) {
        if (o.path == '/auth/refresh') return (200, _tokens('at-2', 'rt-2'));
        return o.headers['Authorization'] == 'Bearer at-2'
            ? (200, {'data': 1})
            : (401, _err('TOKEN_EXPIRED'));
      });
      final api = client(server);
      await api.setTokens(const TokenPair('at-1', null));

      await Future.wait([
        api.get<int>('/a'),
        api.get<int>('/b'),
        api.get<int>('/c'),
      ]);
      expect(server.count('/auth/refresh'), 1);
    },
  );

  test('UNAUTHENTICATED ends the session without refreshing', () async {
    final server = FakeServer((o) => (401, _err('UNAUTHENTICATED')));
    final api = client(server);
    var ended = false;
    api.onSessionEnded = () => ended = true;
    await api.setTokens(const TokenPair('at-1', null));

    await expectLater(api.get<void>('/thing'), throwsA(isA<ApiException>()));
    expect(ended, isTrue);
    expect(server.count('/auth/refresh'), 0);
    expect(await store.readRefreshToken(), isNull);
  });

  test(
    '403 TWO_FACTOR_SETUP_REQUIRED asks the session to re-read /me',
    () async {
      final server = FakeServer(
        (o) => (403, _err('TWO_FACTOR_SETUP_REQUIRED')),
      );
      final api = client(server);
      var restricted = 0;
      api.onAccessRestricted = () => restricted++;
      await api.setTokens(const TokenPair('at-1', null));

      await expectLater(
        api.get<void>('/invoices'),
        throwsA(isA<ApiException>()),
      );
      expect(restricted, 1);
    },
  );

  test('a rejected refresh ends the session', () async {
    final server = FakeServer((o) {
      if (o.path == '/auth/refresh') return (401, _err('UNAUTHENTICATED'));
      return (401, _err('TOKEN_EXPIRED'));
    });
    final api = client(server);
    var ended = false;
    api.onSessionEnded = () => ended = true;
    await api.setTokens(const TokenPair('at-1', null));

    await expectLater(api.get<void>('/thing'), throwsA(isA<ApiException>()));
    expect(ended, isTrue);
    expect(await store.readRefreshToken(), isNull);
  });

  test('every request carries a request ID and the device headers', () async {
    final server = FakeServer((o) => (200, {'data': 1}));
    final api = client(server);
    await api.get<int>('/thing');
    final h = server.calls.single.headers;
    expect(h['X-Request-Id'], isA<String>());
    expect(h[DeviceHeaderNames.networkType], isNotNull);
  });

  test(
    'two clients on one session (app + tracking service) never reuse a refresh token',
    () async {
      var issued = 1;
      final used = <String>[];
      final server = FakeServer((o) {
        if (o.path == '/auth/refresh') {
          final rt = (o.data as Map)['refreshToken'] as String;
          if (used.contains(rt)) return (401, _err('UNAUTHENTICATED'));
          used.add(rt);
          issued++;
          return (200, _tokens('at-$issued', 'rt-$issued'));
        }
        // at-1 has expired; anything issued since is good.
        final auth = o.headers['Authorization'] as String?;
        return auth != null && auth != 'Bearer at-1'
            ? (200, {'data': 1})
            : (401, _err('TOKEN_EXPIRED'));
      });
      final app = client(server);
      final service = client(server);
      await app.setTokens(const TokenPair('at-1', null));
      await service.adoptStoredAccessToken();

      // Both find the token expired at the same moment.
      await Future.wait([app.get<int>('/a'), service.get<int>('/b')]);

      expect(server.count('/auth/refresh'), 1); // one rotated, one adopted
      expect(used.toSet().length, used.length);
      expect(await store.readRefreshToken(), 'rt-2');
    },
  );
}
