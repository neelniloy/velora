import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/network/api_exception.dart';

/// Tells the server this phone's push token (`POST /devices`), until it has
/// worked. The server forgets the phone when a session ends, so a sign-in
/// whose call fails would otherwise leave the user without alerts.
///
/// A failure is tried again after [waits] (the last one repeats), and at
/// once by [retry]: the network is back, or the app was opened.
class PushRegistration {
  PushRegistration({required this.getToken, required this.post});

  final Future<String?> Function() getToken;
  final Future<void> Function(String token) post;

  static const waits = [
    Duration(seconds: 15),
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];

  /// A call to Firebase that never answers must not block the next try.
  static const tokenTimeout = Duration(seconds: 30);

  /// The sign-in this is for; a new number makes older calls void.
  int _run = 0;
  bool _pending = false;
  bool _busy = false;
  int _failed = 0;
  Timer? _timer;

  /// Signed in, and the server doesn't have this phone yet.
  bool get pending => _pending;

  /// A new sign-in, or a new token: register, whatever was done before.
  Future<void> start() {
    stop();
    _pending = true;
    return _try();
  }

  /// Nothing to do when it's registered, or being registered.
  Future<void> retry() async {
    if (_pending && !_busy) await _try();
  }

  /// Signing out: no more tries.
  void stop() {
    _run++;
    _timer?.cancel();
    _timer = null;
    _pending = false;
    _busy = false;
    _failed = 0;
  }

  Future<void> _try() async {
    final run = _run;
    _busy = true;
    _timer?.cancel();
    _timer = null;
    var again = true;
    try {
      final token = await getToken().timeout(tokenTimeout);
      if (run != _run) return;
      if (token != null) {
        await post(token);
        again = false;
      }
    } on ApiException catch (e) {
      debugPrint('POST /devices: $e');
      // Refused by the server: the same call would be refused again.
      again = e.isRetryable;
    } catch (e) {
      debugPrint('Push token: $e');
    }
    if (run != _run) return;
    _busy = false;
    _pending = again;
    if (again) {
      final wait = waits[_failed < waits.length ? _failed : waits.length - 1];
      _failed++;
      _timer = Timer(wait, retry);
    }
  }
}
