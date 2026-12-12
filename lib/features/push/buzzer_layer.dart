import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/router.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text.dart';
import '../auth/session_controller.dart';
import '../notifications/data/notifications.dart';
import '../tracking/service/tracking_bus.dart';
import 'app_badge.dart';
import 'push_controller.dart';
import 'push_message.dart';

/// A pushed field alarm above every screen (push-notifications.md:
/// `field_alert_buzzer`): a manager acknowledges it; the SO answers their
/// own zone-exit alert.
class BuzzerLayer extends ConsumerWidget {
  const BuzzerLayer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ringing = ref.watch(pushProvider);
    final signedIn = ref.watch(sessionProvider) is SignedIn;
    return _Resume(
      child: Stack(
        children: [
          child,
          if (ringing != null && signedIn)
            Positioned.fill(
              child: BuzzerView(
                key: ValueKey(ringing.notificationId ?? ringing.alertId),
                message: ringing,
              ),
            ),
        ],
      ),
    );
  }
}

/// Back in the app: is the buzzer still ringing?
class _Resume extends ConsumerStatefulWidget {
  const _Resume({required this.child});
  final Widget child;

  @override
  ConsumerState<_Resume> createState() => _ResumeState();
}

class _ResumeState extends ConsumerState<_Resume> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) return;
    if (pushReady) {
      Future.microtask(() => ref.read(pushProvider.notifier).syncBuzzer());
    }
    // Pushes that came while away change the count on the icon.
    if (ref.read(sessionProvider) is SignedIn) {
      ref.invalidate(unreadCountProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appBadgeSyncProvider);
    return widget.child;
  }
}

class BuzzerView extends ConsumerStatefulWidget {
  const BuzzerView({super.key, required this.message});
  final PushMessage message;

  @override
  ConsumerState<BuzzerView> createState() => _BuzzerViewState();
}

class _BuzzerViewState extends ConsumerState<BuzzerView>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);
  bool _busy = false;
  String? _problem;

  bool get _so => actionFor(widget.message) == PushAction.buzzSo;

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _answer(String response) async {
    if (_busy) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await ref.read(pushProvider.notifier).answer(response);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem =
              "Couldn't send your answer. Check the connection and try again.";
        });
      }
    }
  }

  /// Quiet, and the alert's detail (where it can be acknowledged too).
  Future<void> _openAlert() async {
    final id = widget.message.alertId;
    final push = ref.read(pushProvider.notifier);
    final router = ref.read(routerProvider);
    await push.stop();
    if (id != null) await router.push(Routes.fieldAlert(id));
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final title = m.title.isNotEmpty
        ? m.title
        : (_so ? 'You left your area' : 'Field alert');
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
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          ScaleTransition(
                            scale: Tween(begin: 0.92, end: 1.08).animate(
                              CurvedAnimation(
                                parent: _pulse,
                                curve: Curves.easeInOut,
                              ),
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
                            title,
                            style: AppText.display.copyWith(
                              color: Colors.white,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          if (m.body.isNotEmpty) ...[
                            const SizedBox(height: Space.x3),
                            Text(
                              m.body,
                              style: AppText.body.copyWith(
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                          if (_problem != null) ...[
                            const SizedBox(height: Space.x4),
                            Text(
                              _problem!,
                              style: AppText.bodyStrong.copyWith(
                                color: Colors.white,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Space.x4),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _answer(
                          _so ? AlarmAnswer.working : AlarmAnswer.acknowledged,
                        ),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.primary,
                    minimumSize: const Size.fromHeight(Sizes.buttonLg + 8),
                    shape: const StadiumBorder(),
                    textStyle: AppText.button.copyWith(fontSize: 17),
                  ),
                  child: Text(_so ? "I'm working" : 'Acknowledge'),
                ),
                const SizedBox(height: Space.x3),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : _so
                      ? () => _answer(AlarmAnswer.acknowledged)
                      : _openAlert,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.transparent,
                    side: const BorderSide(color: Colors.white, width: 1.5),
                    minimumSize: const Size.fromHeight(Sizes.buttonLg),
                    shape: const StadiumBorder(),
                    textStyle: AppText.button,
                  ),
                  child: Text(_so ? 'Acknowledge' : 'Open the alert'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
