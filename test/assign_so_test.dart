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
import 'package:velora/features/distributors/ui/distributor_detail_screen.dart';
import 'package:velora/features/territory/ui/assign_so_screen.dart';
import 'package:velora/features/zones/ui/zones_screen.dart';

import 'support/fake_server.dart';

Me _me(List<String> permissions) => Me.fromJson({
  'id': 'me',
  'name': 'Farhana Rahman',
  'phone': '01711000009',
  'email': null,
  'role': {'id': 'r90', 'name': 'Admin', 'level': 90},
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

class _Admin extends SessionController {
  @override
  SessionState build() =>
      SignedIn(_me(['users.view', 'assignments.manage', 'reports.view']));
}

class _Viewer extends SessionController {
  @override
  SessionState build() => SignedIn(_me(['users.view', 'reports.view']));
}

Map<String, Object?> _user(String id, String name, String phone) => {
  'id': id,
  'name': name,
  'phone': phone,
  'role': {'id': 'r10', 'name': 'SO', 'level': 10},
  'status': 'active',
};

/// Lake View Traders with Arif; assigning adds the SO, ending removes them.
class _World {
  _World({this.active = true});
  final bool active;
  final sos = <Map<String, Object?>>[
    {
      'id': 'arif',
      'name': 'Arif Hossain',
      'phone': '01836471925',
      'startsOn': '2026-12-11',
    },
  ];
  (int, Object?)? onPost;

  Map<String, Object?> get dist => {
    'id': 'd1',
    'name': 'Lake View Traders',
    'code': 'D-001',
    'zone': {'id': 'z1', 'name': 'Dhaka'},
    'area': {'id': 'a1', 'name': 'Mohammadpur'},
    'ownerName': 'Mr. Kamal',
    'phone': '01811000000',
    'address': null,
    'isActive': active,
    'salesOfficers': sos,
  };

  (int, Object?) handle(RequestOptions o) {
    if (o.method == 'POST' && o.path == '/distributors/d1/sales-officers') {
      if (onPost != null) return onPost!;
      final b = o.data as Map;
      sos.add({
        'id': b['soId'],
        'name': 'Shakil Ahmed',
        'phone': '01923768540',
        'startsOn': b['startsOn'],
      });
      return (201, {'data': dist});
    }
    if (o.method == 'DELETE' &&
        o.path.startsWith('/distributors/d1/sales-officers/')) {
      sos.removeWhere((s) => s['id'] == o.path.split('/').last);
      return (200, {'data': dist});
    }
    return switch (o.path) {
      '/distributors/d1' => (200, {'data': dist}),
      '/distributors/d1/summary' => (
        200,
        {
          'data': {
            'month': '2026-12',
            'primarySales': '0.00',
            'secondarySales': '0.00',
            'collection': '0.00',
            'outstanding': '0.00',
          },
        },
      ),
      '/roles' => (
        200,
        {
          'data': [
            {'id': 'r90', 'name': 'Admin', 'level': 90, 'isSystem': true},
            {'id': 'r10', 'name': 'SO', 'level': 10, 'isSystem': true},
          ],
        },
      ),
      '/users' => (
        200,
        {
          'data': [
            _user('arif', 'Arif Hossain', '01836471925'),
            _user('shakil', 'Shakil Ahmed', '01923768540'),
          ],
          'meta': {'total': 2},
        },
      ),
      _ => (404, null),
    };
  }
}

void main() {
  setUpAll(fmt.initFormats);
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  Future<FakeServer> pump(
    WidgetTester tester,
    _World world, {
    SessionController Function() session = _Admin.new,
    double textScale = 1.0,
    Widget home = const DistributorDetailScreen(id: 'd1'),
    (int, Object?) Function(RequestOptions)? handler,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final server = FakeServer(handler ?? world.handle);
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
          home: home,
        ),
      ),
    );
    await settle(tester);
    return server;
  }

  Future<void> reveal(WidgetTester tester, Finder f) =>
      tester.scrollUntilVisible(
        f,
        120,
        scrollable: find
            .descendant(
              of: find.byWidgetPredicate(
                (w) => w is DistributorDetailScreen || w is AreaDetailScreen,
              ),
              matching: find.byType(Scrollable),
            )
            .first,
      );

  Future<void> openAssign(WidgetTester tester) async {
    await reveal(tester, find.text('Assign SO'));
    await tester.ensureVisible(find.text('Assign SO'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Assign SO'));
    await settle(tester);
    expect(find.byType(AssignSoScreen), findsOneWidget);
  }

  Future<void> pickShakil(WidgetTester tester) async {
    await tester.tap(find.text('Pick a Sales Officer'));
    await settle(tester);
    // Arif already serves it: listed, but can't be picked.
    expect(find.text('Serves it now'), findsOneWidget);
    await tester.tap(find.text('Arif Hossain').last);
    await settle(tester);
    expect(find.text('Serves it now'), findsOneWidget);
    await tester.tap(find.text('Shakil Ahmed'));
    await settle(tester);
  }

  testWidgets('assign an SO: pick, today by default, confirm, saved', (
    tester,
  ) async {
    final world = _World();
    final server = await pump(tester, world);
    await openAssign(tester);

    // Nothing picked: asks for an SO, sends nothing.
    await tester.tap(find.widgetWithText(FilledButton, 'Assign SO'));
    await settle(tester);
    expect(find.text('Pick a Sales Officer.'), findsWidgets);

    await pickShakil(tester);
    final roleQuery = server.calls.lastWhere((c) => c.path == '/users');
    expect(roleQuery.queryParameters['roleId'], 'r10');
    expect(roleQuery.queryParameters['status'], 'active');
    expect(find.textContaining('Today, '), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Assign SO'));
    await settle(tester);
    expect(
      find.text('Assign Shakil Ahmed to Lake View Traders?'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Assign'));
    await settle(tester);

    final post = server.calls.singleWhere((c) => c.method == 'POST');
    expect(post.data, {
      'soId': 'shakil',
      'startsOn': fmt.apiDate(DateTime.now()),
    });
    expect(find.byType(AssignSoScreen), findsNothing);
    expect(find.text('SO assigned to Lake View Traders'), findsOneWidget);
    await reveal(tester, find.text('Shakil Ahmed'));
    expect(find.text('Shakil Ahmed'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('assign an SO: the server says no', (tester) async {
    final world = _World()
      ..onPost = (
        409,
        {
          'error': {
            'code': 'ALREADY_ASSIGNED',
            'message': 'Already assigned',
            'details': [],
          },
        },
      );
    await pump(tester, world);
    await openAssign(tester);
    await pickShakil(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Assign SO'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Assign'));
    await settle(tester);
    expect(
      find.text('Shakil Ahmed already serves Lake View Traders.'),
      findsOneWidget,
    );
    expect(
      find.text('Not saved. Check the fields marked in red.'),
      findsOneWidget,
    );
    expect(find.byType(AssignSoScreen), findsOneWidget);

    world.onPost = (
      409,
      {
        'error': {
          'code': 'CONFLICT',
          'message': 'Distributor is inactive',
          'details': [],
        },
      },
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Assign SO'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Assign'));
    await settle(tester);
    expect(
      find.text(
        'Not saved. Lake View Traders is inactive, so nobody can be '
        'assigned to it.',
      ),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('end an assignment: confirm, then gone', (tester) async {
    final world = _World();
    final server = await pump(tester, world);
    await reveal(tester, find.byTooltip('More for Arif Hossain'));
    await tester.tap(find.byTooltip('More for Arif Hossain'));
    await settle(tester);
    await tester.tap(find.text('End assignment'));
    await settle(tester);
    expect(find.text('End Arif Hossain’s assignment?'), findsOneWidget);

    // Keep: nothing sent.
    await tester.tap(find.text('Keep'));
    await settle(tester);
    expect(server.calls.where((c) => c.method == 'DELETE'), isEmpty);

    await tester.tap(find.byTooltip('More for Arif Hossain'));
    await settle(tester);
    await tester.tap(find.text('End assignment'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'End assignment'));
    await settle(tester);
    expect(
      server.calls.singleWhere((c) => c.method == 'DELETE').path,
      '/distributors/d1/sales-officers/arif',
    );
    expect(
      find.text('Arif Hossain no longer serves Lake View Traders'),
      findsOneWidget,
    );
    expect(find.text('No SO serves this distributor now.'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('no assignments.manage: no Assign SO, no End', (tester) async {
    await pump(tester, _World(), session: _Viewer.new);
    await reveal(tester, find.text('Arif Hossain'));
    expect(find.text('Assign SO'), findsNothing);
    expect(find.byTooltip('More for Arif Hossain'), findsNothing);
    await unmount(tester);
  });

  testWidgets('inactive distributor: nobody can be assigned', (tester) async {
    await pump(tester, _World(active: false));
    await reveal(tester, find.text('Inactive: nobody can be assigned to it.'));
    expect(find.text('Assign SO'), findsNothing);
    await unmount(tester);
  });

  testWidgets('assign screen and picker fit at 1.4× on a 360 dp phone', (
    tester,
  ) async {
    await pump(tester, _World(), textScale: 1.4);
    await openAssign(tester);
    await pickShakil(tester);
    expect(find.text('Shakil Ahmed'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  group('area postings', () {
    late List<Map<String, Object?>> posted;
    late bool areaActive;
    (int, Object?)? onPost;

    setUp(() {
      areaActive = true;
      onPost = null;
      posted = [
        {
          'id': 'arif',
          'name': 'Arif Hossain',
          'phone': '01836471925',
          'startsOn': '2026-12-11',
        },
      ];
    });

    (int, Object?) handle(RequestOptions o) {
      if (o.path == '/areas/a1/sales-officers') {
        if (o.method == 'POST') {
          if (onPost != null) return onPost!;
          final b = o.data as Map;
          posted.add({
            'id': b['soId'],
            'name': 'Shakil Ahmed',
            'phone': '01923768540',
            'startsOn': b['startsOn'],
          });
        }
        return (o.method == 'POST' ? 201 : 200, {'data': posted});
      }
      if (o.method == 'DELETE' &&
          o.path.startsWith('/areas/a1/sales-officers/')) {
        posted.removeWhere((s) => s['id'] == o.path.split('/').last);
        return (200, {'data': posted});
      }
      if (o.path == '/zones') {
        return (
          200,
          {
            'data': [
              {
                'id': 'z1',
                'name': 'Dhaka',
                'code': 'Z-01',
                'isActive': true,
                'distributorCount': 3,
                'areas': [
                  {
                    'id': 'a1',
                    'zoneId': 'z1',
                    'name': 'Mohammadpur',
                    'isActive': areaActive,
                    'boundary': null,
                    'salesOfficerCount': posted.length,
                  },
                ],
              },
            ],
          },
        );
      }
      return _World().handle(o);
    }

    testWidgets('post an SO to an area, then end the posting', (tester) async {
      final server = await pump(
        tester,
        _World(),
        home: const AreaDetailScreen(id: 'a1'),
        handler: handle,
      );
      await reveal(tester, find.text('Post SO'));
      await tester.ensureVisible(find.text('Post SO'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Post SO'));
      await settle(tester);
      expect(find.byType(AssignSoScreen), findsOneWidget);

      await tester.tap(find.text('Pick a Sales Officer'));
      await settle(tester);
      expect(find.text('Posted here now'), findsOneWidget);
      await tester.tap(find.text('Shakil Ahmed'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Post SO'));
      await settle(tester);
      expect(find.text('Post Shakil Ahmed to Mohammadpur?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Post'));
      await settle(tester);

      final post = server.calls.singleWhere((c) => c.method == 'POST');
      expect(post.path, '/areas/a1/sales-officers');
      expect(post.data, {
        'soId': 'shakil',
        'startsOn': fmt.apiDate(DateTime.now()),
      });
      expect(find.text('SO posted to Mohammadpur'), findsOneWidget);
      await reveal(tester, find.byTooltip('More for Shakil Ahmed'));

      await tester.tap(find.byTooltip('More for Shakil Ahmed'));
      await settle(tester);
      await tester.tap(find.text('End posting'));
      await settle(tester);
      expect(find.text('End Shakil Ahmed’s posting?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'End posting'));
      await settle(tester);
      expect(
        server.calls.singleWhere((c) => c.method == 'DELETE').path,
        '/areas/a1/sales-officers/shakil',
      );
      expect(
        find.text('Shakil Ahmed is no longer posted to Mohammadpur'),
        findsOneWidget,
      );
      expect(find.byTooltip('More for Shakil Ahmed'), findsNothing);
      await unmount(tester);
    });

    testWidgets('posting refused: already posted', (tester) async {
      onPost = (
        409,
        {
          'error': {
            'code': 'ALREADY_ASSIGNED',
            'message': 'Already posted',
            'details': [],
          },
        },
      );
      await pump(
        tester,
        _World(),
        home: const AreaDetailScreen(id: 'a1'),
        handler: handle,
      );
      await reveal(tester, find.text('Post SO'));
      await tester.ensureVisible(find.text('Post SO'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Post SO'));
      await settle(tester);
      await tester.tap(find.text('Pick a Sales Officer'));
      await settle(tester);
      await tester.tap(find.text('Shakil Ahmed'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Post SO'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Post'));
      await settle(tester);
      expect(
        find.text('Shakil Ahmed is already posted to Mohammadpur.'),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('inactive area: nobody can be posted', (tester) async {
      areaActive = false;
      await pump(
        tester,
        _World(),
        home: const AreaDetailScreen(id: 'a1'),
        handler: handle,
      );
      await reveal(tester, find.text('Inactive: nobody can be posted here.'));
      expect(find.text('Post SO'), findsNothing);
      await unmount(tester);
    });
  });
}
