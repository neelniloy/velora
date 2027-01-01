import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/network/api_exception.dart';
import 'package:velora/features/push/push_registration.dart';

void main() {
  late List<String> sent;
  late Object? problem;
  late String? token;
  late PushRegistration reg;

  setUp(() {
    sent = [];
    problem = null;
    token = 'token-1';
    reg = PushRegistration(
      getToken: () async => token,
      post: (t) async {
        sent.add(t);
        if (problem != null) throw problem!;
      },
    );
  });
  tearDown(() => reg.stop());

  const offline = ApiException(code: ApiException.network);

  test('every sign-in registers, also with the same token', () async {
    await reg.start();
    await reg.start();
    expect(sent, ['token-1', 'token-1']);
    expect(reg.pending, isFalse);
  });

  test('once registered, opening the app or a network change sends '
      'nothing', () async {
    await reg.start();
    await reg.retry();
    expect(sent, hasLength(1));
  });

  test('failed at sign-in: sent when the network is back, then never '
      'again', () async {
    problem = offline;
    await reg.start();
    expect(reg.pending, isTrue);
    problem = null;
    await reg.retry();
    await reg.retry();
    expect(sent, hasLength(2));
    expect(reg.pending, isFalse);
  });

  testWidgets('tried again by itself, further and further apart', (t) async {
    problem = offline;
    await reg.start();
    for (final wait in [
      ...PushRegistration.waits,
      PushRegistration.waits.last,
    ]) {
      final before = sent.length;
      await t.pump(wait - const Duration(seconds: 1));
      expect(sent, hasLength(before));
      await t.pump(const Duration(seconds: 1));
      expect(sent, hasLength(before + 1));
    }
    problem = null;
    await t.pump(PushRegistration.waits.last);
    final done = sent.length;
    await t.pump(const Duration(hours: 2));
    expect(sent, hasLength(done));
  });

  test('no token from Firebase yet: tried again', () async {
    token = null;
    await reg.start();
    expect(sent, isEmpty);
    expect(reg.pending, isTrue);
    token = 'token-2';
    await reg.retry();
    expect(sent, ['token-2']);
  });

  testWidgets('Firebase never answers: tried again', (t) async {
    var asked = 0;
    final r = PushRegistration(
      getToken: () =>
          ++asked == 1 ? Completer<String>().future : Future.value('token-1'),
      post: (t) async => sent.add(t),
    );
    unawaited(r.start());
    await t.pump(PushRegistration.tokenTimeout);
    await t.pump(PushRegistration.waits.first);
    expect(sent, ['token-1']);
    expect(r.pending, isFalse);
  });

  test('refused by the server: not repeated', () async {
    problem = const ApiException(code: 'VALIDATION_ERROR', statusCode: 400);
    await reg.start();
    await reg.retry();
    expect(sent, hasLength(1));
  });

  testWidgets('signed out: no more tries', (t) async {
    problem = offline;
    await reg.start();
    reg.stop();
    await reg.retry();
    await t.pump(const Duration(hours: 1));
    expect(sent, hasLength(1));
  });

  test('signed out while asking Firebase: nothing is sent', () async {
    final gate = Completer<String>();
    final r = PushRegistration(
      getToken: () => gate.future,
      post: (t) async => sent.add(t),
    );
    final going = r.start();
    r.stop();
    gate.complete('token-1');
    await going;
    expect(sent, isEmpty);
  });

  test('a retry waits for the call under way; a new sign-in does not, and '
      "the old call's failure leaves it alone", () async {
    final calls = <Completer<void>>[];
    final r = PushRegistration(
      getToken: () async => 'token-1',
      post: (_) {
        calls.add(Completer());
        return calls.last.future;
      },
    );
    final first = r.start();
    await pumpEventQueue();
    await r.retry();
    expect(calls, hasLength(1));
    final second = r.start();
    await pumpEventQueue();
    expect(calls, hasLength(2));
    calls[1].complete();
    await second;
    calls[0].completeError(offline);
    await first;
    expect(r.pending, isFalse);
  });
}
