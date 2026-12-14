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
import 'package:velora/features/roles/ui/edit_permissions_screen.dart';
import 'package:velora/features/roles/ui/roles_screen.dart';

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
  SessionState build() => SignedIn(
    _me(['roles.manage', 'users.view', 'invoices.view', 'invoices.cancel']),
  );
}

class _Viewer extends SessionController {
  @override
  SessionState build() => SignedIn(_me(['users.view']));
}

Map<String, Object?> _role(String id, String name, int level, List<String> p) =>
    {
      'id': id,
      'name': name,
      'level': level,
      'isSystem': id != 'r30',
      'description': null,
      'userCount': 2,
      'permissions': p,
    };

/// Supervisor (30) holds invoices.view and targets.manage; I (Admin) hold
/// invoices.* and users.view but not targets.manage.
class _World {
  (int, Object?)? answer;
  final puts = <Object?>[];

  (int, Object?) handle(RequestOptions o) {
    if (o.method == 'PUT') {
      puts.add(o.data);
      if (answer != null) return answer!;
      return (
        200,
        {
          'data': _role('r30', 'Supervisor', 30, [
            ...((o.data as Map)['permissions'] as List).cast<String>(),
          ]),
        },
      );
    }
    return switch (o.path) {
      '/roles/r30' => (
        200,
        {
          'data': _role('r30', 'Supervisor', 30, [
            'invoices.view',
            'targets.manage',
          ]),
        },
      ),
      '/roles/r90' => (
        200,
        {
          'data': _role('r90', 'Admin', 90, ['invoices.view']),
        },
      ),
      '/permissions' => (
        200,
        {
          'data': [
            {
              'code': 'invoices.cancel',
              'group': 'invoices',
              'description': 'Cancel invoices',
            },
            {
              'code': 'invoices.view',
              'group': 'invoices',
              'description': 'See invoices',
            },
            {
              'code': 'targets.manage',
              'group': 'targets',
              'description': 'Set targets',
            },
            {
              'code': 'users.view',
              'group': 'users',
              'description': 'See people',
            },
          ],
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

  Future<void> pump(
    WidgetTester tester,
    _World world,
    String roleId, {
    SessionController Function() session = _Admin.new,
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = FakeServer(world.handle);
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
          home: RoleDetailScreen(id: roleId),
        ),
      ),
    );
    await settle(tester);
  }

  Finder box(String description) => find.ancestor(
    of: find.text(description),
    matching: find.byType(CheckboxListTile),
  );

  bool ticked(WidgetTester tester, String d) =>
      tester.widget<CheckboxListTile>(box(d)).value!;
  bool enabled(WidgetTester tester, String d) =>
      tester.widget<CheckboxListTile>(box(d)).onChanged != null;

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('Edit permissions'));
    await settle(tester);
    expect(find.byType(EditPermissionsScreen), findsOneWidget);
  }

  testWidgets('only roles below mine can be edited', (tester) async {
    await pump(tester, _World(), 'r90');
    expect(find.text('Edit permissions'), findsNothing);
    await unmount(tester);
    await pump(tester, _World(), 'r30', session: _Viewer.new);
    expect(find.text('Edit permissions'), findsNothing);
    await unmount(tester);
  });

  testWidgets('add mine, remove any; confirm lists the change; saved', (
    tester,
  ) async {
    final world = _World();
    await pump(tester, world, 'r30');
    await open(tester);

    expect(ticked(tester, 'See invoices'), isTrue);
    expect(ticked(tester, 'Set targets'), isTrue);
    // Not mine: can't be added, but a held one can be removed.
    expect(enabled(tester, 'Set targets'), isTrue);
    expect(find.textContaining('Not yours to give back'), findsOneWidget);
    expect(find.text('No changes'), findsOneWidget);

    await tester.tap(box('Cancel invoices'));
    await tester.tap(box('Set targets'));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'Set targets'), isFalse);
    expect(find.text('Save · +1 −1'), findsOneWidget);
    expect(find.text('INVOICES · 2 OF 2'), findsOneWidget);

    await tester.tap(find.text('Save · +1 −1'));
    await settle(tester);
    expect(find.text('Save Supervisor’s permissions?'), findsOneWidget);
    expect(find.textContaining('Adds:\n• Cancel invoices'), findsOneWidget);
    expect(find.textContaining('Removes:\n• Set targets'), findsOneWidget);
    expect(find.textContaining('The 2 people with this role'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);

    expect(world.puts.single, {
      'permissions': ['invoices.cancel', 'invoices.view'],
    });
    expect(find.byType(EditPermissionsScreen), findsNothing);
    expect(find.text('Supervisor permissions saved'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Back with changes asks before discarding', (tester) async {
    final world = _World();
    await pump(tester, world, 'r30');
    await open(tester);
    await tester.tap(box('Cancel invoices'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.text('Discard these changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await settle(tester);
    expect(find.byType(EditPermissionsScreen), findsNothing);
    expect(world.puts, isEmpty);
    await unmount(tester);
  });

  testWidgets('a permission the server won\'t grant is marked', (tester) async {
    final world = _World()
      ..answer = (
        403,
        {
          'error': {
            'code': 'PERMISSION_NOT_GRANTABLE',
            'message': 'Cannot grant',
            'details': [
              {'field': 'permissions', 'message': 'invoices.cancel'},
            ],
          },
        },
      );
    await pump(tester, world, 'r30');
    await open(tester);
    await tester.tap(box('Cancel invoices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save · +1'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(
      find.text(
        'Not saved. You can only add permissions you have yourself: untick '
        'those marked in red.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('You can’t give this one'), findsOneWidget);
    expect(find.byType(EditPermissionsScreen), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('checklist fits at 1.4× on a 360 dp phone', (tester) async {
    await pump(tester, _World(), 'r30', textScale: 1.4);
    await open(tester);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });
}
