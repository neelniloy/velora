import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/router.dart';
import '../../core/providers.dart';
import '../../firebase_options.dart';
import '../auth/session_controller.dart';
import '../dashboard/data/management_dashboard.dart';
import '../field/data/field_alerts.dart';
import '../field/data/own_alerts.dart';
import '../home/so_dashboard.dart';
import '../leave/data/leave.dart';
import '../notifications/data/notifications.dart';
import '../tracking/service/tracking_bus.dart';
import '../tracking/service/tracking_notifications.dart';
import 'push_message.dart';
import 'push_registration.dart';
import 'push_token.dart';

/// Firebase is set up (main); false in tests and when it failed, and then
/// the app works without pushes.
bool pushReady = false;

Future<void> initPush() async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    FirebaseMessaging.onBackgroundMessage(onBackgroundPush);
    pushReady = true;
  } catch (e) {
    debugPrint('Push off: $e');
  }
}

/// A push while the app is in the background or closed (its own isolate).
/// Shown types carry a `notification` block, which the system shows; the
/// buzzer is data only, so it's rung here.
@pragma('vm:entry-point')
Future<void> onBackgroundPush(RemoteMessage msg) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await TrackingNotifications.init();
  final token = PushToken.device();
  if (await nobodySignedIn(token.store)) {
    // Sent to whoever was signed in before: no ringing, and no more of them.
    await TrackingNotifications.clearAll();
    await token.drop(signedOut: () => nobodySignedIn(token.store));
    return;
  }
  final m = PushMessage.from(msg.data);
  switch (actionFor(m)) {
    case PushAction.buzzManager || PushAction.buzzSo:
      await TrackingNotifications.showBuzzer(
        title: m.title,
        body: m.body,
        payload: m.encode(),
      );
    case PushAction.stopBuzzer:
      final ringing = PushMessage.decode(
        await TrackingNotifications.buzzerPayload(),
      );
      if (ringing != null && ringing.alertId == m.alertId) {
        await TrackingNotifications.cancelBuzzer();
      }
    case PushAction.refreshConfig:
      // The running tracking service fetches it now; the app's profile is
      // read again on its next start.
      TrackingBus.refreshConfig();
    case PushAction.show:
      break; // shown by the system
  }
}

/// The ringing buzzer, if any (null when quiet).
final pushProvider = NotifierProvider<PushController, PushMessage?>(
  PushController.new,
);

class PushController extends Notifier<PushMessage?> {
  final _dedupe = PushDedupe();
  final _subs = <StreamSubscription<Object?>>[];
  String? _token;
  late final _phone = PushToken(
    store: ref.read(secureStoreProvider),
    // The registration token, like getToken in [_register].
    // ignore: deprecated_member_use
    delete: () => FirebaseMessaging.instance.deleteToken(),
  );
  late final _registration = PushRegistration(
    // ignore: deprecated_member_use
    getToken: () => _phone.take(FirebaseMessaging.instance.getToken),
    post: _send,
  );

  @override
  PushMessage? build() {
    if (!pushReady) return null;
    ref.onDispose(() {
      for (final s in _subs) {
        s.cancel();
      }
      _registration.stop();
    });
    final fm = FirebaseMessaging.instance;
    _subs
      ..add(FirebaseMessaging.onMessage.listen(_onForeground))
      ..add(FirebaseMessaging.onMessageOpenedApp.listen(_onOpened))
      // FCM registration tokens, what the server sends to (auth.md);
      // register()/onRegistered give an installation id instead.
      ..add(
        // ignore: deprecated_member_use
        fm.onTokenRefresh.listen((token) {
          // Not the one just registered: getToken reports it here too.
          if (token != _token && _signedIn) unawaited(_registration.start());
        }),
      )
      // Signed in or out without network: registering or the clean-up
      // works once it's back.
      ..add(
        Connectivity().onConnectivityChanged.listen((r) {
          if (r.contains(ConnectivityResult.none)) return;
          unawaited(_registration.retry());
          unawaited(_dropToken());
        }),
      );
    TrackingNotifications.onOtherOpen = (r) {
      final m = PushMessage.decode(r.payload);
      if (m != null) _onTapped(m);
    };
    ref.listen(sessionProvider, (prev, next) {
      if (next is SignedIn && prev is! SignedIn) unawaited(_register());
      if (next is SignedOut && prev is! SignedOut) {
        Future.microtask(_signedOut); // not while this is being built
      }
    }, fireImmediately: true);
    final steps = ref.read(beforeLogoutProvider)..add(unregister);
    ref.onDispose(() => steps.remove(unregister));
    Future.microtask(_startup);
    return null;
  }

  /// However the session ended (logged out, password changed elsewhere,
  /// deactivated): nothing of it rings, shows or arrives on this phone.
  Future<void> _signedOut() async {
    if (_nobody) _registration.stop(); // not a sign-in since
    _token = null;
    try {
      await _quiet();
      await TrackingNotifications.clearAll();
    } catch (e) {
      debugPrint('Notifications not cleared: $e');
    }
    await _dropToken();
  }

  Future<void> _dropToken() async {
    if (_nobody) {
      await _phone.drop(signedOut: () async => _nobody);
    }
  }

  bool get _signedIn => ref.read(sessionProvider) is SignedIn;

  /// Nobody is signed in. Not while the saved session is being restored:
  /// that user's alarm still rings.
  bool get _nobody => switch (ref.read(sessionProvider)) {
    SignedOut() || AwaitingTwoFactor() => true,
    SignedIn() || SessionRestoring() => false,
  };

  Future<void> _startup() async {
    await TrackingNotifications.init();
    await TrackingNotifications.plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            TrackingNotifications.generalChannel,
            'Notifications',
            description: 'Targets, announcements, approvals and alerts.',
            importance: Importance.high,
          ),
        );
    // Opened from a push the system showed, or from one of ours.
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) _onOpened(initial);
    final launch = await TrackingNotifications.plugin
        .getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      final m = PushMessage.decode(launch!.notificationResponse?.payload);
      if (m != null) _onTapped(m);
    }
    await syncBuzzer();
  }

  // ------------------------------------------------------------ the token

  Future<void> _register() async {
    try {
      await FirebaseMessaging.instance.requestPermission();
    } catch (e) {
      debugPrint('Push permission: $e'); // the token doesn't need it
    }
    if (_signedIn) await _registration.start();
  }

  /// The app was opened: register now if that hasn't worked yet.
  Future<void> retryRegistration() => _registration.retry();

  /// Throws when it didn't reach the server: [_registration] tries again.
  Future<void> _send(String token) async {
    if (!_signedIn) return;
    _token = token;
    try {
      await ref
          .read(apiClientProvider)
          .post<void>(
            '/devices',
            body: {
              'token': token,
              'platform': Platform.isIOS ? 'ios' : 'android',
            },
          );
      // Debug builds only: lets a developer send this phone a test push.
      if (kDebugMode) debugPrint('Push: registered, token $token');
    } finally {
      // Signed out meanwhile: this may have reached the server after the
      // sign-out's DELETE.
      if (_nobody) {
        await _phone.store.writePushRegistered(true);
        await _dropToken();
      }
    }
  }

  /// Sign-out: this phone stops getting the user's pushes (auth.md).
  Future<void> unregister() async {
    if (!pushReady) return;
    _registration.stop();
    try {
      final token =
          _token ??
          // ignore: deprecated_member_use
          await FirebaseMessaging.instance.getToken();
      if (token == null) return;
      await ref
          .read(apiClientProvider)
          .delete<void>('/devices/${Uri.encodeComponent(token)}')
          .timeout(const Duration(seconds: 5));
      await _phone.released();
    } catch (_) {
      // Signing out goes on; the phone deletes its token (_signedOut).
    }
    _token = null;
    await stop();
  }

  // ------------------------------------------------------------ arriving

  void _onForeground(RemoteMessage msg) {
    if (_nobody) {
      // Meant for the last user: the server still has this phone.
      unawaited(_dropToken());
      return;
    }
    final m = PushMessage.from(msg.data);
    if (!_dedupe.first(m)) return;
    ref.invalidate(unreadCountProvider);
    if (m.type.startsWith('field_alert')) {
      // An alert opened or closed: Home's "still open" cards are stale.
      ref.invalidate(soDashboardProvider);
      ref.invalidate(myOpenAlertsProvider);
      ref.invalidate(managementDashboardProvider);
    }
    // Decided on the web: a request on the screen shows it at once.
    if (m.type.startsWith('leave_')) leaveProviders.forEach(ref.invalidate);
    switch (actionFor(m)) {
      case PushAction.buzzManager || PushAction.buzzSo:
        _ring(m);
        unawaited(
          TrackingNotifications.showBuzzer(
            title: m.title,
            body: m.body,
            payload: m.encode(),
          ),
        );
      case PushAction.stopBuzzer:
        if (state?.alertId == m.alertId) unawaited(stop());
        unawaited(_showGeneral(m));
      case PushAction.refreshConfig:
        TrackingBus.refreshConfig();
        unawaited(
          ref.read(sessionProvider.notifier).reloadMe().catchError((_) {}),
        );
      case PushAction.show:
        unawaited(_showGeneral(m));
    }
  }

  Future<void> _showGeneral(PushMessage m) => TrackingNotifications.showGeneral(
    id: (m.notificationId ?? m.encode()).hashCode & 0x3fffffff,
    title: m.title,
    body: m.body,
    payload: m.encode(),
  );

  void _onOpened(RemoteMessage msg) => _onTapped(PushMessage.from(msg.data));

  // ------------------------------------------------------------ opening

  void _onTapped(PushMessage m) {
    if (_nobody) return;
    switch (actionFor(m)) {
      case PushAction.buzzManager || PushAction.buzzSo:
        _ring(m);
      case _:
        unawaited(_open(m));
    }
  }

  Future<void> _open(PushMessage m) async {
    final session = ref.read(sessionProvider);
    if (session is! SignedIn) return;
    final id = m.notificationId;
    if (id != null && id.isNotEmpty) {
      unawaited(
        ref
            .read(notificationsRepositoryProvider)
            .markRead(id)
            .then((_) => ref.invalidate(unreadCountProvider))
            .catchError((_) {}),
      );
    }
    final target = targetOf(
      m.asNotification(DateTime.now()),
      can: session.me.can,
      targets: (mo) => mo == null ? Routes.targets : Routes.targetsFor(mo),
      approvals: Routes.approvals,
      fieldAlert: Routes.fieldAlert,
      announcement: Routes.announcement,
      attendance: Routes.attendanceOn,
      user: Routes.user,
      leave: Routes.leaveRequest,
    );
    final router = ref.read(routerProvider);
    unawaited(
      router.push(switch (target) {
        OpenRoute(:final path) => path,
        ShowText() => Routes.notifications,
      }),
    );
  }

  // ------------------------------------------------------------ the alarm

  void _ring(PushMessage m) => state = m;

  /// Back in the app: ring if the buzzer is still in the shade (rung in
  /// the background), go quiet if it was answered or cleared elsewhere.
  Future<void> syncBuzzer() async {
    if (_nobody) return;
    final m = PushMessage.decode(await TrackingNotifications.buzzerPayload());
    if (m != null) {
      _ring(m);
    } else if (state != null) {
      await _quiet();
    }
  }

  Future<void> stop() async {
    await _quiet();
    await TrackingNotifications.cancelBuzzer();
  }

  /// No buzzer: the app goes back behind the lock screen (the buzzer's
  /// full-screen launch put it over it, see MainActivity).
  Future<void> _quiet() async {
    state = null;
    try {
      await const MethodChannel(
        'velora/device',
      ).invokeMethod<void>('setShowOverLock', false);
    } catch (_) {}
  }

  /// The answer: a manager acknowledges (stops the escalation); the SO
  /// answers their own alert. Throws when it couldn't be sent, and the
  /// alarm stays.
  Future<void> answer(String response) async {
    final m = state;
    final id = m?.alertId;
    if (m == null || id == null) return;
    if (actionFor(m) == PushAction.buzzSo) {
      await answerOwn(id, response);
      return;
    }
    await ref.read(fieldRepositoryProvider).acknowledge(id, null);
    _afterAnswer();
    await stop();
  }

  /// The SO answers one of their own alerts (`so-response`): from the
  /// buzzer, or from Home's list of open alerts once the buzzer is gone.
  /// A buzzer still ringing for it goes quiet. Throws when it couldn't be
  /// sent.
  Future<void> answerOwn(String alertId, String response) async {
    await ref
        .read(apiClientProvider)
        .post<void>(
          '/tracking/alerts/${Uri.encodeComponent(alertId)}/so-response',
          body: {
            'response': response,
            'respondedAt': DateTime.now().toUtc().toIso8601String(),
          },
        );
    _afterAnswer();
    if (state?.alertId == alertId) await stop();
  }

  /// The server sends no "resolved" push to whoever resolved it: Home's
  /// open alerts are re-read here.
  void _afterAnswer() {
    ref.invalidate(soDashboardProvider);
    ref.invalidate(myOpenAlertsProvider);
    ref.invalidate(managementDashboardProvider);
  }
}
