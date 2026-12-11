import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

/// A lock shared by every isolate in the app's process: the app's own and
/// the tracking service's. Dart's file locks don't exclude isolates of one
/// process, but the name server's register-if-free is atomic across them.
abstract final class IsolateLock {
  /// Waits for [name], then returns the function that releases it. A holder
  /// that died without releasing (killed mid-call) is overtaken after
  /// [staleAfter].
  static Future<void Function()> acquire(
    String name, {
    Duration staleAfter = const Duration(seconds: 60),
  }) async {
    final port = ReceivePort();
    final give = DateTime.now().add(staleAfter);
    while (!IsolateNameServer.registerPortWithName(port.sendPort, name)) {
      if (DateTime.now().isAfter(give)) {
        IsolateNameServer.removePortNameMapping(name);
        continue;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    var released = false;
    return () {
      if (released) return;
      released = true;
      IsolateNameServer.removePortNameMapping(name);
      port.close();
    };
  }
}
