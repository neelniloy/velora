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
import 'package:velora/features/announcements/data/announcements.dart';
import 'package:velora/features/announcements/ui/announcements_screen.dart';
import 'package:velora/features/announcements/ui/new_announcement_screen.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';

import 'support/fake_server.dart';

Map<String, Object?> _a(
  String id,
  String title, {
  String senderId = 'admin',
  Map<String, Object?> audience = const {'all': true},
}) => {
  'id': id,
  'title': title,
  'body': 'Line one\nLine two',
  'audience': {'roleIds': <String>[], 'zoneIds': <String>[], ...audience},
  'sentBy': {'id': senderId, 'name': 'Farhana Admin'},
  'createdAt': '2026-12-09T04:00:00.000Z',
};

Me _me(List<String> permissions) => Me.fromJson({
  'id': 'me',
  'name': 'Mahmudul Hasan',
  'phone': '01711000009',
  'email': null,
  'role': {'id': 'r70', 'name': 'RMM', 'level': 70},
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

class _Sender extends SessionController {
  @override
  SessionState build() => SignedIn(_me(['announcements.send', 'users.view']));
}

class _Reader extends SessionController {
  @override
  SessionState build() => SignedIn(_me([]));
}

void main() {
  setUpAll(fmt.initFormats);

  test('audience: json and label', () {
    const all = Audience(all: true, roleIds: ['r1']);
    expect(all.toJson(), {'all': true, 'roleIds': [], 'zoneIds': []});
    expect(const Audience().valid, isFalse);

    final names = {
      'roleNames': {'r1': 'Sales Officer', 'r2': 'ASM'},
      'zoneNames': {'z1': 'Dhaka'},
    };
    String label(Audience a) => audienceLabel(
      a,
      roleNames: names['roleNames']!,
      zoneNames: names['zoneNames']!,
    );
    expect(label(all), 'Everyone');
    expect(label(const Audience(roleIds: ['r1', 'r2'])), 'Sales Officer, ASM');
    expect(label(const Audience(zoneIds: ['z1'])), 'Everyone in Dhaka');
    expect(
      label(const Audience(roleIds: ['r1'], zoneIds: ['z1', 'z9'])),
      'Sales Officer · Dhaka +1',
    );
    expect(label(const Audience(roleIds: ['x', 'y'])), '2 roles');
  });

  Future<FakeServer> pump(
    WidgetTester tester,
    Widget home,
    SessionController Function() session,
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
        retry: (_, _) => null, // as in main.dart
        overrides: [
          sessionProvider.overrideWith(session),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await tester.pumpAndSettle();
    return server;
  }

  (int, Object?) list(List<Map<String, Object?>> rows) => (
    200,
    {
      'data': rows,
      'meta': {'total': rows.length},
    },
  );

  testWidgets('list: received and sent; New only for senders', (tester) async {
    await pump(
      tester,
      const AnnouncementsScreen(),
      _Sender.new,
      (o) => list([
        _a('a1', 'Eid stock update'),
        _a('a2', 'Collection drive', senderId: 'me'),
      ]),
    );
    expect(find.text('Eid stock update'), findsOneWidget);
    expect(find.textContaining('Farhana Admin'), findsOneWidget);
    expect(find.text('Sent'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
  });

  testWidgets('list: no New without announcements.send', (tester) async {
    await pump(
      tester,
      const AnnouncementsScreen(),
      _Reader.new,
      (o) => list([_a('a1', 'Eid stock update')]),
    );
    expect(find.text('New'), findsNothing);
  });

  testWidgets('detail keeps line breaks; sender sees the audience', (
    tester,
  ) async {
    await pump(
      tester,
      const AnnouncementDetailScreen(id: 'a2'),
      _Sender.new,
      (o) => switch (o.path) {
        '/announcements/a2' => (
          200,
          {
            'data': _a(
              'a2',
              'Collection drive',
              senderId: 'me',
              audience: {
                'all': false,
                'roleIds': ['r1'],
                'zoneIds': ['z1'],
              },
            ),
          },
        ),
        '/roles' => (
          200,
          {
            'data': [
              {'id': 'r1', 'name': 'Sales Officer'},
            ],
          },
        ),
        _ => (
          200,
          {
            'data': [
              {'id': 'z1', 'name': 'Dhaka'},
            ],
          },
        ),
      },
    );
    expect(find.text('Line one\nLine two'), findsOneWidget);
    expect(find.text('To: Sales Officer · Dhaka'), findsOneWidget);
    expect(find.textContaining('Sent by you'), findsOneWidget);
  });

  testWidgets('a removed announcement says so, without Try again', (
    tester,
  ) async {
    await pump(
      tester,
      const AnnouncementDetailScreen(id: 'gone'),
      _Reader.new,
      (o) => (
        404,
        {
          'error': {'code': 'NOT_FOUND', 'message': 'x'},
        },
      ),
    );
    expect(find.text("This announcement isn't available"), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  (int, Object?) composeServer(RequestOptions o, {bool nobody = false}) {
    if (o.path == '/roles') {
      return (
        200,
        {
          'data': [
            {'id': 'r1', 'name': 'Sales Officer'},
            {'id': 'r2', 'name': 'ASM'},
          ],
        },
      );
    }
    if (o.path == '/zones') {
      return (
        200,
        {
          'data': [
            {'id': 'z1', 'name': 'Dhaka'},
          ],
        },
      );
    }
    if (nobody) {
      return (
        422,
        {
          'error': {'code': 'NO_RECIPIENTS', 'message': 'x'},
        },
      );
    }
    return (
      201,
      {
        'data': {..._a('a9', 'Eid'), 'recipientCount': 12},
      },
    );
  }

  Future<void> fill(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).at(0), '  Eid stock  ');
    await tester.enterText(find.byType(TextField).at(1), 'Line one\nLine two');
    await tester.pump();
  }

  testWidgets('compose: checks, asks, then sends roles and zones', (
    tester,
  ) async {
    final server = await pump(
      tester,
      const NewAnnouncementScreen(),
      _Sender.new,
      composeServer,
    );
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Give it a title'), findsOneWidget);
    expect(find.text('Write the message'), findsOneWidget);

    await fill(tester);
    await tester.tap(find.text('Everyone'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Send').last);
    await tester.tap(find.text('Send').last);
    await tester.pumpAndSettle();
    expect(find.text('Pick at least one role or zone'), findsOneWidget);

    await tester.ensureVisible(find.text('Sales Officer'));
    await tester.tap(find.text('Sales Officer'));
    // The zone chips sit low, under the pinned Send button: scroll first.
    await tester.dragUntilVisible(
      find.text('Dhaka'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dhaka'));
    await tester.pump();
    await tester.tap(find.text('Send').last);
    await tester.pumpAndSettle();
    expect(find.text('Send this announcement?'), findsOneWidget);
    expect(find.textContaining('To: Sales Officer · Dhaka'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Send').last);
    await tester.pumpAndSettle();

    final post = server.calls.lastWhere((c) => c.method == 'POST');
    expect(post.path, '/announcements');
    expect(post.data, {
      'title': 'Eid stock',
      'body': 'Line one\nLine two',
      'audience': {
        'all': false,
        'roleIds': ['r1'],
        'zoneIds': ['z1'],
      },
    });
  });

  testWidgets('compose: nobody matches keeps the form', (tester) async {
    await pump(
      tester,
      const NewAnnouncementScreen(),
      _Sender.new,
      (o) => composeServer(o, nobody: true),
    );
    await fill(tester);
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.textContaining('To: Everyone'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Send').last);
    await tester.pumpAndSettle();
    expect(
      find.text('Nobody matches this audience. Pick other roles or zones.'),
      findsOneWidget,
    );
    expect(find.text('  Eid stock  '), findsOneWidget);
  });
}
