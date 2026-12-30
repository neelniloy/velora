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
import 'package:velora/features/notifications/data/notifications.dart';
import 'package:velora/features/notifications/ui/notifications_screen.dart';

import 'support/fake_server.dart';

Map<String, Object?> _n(
  String id,
  String type,
  String title, {
  Map<String, Object?> data = const {},
  String? readAt,
}) => {
  'id': id,
  'type': type,
  'title': title,
  'body': 'Body of $title',
  'data': data,
  'readAt': readAt,
  'createdAt': DateTime.now()
      .toUtc()
      .subtract(const Duration(hours: 2))
      .toIso8601String(),
};

class _So extends SessionController {
  @override
  SessionState build() => SignedIn(
    Me.fromJson({
      'id': 'me',
      'name': 'Arif Hossain',
      'phone': '01711000001',
      'email': null,
      'role': {'id': 'r10', 'name': 'Sales Officer', 'level': 10},
      'permissions': ['targets.view'],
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

  test('parses, and data values read as strings', () {
    final n = AppNotification.fromJson(
      _n('n1', 'field_alert_info', 'Alert', data: {'alertId': 'a1', 'n': 3}),
    );
    expect(n.unread, isTrue);
    expect(n.str('alertId'), 'a1');
    expect(n.str('n'), '3');
    expect(n.str('missing'), isNull);
    expect(n.read(DateTime.utc(2026)).unread, isFalse);
  });

  test('target by type and permission', () {
    NotificationTarget t(String type, Set<String> perms, [Map? data]) =>
        targetOf(
          AppNotification.fromJson(
            _n('x', type, 't', data: (data ?? {}).cast()),
          ),
          can: perms.contains,
          targets: (m) => m == null ? '/targets' : '/targets?month=$m',
          approvals: '/approvals',
          fieldAlert: (id) => '/field/alerts/$id',
          announcement: (id) => '/announcements/$id',
          attendance: (d) => '/attendance?month=${d.substring(0, 7)}',
          user: (id) => '/users/$id',
          leave: (id) => '/leave/$id',
        );
    String? path(NotificationTarget x) => x is OpenRoute ? x.path : null;

    for (final type in ['user_approved', 'super_admin_created']) {
      expect(path(t(type, {'users.view'}, {'userId': 'u9'})), '/users/u9');
      expect(t(type, {}, {'userId': 'u9'}), isA<ShowText>());
      expect(t(type, {'users.view'}), isA<ShowText>()); // no id
    }

    expect(path(t('target_assigned', {'targets.view'})), '/targets');
    expect(
      path(t('target_assigned', {'targets.view'}, {'month': '2026-09'})),
      '/targets?month=2026-09',
    );
    expect(t('target_assigned', {}), isA<ShowText>());
    expect(
      path(t('user_pending_approval', {'users.approve', 'users.view'})),
      '/approvals',
    );
    expect(t('user_pending_approval', {'users.view'}), isA<ShowText>());
    expect(
      path(t('field_alert_buzzer', {'tracking.view'}, {'alertId': 'a9'})),
      '/field/alerts/a9',
    );
    expect(t('field_alert_info', {'tracking.view'}), isA<ShowText>());
    expect(t('field_alert_resolved', {}, {'alertId': 'a9'}), isA<ShowText>());
    expect(
      path(t('announcement', {}, {'announcementId': 'an1'})),
      '/announcements/an1',
    );
    expect(t('announcement', {}), isA<ShowText>());
    for (final (type, perm) in [
      ('leave_approved', 'leave.apply'),
      ('leave_rejected', 'leave.apply'),
      ('leave_submitted', 'leave.manage'),
    ]) {
      expect(path(t(type, {perm}, {'applicationId': 'l1'})), '/leave/l1');
      expect(t(type, {}, {'applicationId': 'l1'}), isA<ShowText>());
      expect(t(type, {perm}), isA<ShowText>()); // no id
    }
    expect(t('something_new', {}), isA<ShowText>());
    expect(
      path(
        t(
          'checkout_request_rejected',
          {'attendance.self'},
          {'requestId': 'r1', 'date': '2026-11-28', 'priority': 'high'},
        ),
      ),
      '/attendance?month=2026-11',
    );
    expect(
      path(
        t(
          'checkout_request_approved',
          {'attendance.self'},
          {'date': '2026-12-09'},
        ),
      ),
      '/attendance?month=2026-12',
    );
    expect(
      t('checkout_request_approved', {}, {'date': '2026-12-09'}),
      isA<ShowText>(),
    );
    expect(
      t(
        'checkout_request_submitted',
        {'attendance.self'},
        {'date': '2026-12-09'},
      ),
      isA<ShowText>(),
    );
  });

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
          sessionProvider.overrideWith(_So.new),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: const MaterialApp(home: NotificationsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return server;
  }

  final rows = [
    _n('n1', 'user_approved', 'Eid stock plan', data: {'userId': 'u1'}),
    _n(
      'n2',
      'field_alert_resolved',
      'Alert closed',
      data: {'alertId': 'a1'},
      readAt: '2026-12-10T05:00:00.000Z',
    ),
  ];

  (int, Object?) handler(RequestOptions o) => switch (o.path) {
    '/notifications' => (
      200,
      {
        'data': rows,
        'meta': {'total': 2},
      },
    ),
    '/notifications/unread-count' => (
      200,
      {
        'data': {'count': 1},
      },
    ),
    '/notifications/read-all' => (
      200,
      {
        'data': {'count': 1},
      },
    ),
    _ => (200, {'data': null}),
  };

  testWidgets('tapping an unread one marks it read and shows the text', (
    tester,
  ) async {
    final server = await pump(tester, handler);
    expect(find.text('Eid stock plan'), findsOneWidget);
    expect(find.text('Alert closed'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Unread. Eid')), findsOneWidget);

    await tester.tap(find.text('Eid stock plan'));
    await tester.pumpAndSettle();

    expect(server.count('/notifications/n1/read'), 1);
    // No user detail screen yet: the sheet shows the whole body.
    expect(find.text('Body of Eid stock plan'), findsNWidgets(2));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Unread.')), findsNothing);

    // A read one isn't posted again.
    await tester.tap(find.text('Alert closed'));
    await tester.pumpAndSettle();
    expect(server.count('/notifications/n2/read'), 0);
  });

  testWidgets('mark all read', (tester) async {
    final server = await pump(tester, handler);
    final button = find.widgetWithText(TextButton, 'Mark all read');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(server.count('/notifications/read-all'), 1);
    expect(find.text('1 marked as read'), findsOneWidget);
    expect(tester.widget<TextButton>(button).onPressed, isNull);
  });

  testWidgets('Unread filter asks the server for unread only', (tester) async {
    final server = await pump(tester, handler);
    await tester.tap(find.text('Unread'));
    await tester.pumpAndSettle();
    expect(server.calls.last.path, '/notifications');
    expect(
      server.calls
          .lastWhere((c) => c.path == '/notifications')
          .queryParameters['unread'],
      'true',
    );
  });

  testWidgets('empty inbox', (tester) async {
    await pump(
      tester,
      (o) => o.path == '/notifications'
          ? (
              200,
              {
                'data': <Object>[],
                'meta': {'total': 0},
              },
            )
          : (
              200,
              {
                'data': {'count': 0},
              },
            ),
    );
    expect(find.text('No notifications yet'), findsOneWidget);
  });
}
