import 'dart:isolate';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:velora/features/tracking/service/tracking_bus.dart';

void main() {
  test(
    'refreshConfig asks the running service to fetch the settings',
    () async {
      final port = ReceivePort();
      IsolateNameServer.removePortNameMapping(TrackingBus.servicePort);
      IsolateNameServer.registerPortWithName(
        port.sendPort,
        TrackingBus.servicePort,
      );
      addTearDown(() {
        IsolateNameServer.removePortNameMapping(TrackingBus.servicePort);
        port.close();
      });

      expect(TrackingBus.refreshConfig(), isTrue);
      expect(await port.first, {'type': 'refreshConfig'});
    },
  );

  test('refreshConfig is safe with no service running', () {
    IsolateNameServer.removePortNameMapping(TrackingBus.servicePort);
    expect(TrackingBus.refreshConfig(), isFalse);
  });
}
