import 'package:flutter_test/flutter_test.dart';
import 'package:velora/features/tracking/service/buzzer_store.dart';
import 'package:velora/features/tracking/service/tracking_notifications.dart';

void main() {
  // Android's list of active notifications carries no payload, so the
  // buzzer's is kept on the side (seen on the phone 13/12: the alarm
  // launched the app, then the app found "no buzzer" and went quiet).
  test('a buzzer in the shade gives back the payload kept for it', () async {
    final store = MemoryBuzzerStore();
    await store.write('{"type":"field_alert_buzzer","alertId":"a1"}');
    expect(
      await TrackingNotifications.buzzerPayloadFrom(
        inShade: true,
        store: store,
      ),
      '{"type":"field_alert_buzzer","alertId":"a1"}',
    );
  });

  test(
    'no buzzer in the shade: nothing, and the kept payload is dropped',
    () async {
      final store = MemoryBuzzerStore();
      await store.write('{"alertId":"a1"}');
      expect(
        await TrackingNotifications.buzzerPayloadFrom(
          inShade: false,
          store: store,
        ),
        isNull,
      );
      expect(store.value, isNull);
    },
  );

  test('in the shade but nothing kept (an older build showed it)', () async {
    expect(
      await TrackingNotifications.buzzerPayloadFrom(
        inShade: true,
        store: MemoryBuzzerStore(),
      ),
      isNull,
    );
  });
}
