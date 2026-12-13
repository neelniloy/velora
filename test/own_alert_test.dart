import 'package:flutter_test/flutter_test.dart';
import 'package:velora/features/push/own_alert.dart';
import 'package:velora/features/push/push_message.dart';
import 'package:velora/features/tracking/service/buzzer_store.dart';

PushMessage _push(
  String type, {
  String alertId = 'a1',
  String? level,
  String? soId,
}) => PushMessage({
  'type': type,
  'alertId': alertId,
  'level': ?level,
  'soId': ?soId,
  'title': 'You are outside your area',
  'body': '',
});

void main() {
  // The SO's open alert on Home could not be answered once its buzzer had
  // gone (the server gives the SO only a count): the phone keeps it.
  late MemoryBuzzerStore store;
  late DateTime now;
  late OwnAlert own;

  setUp(() {
    store = MemoryBuzzerStore();
    now = DateTime.utc(2026, 12, 14, 4);
    own = OwnAlert(store, now: () => now);
  });

  test('keeps the SO\'s own buzzer and gives it back', () async {
    await own.onPush(_push('field_alert_buzzer', level: '0', soId: 'u1'));
    final m = await own.read('u1');
    expect(m?.alertId, 'a1');
    expect(actionFor(m!), PushAction.buzzSo);
  });

  test('a manager\'s buzzer is not kept', () async {
    await own.onPush(_push('field_alert_buzzer', level: '2', soId: 'u1'));
    expect(await own.read('u1'), isNull);
  });

  test('resolved for that alert: forgotten; for another: kept', () async {
    await own.onPush(_push('field_alert_buzzer', level: '0', soId: 'u1'));
    await own.onPush(_push('field_alert_resolved', alertId: 'other'));
    expect(await own.read('u1'), isNotNull);
    await own.onPush(_push('field_alert_resolved'));
    expect(await own.read('u1'), isNull);
  });

  test('another user\'s alert is dropped, not shown', () async {
    await own.onPush(_push('field_alert_buzzer', level: '0', soId: 'u1'));
    expect(await own.read('u2'), isNull);
    expect(store.value, isNull);
  });

  test('from another work day: dropped', () async {
    await own.onPush(_push('field_alert_buzzer', level: '0', soId: 'u1'));
    now = now.add(const Duration(hours: 13));
    expect(await own.read('u1'), isNull);
    expect(store.value, isNull);
  });

  test('a broken file reads as nothing', () async {
    await store.write('not json');
    expect(await own.read('u1'), isNull);
    expect(store.value, isNull);
  });
}
