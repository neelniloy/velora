import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/features/auth/models/me.dart';
import 'package:velora/features/auth/session_controller.dart';
import 'package:velora/features/field/data/field_alerts.dart';
import 'package:velora/features/notifications/data/notifications.dart';
import 'package:velora/features/push/buzzer_layer.dart';
import 'package:velora/features/push/push_controller.dart';
import 'package:velora/features/push/push_message.dart';

PushMessage _buzz({String level = '1', String id = 'n-1'}) => PushMessage.from({
  'type': 'field_alert_buzzer',
  'notificationId': id,
  'title': 'Rahim Uddin inactive 25 min',
  'body': 'Mohammadpur Belt · tap to respond',
  'alertId': 'a-1',
  'soId': 's-1',
  'soName': 'Rahim Uddin',
  'level': level,
  'alertType': 'inactivity',
});

/// The buzzer without Firebase: records the answers.
class _Session extends SessionController {
  _Session(this.state0);
  final SessionState state0;

  @override
  SessionState build() => state0;
}

SessionState _manager() => SignedIn(
  Me.fromJson({
    'id': 'm1',
    'name': 'Karim ASM',
    'phone': '01711000001',
    'email': null,
    'role': {'id': 'r2', 'name': 'ASM', 'level': 30},
    'permissions': ['tracking.view', 'tracking.respond'],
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
  }),
);

FieldAlert _openAlert({double? lat}) => FieldAlert.fromJson({
  'id': 'a-1',
  'type': 'inactivity',
  'status': 'open',
  'so': {'id': 's-1', 'name': 'Rahim Uddin', 'phone': '01711000000'},
  'startedAt': DateTime.now()
      .toUtc()
      .subtract(const Duration(minutes: 25))
      .toIso8601String(),
  'lat': lat,
  'lng': lat == null ? null : 90.3589,
  'currentLevel': 1,
});

class _FakePush extends PushController {
  _FakePush(this.ringing, {this.fail = false});
  final PushMessage ringing;
  final bool fail;
  final answers = <String>[];

  @override
  PushMessage? build() => ringing;

  @override
  Future<void> answer(String response) async {
    if (fail) throw Exception('offline');
    answers.add(response);
    state = null;
  }

  @override
  Future<void> stop() async => state = null;
}

void main() {
  group('messages', () {
    test('every value a string; level parsed; payload round trip', () {
      final m = PushMessage.from({'type': 'field_alert_buzzer', 'level': 2});
      expect(m.data['level'], '2');
      expect(m.level, 2);
      final back = PushMessage.decode(_buzz().encode())!;
      expect(back.data, _buzz().data);
      expect(PushMessage.decode('{"kind":"alarm","alertId":"x"}'), isNull);
      expect(PushMessage.decode('not json'), isNull);
    });

    test('actions by type and level', () {
      expect(actionFor(_buzz()), PushAction.buzzManager);
      expect(actionFor(_buzz(level: '0')), PushAction.buzzSo);
      expect(
        actionFor(PushMessage.from({'type': 'field_alert_buzzer'})),
        PushAction.show, // no alert id: nothing to answer
      );
      expect(
        actionFor(
          PushMessage.from({'type': 'field_alert_resolved', 'alertId': 'a'}),
        ),
        PushAction.stopBuzzer,
      );
      expect(
        actionFor(PushMessage.from({'type': 'tracking_config_changed'})),
        PushAction.refreshConfig,
      );
      expect(
        actionFor(PushMessage.from({'type': 'announcement'})),
        PushAction.show,
      );
    });

    test('a push sent twice is handled once', () {
      final d = PushDedupe(keep: 2);
      expect(d.first(_buzz(id: 'x')), isTrue);
      expect(d.first(_buzz(id: 'x')), isFalse);
      expect(d.first(_buzz(id: 'y')), isTrue);
      expect(d.first(_buzz(id: 'z')), isTrue);
      expect(d.first(_buzz(id: 'x')), isTrue); // forgotten after [keep]
    });

    test('a tap goes where the inbox row would', () {
      final n = PushMessage.from({
        'type': 'announcement',
        'notificationId': 'n-9',
        'announcementId': 'ann-1',
      }).asNotification(DateTime(2026, 12, 12));
      final t = targetOf(
        n,
        can: (_) => true,
        targets: (_) => '/targets',
        approvals: '/approvals',
        fieldAlert: (id) => '/field/alerts/$id',
        announcement: (id) => '/announcements/$id',
      );
      expect((t as OpenRoute).path, '/announcements/ann-1');
    });
  });

  group('buzzer screen', () {
    Future<_FakePush> pump(
      WidgetTester tester,
      PushMessage m, {
      double scale = 1,
      bool fail = false,
      SessionState session = const SignedOut(),
      FieldAlert? alert,
    }) async {
      final fake = _FakePush(m, fail: fail);
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pushProvider.overrideWith(() => fake),
            sessionProvider.overrideWith(() => _Session(session)),
            if (alert != null)
              alertDetailProvider.overrideWith((ref, id) async => alert),
          ],
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(360, 740),
                textScaler: TextScaler.linear(scale),
              ),
              child: BuzzerView(message: m),
            ),
          ),
        ),
      );
      await tester.pump();
      return fake;
    }

    for (final scale in [1.0, 1.4]) {
      testWidgets('manager: the push text and Acknowledge (×$scale)', (
        tester,
      ) async {
        final fake = await pump(tester, _buzz(), scale: scale);
        expect(find.text('Rahim Uddin inactive 25 min'), findsOneWidget);
        expect(find.text('Mohammadpur Belt · tap to respond'), findsOneWidget);
        expect(find.text('Open the alert'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Acknowledge'));
        await tester.pump();
        expect(fake.answers, ['acknowledged']);
      });

      testWidgets('SO zone exit: I\'m working (×$scale)', (tester) async {
        final fake = await pump(tester, _buzz(level: '0'), scale: scale);
        expect(find.text("I'm working"), findsOneWidget);
        expect(find.text('Acknowledge'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text("I'm working"));
        await tester.pump();
        expect(fake.answers, ['working']);
      });
    }

    for (final scale in [1.0, 1.4]) {
      testWidgets('manager who can view alerts: how long and Call (×$scale)', (
        tester,
      ) async {
        await pump(
          tester,
          _buzz(),
          scale: scale,
          session: _manager(),
          alert: _openAlert(),
        );
        await tester.pump();
        expect(find.text('Not moving for 25m'), findsOneWidget);
        expect(find.text('Call Rahim'), findsOneWidget);
        expect(find.text('Open the alert'), findsOneWidget);
        expect(find.text('Acknowledge'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('not sent: says so and keeps ringing', (tester) async {
      await pump(tester, _buzz(), fail: true);
      await tester.tap(find.text('Acknowledge'));
      await tester.pump();
      expect(find.textContaining("Couldn't send your answer"), findsOneWidget);
      expect(find.text('Acknowledge'), findsOneWidget);
    });
  });

  // MainActivity shows the app over the lock screen and turns the screen
  // on only for payloads containing this exact text (13/12: a buzzer
  // launch stayed behind the lock with the screen off).
  test('a buzzer payload carries the text MainActivity looks for', () {
    expect(_buzz().encode(), contains('"type":"field_alert_buzzer"'));
  });

  test('the manager buzzer says how long, by alert type', () {
    FieldAlert a(String type) => FieldAlert.fromJson({
      'id': 'a-1',
      'type': type,
      'status': 'open',
      'so': {'id': 's-1', 'name': 'Rahim Uddin', 'phone': '01711000000'},
      'startedAt': '2026-12-13T03:00:00.000Z',
      'currentLevel': 1,
    });
    final now = DateTime.utc(2026, 12, 13, 3, 25);
    expect(buzzerSince(a('inactivity'), now), 'Not moving for 25m');
    expect(buzzerSince(a('zone_exit'), now), 'Outside their area for 25m');
    expect(
      buzzerSince(a('signal_lost'), now.add(const Duration(hours: 1))),
      'No signal for 1h 25m',
    );
  });
}
