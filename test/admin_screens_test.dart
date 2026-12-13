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
import 'package:velora/core/widgets/place_map.dart' show googleMapsProvider;
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/roles/data/roles.dart';
import 'package:velora/features/roles/ui/roles_screen.dart';
import 'package:velora/features/settings/data/settings.dart';
import 'package:velora/features/settings/ui/settings_screen.dart';
import 'package:velora/features/zones/data/zones.dart';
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

const _adminPermissions = [
  'users.view',
  'roles.manage',
  'zones.manage',
  'assignments.manage',
  'tracking.settings',
  'products.view',
  'pricing.manage',
  'attendance.self',
  'attendance.view',
  'settings.manage',
  'payroll.view',
];

class _Signed extends SessionController {
  _Signed(this.permissions);
  final List<String> permissions;
  @override
  SessionState build() => SignedIn(_me(permissions));
}

const _roles = [
  {
    'id': 'r10',
    'name': 'Sales Officer',
    'level': 10,
    'isSystem': true,
    'description': null,
    'userCount': 1,
  },
  {
    'id': 'r90',
    'name': 'Admin',
    'level': 90,
    'isSystem': true,
    'description': 'Runs the business',
    'userCount': 2,
  },
  {
    'id': 'r30',
    'name': 'Supervisor',
    'level': 30,
    'isSystem': false,
    'description': 'Team lead',
    'userCount': 0,
  },
];

const _catalog = [
  {'code': 'invoices.cancel', 'group': 'invoices', 'description': 'Cancel'},
  {'code': 'invoices.view', 'group': 'invoices', 'description': 'See invoices'},
  {'code': 'users.view', 'group': 'users', 'description': 'See users'},
];

Map<String, Object?> _area(
  String id,
  String zone,
  String name, {
  bool active = true,
  bool boundary = false,
  int sos = 0,
}) => {
  'id': id,
  'zoneId': zone,
  'name': name,
  'isActive': active,
  'boundary': boundary
      ? {
          'type': 'Polygon',
          'coordinates': [
            [
              [90.35, 23.75],
              [90.37, 23.75],
              [90.37, 23.77],
              [90.35, 23.75],
            ],
          ],
        }
      : null,
  'salesOfficerCount': sos,
};

final _zones = [
  {
    'id': 'z1',
    'name': 'Dhaka',
    'code': 'Z-01',
    'isActive': true,
    'distributorCount': 3,
    'areas': [
      _area('a2', 'z1', 'Mohammadpur', boundary: true, sos: 2),
      _area('a1', 'z1', 'Mirpur', sos: 1),
    ],
  },
  {
    'id': 'z2',
    'name': 'Chattogram',
    'code': 'Z-02',
    'isActive': true,
    'distributorCount': 1,
    'areas': [_area('a3', 'z2', 'Agrabad')],
  },
  {
    'id': 'z3',
    'name': 'Old Belt',
    'code': null,
    'isActive': false,
    'distributorCount': 0,
    'areas': <Object>[],
  },
];

(int, Object?) _server(RequestOptions o) => switch (o.path) {
  '/roles' => (200, {'data': _roles}),
  '/roles/r30' => (
    200,
    {
      'data': {
        ..._roles[2],
        'permissions': ['invoices.view', 'legacy.thing'],
      },
    },
  ),
  '/permissions' => (200, {'data': _catalog}),
  '/zones' => (200, {'data': _zones}),
  '/areas/a2/sales-officers' => (
    200,
    {
      'data': [
        {
          'id': 'so1',
          'name': 'Shakil Ahmed',
          'phone': '01923768540',
          'startsOn': '2026-12-05',
        },
      ],
    },
  ),
  '/settings/tracking' => (
    200,
    {
      'data': {
        'workDays': [6, 7, 1, 2, 3, 4],
        'workStart': '09:00',
        'workEnd': '18:00',
        'inactivityMinutes': 20,
        'radiusM': 50,
        'pingIntervalS': 60,
        'signalLostMinutes': 15,
        'escalationTimeoutMinutes': 5,
      },
    },
  ),
  '/settings/pricing' => (
    200,
    {
      'data': {'tpPct': '10.00', 'dpPct': '15.50', 'invoicePriceType': 'TP'},
    },
  ),
  '/settings/attendance' => (
    200,
    {
      'data': {
        'officeStart': '10:00',
        'lateThreshold': '10:20',
        'earlyCheckOutThreshold': '18:00',
        'officeClose': '18:00',
        'lateRuleDays': 3,
        'timeZone': 'Asia/Dhaka',
      },
    },
  ),
  '/settings/calendar' => (
    200,
    {
      'data': {
        'weeklyOffDays': [5],
        'holidays': [
          {'id': 'h1', 'date': '2026-12-16', 'name': 'Victory Day'},
        ],
      },
    },
  ),
  '/settings/payroll' => (
    200,
    {
      'data': {
        'dayRateBasis': 'calendar_30',
        'dayRateBase': 'gross',
        'basicPercent': 60,
        'allowanceSplit': [
          {'name': 'House rent', 'percent': 30},
          {'name': 'Medical', 'percent': 10},
        ],
      },
    },
  ),
  _ => (
    404,
    {
      'error': {'code': 'NOT_FOUND', 'message': 'Not found'},
    },
  ),
};

void main() {
  setUpAll(fmt.initFormats);

  group('formats', () {
    test('clock: 12-hour from HH:mm', () {
      expect(fmt.clock('09:00'), '9:00 am');
      expect(fmt.clock('00:05'), '12:05 am');
      expect(fmt.clock('12:30'), '12:30 pm');
      expect(fmt.clock('18:00'), '6:00 pm');
      expect(fmt.clock(null), fmt.dash);
      expect(fmt.clock('soon'), 'soon');
    });

    test('weekdays: short names in the given order', () {
      expect(fmt.weekdays([6, 7, 1]), 'Sat, Sun, Mon');
      expect(fmt.weekdays([9]), fmt.dash);
    });
  });

  group('data', () {
    test('permissions grouped in catalog order; unknown codes kept', () {
      final groups = groupPermissions(
        ['users.view', 'invoices.view', 'legacy.thing'],
        [for (final p in _catalog) Permission.fromJson(p)],
      );
      expect(groups.map((g) => g.name), ['invoices', 'users', 'Other']);
      expect(groups[0].all.length, 2);
      expect(groups[0].held.map((p) => p.code), ['invoices.view']);
      expect(groups[2].held.single.code, 'legacy.thing');
    });

    test('boundary: [lng, lat] ring to points, closing point dropped', () {
      final pts = parseBoundary(
        _area('a', 'z', 'A', boundary: true)['boundary'],
      );
      expect(pts.length, 3);
      expect(pts.first, (lat: 23.75, lng: 90.35));
      expect(parseBoundary(null), isEmpty);
      expect(
        parseBoundary({
          'type': 'Point',
          'coordinates': [1, 2],
        }),
        isEmpty,
      );
    });

    test('settings rows read the way people talk', () {
      final t = trackingRows({
        'workDays': [6, 7],
        'workStart': '09:00',
        'workEnd': '18:00',
        'inactivityMinutes': 20,
        'radiusM': 50,
        'pingIntervalS': 45,
        'signalLostMinutes': 15,
        'escalationTimeoutMinutes': 5,
      });
      expect(t, contains(('Work hours', '9:00 am – 6:00 pm')));
      expect(t, contains(('Location every', '45 seconds')));
      expect(t, contains(('Escalation wait', '5 min per level')));
      expect(
        pricingRows({'tpPct': '10.00', 'dpPct': '15.50'}),
        contains(('DP', '15.5% below MRP')),
      );
      expect(calendarRows({'weeklyOffDays': [], 'holidays': []}), [
        ('Weekly off days', 'None'),
        ('Holidays', 'None this year'),
      ]);
      expect(
        payrollRows({'dayRateBasis': 'working_days', 'basicPercent': 100}),
        contains(('Day rate', 'Monthly pay ÷ working days')),
      );
    });

    test('only the groups the user may read', () {
      expect(visibleGroups(_me(['tracking.settings'])).map((g) => g.key), [
        'tracking',
      ]);
      expect(visibleGroups(_me(_adminPermissions)).map((g) => g.key), [
        'tracking',
        'pricing',
        'attendance',
        'calendar',
        'payroll',
      ]);
    });
  });

  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<FakeServer> pump(
    WidgetTester tester,
    Widget home, {
    (int, Object?) Function(RequestOptions) handler = _server,
    List<String> permissions = _adminPermissions,
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final server = FakeServer(handler);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sessionProvider.overrideWith(() => _Signed(permissions)),
          databaseProvider.overrideWithValue(db),
          // No real map in tests: the placeholder stays.
          googleMapsProvider.overrideWith((ref) => Future.any<bool>([])),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: MaterialApp(
          home: home,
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
    testWidgets('roles: highest level first, system tag at $scale×', (
      tester,
    ) async {
      await pump(tester, const RolesScreen(), scale: scale);
      final names = ['Admin', 'Supervisor', 'Sales Officer'];
      final ys = [for (final n in names) tester.getTopLeft(find.text(n)).dy];
      expect(ys, orderedEquals([...ys]..sort()));
      expect(find.text('System'), findsNWidgets(2));
      expect(find.text('Level 90 · 2 users'), findsOneWidget);
      expect(find.text('Level 30 · 0 users'), findsOneWidget);
      expect(find.text('Team lead'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('role detail: permissions by group, held marked at $scale×', (
      tester,
    ) async {
      await pump(tester, const RoleDetailScreen(id: 'r30'), scale: scale);
      expect(find.text('Supervisor'), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);
      expect(find.text('Level 30 · 0 users · 2 permissions'), findsOneWidget);
      expect(find.text('INVOICES · 1 OF 2'), findsOneWidget);
      expect(find.text('USERS · 0 OF 1'), findsOneWidget);
      expect(find.text('OTHER · 1 OF 1'), findsOneWidget);
      expect(find.bySemanticsLabel('See invoices, allowed'), findsOneWidget);
      expect(find.bySemanticsLabel('Cancel, not allowed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('zones: active first, open a zone, search finds areas at '
        '$scale×', (tester) async {
      await pump(tester, const ZonesScreen(), scale: scale);
      expect(find.bySemanticsLabel('Active, 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Inactive, 1'), findsOneWidget);
      expect(find.text('Old Belt'), findsNothing);
      expect(find.text('Z-01 · 2 areas · 3 distributors'), findsOneWidget);
      expect(find.text('Mirpur'), findsNothing);

      await tester.tap(find.text('Dhaka'));
      await tester.pumpAndSettle();
      // Areas by name; boundary and SO counts.
      expect(
        tester.getTopLeft(find.text('Mirpur')).dy,
        lessThan(tester.getTopLeft(find.text('Mohammadpur')).dy),
      );
      expect(find.text('2 SOs · Boundary drawn'), findsOneWidget);
      expect(find.text('1 SO · No boundary'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'agra');
      await tester.pumpAndSettle();
      expect(find.text('Agrabad'), findsOneWidget);
      expect(find.text('Dhaka'), findsNothing);

      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.bySemanticsLabel('Inactive, 1'));
      await tester.pumpAndSettle();
      expect(find.text('Old Belt'), findsOneWidget);
      expect(find.text('Dhaka'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('area: zone, boundary map and posted SOs at $scale×', (
      tester,
    ) async {
      final server = await pump(
        tester,
        const AreaDetailScreen(id: 'a2'),
        scale: scale,
      );
      expect(find.text('Mohammadpur'), findsOneWidget);
      expect(find.text('Zone Dhaka'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Map of the Mohammadpur boundary'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('Shakil Ahmed'), 100);
      expect(find.text('01923768540 · since 05/12/2026'), findsOneWidget);
      expect(server.count('/areas/a2/sales-officers'), 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings: every readable group at $scale×', (tester) async {
      final server = await pump(tester, const SettingsScreen(), scale: scale);
      expect(find.text('Field tracking'), findsOneWidget);
      expect(find.text('9:00 am – 6:00 pm'), findsOneWidget);
      expect(find.text('Sat, Sun, Mon, Tue, Wed, Thu'), findsOneWidget);
      expect(find.text('1 min'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('15.5% below MRP'), 200);
      await tester.scrollUntilVisible(find.text('3 late days'), 200);
      await tester.scrollUntilVisible(find.text('Victory Day'), 200);
      expect(find.text('16/12/2026'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('House rent'), 200);
      expect(find.text('60%'), findsOneWidget);
      // Security is Super Admin only: not asked for.
      expect(server.count('/settings/security'), 0);
      expect(
        server.calls
            .firstWhere((c) => c.path == '/settings/calendar')
            .queryParameters['year'],
        fmt.toDhaka(DateTime.now()).year,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('area without assignments.manage: no SO list asked for', (
    tester,
  ) async {
    final server = await pump(
      tester,
      const AreaDetailScreen(id: 'a1'),
      permissions: ['zones.manage'],
    );
    expect(find.text('No boundary drawn for this area.'), findsOneWidget);
    expect(find.text('Sales officers posted here'), findsNothing);
    expect(server.count('/areas/a1/sales-officers'), 0);
  });

  testWidgets('offline: the saved roles, marked as saved', (tester) async {
    await pump(tester, const RolesScreen());
    await tester.pumpWidget(const SizedBox());
    await pump(
      tester,
      const RolesScreen(),
      handler: (o) => throw DioException.connectionError(
        requestOptions: o,
        reason: 'offline',
      ),
    );
    expect(find.text('Supervisor'), findsOneWidget);
    expect(find.textContaining('Offline · saved'), findsOneWidget);
  });

  testWidgets('a group that fails shows Try again; the others still show', (
    tester,
  ) async {
    await pump(
      tester,
      const SettingsScreen(),
      handler: (o) => o.path == '/settings/tracking'
          ? (
              403,
              {
                'error': {'code': 'FORBIDDEN', 'message': 'no'},
              },
            )
          : _server(o),
    );
    expect(find.text('Try again'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('15.5% below MRP'), 200);
  });
}
