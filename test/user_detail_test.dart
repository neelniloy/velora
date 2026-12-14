import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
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
import 'package:velora/features/users/ui/user_detail_screen.dart';

import 'support/fake_server.dart';

Map<String, Object?> _user({String status = 'active', Object? lastLogin}) => {
  'id': 'u1',
  'name': 'Shakil Ahmed Chowdhury Rahman',
  'phone': '01923768540',
  'email': 'shakil.ahmed.longname@velora.example.com',
  'employeeCode': 'SO-0042',
  'role': {'id': 'r10', 'name': 'Sales Officer', 'level': 10},
  'tracked': true,
  'twoFactorEnabled': false,
  'twoFactorPolicy': 'inherit',
  'reportsTo': {'id': 'm1', 'name': 'Rakibul Islam'},
  'status': status,
  'createdBy': {'id': 'a1', 'name': 'Farhana Rahman'},
  'approvedAt': null,
  'lastLoginAt': lastLogin,
  'createdAt': '2026-11-01T04:00:00.000Z',
};

class _Admin extends SessionController {
  @override
  SessionState build() => SignedIn(
    Me.fromJson({
      'id': 'me',
      'name': 'Farhana Rahman',
      'phone': '01711000009',
      'email': null,
      'role': {'id': 'r90', 'name': 'Admin', 'level': 90},
      'permissions': ['users.view', 'attendance.view'],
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
}

void main() {
  setUpAll(fmt.initFormats);

  Future<FakeServer> pump(
    WidgetTester tester,
    (int, Object?) Function(RequestOptions) h, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final server = FakeServer(h);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sessionProvider.overrideWith(_Admin.new),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: MaterialApp(
          home: const UserDetailScreen(id: 'u1'),
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return server;
  }

  for (final scale in [1.0, 1.4]) {
    testWidgets('shows the person, role, manager and account at $scale×', (
      tester,
    ) async {
      final server = await pump(
        tester,
        (o) => (200, {'data': _user()}),
        scale: scale,
      );
      expect(server.count('/users/u1'), 1);
      expect(find.text('Shakil Ahmed Chowdhury Rahman'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Sales Officer'), findsOneWidget);
      expect(find.text('Rakibul Islam'), findsOneWidget);
      expect(find.text('On'), findsOneWidget); // field tracking
      expect(find.text('Call'), findsOneWidget);
      expect(find.text('Attendance'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Never'), 200);
      expect(find.text('Farhana Rahman'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('team: direct reports, pending marked, each opens', (
    tester,
  ) async {
    final server = await pump(
      tester,
      (o) => o.path == '/users'
          ? (
              200,
              {
                'data': [
                  _user()..addAll({'id': 'a', 'name': 'Arif Hossain'}),
                  _user(status: 'pending')
                    ..addAll({'id': 'r', 'name': 'Rahim Uddin'}),
                ],
                'meta': {'total': 2},
              },
            )
          : (200, {'data': _user()}),
    );
    final team = server.calls.singleWhere((c) => c.path == '/users');
    expect(team.queryParameters['reportsTo'], 'u1');
    await tester.scrollUntilVisible(find.text('Rahim Uddin'), 200);
    expect(find.text('2 people'), findsOneWidget);
    expect(find.text('Arif Hossain'), findsOneWidget);
    expect(find.text('Pending approval'), findsOneWidget);
  });

  testWidgets('a pending user: no attendance link', (tester) async {
    await pump(tester, (o) => (200, {'data': _user(status: 'pending')}));
    expect(find.text('Pending approval'), findsOneWidget);
    expect(find.text('Attendance'), findsNothing);
  });

  testWidgets('not found: a message and Try again', (tester) async {
    var calls = 0;
    await pump(tester, (o) {
      calls++;
      return calls == 1
          ? (
              404,
              {
                'error': {'code': 'NOT_FOUND', 'message': 'User not found'},
              },
            )
          : (200, {'data': _user()});
    });
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Shakil Ahmed Chowdhury Rahman'), findsOneWidget);
  });
}
