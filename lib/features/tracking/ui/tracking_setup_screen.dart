import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/location/location_notice.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/models/me.dart' show TrackingConfig;
import '../../auth/session_controller.dart';
import '../data/tracking_rules.dart';
import '../service/tracking_notifications.dart';
import '../tracking_controller.dart';

/// "Keep field tracking working": the permissions and phone settings it
/// needs, each with a button that opens the right place, the brand's
/// battery steps (field-tracking.md "Gotchas"), the current state, and a
/// test of the alarm.
class TrackingSetupScreen extends ConsumerStatefulWidget {
  const TrackingSetupScreen({super.key});

  @override
  ConsumerState<TrackingSetupScreen> createState() =>
      _TrackingSetupScreenState();
}

class _TrackingSetupScreenState extends ConsumerState<TrackingSetupScreen>
    with WidgetsBindingObserver {
  TrackingReadiness? _r;
  String _maker = '';
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from a settings page: read everything again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    if (_maker.isEmpty && Platform.isAndroid) {
      _maker = (await DeviceInfoPlugin().androidInfo).manufacturer
          .toLowerCase();
    }
    final r = await TrackingReadiness.check();
    if (!mounted) return;
    setState(() => _r = r);
    await ref.read(trackingProvider.notifier).ensure();
  }

  Future<void> _askLocation() async {
    final p = await Geolocator.checkPermission();
    if (p == LocationPermission.deniedForever) {
      await Geolocator.openAppSettings();
    } else if (await _notice()) {
      await Geolocator.requestPermission();
    }
    await _load();
  }

  /// Play's location notice before the system prompt or the settings page.
  Future<bool> _notice() {
    final s = ref.read(sessionProvider);
    return showLocationNotice(
      context,
      tracked: s is SignedIn && s.me.tracking.enabled,
    );
  }

  Future<void> _askNotifications() async {
    final p = await FlutterForegroundTask.checkNotificationPermission();
    if (p == NotificationPermission.permanently_denied) {
      await Geolocator.openAppSettings();
    } else {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    await _load();
  }

  Future<void> _askFullScreen() async {
    await TrackingNotifications.plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestFullScreenIntentPermission();
    await _load();
  }

  Future<void> _test() async {
    setState(() => _testing = true);
    await ref.read(trackingProvider.notifier).testAlarm();
    if (mounted) setState(() => _testing = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final status = ref.watch(trackingProvider);
    final session = ref.watch(sessionProvider);
    final config = session is SignedIn ? session.me.tracking : null;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Field tracking'),
            Expanded(
              child: r == null
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    )
                  : ListView(
                      padding: EdgeInsets.fromLTRB(
                        Space.x4,
                        Space.x2,
                        Space.x4,
                        MediaQuery.paddingOf(context).bottom + Space.x8,
                      ),
                      children: [
                        _StatusCard(status: status, config: config),
                        const SizedBox(height: Space.x4),
                        Padding(
                          padding: const EdgeInsets.only(
                            left: Space.x1,
                            bottom: Space.x2,
                          ),
                          child: Text('Needed', style: AppText.cardTitle),
                        ),
                        _Check(
                          title: 'Location is on',
                          body: 'GPS must stay on during work hours.',
                          ok: r.gpsOn,
                          action: 'Turn on',
                          onFix: () async {
                            await Geolocator.openLocationSettings();
                          },
                        ),
                        _Check(
                          title: 'Location permission',
                          body: 'So Velora can record your work route.',
                          ok: r.location,
                          action: 'Allow',
                          onFix: _askLocation,
                        ),
                        if (!r.precise)
                          _Check(
                            title: 'Precise Location',
                            body:
                                'Velora only gets a rough area now. Tap Location, then turn on Precise Location.',
                            ok: false,
                            action: 'Open settings',
                            onFix: () async {
                              await Geolocator.openAppSettings();
                            },
                          ),
                        _Check(
                          title: 'Notifications',
                          body: 'For the tracking notice and the alarm.',
                          ok: r.notifications,
                          action: 'Allow',
                          onFix: _askNotifications,
                        ),
                        const SizedBox(height: Space.x3),
                        Padding(
                          padding: const EdgeInsets.only(
                            left: Space.x1,
                            bottom: Space.x2,
                          ),
                          child: Text('Recommended', style: AppText.cardTitle),
                        ),
                        _Check(
                          // Named as each system's settings name it.
                          title: Platform.isIOS
                              ? 'Location: Always'
                              : 'Location: Allow all the time',
                          body: Platform.isIOS
                              ? 'Lets tracking go on with the phone locked. Tap Location, then pick "Always".'
                              : 'Keeps tracking going if the phone restarts. In Permissions → Location, pick "Allow all the time".',
                          ok: r.locationAlways,
                          action: 'Open settings',
                          onFix: () async {
                            if (await _notice()) {
                              await Geolocator.openAppSettings();
                            }
                          },
                        ),
                        if (Platform.isAndroid) ...[
                          _Check(
                            title: 'No battery limits',
                            body:
                                "So the phone doesn't stop tracking to save battery.",
                            ok: r.battery,
                            action: 'Allow',
                            onFix: () async {
                              await FlutterForegroundTask.requestIgnoreBatteryOptimization();
                              await _load();
                            },
                          ),
                          _Check(
                            title: 'Full-screen alarm',
                            body: 'Lets the alarm show over the lock screen.',
                            ok: r.fullScreen,
                            action: 'Allow',
                            onFix: _askFullScreen,
                          ),
                          const SizedBox(height: Space.x3),
                          _BrandTips(maker: _maker),
                        ],
                        const SizedBox(height: Space.x4),
                        OutlinedButton.icon(
                          onPressed: _testing ? null : _test,
                          icon: const Icon(AppIcons.alarm),
                          label: Text(
                            _testing
                                ? 'Ringing in 10 seconds… lock the phone'
                                : 'Test the alarm',
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(Sizes.buttonMd),
                            shape: const StadiumBorder(),
                          ),
                        ),
                        const SizedBox(height: Space.x2),
                        Text(
                          'The test rings like a real alarm and sends nothing to your manager.',
                          style: AppText.caption,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.status, required this.config});
  final TrackingStatus status;
  final TrackingConfig? config;

  @override
  Widget build(BuildContext context) {
    final c = config;
    final hours = c == null
        ? null
        : 'Work hours ${fmt.clock(c.workStart)} – ${fmt.clock(c.workEnd)}';
    final (String title, String body, StatusTone tone) = switch (status) {
      TrackingStatus(running: false) => (
        'Not tracking',
        'Tracking starts when you check in, during work hours.',
        StatusTone.neutral,
      ),
      TrackingStatus(gpsOn: false) => (
        'Location is off',
        'Turn on GPS. Your manager is alerted if it stays off.',
        StatusTone.danger,
      ),
      TrackingStatus(phase: WorkPhase.before) => (
        'Waiting for work hours',
        'Tracking starts at ${c == null ? 'the start of work' : fmt.clock(c.workStart)}.',
        StatusTone.neutral,
      ),
      _ => (
        'Tracking is on',
        status.lastFixAt == null
            ? 'Finding your location…'
            : 'Last location at ${fmt.time(status.lastFixAt)}'
                  '${status.pendingPings > 0 ? ' · ${status.pendingPings} waiting to send' : ''}',
        StatusTone.success,
      ),
    };
    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconCircle(icon: AppIcons.field, size: 44),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(title, style: AppText.bodyStrong)),
                    StatusPill(
                      label: status.running ? 'On' : 'Off',
                      tone: tone,
                    ),
                  ],
                ),
                const SizedBox(height: Space.x1),
                Text(body, style: AppText.caption),
                if (hours != null) Text(hours, style: AppText.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({
    required this.title,
    required this.body,
    required this.ok,
    required this.action,
    required this.onFix,
  });

  final String title;
  final String body;
  final bool ok;
  final String action;
  final Future<void> Function() onFix;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppText.bodyStrong),
        Text(body, style: AppText.caption),
      ],
    );
    final button = FilledButton(
      onPressed: onFix,
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(0, Sizes.buttonSm),
        padding: const EdgeInsets.symmetric(horizontal: Space.x4),
      ),
      child: Text(action),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x2),
      child: SoftCard(
        padding: const EdgeInsets.all(Space.x4),
        semanticLabel: '$title: ${ok ? 'done' : 'needs attention'}',
        child: Row(
          children: [
            Icon(
              ok ? AppIcons.check : AppIcons.warning,
              color: ok ? AppColors.success : AppColors.warning,
              size: 22,
            ),
            const SizedBox(width: Space.x3),
            Expanded(
              child: ok ? text : AdaptiveTrailing(main: text, trailing: button),
            ),
          ],
        ),
      ),
    );
  }
}

/// Phone makers that stop apps to save battery, with their own switches
/// (dontkillmyapp.com). Shown for the phone in hand.
class _BrandTips extends StatelessWidget {
  const _BrandTips({required this.maker});
  final String maker;

  static (String, List<String>) tipsFor(String m) {
    if (m.contains('samsung')) {
      return (
        'Samsung',
        [
          'Settings → Battery → Background usage limits → Never sleeping apps → add Velora.',
          'Settings → Apps → Velora → Battery → Unrestricted.',
        ],
      );
    }
    if (m.contains('xiaomi') || m.contains('redmi') || m.contains('poco')) {
      return (
        'Xiaomi / Redmi / POCO',
        [
          'Settings → Apps → Manage apps → Velora → Autostart: on.',
          'Same page → Battery saver → No restrictions.',
          'Open recent apps, pull Velora down a little and tap the lock.',
        ],
      );
    }
    if (m.contains('oppo') || m.contains('realme') || m.contains('oneplus')) {
      return (
        'OPPO / realme / OnePlus',
        [
          'Settings → Apps → Velora → Battery usage → Allow background activity and Allow auto launch.',
          'Open recent apps and lock Velora.',
        ],
      );
    }
    if (m.contains('vivo') || m.contains('iqoo')) {
      return (
        'vivo',
        [
          'Settings → Battery → Background power consumption → Velora → Allow.',
          'i Manager → App manager → Autostart → Velora: on.',
        ],
      );
    }
    if (m.contains('huawei') || m.contains('honor')) {
      return (
        'Huawei / Honor',
        [
          'Settings → Battery → App launch → Velora → Manage manually, all three on.',
        ],
      );
    }
    return (
      'Your phone',
      [
        "Settings → Apps → Velora → Battery: don't restrict or optimise.",
        "Don't close Velora from recent apps during work hours.",
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final (brand, steps) = tipsFor(maker);
    return SoftCard(
      color: AppColors.panel,
      padding: const EdgeInsets.all(Space.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('On $brand phones, also:', style: AppText.bodyStrong),
          const SizedBox(height: Space.x2),
          for (final (i, s) in steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.x1),
              child: Text('${i + 1}. $s', style: AppText.body),
            ),
        ],
      ),
    );
  }
}
