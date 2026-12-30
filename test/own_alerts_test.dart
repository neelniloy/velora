import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'package:velora/features/home/own_alerts_card.dart';

import 'support/fake_server.dart';

Map<String, Object?> _alert(String id, String type) => {
  'id': id,
  'type': type,
  'status': 'open',
  'so': {'id': 'so', 'name': 'Shakil Ahmed'},
  'zone': {'id': 'z', 'name': 'Uttara'},
  'startedAt': '2026-12-18T03:02:00.000Z',
  'lat': 23.8,
  'lng': 90.4,
  'soResponse': null,
  'currentLevel': 1,
  'resolvedAt': null,
};

class _So extends SessionController {
  @override
  SessionState build() => SignedIn(
    Me.fromJson({
      'id': 'so',
      'name': 'Shakil Ahmed',
      'phone': '01923768540',
      'email': null,
      'role': {'id': 'r10', 'name': 'SO', 'level': 10},
      'permissions': ['tracking.ping'],
      'reportsTo': null,
      'scope': {'zones': [], 'areas': []},
      'distributors': [],
      'tracking': {
        'enabled': true,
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

  Future<FakeServer> pump(
    WidgetTester tester,
    (int, Object?) Function(RequestOptions) h, {
    int count = 0,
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
          sessionProvider.overrideWith(_So.new),
          apiClientProvider.overrideWithValue(
            ApiClient(
              store: store,
              deviceHeaders: DeviceHeaders(store),
              dio: dio,
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ListView(children: [OwnAlertsCard(count: count)]),
          ),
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
    testWidgets('lists each open alert with both answers at $scale×', (
      tester,
    ) async {
      final server = await pump(
        tester,
        (o) => (
          200,
          {
            'data': [_alert('a1', 'zone_exit'), _alert('a2', 'inactivity')],
            'meta': {'page': 1, 'limit': 100, 'total': 2},
          },
        ),
        scale: scale,
      );
      final call = server.calls.single;
      expect(call.path, '/tracking/alerts/mine');
      expect(call.queryParameters['status'], 'open');
      expect(find.text('2 field alerts are still open'), findsOneWidget);
      expect(find.text('You left your area'), findsOneWidget);
      expect(find.text('You stayed in one place'), findsOneWidget);
      expect(find.text('Since 9:02 am · Uttara'), findsNWidgets(2));
      expect(find.text("I'm working"), findsNWidgets(2));
      expect(find.text('Acknowledge'), findsNWidgets(2));
      // The whole word, not cut off at the button's edge.
      for (final label in ["I'm working", 'Acknowledge']) {
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(label).first,
            matching: find.byType(RichText),
          ),
        );
        expect(
          text.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(text.size.width),
          reason: label,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('I\'m working sends so-response and re-reads the list', (
    tester,
  ) async {
    var answered = false;
    final server = await pump(tester, (o) {
      if (o.method == 'POST') {
        answered = true;
        return (200, {'data': _alert('a1', 'zone_exit')});
      }
      return (
        200,
        {
          'data': answered ? [] : [_alert('a1', 'zone_exit')],
          'meta': {'page': 1, 'limit': 100, 'total': answered ? 0 : 1},
        },
      );
    });
    expect(find.text('1 field alert is still open'), findsOneWidget);
    await tester.tap(find.text("I'm working"));
    await tester.pumpAndSettle();

    final post = server.calls.firstWhere((c) => c.method == 'POST');
    expect(post.path, '/tracking/alerts/a1/so-response');
    final body = post.data is String
        ? jsonDecode(post.data as String) as Map
        : post.data as Map;
    expect(body['response'], 'working');
    expect(DateTime.tryParse(body['respondedAt'] as String), isNotNull);
    expect(server.count('/tracking/alerts/mine'), 2);
    expect(find.text('1 field alert is still open'), findsNothing);
    expect(find.text('Answered. Thank you.'), findsOneWidget);
  });

  testWidgets('a failed answer keeps the alert and says why', (tester) async {
    await pump(tester, (o) {
      if (o.method == 'POST') {
        return (
          403,
          {
            'error': {'code': 'FORBIDDEN', 'message': 'Not allowed'},
          },
        );
      }
      return (
        200,
        {
          'data': [_alert('a1', 'signal_lost')],
          'meta': {'page': 1, 'limit': 100, 'total': 1},
        },
      );
    });
    await tester.tap(find.text('Acknowledge'));
    await tester.pumpAndSettle();
    expect(find.text('Your location stopped reaching us'), findsOneWidget);
    expect(find.textContaining('Not sent.'), findsOneWidget);
  });

  testWidgets('nothing open: no card', (tester) async {
    await pump(
      tester,
      (o) => (
        200,
        {
          'data': [],
          'meta': {'page': 1, 'limit': 100, 'total': 0},
        },
      ),
      count: 1,
    );
    expect(find.textContaining('still open'), findsNothing);
  });

  testWidgets('the list failed: the dashboard count stays, with a retry', (
    tester,
  ) async {
    await pump(
      tester,
      (o) => (
        500,
        {
          'error': {'code': 'INTERNAL', 'message': 'x'},
        },
      ),
      count: 1,
    );
    expect(find.text('1 field alert is still open'), findsOneWidget);
    expect(find.text('Load to answer'), findsOneWidget);
  });
}
