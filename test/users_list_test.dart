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
import 'package:velora/features/users/ui/users_screen.dart';

import 'support/fake_server.dart';

Map<String, Object?> _u(String id, String name, {String status = 'active'}) => {
  'id': id,
  'name': name,
  'phone': '0171100000${id.substring(1)}',
  'email': null,
  'employeeCode': null,
  'role': {'id': 'r10', 'name': 'SO', 'level': 10},
  'tracked': true,
  'twoFactorEnabled': false,
  'reportsTo': {'id': 'm1', 'name': 'Rakibul Islam'},
  'status': status,
  'createdBy': null,
  'approvedAt': null,
  'lastLoginAt': null,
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

  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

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
          home: const UsersScreen(),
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

  /// 60 people; filters by status and search like the server.
  (int, Object?) server(RequestOptions o) {
    final people = [
      for (var i = 0; i < 58; i++)
        _u('u$i', 'Person ${i.toString().padLeft(2, '0')}'),
      _u('u90', 'Rahim Pending', status: 'pending'),
      _u('u91', 'Karim Inactive', status: 'inactive'),
    ];
    final q = o.queryParameters;
    final status = q['status'] as String?;
    final search = (q['search'] as String? ?? '').toLowerCase();
    final match = [
      for (final p in people)
        if ((status == null || p['status'] == status) &&
            (p['name'] as String).toLowerCase().contains(search))
          p,
    ];
    if (o.path == '/users/stats') {
      int n(String s) => match.where((p) => p['status'] == s).length;
      return (
        200,
        {
          'data': {
            'count': match.length,
            'active': n('active'),
            'pending': n('pending'),
            'inactive': n('inactive'),
            'rejected': 0,
          },
        },
      );
    }
    if (o.path == '/users' && status == 'pending' && q['limit'] == 1) {
      return (
        200,
        {
          'data': [],
          'meta': {'total': 1},
        },
      );
    }
    final page = (q['page'] as int?) ?? 1;
    final limit = (q['limit'] as int?) ?? 50;
    final rows = match.skip((page - 1) * limit).take(limit).toList();
    return (
      200,
      {
        'data': rows,
        'meta': {'total': match.length},
      },
    );
  }

  for (final scale in [1.0, 1.4]) {
    testWidgets('list, counts, chips and Show more at $scale×', (tester) async {
      final s = await pump(tester, server, scale: scale);
      expect(find.text('Person 00'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(s.calls.any((c) => c.path == '/users/stats'), isTrue);

      // Pending: only Rahim, with his pill.
      await tester.ensureVisible(find.text('Pending'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pending'));
      await tester.pumpAndSettle();
      expect(find.text('Rahim Pending'), findsOneWidget);
      expect(find.text('Pending approval'), findsOneWidget);
      expect(find.text('Person 00'), findsNothing);

      // All again: 60 people, 50 shown, then the rest.
      await tester.ensureVisible(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      final more = find.text('Show more (10 left)');
      await tester.scrollUntilVisible(
        more,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Karim Inactive'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Show more'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('search sends the text and shows the matches', (tester) async {
    final s = await pump(tester, server);
    await tester.enterText(find.byType(TextField), 'person 01');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Person 01'), findsOneWidget);
    expect(find.text('Person 00'), findsNothing);
    final last = s.calls.where((c) => c.path == '/users').last;
    expect(last.queryParameters['search'], 'person 01');
    // Opens on Active.
    expect(last.queryParameters['status'], 'active');

    await tester.enterText(find.byType(TextField), 'nobody');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('No one found'), findsOneWidget);
  });

  testWidgets('people waiting for approval: a link to Approvals', (
    tester,
  ) async {
    await pump(tester, server);
    expect(find.text('1 person waiting for approval'), findsOneWidget);
  });

  testWidgets('offline: the saved list, marked as saved', (tester) async {
    var online = true;
    await pump(tester, (o) {
      if (!online) {
        throw DioException.connectionError(
          requestOptions: o,
          reason: 'offline',
        );
      }
      return server(o);
    });
    expect(find.text('Person 00'), findsOneWidget);

    online = false;
    await tester.fling(find.text('Person 00'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Person 00'), findsOneWidget);
    expect(find.textContaining('Offline · saved'), findsOneWidget);
  });
}
