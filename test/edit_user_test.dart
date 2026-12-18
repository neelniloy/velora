import 'dart:convert';
import 'dart:io';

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
import 'package:velora/core/widgets/app_text_field.dart';
import 'package:velora/features/account/ui/profile_screen.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/users/data/edit_user.dart';
import 'package:velora/features/users/data/user_detail.dart';
import 'package:velora/features/users/ui/edit_user_screen.dart';
import 'package:velora/features/users/ui/user_detail_screen.dart';
import 'package:velora/features/users/ui/user_photo.dart';

import 'support/fake_server.dart';

Map<String, Object?> _meJson(String role, int level, List<String> perms) => {
  'id': 'me',
  'name': 'Farhana Rahman',
  'phone': '01712458903',
  'email': null,
  'employeeCode': null,
  'avatarUrl': null,
  'role': {'id': 'r$level', 'name': role, 'level': level},
  'permissions': perms,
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
};

const _admin = [
  'users.view',
  'users.update',
  'users.deactivate',
  'tracking.settings',
];
const _superAdmin = [..._admin, 'security.manage'];

class _Signed extends SessionController {
  _Signed(this.json);
  final Map<String, Object?> json;
  int reloads = 0;
  @override
  SessionState build() => SignedIn(Me.fromJson(json));
  @override
  Future<void> reloadMe() async => reloads++;
}

Map<String, Object?> _role(String id, String name, int level) => {
  'id': id,
  'name': name,
  'level': level,
  'isSystem': true,
  'description': null,
  'userCount': 1,
};

Map<String, Object?> _user({
  String id = 'u1',
  String name = 'Shakil Ahmed',
  String phone = '01923768540',
  String status = 'active',
  int level = 10,
  String? avatarUrl,
}) => {
  'id': id,
  'name': name,
  'phone': phone,
  'email': null,
  'employeeCode': 'SO-0042',
  'avatarUrl': avatarUrl,
  'role': {'id': 'r$level', 'name': level == 10 ? 'SO' : 'ASM', 'level': level},
  'tracked': level == 10,
  'twoFactorEnabled': false,
  'reportsTo': {'id': 'm1', 'name': 'Rakibul Islam'},
  'status': status,
  'createdAt': '2026-11-01T04:00:00.000Z',
};

/// The screen under test opened over another one, as in the app, so it
/// can close itself and its snack bars still show.
class _Launcher extends StatefulWidget {
  const _Launcher(this.child);
  final Widget child;
  @override
  State<_Launcher> createState() => _LauncherState();
}

class _LauncherState extends State<_Launcher> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => widget.child)),
    );
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('Launcher')));
}

Map<String, dynamic> _json(RequestOptions o) => o.data is String
    ? jsonDecode(o.data as String) as Map<String, dynamic>
    : (o.data as Map).cast();

class _World {
  (int, Object?)? patch;
  (int, Object?)? photo;

  (int, Object?) handle(RequestOptions o) {
    final m = o.method, p = o.path;
    if (m == 'PATCH') {
      return patch ??
          (
            200,
            {
              'data': {..._user(), ..._json(o)},
            },
          );
    }
    if (m == 'PUT' && p.endsWith('/avatar')) {
      return photo ?? (200, {'data': _user(avatarUrl: '/avatars/new.webp')});
    }
    if (m == 'DELETE' && p.endsWith('/avatar')) return (204, null);
    if (m == 'POST' && p.endsWith('/reset-password')) return (204, null);
    if (m == 'POST' && p.endsWith('/deactivate')) {
      return (200, {'data': _user(status: 'inactive')});
    }
    return switch (p) {
      '/users/u1' => (200, {'data': _user()}),
      '/users/a1' => (200, {'data': _user(id: 'a1', level: 90)}),
      '/roles' => (
        200,
        {
          'data': [
            _role('r100', 'Super Admin', 100),
            _role('r90', 'Admin', 90),
            _role('r50', 'ASM', 50),
            _role('r10', 'SO', 10),
          ],
        },
      ),
      '/users' => (
        200,
        {
          'data': [
            {..._user(id: 'm1', name: 'Rakibul Islam', level: 50)},
            {..._user(id: 'm2', name: 'Nusrat Jahan', level: 50)},
          ],
          'meta': {'total': 2},
        },
      ),
      _ => (404, null),
    };
  }
}

void main() {
  setUpAll(() {
    fmt.initFormats();
    // A 1×1 PNG in place of the network photo.
    UserAvatar.imageFor = (_) => MemoryImage(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
      ),
    );
  });

  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<(FakeServer, _Signed)> pump(
    WidgetTester tester,
    Widget home,
    _World world, {
    List<String> perms = _admin,
    int level = 90,
    String? photoPath,
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final server = FakeServer(world.handle);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    final session = _Signed(
      _meJson(level == 100 ? 'Super Admin' : 'Admin', level, perms),
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sessionProvider.overrideWith(() => session),
          databaseProvider.overrideWithValue(db),
          photoPickerProvider.overrideWithValue((_) async => photoPath),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: MaterialApp(
          home: _Launcher(home),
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
    return (server, session);
  }

  Finder field(String label) => find.descendant(
    of: find
        .ancestor(of: find.text(label), matching: find.byType(AppTextField))
        .first,
    matching: find.byType(TextField),
  );

  /// Scrolls the screen's list (not a text field's) until [f] is built.
  Future<void> reveal(WidgetTester tester, Finder f) async {
    if (f.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        f,
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await tester.ensureVisible(f.last);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await reveal(tester, find.text(text));
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  test('who may edit whom', () {
    UserDetail u(int level) =>
        UserDetail.fromJson(_user(id: 'x', level: level));
    Me me(List<String> p, int level) => Me.fromJson(_meJson('R', level, p));
    expect(canEditUser(me(_admin, 90), u(10)), isTrue);
    expect(canEditUser(me(_admin, 90), u(90)), isFalse);
    expect(canEditUser(me(['users.view'], 90), u(10)), isFalse);
    expect(
      avatarAddress('/avatars/a.webp'),
      endsWith('/api/v1/avatars/a.webp'),
    );
    expect(avatarAddress(null), isNull);
    expect(initialsOf('Shakil Ahmed'), 'SA');
  });

  testWidgets('user detail: Edit only on a lower role', (tester) async {
    await pump(tester, const UserDetailScreen(id: 'u1'), _World());
    expect(find.byTooltip('Edit'), findsOneWidget);
    expect(find.text('SA'), findsOneWidget); // initials, no photo
    await tester.scrollUntilVisible(find.text('Tracking settings'), 200);
    expect(find.text('Tracking settings'), findsOneWidget);
  });

  testWidgets('user detail: no Edit on an equal role', (tester) async {
    await pump(tester, const UserDetailScreen(id: 'a1'), _World());
    expect(find.byTooltip('Edit'), findsNothing);
    expect(find.text('Tracking settings'), findsNothing); // not tracked
  });

  for (final scale in [1.0, 1.4]) {
    testWidgets('Admin: phone read-only; only changes sent at $scale×', (
      tester,
    ) async {
      final (s, _) = await pump(
        tester,
        const EditUserScreen(id: 'u1'),
        _World(),
        scale: scale,
      );
      expect(
        find.text('Only a Super Admin can change the phone number.'),
        findsOneWidget,
      );
      final phone = tester.widget<TextField>(field('Mobile number'));
      expect(phone.readOnly, isTrue);
      await reveal(tester, find.text('Rakibul Islam (ASM)'));
      expect(find.text('Rakibul Islam (ASM)'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.enterText(field('Full name'), 'Shakil Ahmed Khan');
      await tester.enterText(field('Employee code (optional)'), '');
      await tester.pump();
      await tapText(tester, 'Save');
      final patch = s.calls.singleWhere((c) => c.method == 'PATCH');
      expect(patch.path, '/users/u1');
      expect(_json(patch), {'name': 'Shakil Ahmed Khan', 'employeeCode': null});
      expect(find.byType(EditUserScreen), findsNothing);
    });
  }

  testWidgets('a role at or above the manager clears the manager', (
    tester,
  ) async {
    final (s, _) = await pump(tester, const EditUserScreen(id: 'u1'), _World());
    await tapText(tester, 'ASM');
    expect(find.text('Pick someone'), findsOneWidget);
    await tapText(tester, 'Save');
    expect(find.text('Pick who they report to.'), findsOneWidget);
    expect(s.calls.where((c) => c.method == 'PATCH'), isEmpty);
  });

  testWidgets('Super Admin: new phone confirmed, taken shown on the field', (
    tester,
  ) async {
    final world = _World()
      ..patch = (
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
      );
    final (s, _) = await pump(
      tester,
      const EditUserScreen(id: 'u1'),
      world,
      perms: _superAdmin,
      level: 100,
    );
    expect(tester.widget<TextField>(field('Mobile number')).readOnly, isFalse);
    await tester.enterText(field('Mobile number'), '0192376854');
    await tester.pump();
    await tapText(tester, 'Save');
    // Not a full number: stopped on the phone.
    expect(s.calls.where((c) => c.method == 'PATCH'), isEmpty);

    await tester.enterText(field('Mobile number'), '01923768541');
    await tester.pump();
    await tapText(tester, 'Save');
    expect(find.text('Change their sign-in number?'), findsOneWidget);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    final patch = s.calls.singleWhere((c) => c.method == 'PATCH');
    expect(_json(patch), {'phone': '01923768541'});
    expect(
      find.text('Someone already signs in with this number.'),
      findsOneWidget,
    );
  });

  testWidgets('temporary password: sent, then shown to pass on', (
    tester,
  ) async {
    final (s, _) = await pump(tester, const EditUserScreen(id: 'u1'), _World());
    await tapText(tester, 'Set a temporary password');
    await tester.tap(find.text('Set password'));
    await tester.pumpAndSettle();
    final post = s.calls.singleWhere((c) => c.path.endsWith('/reset-password'));
    final password = _json(post)['password'] as String;
    expect(password, matches(RegExp(r'^\w{4}-\w{4}$')));
    expect(find.text(password), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  });

  testWidgets('deactivate after asking', (tester) async {
    final (s, _) = await pump(tester, const EditUserScreen(id: 'u1'), _World());
    await tapText(tester, 'Deactivate');
    expect(find.text('Deactivate Shakil Ahmed?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Deactivate'));
    await tester.pumpAndSettle();
    expect(
      s.calls.where((c) => c.path == '/users/u1/deactivate'),
      hasLength(1),
    );
    expect(find.text('Shakil Ahmed is inactive.'), findsOneWidget);
  });

  group('photos', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('velora_photo');
      path = '${dir.path}/pick.jpg';
      File(path).writeAsBytesSync(List.filled(64, 1));
    });
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    /// The upload reads a real file (real time) and the fake server
    /// waits on the test clock: step both until it's done.
    Future<void> settleUpload(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
    }

    testWidgets("someone else's photo: uploaded as photo, at once", (
      tester,
    ) async {
      final (s, _) = await pump(
        tester,
        const EditUserScreen(id: 'u1'),
        _World(),
        photoPath: path,
      );
      await tester.tap(find.text('Add photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose from gallery'));
      await settleUpload(tester);
      final put = s.calls.singleWhere((c) => c.method == 'PUT');
      expect(put.path, '/users/u1/avatar');
      final form = put.data as FormData;
      expect(form.files.single.key, 'photo');
      expect(form.files.single.value.contentType.toString(), 'image/jpeg');
      expect(find.text('Photo saved.'), findsOneWidget);
      expect(find.text('Change photo'), findsOneWidget);
    });

    testWidgets('too big: "Choose a smaller photo"', (tester) async {
      final world = _World()
        ..photo = (
          413,
          {
            'error': {'code': 'PAYLOAD_TOO_LARGE', 'message': 'Too large'},
          },
        );
      await pump(
        tester,
        const EditUserScreen(id: 'u1'),
        world,
        photoPath: path,
      );
      await tester.tap(find.text('Add photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take a photo'));
      await settleUpload(tester);
      expect(find.text('Choose a smaller photo.'), findsOneWidget);
      expect(find.text('Add photo'), findsOneWidget);
    });

    testWidgets('my own photo: /users/me/avatar, then the profile reloads', (
      tester,
    ) async {
      final (s, session) = await pump(
        tester,
        const ProfileScreen(),
        _World(),
        perms: const ['users.view'],
        photoPath: path,
      );
      await tester.tap(find.text('Add photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose from gallery'));
      await settleUpload(tester);
      expect(
        s.calls.where((c) => c.method == 'PUT' && c.path == '/users/me/avatar'),
        hasLength(1),
      );
      expect(session.reloads, 1);
    });
  });

  testWidgets('Super Admin edits own details; new phone asks the password', (
    tester,
  ) async {
    final (s, session) = await pump(
      tester,
      const ProfileScreen(),
      _World(),
      perms: _superAdmin,
      level: 100,
    );
    expect(find.text('My details'), findsOneWidget);
    await tester.enterText(field('Mobile number'), '01712458904');
    await tester.pump();
    await tapText(tester, 'Save my details');
    expect(find.text('Change your sign-in number?'), findsOneWidget);
    await tester.enterText(field('Your password'), 'secret-pass');
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    final patch = s.calls.singleWhere((c) => c.method == 'PATCH');
    expect(patch.path, '/users/me');
    expect(_json(patch), {
      'phone': '01712458904',
      'currentPassword': 'secret-pass',
    });
    expect(
      find.text('Saved. Your other devices are signed out.'),
      findsOneWidget,
    );
    expect(session.reloads, 1);
  });

  testWidgets('not a Super Admin: own details read-only', (tester) async {
    await pump(tester, const ProfileScreen(), _World(), perms: _admin);
    expect(find.text('My details'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('To change your details, ask your manager.'),
      200,
    );
    expect(
      find.text('To change your details, ask your manager.'),
      findsOneWidget,
    );
  });
}
