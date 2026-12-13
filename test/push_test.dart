import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
    }) async {
      final fake = _FakePush(m, fail: fail);
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pushProvider.overrideWith(() => fake)],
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
}
