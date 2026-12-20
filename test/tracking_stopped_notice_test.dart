import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/features/tracking/service/tracking_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'iOS: the "tracking has stopped" notice is moved ahead, not added',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      IOSFlutterLocalNotificationsPlugin.registerWith();
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final before = DateTime.now().toUtc();
      await TrackingNotifications.armStopped();

      // The last one goes first (shown or still waiting), then the new one.
      expect(calls.map((c) => c.method), ['cancel', 'zonedSchedule']);
      final args = calls.last.arguments as Map;
      expect(args['id'], TrackingNotifications.gpsId);
      expect(args['timeZoneName'], 'Etc/UTC');
      final at = DateTime.parse('${args['scheduledDateTime']}Z');
      final wait = at.difference(before);
      expect(wait, greaterThan(const Duration(seconds: 118)));
      expect(wait, lessThan(const Duration(seconds: 130)));
    },
  );
}
