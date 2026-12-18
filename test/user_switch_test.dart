import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/field/data/field_alerts.dart';
import 'package:velora/features/invoices/data/invoice_models.dart';
import 'package:velora/features/invoices/data/invoice_repository.dart';
import 'package:velora/features/notifications/data/notifications.dart';

import 'support/fake_server.dart';

const Map<String, Object?> _meJson = {
  'id': 'u1',
  'name': 'Rahim Uddin',
  'phone': '01711000000',
  'email': null,
  'role': {'id': 'r1', 'name': 'Sales Officer', 'level': 10},
  'permissions': [
    'dashboard.management',
    'targets.view',
    'tracking.view',
    'users.approve',
  ],
  'reportsTo': {'id': 'u0', 'name': 'Karim ASM'},
  'scope': {
    'zones': [
      {'id': 'z1', 'name': 'Dhaka'},
      {'id': 'z2', 'name': 'Chattogram'},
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

class _Users extends SessionController {
  @override
  SessionState build() => _as('arif');

  static SessionState _as(String id) =>
      SignedIn(Me.fromJson({..._meJson, 'id': id}));

  void signOut() => state = const SignedOut();
  void signIn(String id) => state = _as(id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(fmt.initFormats);

  test("the next user on this phone never sees the last one's data", () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    var who = 'arif';
    final server = FakeServer(
      (o) => o.path == '/invoices'
          ? (
              200,
              {
                'data': [
                  {
                    'id': '$who-1',
                    'invoiceNo': 'INV-1',
                    'status': 'active',
                    'invoiceDate': '2026-12-11',
                    'outlet': {'id': 'o', 'name': 'Outlet'},
                    'distributor': {'id': 'd', 'name': 'ABC Traders'},
                    'total': '100.00',
                    'itemCount': 1,
                  },
                ],
                'meta': {'total': who == 'arif' ? 36 : 96},
              },
            )
          : (
              200,
              {
                'data': {'count': who == 'arif' ? 6 : 2},
              },
            ),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sessionProvider.overrideWith(_Users.new),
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

    Future<InvoiceListState> list() async {
      c.read(invoiceListProvider);
      for (var i = 0; i < 100 && c.read(invoiceListProvider).loading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      return c.read(invoiceListProvider);
    }

    c.read(invoiceSearchProvider.notifier).set('Karim');
    c
        .read(invoiceFilterProvider.notifier)
        .set(const InvoiceFilter(status: 'cancelled'));
    c.read(alertFilterProvider.notifier).set(const AlertFilter(days: 30));
    expect((await list()).total, 36);
    expect(await c.read(unreadCountProvider.future), 6);

    final users = c.read(sessionProvider.notifier) as _Users..signOut();
    who = 'farhana';
    users.signIn('farhana');

    // Nothing of Arif's, not even while her own list loads.
    expect(c.read(invoiceListProvider).rows, isNull);
    expect(c.read(invoiceSearchProvider), '');
    expect(c.read(invoiceFilterProvider).status, isNull);
    expect(c.read(alertFilterProvider).days, 7);
    final s = await list();
    expect(s.total, 96);
    expect(s.rows!.single.id, 'farhana-1');
    expect(await c.read(unreadCountProvider.future), 2);
  });
}
