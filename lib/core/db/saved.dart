import 'dart:convert';

import '../network/api_exception.dart';
import 'app_database.dart';

/// A result and, when it came from the phone's saved copy, when that was.
class Saved<T> {
  const Saved(this.data, {this.savedAt});
  final T data;
  final DateTime? savedAt;
}

/// Live when it can; when the server can't be reached, the last copy saved
/// under [key] in `sync_meta`. Errors the server answered still throw.
Future<Saved<T>> cachedFetch<T>(
  AppDatabase db,
  String key,
  Future<Object?> Function() fetch,
  T Function(Object? json) parse,
) async {
  try {
    final json = await fetch();
    await db.writeMeta(
      key,
      jsonEncode({
        'at': DateTime.now().toUtc().toIso8601String(),
        'data': json,
      }),
    );
    return Saved(parse(json));
  } on ApiException catch (e) {
    if (!e.isRetryable) rethrow;
    final saved = await db.readMeta(key);
    if (saved == null) rethrow;
    final m = jsonDecode(saved) as Map<String, dynamic>;
    return Saved(parse(m['data']), savedAt: DateTime.parse(m['at'] as String));
  }
}
