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
import 'package:velora/features/users/ui/approvals_screen.dart';

import 'support/fake_server.dart';

Map<String, Object?> _user(
  String id,
  String name, {
  String role = 'Sales Officer',
  int level = 10,
}) => {
  'id': id,
  'name': name,
  'phone': '01711000000',
  'email': null,
  'employeeCode': 'SO-0042',
  'role': {'id': 'r$level', 'name': role, 'level': level},
  'reportsTo': {'id': 'm1', 'name': 'ASM Karim'},
  'status': 'pending',
  'createdBy': {'id': 'm2', 'name': 'RMM Hasan'},
  'createdAt': '2026-12-05T04:00:00.000Z',
};

class _Rmm extends SessionController {
  @override
  SessionState build() => SignedIn(
    Me.fromJson({
      'id': 'me',
      'name': 'Mahmudul Hasan',
      'phone': '01711000009',
      'email': null,
      'role': {'id': 'r70', 'name': 'RMM', 'level': 70},
      'permissions': ['users.view', 'users.approve'],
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
    (int, Object?) Function(RequestOptions) h,
  ) async {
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
        overrides: [
          sessionProvider.overrideWith(_Rmm.new),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: const MaterialApp(home: ApprovalsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return server;
  }

  (int, Object?) list(RequestOptions o, List<Map<String, Object?>> rows) => (
    200,
    {
      'data': rows,
      'meta': {'total': rows.length},
    },
  );

  testWidgets('approve: asks, posts, removes the row', (tester) async {
    final server = await pump(tester, (o) {
      if (o.path == '/users') {
        return list(o, [_user('u1', 'Rahim Uddin'), _user('u2', 'Karim Mia')]);
      }
      return (200, {'data': _user('u1', 'Rahim Uddin')});
    });
    expect(find.text('2 people waiting'), findsOneWidget);
    expect(server.calls.first.queryParameters['status'], 'pending');

    await tester.tap(find.widgetWithText(FilledButton, 'Approve').first);
    await tester.pumpAndSettle();
    expect(find.text('Approve Rahim Uddin?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
    await tester.pumpAndSettle();

    expect(server.calls.last.path, '/users/u1/approve');
    expect(find.text('Rahim Uddin'), findsNothing);
    expect(find.text('Rahim Uddin approved'), findsOneWidget);
    expect(find.text('1 person waiting'), findsOneWidget);
  });

  testWidgets('reject needs a reason, and sends it', (tester) async {
    final server = await pump(tester, (o) {
      if (o.path == '/users') return list(o, [_user('u1', 'Rahim Uddin')]);
      return (200, {'data': _user('u1', 'Rahim Uddin')});
    });
    await tester.tap(find.widgetWithText(OutlinedButton, 'Reject'));
    await tester.pumpAndSettle();
    final send = find.widgetWithText(FilledButton, 'Reject');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '  Wrong phone number ');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(server.calls.last.path, '/users/u1/reject');
    expect(server.calls.last.data, {'reason': 'Wrong phone number'});
    expect(find.text('No one is waiting'), findsOneWidget);
  });

  testWidgets('someone else decided first: the row goes, with a note', (
    tester,
  ) async {
    await pump(tester, (o) {
      if (o.path == '/users') return list(o, [_user('u1', 'Rahim Uddin')]);
      return (
        409,
        {
          'error': {'code': 'CONFLICT', 'message': 'x'},
        },
      );
    });
    await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Rahim Uddin was already approved or rejected by someone else.',
      ),
      findsOneWidget,
    );
    expect(find.text('No one is waiting'), findsOneWidget);
  });

  testWidgets('a user at or above my level has no buttons', (tester) async {
    await pump(
      tester,
      (o) => list(o, [_user('u1', 'Big Boss', role: 'Admin', level: 90)]),
    );
    expect(find.text('Approve'), findsNothing);
    expect(
      find.text('Only someone above Admin level can decide on this.'),
      findsOneWidget,
    );
  });
}
