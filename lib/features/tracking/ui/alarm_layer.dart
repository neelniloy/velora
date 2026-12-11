import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../attendance/data/attendance_repository.dart'
    show todayAttendanceProvider;
import '../../auth/session_controller.dart';
import '../service/tracking_bus.dart';
import '../tracking_controller.dart';

/// The field alarm, above every screen while it waits for an answer
/// (field-tracking.md "Raise alert"; design guide: emerald, full screen).
/// It sits over the router, so it shows however the app was opened: the
/// full-screen intent, a tap on the notification, or already open.
class AlarmLayer extends ConsumerWidget {
  const AlarmLayer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ringing = ref.watch(trackingProvider.select((s) => s.ringingAlertId));
    final session = ref.watch(sessionProvider);
    final signedIn = session is SignedIn;
    final tracked = session is SignedIn && session.me.tracking.enabled;
    final tracking = ref.read(trackingProvider.notifier);
    if (tracked) {
      // Check-in, check-out (also when a queued one finally syncs).
      ref.listen(todayAttendanceProvider, (_, _) => tracking.ensure());
    }
    return Stack(
      children: [
        _Lifecycle(
          active: tracked,
          child: Listener(
            // Using the app counts as activity (BR-7.2).
            onPointerDown: tracked ? (_) => tracking.touch() : null,
            behavior: HitTestBehavior.translucent,
            child: child,
          ),
        ),
        if (ringing != null && signedIn)
          Positioned.fill(child: _AlarmView(key: ValueKey(ringing))),
      ],
    );
  }
}

/// Start, foreground: is the service in the state it should be?
class _Lifecycle extends ConsumerStatefulWidget {
  const _Lifecycle({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  ConsumerState<_Lifecycle> createState() => _LifecycleState();
}

class _LifecycleState extends ConsumerState<_Lifecycle>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.active) _check();
  }

  @override
  void didUpdateWidget(_Lifecycle old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) return;
    Future.microtask(() => ref.read(trackingProvider.notifier).syncRinging());
    if (widget.active) {
      _check();
      TrackingBus.activity(); // opening the app is activity
    }
  }

  void _check() =>
      Future.microtask(() => ref.read(trackingProvider.notifier).ensure());

  @override
  Widget build(BuildContext context) => widget.child;
}

class _AlarmView extends ConsumerStatefulWidget {
  const _AlarmView({super.key});

  @override
  ConsumerState<_AlarmView> createState() => _AlarmViewState();
}

class _AlarmViewState extends ConsumerState<_AlarmView>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);
  bool _busy = false;

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _answer(String response) async {
    if (_busy) return;
    setState(() => _busy = true);
    HapticFeedback.mediumImpact();
    await ref.read(trackingProvider.notifier).answer(response);
  }

  @override
  Widget build(BuildContext context) {
    final minutes = switch (ref.read(sessionProvider)) {
      SignedIn(:final me) => me.tracking.inactivityMinutes,
      _ => 20,
    };
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Material(
        color: AppColors.primary,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Space.x6),
            child: Column(
              children: [
                const Spacer(),
                ScaleTransition(
                  scale: Tween(begin: 0.92, end: 1.08).animate(
                    CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
                  ),
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                    child: const Icon(
                      AppIcons.alarm,
                      size: 56,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: Space.x8),
                Text(
                  'Are you working?',
                  style: AppText.display.copyWith(color: Colors.white),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Space.x3),
                Text(
                  "You've been in one place for $minutes minutes. If you don't answer, your manager is alerted.",
                  style: AppText.body.copyWith(
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                  textAlign: TextAlign.center,
                ),
                const Spacer(),
                FilledButton(
                  onPressed: _busy ? null : () => _answer(AlarmAnswer.working),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.primary,
                    minimumSize: const Size.fromHeight(Sizes.buttonLg + 8),
                    shape: const StadiumBorder(),
                    textStyle: AppText.button.copyWith(fontSize: 17),
                  ),
                  child: const Text("I'm working"),
                ),
                const SizedBox(height: Space.x3),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _answer(AlarmAnswer.acknowledged),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.transparent,
                    side: const BorderSide(color: Colors.white, width: 1.5),
                    minimumSize: const Size.fromHeight(Sizes.buttonLg),
                    shape: const StadiumBorder(),
                    textStyle: AppText.button,
                  ),
                  child: const Text('Acknowledge'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
