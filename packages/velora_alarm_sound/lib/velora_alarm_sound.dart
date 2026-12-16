import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The field alarm's sound when the phone is on silent or vibrate.
///
/// Samsung (and possibly other) phones mute a notification's sound outside
/// normal ringer mode, even on the alarm stream, so the alarm only
/// vibrated. This plays the sound itself on the alarm stream, the way alarm
/// clocks do. In normal mode it does nothing: the notification's own sound
/// rings. It stops by itself once none of the given notifications is
/// showing; [sync] checks that at once.
abstract final class VeloraAlarmSound {
  @visibleForTesting
  static const channel = MethodChannel('velora/alarm_sound');

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Starts the looping [sound] (a raw resource name) unless the phone is
  /// in normal ringer mode. True when it is playing.
  static Future<bool> start({
    required String sound,
    required List<int> notificationIds,
  }) async {
    if (!_android) return false;
    try {
      return await channel.invokeMethod<bool>('start', {
            'sound': sound,
            'ids': notificationIds,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Stops the sound if none of its notifications is showing any more.
  static Future<void> sync() async {
    if (!_android) return;
    try {
      await channel.invokeMethod<void>('sync');
    } catch (_) {}
  }
}
