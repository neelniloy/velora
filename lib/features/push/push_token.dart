import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../../core/storage/secure_store.dart';
import '../../firebase_options.dart';

/// Makes sure a signed-out phone gets no pushes. The server is told at
/// sign-out (`DELETE /devices/:token`), but that needs the network and a
/// session that still works. When it can't be told, the phone deletes its
/// own push token instead: whatever the server still sends to it then goes
/// nowhere. Deleting needs the network too, so it's tried until it works.
class PushToken {
  PushToken({required this.store, required this.delete});

  /// With the phone's own storage and Firebase, for any isolate.
  PushToken.device()
    : store = SecureStore(),
      delete = (() async {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
        // The registration token, what the server sends to.
        // ignore: deprecated_member_use
        await FirebaseMessaging.instance.deleteToken();
      });

  final SecureStore store;
  final Future<void> Function() delete;

  Future<void> _last = Future.value();

  /// One at a time: a new sign-in waits for a deletion under way, so it
  /// doesn't register a token that is about to go.
  Future<T> _inTurn<T>(Future<T> Function() work) {
    final r = _last.then((_) => work());
    _last = r.then<void>((_) {}, onError: (_) {});
    return r;
  }

  /// [get] a token to register, noting first that the server may know it.
  Future<String?> take(Future<String?> Function() get) => _inTurn(() async {
    await store.writePushRegistered(true);
    return get();
  });

  /// The server was told and has dropped this phone.
  Future<void> released() => store.writePushRegistered(false);

  /// Nobody is signed in: delete the token if the server may still have
  /// it. That's also assumed when nothing is noted (signed out in a version
  /// from before this). True when there is nothing left to do.
  Future<bool> drop({required Future<bool> Function() signedOut}) =>
      _inTurn(() async {
        try {
          if (!await signedOut()) return true;
          if (await store.readPushRegistered() == false) return true;
          await delete();
          await store.writePushRegistered(false);
          debugPrint('Push token deleted: nobody is signed in');
          return true;
        } catch (e) {
          debugPrint('Push token not deleted yet: $e');
          return false;
        }
      });
}

/// Whether nobody is signed in on this phone, for the isolates without the
/// app's session. False when it can't be read: a real alarm must ring.
Future<bool> nobodySignedIn(SecureStore store) async {
  try {
    return await store.readRefreshToken() == null;
  } catch (_) {
    return false;
  }
}
