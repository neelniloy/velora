import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/attendance/data/attendance_models.dart';
import 'package:velora/features/attendance/data/attendance_repository.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/home/home_shell.dart';

import 'support/fake_server.dart';

/// A check-out made elsewhere (a manager, another phone) is noticed on the
/// return to Velora and on Home's pull to refresh. Field tracking follows
/// the same provider (AlarmLayer), so it stops too.
void main() {
  setUpAll(fmt.initFormats);

  for (final how in ['return to the app', 'pull to refresh']) {
    testWidgets('a check-out made elsewhere shows on $how', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 740 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      FlutterSecureStorage.setMockInitialValues({});
      for (final name in [
        'dev.fluttercommunity.plus/connectivity',
        'dev.fluttercommunity.plus/connectivity_status',
      ]) {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          MethodChannel(name),
          (c) async => c.method == 'check' ? ['wifi'] : null,
        );
      }
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final today = fmt.apiDate(DateTime.now());
      var out = false;
      final dash = {
        'distributors': <Object?>[],
        'today': {'date': today, 'invoiceCount': 0, 'invoiceValue': '0.00'},
        'month': {
          'month': today.substring(0, 7),
          'primarySales': '0.00',
          'secondarySales': '0.00',
          'collection': '0.00',
        },
        'targets': null,
        'openAlerts': 0,
      };
      final server = FakeServer(
        (o) => o.path == '/attendance/me/month'
            ? (
                200,
                {
                  'data': {
                    'user': {'id': 'me', 'name': 'Arif Hossain'},
                    'since': '2026-01-01',
                    'leftOn': null,
                    'days': [
                      {
                        'id': 'd1',
                        'date': today,
                        'status': out ? 'checked_out' : 'checked_in',
                        'checkIn': {
                          'at': '${today}T03:00:00.000Z',
                          'hasSelfie': true,
                        },
                        'checkOut': out
                            ? {
                                'at': '${today}T03:30:00.000Z',
                                'hasSelfie': false,
                              }
                            : null,
                      },
                    ],
                    'leaves': [],
                    'statuses': [],
                    'totals': <String, Object?>{},
                  },
                },
              )
            : o.path == '/dashboard/so'
            ? (200, {'data': dash})
            : (
                404,
                {
                  'error': {'code': 'NOT_FOUND', 'message': 'x'},
                },
              ),
      );
      final store = SecureStore();
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            sessionProvider.overrideWith(_So.new),
            databaseProvider.overrideWithValue(db),
            deviceHeadersProvider.overrideWithValue(DeviceHeaders(store)),
            apiClientProvider.overrideWithValue(
              ApiClient(
                store: store,
                deviceHeaders: DeviceHeaders(store),
                dio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
                  ..httpClientAdapter = server,
              ),
            ),
          ],
          child: const MaterialApp(home: HomeShell()),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await settle();
      final c = ProviderScope.containerOf(
        tester.element(find.byType(HomeShell)),
      );
      NextMark? next() => c.read(todayAttendanceProvider).value?.next;
      expect(next(), NextMark.checkOut);
      expect(find.text('Check Out'), findsOneWidget);

      out = true;
      if (how == 'pull to refresh') {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 400));
      } else {
        for (final s in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
      }
      await settle();

      expect(next(), NextMark.done);
      expect(find.text('Check Out'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}

class _So extends SessionController {
  @override
  SessionState build() => SignedIn(
    Me.fromJson({
      'id': 'me',
      'name': 'Arif Hossain',
      'phone': '01711000001',
      'email': null,
      'role': {'id': 'r10', 'name': 'SO', 'level': 10},
      'permissions': ['attendance.self', 'dashboard.so'],
      'reportsTo': null,
      'scope': {'zones': [], 'areas': []},
      'distributors': [],
      'tracking': {
        'enabled': false,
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
      'sessionExpiresAt': null,
      'serverTime': null,
    }),
  );

  @override
  Future<void> reloadMe() async {}
}
