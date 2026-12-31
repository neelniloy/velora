import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/storage/secure_store.dart';
import 'package:velora/features/push/push_token.dart';

class _LockedStorage extends Fake implements FlutterSecureStorage {
  @override
  dynamic noSuchMethod(Invocation i) => throw PlatformException(code: 'locked');
}

void main() {
  late SecureStore store;
  late int deleted;
  late bool online;
  late PushToken phone;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    store = SecureStore();
    deleted = 0;
    online = true;
    phone = PushToken(
      store: store,
      delete: () async {
        if (!online) throw Exception('SERVICE_NOT_AVAILABLE');
        deleted++;
      },
    );
  });

  Future<bool> drop() => phone.drop(signedOut: () => nobodySignedIn(store));

  test('signed out without network: the token is deleted once it is back, '
      'and only once', () async {
    await phone.take(() async => 'token-1');
    await store.writeRefreshToken('r');
    online = false;
    await store.clearSession(); // the note outlives the session
    expect(await drop(), isFalse);
    expect(await store.readPushRegistered(), isTrue);

    online = true;
    expect(await drop(), isTrue);
    expect(await drop(), isTrue);
    expect(deleted, 1);
  });

  test('the server was told at sign-out: nothing left to delete', () async {
    await phone.take(() async => 'token-1');
    await phone.released();
    expect(await drop(), isTrue);
    expect(deleted, 0);
  });

  test('signed out in an older version, with nothing noted: deleted', () async {
    expect(await drop(), isTrue);
    expect(deleted, 1);
  });

  test('never while someone is signed in', () async {
    await phone.take(() async => 'token-1');
    await store.writeRefreshToken('r');
    expect(await drop(), isTrue);
    expect(deleted, 0);
    expect(await store.readPushRegistered(), isTrue);
  });

  test('a new sign-in waits for a deletion under way, then gets the new '
      'token', () async {
    final order = <String>[];
    final gate = Completer<void>();
    phone = PushToken(
      store: store,
      delete: () async {
        await gate.future;
        order.add('deleted');
      },
    );
    final dropping = drop();
    final token = phone.take(() async {
      order.add('taken');
      return 'token-2';
    });
    await pumpEventQueue();
    expect(order, isEmpty);
    gate.complete();
    expect(await token, 'token-2');
    await dropping;
    expect(order, ['deleted', 'taken']);
    expect(await store.readPushRegistered(), isTrue);
  });

  test(
    'a store that cannot be read counts as signed in: the alarm rings',
    () async {
      expect(await nobodySignedIn(store), isTrue);
      expect(await nobodySignedIn(SecureStore(_LockedStorage())), isFalse);
    },
  );
}
