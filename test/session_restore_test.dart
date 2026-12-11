import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/auth/session_controller.dart';

import 'support/fake_server.dart';

const Map<String, Object?> _meJson = {
  'id': 'u1',
  'name': 'Rahim Uddin',
  'phone': '01711000000',
  'email': null,
  'role': {'id': 'r1', 'name': 'Sales Officer', 'level': 10},
  'permissions': ['dashboard.so'],
  'reportsTo': {'id': 'u0', 'name': 'Karim ASM'},
  'scope': {
    'zones': [
      {'id': 'z1', 'name': 'Dhaka'},
    ],
    'areas': [],
  },
  'distributors': [
    {
      'id': 'd1',
      'name': 'ABC Traders',
      'code': 'ABC',
      'zone': {'id': 'z1', 'name': 'Dhaka'},
    },
  ],
  'tracking': {
    'enabled': true,
    'workDays': [6, 7, 1, 2, 3, 4],
    'workStart': '09:00',
    'workEnd': '18:00',
    'inactivityMinutes': 20,
    'radiusM': 50,
    'pingIntervalS': 60,
  },
  'mustChangePassword': false,
  'twoFactor': {
    'required': false,
    'enabled': false,
    'skipped': false,
    'recoveryCodesLeft': 0,
  },
  'sessionExpiresAt': '2026-12-17T05:00:00.000Z',
  'serverTime': '2026-12-10T05:00:00.000Z',
};

void main() {
  test(
    'startup with a fresh saved access token reads the profile (no refresh)',
    () async {
      // The tracking service (or the last run) saved a token a minute ago.
      final at = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
      FlutterSecureStorage.setMockInitialValues({
        'refresh_token': 'rt-1',
        'access_token': 'at-saved',
        'access_token_at': '${at.millisecondsSinceEpoch}',
      });
      final store = SecureStore();
      final server = FakeServer((o) {
        if (o.path == '/auth/me') return (200, {'data': _meJson});
        return (500, null);
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = server;
      final c = ProviderContainer(
        overrides: [
          secureStoreProvider.overrideWithValue(store),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
      );
      addTearDown(c.dispose);

      expect(c.read(sessionProvider), isA<SessionRestoring>());
      for (
        var i = 0;
        i < 100 && c.read(sessionProvider) is SessionRestoring;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      final s = c.read(sessionProvider);
      expect(s, isA<SignedIn>());
      expect((s as SignedIn).offline, isFalse);
      expect(server.count('/auth/refresh'), 0);
      expect(server.calls.single.headers['Authorization'], 'Bearer at-saved');
    },
  );
}
