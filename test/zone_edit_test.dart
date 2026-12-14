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

class _Manager extends SessionController {
  @override
  SessionState build() => SignedIn(_me(['zones.manage']));
}

class _Viewer extends SessionController {
  @override
  SessionState build() => SignedIn(_me(['reports.view']));
}

(int, Object?) _conflict(String field, String message) => (
  409,
  {
    'error': {
      'code': 'CONFLICT',
      'message': message,
      'details': [
        {'field': field, 'message': message},
      ],
    },
  },
);

/// Dhaka (Mirpur, Mohammadpur) and Chattogram (Agrabad). Writes go to
/// [calls]; [answer] can refuse one.
class _World {
  (int, Object?)? answer;

  Map<String, Object?> area(String id, String zoneId, String name) => {
    'id': id,
    'zoneId': zoneId,
    'name': name,
    'isActive': true,
    'boundary': null,
    'salesOfficerCount': 0,
  };

  late final zones = <Map<String, Object?>>[
    {
      'id': 'z1',
      'name': 'Dhaka',
      'code': 'Z-01',
      'isActive': true,
      'distributorCount': 3,
      'areas': [area('a1', 'z1', 'Mirpur'), area('a2', 'z1', 'Mohammadpur')],
    },
    {
      'id': 'z2',
      'name': 'Chattogram',
      'code': 'Z-02',
      'isActive': true,
      'distributorCount': 1,
      'areas': [area('a3', 'z2', 'Agrabad')],
    },
  ];

  (int, Object?) handle(RequestOptions o) {
    if (o.method == 'GET' && o.path == '/zones') {
      return (200, {'data': zones});
    }
    if (o.method == 'GET') return (404, null);
    if (answer != null) return answer!;
    final b = (o.data as Map?) ?? const {};
    return switch ((o.method, o.path)) {
      ('POST', '/zones') => (
        201,
        {
          'data': {'id': 'z9', ...b, 'isActive': true, 'areas': []},
        },
      ),
      ('POST', '/areas') => (
        201,
        {'data': area('a9', b['zoneId'] as String, b['name'] as String)},
      ),
      ('POST', '/zones/z1/merge') => (201, {'data': zones[1]}),
      ('PATCH', final p) when p.startsWith('/zones/') => (
        200,
        {
          'data': {...zones[0], ...b},
        },
      ),
      ('PATCH', final p) when p.startsWith('/areas/') => (
        200,
        {
          'data': {...area('a2', 'z1', 'Mohammadpur'), ...b},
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
    for (var i = 0; i < 3; i++) {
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
    _World world,
    Widget home, {
    SessionController Function() session = _Manager.new,
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final server = FakeServer(world.handle);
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

  Finder input(String label) => find.descendant(
    of: find
        .ancestor(of: find.text(label), matching: find.byType(Column))
        .first,
    matching: find.byType(TextField),
  );

  Iterable<RequestOptions> writes(FakeServer s) =>
      s.calls.where((c) => c.method != 'GET');

  Future<void> zoneMenu(WidgetTester tester, String zone, String item) async {
    await tester.tap(find.byTooltip('Change $zone'));
    await settle(tester);
    await tester.tap(find.text(item));
    await settle(tester);
  }

  testWidgets('add a zone: name required, code optional, list re-read', (
    tester,
  ) async {
    final server = await pump(tester, _World(), const ZonesScreen());
    expect(server.count('/zones'), 1);
    await tester.tap(find.byTooltip('Add zone'));
    await settle(tester);
    expect(find.text('New zone'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Add zone'));
    await settle(tester);
    expect(find.text('Enter a name.'), findsOneWidget);
    expect(writes(server), isEmpty);

    await tester.enterText(input('Name'), ' Sylhet ');
    await tester.enterText(input('Code (optional)'), 'Z-03');
    await tester.tap(find.widgetWithText(FilledButton, 'Add zone'));
    await settle(tester);
    expect(writes(server).single.data, {'name': 'Sylhet', 'code': 'Z-03'});
    expect(find.text('Zone Sylhet added'), findsOneWidget);
    expect(server.count('/zones'), 3); // list re-read
    await unmount(tester);
  });

  testWidgets('rename a zone: a taken name shows on the field', (tester) async {
    final world = _World()..answer = _conflict('name', 'Name already used');
    final server = await pump(tester, world, const ZonesScreen());
    await zoneMenu(tester, 'Dhaka', 'Rename');
    expect(find.text('Rename zone'), findsOneWidget);

    // Nothing changed: nothing sent.
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(writes(server), isEmpty);
    expect(find.text('Rename zone'), findsNothing);

    await zoneMenu(tester, 'Dhaka', 'Rename');
    await tester.enterText(input('Name'), 'Chattogram');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(writes(server).single.path, '/zones/z1');
    expect(writes(server).single.data, {'name': 'Chattogram'});
    expect(find.text('Another zone already has this name.'), findsOneWidget);
    expect(find.text('Rename zone'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('add an area to a zone', (tester) async {
    final server = await pump(tester, _World(), const ZonesScreen());
    await zoneMenu(tester, 'Dhaka', 'Add an area');
    expect(find.text('New area in Dhaka'), findsOneWidget);
    await tester.enterText(input('Name'), 'Uttara');
    await tester.tap(find.widgetWithText(FilledButton, 'Add area'));
    await settle(tester);
    expect(writes(server).single.path, '/areas');
    expect(writes(server).single.data, {'zoneId': 'z1', 'name': 'Uttara'});
    expect(find.text('Area Uttara added to Dhaka'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('merge a zone: pick, explain, confirm; a name clash explained', (
    tester,
  ) async {
    final world = _World();
    final server = await pump(tester, world, const ZonesScreen());
    await zoneMenu(tester, 'Dhaka', 'Merge into another zone');
    expect(find.text('Merge Dhaka into'), findsOneWidget);
    await tester.tap(find.text('Chattogram').last);
    await settle(tester);
    expect(find.text('Merge Dhaka into Chattogram?'), findsOneWidget);
    expect(find.textContaining('2 areas and the distributors'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(writes(server), isEmpty);

    world.answer = _conflict('areas', 'Mirpur');
    await zoneMenu(tester, 'Dhaka', 'Merge into another zone');
    await tester.tap(find.text('Chattogram').last);
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Merge'));
    await settle(tester);
    expect(writes(server).single.path, '/zones/z1/merge');
    expect(writes(server).single.data, {'intoZoneId': 'z2'});
    expect(
      find.text(
        'Not merged: both zones have an area with the same name (Mirpur). '
        'Rename one first.',
      ),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('deactivate a zone with distributors: refused, explained', (
    tester,
  ) async {
    final world = _World()..answer = _conflict('isActive', 'Has distributors');
    final server = await pump(tester, world, const ZonesScreen());
    await zoneMenu(tester, 'Dhaka', 'Deactivate');
    await tester.tap(find.widgetWithText(FilledButton, 'Deactivate'));
    await settle(tester);
    expect(writes(server).single.data, {'isActive': false});
    expect(
      find.textContaining('Not deactivated: Dhaka still has active'),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('area: rename and move to another zone', (tester) async {
    final server = await pump(
      tester,
      _World(),
      const AreaDetailScreen(id: 'a2'),
    );
    await tester.tap(find.byTooltip('Change Mohammadpur'));
    await settle(tester);
    await tester.tap(find.text('Rename'));
    await settle(tester);
    await tester.enterText(input('Name'), 'Mohammadpur Belt');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(writes(server).single.path, '/areas/a2');
    expect(writes(server).single.data, {'name': 'Mohammadpur Belt'});
    expect(find.text('Area saved'), findsOneWidget);

    await tester.tap(find.byTooltip('Change Mohammadpur'));
    await settle(tester);
    await tester.tap(find.text('Move to another zone'));
    await settle(tester);
    await tester.tap(find.text('Chattogram'));
    await settle(tester);
    expect(find.text('Move Mohammadpur to Chattogram?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Move'));
    await settle(tester);
    expect(writes(server).last.data, {'zoneId': 'z2'});
    expect(find.text('Mohammadpur moved to Chattogram'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('area: deactivating with SOs posted is refused', (tester) async {
    final world = _World()..answer = _conflict('isActive', 'Has SOs');
    await pump(tester, world, const AreaDetailScreen(id: 'a2'));
    await tester.tap(find.byTooltip('Change Mohammadpur'));
    await settle(tester);
    await tester.tap(find.text('Deactivate'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Deactivate'));
    await settle(tester);
    expect(
      find.textContaining('Not deactivated: Mohammadpur still has'),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('without zones.manage: no Add zone, no menus', (tester) async {
    await pump(tester, _World(), const ZonesScreen(), session: _Viewer.new);
    expect(find.byTooltip('Add zone'), findsNothing);
    expect(find.byTooltip('Change Dhaka'), findsNothing);
    await unmount(tester);
    await pump(
      tester,
      _World(),
      const AreaDetailScreen(id: 'a2'),
      session: _Viewer.new,
    );
    expect(find.byTooltip('Change Mohammadpur'), findsNothing);
    await unmount(tester);
  });

  testWidgets('zone sheet fits at 1.4× on a 360 dp phone', (tester) async {
    await pump(tester, _World(), const ZonesScreen(), textScale: 1.4);
    await zoneMenu(tester, 'Dhaka', 'Rename');
    expect(input('Code'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });
}
