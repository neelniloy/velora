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
import 'package:velora/core/widgets/soft.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/field/data/field_alerts.dart';
import 'package:velora/features/field/ui/alert_detail_screen.dart';
import 'package:velora/features/field/ui/field_activity_screen.dart';

import 'support/fake_server.dart';

// The example from docs/api/tracking.md.
Map<String, Object?> _alert({
  String id = 'a1',
  String status = 'resolved',
  bool located = true,
  bool withEscalations = true,
}) => {
  'id': id,
  'type': 'inactivity',
  'status': status,
  'so': {'id': 's1', 'name': 'Rahim Uddin', 'phone': '01711000000'},
  'zone': {'id': 'z1', 'name': 'Mohammadpur Belt'},
  'startedAt': '2026-12-10T05:20:00.000Z',
  'lat': located ? 23.7656 : null,
  'lng': located ? 90.3589 : null,
  'soResponse': status == 'resolved' ? 'working' : null,
  'soRespondedAt': status == 'resolved' ? '2026-12-10T05:41:10.000Z' : null,
  'currentLevel': 1,
  'resolvedAt': status == 'resolved' ? '2026-12-10T05:41:10.000Z' : null,
  'durationS': status == 'resolved' ? 1270 : null,
  'resolvedBy': null,
  'note': '  ',
  if (withEscalations)
    'escalations': [
      {
        'level': 1,
        'user': {'id': 'm1', 'name': 'ASM Karim'},
        'kind': 'buzzer',
        'notifiedAt': '2026-12-10T05:40:00.000Z',
        'respondedAt': null,
      },
    ],
};

Map<String, Object?> _me(List<String> permissions) => {
  'id': 'm1',
  'name': 'Karim ASM',
  'phone': '01711000001',
  'email': null,
  'role': {'id': 'r2', 'name': 'ASM', 'level': 30},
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
};

class _Manager extends SessionController {
  @override
  SessionState build() =>
      SignedIn(Me.fromJson(_me(['tracking.view', 'tracking.respond'])));
}

void main() {
  setUpAll(fmt.initFormats);

  test('parses an alert; a blank note is no note', () {
    final a = FieldAlert.fromJson(_alert());
    expect(a.open, isFalse);
    expect(a.type, AlertType.inactivity);
    expect(a.typeLabel, 'Inactive');
    expect(a.so.phone, '01711000000');
    expect(a.lasted(DateTime.utc(2030)), const Duration(seconds: 1270));
    expect(a.note, isNull);
    expect(a.escalations!.single.buzzer, isTrue);
    expect(
      FieldAlert.fromJson({..._alert(), 'type': 'new_kind'}).typeLabel,
      'new kind',
    );
  });

  test('an open alert runs from its start', () {
    final a = FieldAlert.fromJson(_alert(status: 'open'));
    expect(
      a.lasted(DateTime.utc(2026, 12, 10, 5, 45)),
      const Duration(minutes: 25),
    );
  });

  test('timeline: start, buzz, SO answer, resolved, in time order', () {
    final steps = timelineOf(FieldAlert.fromJson(_alert()));
    expect(steps.map((s) => s.title), [
      'Alert started',
      'ASM Karim buzzed (level 1)',
      "Rahim Uddin answered: I'm working",
      'Resolved',
    ]);
    // While open, an unanswered buzz is shown as waiting.
    final open = timelineOf(FieldAlert.fromJson(_alert(status: 'open')));
    expect(open.last.title, 'ASM Karim buzzed (level 1)');
    expect(open.last.done, isFalse);
  });

  test('filter → query', () {
    final now = DateTime.utc(2026, 12, 11, 6);
    expect(const AlertFilter().params(now), {
      'from': '2026-12-05',
      'to': '2026-12-11',
      'status': 'open',
    });
    expect(
      const AlertFilter(
        openOnly: false,
        days: 1,
        type: AlertType.zoneExit,
      ).params(now),
      {'from': '2026-12-11', 'to': '2026-12-11', 'type': 'zone_exit'},
    );
  });

  ApiClient client(FakeServer server) {
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureStore();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = server;
    return ApiClient(
      store: store,
      deviceHeaders: DeviceHeaders(store),
      dio: dio,
    );
  }

  testWidgets('the list shows open alerts; Open off re-reads without status', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final server = FakeServer(
      (o) => (
        200,
        {
          'data': [_alert(status: 'open', withEscalations: false)],
          'meta': {'total': 1},
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(_Manager.new),
          apiClientProvider.overrideWithValue(client(server)),
        ],
        child: const MaterialApp(home: Scaffold(body: FieldActivityScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rahim Uddin'), findsOneWidget);
    expect(find.text('Level 1'), findsOneWidget);
    expect(server.calls.last.queryParameters['status'], 'open');

    await tester.tap(find.widgetWithText(PillChip, 'Open'));
    await tester.pumpAndSettle();
    expect(server.calls.last.queryParameters.containsKey('status'), isFalse);
  });

  testWidgets('a manager acknowledges an open alert', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    var resolved = false;
    final server = FakeServer((o) {
      if (o.path.endsWith('/respond')) {
        resolved = true;
        return (200, {'data': _alert()});
      }
      return (
        200,
        {
          'data': _alert(
            status: resolved ? 'resolved' : 'open',
            located: false,
          ),
        },
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(_Manager.new),
          apiClientProvider.overrideWithValue(client(server)),
        ],
        child: const MaterialApp(home: AlertDetailScreen(id: 'a1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No location with this alert.'), findsOneWidget);
    expect(find.text('Call SO'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Acknowledge'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Called him');
    await tester.tap(find.widgetWithText(FilledButton, 'Acknowledge').last);
    await tester.pumpAndSettle();

    final call = server.calls.firstWhere((c) => c.path.endsWith('/respond'));
    expect(call.data, {'action': 'acknowledged', 'note': 'Called him'});
    expect(find.text('Resolved'), findsWidgets);
    expect(find.widgetWithText(FilledButton, 'Acknowledge'), findsNothing);
  });
}
