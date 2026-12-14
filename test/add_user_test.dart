import 'dart:math';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_client.dart';
import 'package:velora/core/network/device_headers.dart';
import 'package:velora/core/providers.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/users/data/add_user.dart';
import 'package:velora/features/users/ui/add_user_screen.dart';

import 'support/fake_server.dart';

Me _me(String role, int level, List<String> permissions) => Me.fromJson({
  'id': 'me',
  'name': 'Rakibul Islam',
  'phone': '01711000009',
  'email': null,
  'role': {'id': 'r$level', 'name': role, 'level': level},
  'permissions': permissions,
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
});

class _Asm extends SessionController {
  @override
  SessionState build() =>
      SignedIn(_me('ASM', 50, ['users.view', 'users.create']));
}

class _Admin extends SessionController {
  @override
  SessionState build() =>
      SignedIn(_me('Admin', 90, ['users.view', 'users.create']));
}

Map<String, Object?> _role(String id, String name, int level) => {
  'id': id,
  'name': name,
  'level': level,
  'isSystem': true,
  'description': null,
  'userCount': 1,
};

Map<String, Object?> _user(
  String id,
  String name,
  String role,
  int level, {
  String status = 'active',
}) => {
  'id': id,
  'name': name,
  'phone': '01711000001',
  'email': null,
  'employeeCode': null,
  'role': {'id': 'r$level', 'name': role, 'level': level},
  'status': status,
  'reportsTo': null,
  'createdAt': '2026-12-01T04:00:00.000Z',
};

(int, Object?) _server(RequestOptions o, {(int, Object?)? onCreate}) {
  if (o.method == 'POST' && o.path == '/users') {
    if (onCreate != null) return onCreate;
    final b = o.data as Map;
    return (
      201,
      {
        'data': _user('new', b['name'] as String, 'SO', 10, status: 'pending')
          ..['phone'] = b['phone'],
      },
    );
  }
  return switch (o.path) {
    '/roles' => (
      200,
      {
        'data': [
          _role('r100', 'Super Admin', 100),
          _role('r90', 'Admin', 90),
          _role('r70', 'RMM', 70),
          _role('r50', 'ASM', 50),
          _role('r10', 'SO', 10),
        ],
      },
    ),
    '/users' => (
      200,
      {
        'data': [
          _user('arif', 'Arif Hossain', 'SO', 10),
          _user('me', 'Rakibul Islam', 'ASM', 50),
          _user('mahmud', 'Mahmudul Hasan', 'RMM', 70),
        ],
        'meta': {'total': 3},
      },
    ),
    _ => (404, null),
  };
}

void main() {
  setUpAll(fmt.initFormats);
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<FakeServer> pump(
    WidgetTester tester,
    SessionController Function() session,
    (int, Object?) Function(RequestOptions) h, {
    double textScale = 1.0,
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
          sessionProvider.overrideWith(session),
          databaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const AddUserScreen(),
        ),
      ),
    );
    await settle(tester);
    return server;
  }

  Finder input(String label) => find.descendant(
    of: find
        .ancestor(of: find.text(label), matching: find.byType(Column))
        .first,
    matching: find.byType(TextField),
  );

  Future<void> tapSave(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await settle(tester);
  }

  test('temporary password: two readable groups of four', () {
    for (var i = 0; i < 50; i++) {
      final p = makeTempPassword(Random(i));
      expect(p, matches(RegExp(r'^[A-Za-z2-9]{4}-[A-Za-z2-9]{4}$')));
      expect(p, isNot(matches(RegExp('[01OIl]'))));
    }
  });

  testWidgets('ASM: SO and themselves picked; sent for approval', (
    tester,
  ) async {
    final server = await pump(tester, _Asm.new, _server);
    // One role below an ASM: picked, and the ASM as manager.
    expect(find.text('Rakibul Islam (ASM)'), findsOneWidget);
    expect(
      find.text('An Admin approves them before they can sign in.'),
      findsOneWidget,
    );
    final password = tester
        .widget<TextField>(input('Temporary password'))
        .controller!
        .text;

    await tester.enterText(input('Full name'), '  Rahim Uddin ');
    await tester.enterText(input('Mobile number'), '+880 1711-000042');
    await tester.pump();
    await tapSave(tester, 'Send for approval');

    final post = server.calls.singleWhere((c) => c.method == 'POST');
    expect(post.data, {
      'name': 'Rahim Uddin',
      'phone': '01711000042',
      'email': null,
      'password': password,
      'roleId': 'r10',
      'reportsTo': 'me',
    });
    expect(find.text('Sent for approval'), findsOneWidget);
    expect(find.text(password), findsOneWidget);
    expect(find.text('01711000042'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.byType(AddUserScreen), findsNothing);
  });

  testWidgets('nothing is sent until the form is right', (tester) async {
    final server = await pump(tester, _Asm.new, _server);
    await tester.enterText(input('Mobile number'), '0171');
    await tester.scrollUntilVisible(
      find.text('Email (optional)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(input('Email (optional)'), 'not-an-email');
    await tester.pump();
    await tapSave(tester, 'Send for approval');
    await tester.scrollUntilVisible(
      find.text('Enter their full name.'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Enter their full name.'), findsOneWidget);
    expect(find.text('Enter all 11 digits, like 01711000000.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Enter an email like name@example.com, or leave it empty.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Enter an email like name@example.com, or leave it empty.'),
      findsOneWidget,
    );
    expect(server.calls.where((c) => c.method == 'POST'), isEmpty);
  });

  testWidgets('a number already used is marked under the phone', (
    tester,
  ) async {
    await pump(
      tester,
      _Asm.new,
      (o) => _server(
        o,
        onCreate: (
          409,
          {
            'error': {
              'code': 'PHONE_TAKEN',
              'message': 'Phone taken',
              'details': [
                {'field': 'phone', 'message': 'Phone taken'},
              ],
            },
          },
        ),
      ),
    );
    await tester.enterText(input('Full name'), 'Rahim Uddin');
    await tester.enterText(input('Mobile number'), '01711000042');
    await tester.pump();
    await tapSave(tester, 'Send for approval');
    expect(
      find.text('Someone already signs in with this number.'),
      findsOneWidget,
    );
    expect(find.byType(AddUserScreen), findsOneWidget);
  });

  testWidgets('Admin: roles below theirs; managers above the role', (
    tester,
  ) async {
    await pump(tester, _Admin.new, _server);
    expect(find.text('They can sign in as soon as you save.'), findsOneWidget);
    expect(find.text('Admin'), findsNothing); // their own level
    expect(find.text('Super Admin'), findsNothing);
    await tester.tap(find.text('RMM'));
    await settle(tester);
    await tester.tap(find.text('Pick someone'));
    await settle(tester);
    // Above RMM there's nobody in this list: SO and ASM are filtered out.
    expect(
      find.text('Nobody active above this role in your area.'),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(10, 10));
    await settle(tester);
    await tester.tap(find.text('ASM'));
    await settle(tester);
    await tester.tap(find.text('Pick someone'));
    await settle(tester);
    expect(find.text('Mahmudul Hasan'), findsOneWidget);
    expect(find.text('Arif Hossain'), findsNothing);
    expect(find.text('Rakibul Islam'), findsNothing);
    await tester.tap(find.text('Mahmudul Hasan'));
    await settle(tester);
    expect(find.text('Mahmudul Hasan (RMM)'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
  });

  testWidgets('Back on an untouched form just closes', (tester) async {
    await pump(tester, _Asm.new, _server);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Discard this person?'), findsNothing);
  });

  testWidgets('fits the largest text on a 360 dp phone', (tester) async {
    await pump(tester, _Asm.new, _server, textScale: 1.4);
    expect(tester.takeException(), isNull);
  });
}
