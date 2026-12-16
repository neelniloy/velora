import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora_alarm_sound/velora_alarm_sound.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    messenger.setMockMethodCallHandler(VeloraAlarmSound.channel, (c) async {
      calls.add(c);
      return c.method == 'start' ? true : null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(VeloraAlarmSound.channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('on Android it asks to ring the sound for the alarm ids', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final playing = await VeloraAlarmSound.start(
      sound: 'velora_buzzer',
      notificationIds: const [7001, 7003],
    );
    await VeloraAlarmSound.sync();

    expect(playing, isTrue);
    expect(calls.map((c) => c.method), ['start', 'sync']);
    expect(calls.first.arguments, {
      'sound': 'velora_buzzer',
      'ids': [7001, 7003],
    });
  });

  test('does nothing on iOS (the notification rings there)', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(
      await VeloraAlarmSound.start(sound: 'x', notificationIds: const [1]),
      isFalse,
    );
    await VeloraAlarmSound.sync();
    expect(calls, isEmpty);
  });

  test('a missing native side never breaks the alarm', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(
      VeloraAlarmSound.channel,
      (c) async => throw PlatformException(code: 'boom'),
    );
    expect(
      await VeloraAlarmSound.start(sound: 'x', notificationIds: const [1]),
      isFalse,
    );
    await VeloraAlarmSound.sync();
  });
}
