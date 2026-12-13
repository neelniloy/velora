import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Keeps the ringing buzzer's push payload, so the app can show the alarm
/// screen for a buzzer still in the shade. A file, not memory: the push is
/// handled in a background isolate and read later by the app's own.
abstract class BuzzerStore {
  Future<void> write(String payload);
  Future<String?> read();
  Future<void> clear();
}

/// One small file in the app's private support folder.
class FileBuzzerStore implements BuzzerStore {
  FileBuzzerStore({this.name = 'buzzer.json'});
  final String name;

  Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/$name');

  /// Never throws: the alarm rings even if this fails.
  @override
  Future<void> write(String payload) async {
    try {
      await (await _file()).writeAsString(payload, flush: true);
    } catch (_) {}
  }

  @override
  Future<String?> read() async {
    try {
      final f = await _file();
      return await f.exists() ? await f.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> clear() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

/// In memory, for tests.
class MemoryBuzzerStore implements BuzzerStore {
  String? value;

  @override
  Future<void> write(String payload) async => value = payload;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> clear() async => value = null;
}
