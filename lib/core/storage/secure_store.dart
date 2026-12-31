import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

/// Keychain (iOS) / Keystore-backed storage (Android). Tokens live here and
/// nowhere else: never in plain storage, the local DB or logs (overview §6.9).
class SecureStore {
  SecureStore([FlutterSecureStorage? storage])
    : _s =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _s;

  static const _refreshToken = 'refresh_token';
  static const _accessToken = 'access_token';
  static const _accessTokenAt = 'access_token_at';
  static const _cachedMe = 'cached_me';
  static const _installId = 'install_id';
  static const _pushRegistered = 'push_registered';

  Future<String?> readRefreshToken() => _s.read(key: _refreshToken);
  Future<void> writeRefreshToken(String token) =>
      _s.write(key: _refreshToken, value: token);

  /// The current access token and when it was obtained. Kept so the
  /// tracking service (its own isolate) and the app share one session
  /// instead of each refreshing: a refresh token used twice ends it.
  Future<(String, DateTime)?> readAccessToken() async {
    final t = await _s.read(key: _accessToken);
    final at = int.tryParse(await _s.read(key: _accessTokenAt) ?? '');
    if (t == null || at == null) return null;
    return (t, DateTime.fromMillisecondsSinceEpoch(at, isUtc: true));
  }

  Future<void> writeAccessToken(String token, DateTime at) async {
    await _s.write(key: _accessToken, value: token);
    await _s.write(
      key: _accessTokenAt,
      value: '${at.toUtc().millisecondsSinceEpoch}',
    );
  }

  /// The last `/auth/me` JSON, so the app opens offline (field work never
  /// waits for the network). Holds no secrets.
  Future<String?> readCachedMe() => _s.read(key: _cachedMe);
  Future<void> writeCachedMe(String json) =>
      _s.write(key: _cachedMe, value: json);

  /// Whether the server may still send this phone pushes; null when never
  /// noted. Outlives the session: it's what is left to clean up after it.
  Future<bool?> readPushRegistered() async =>
      switch (await _s.read(key: _pushRegistered)) {
        'yes' => true,
        'no' => false,
        _ => null,
      };
  Future<void> writePushRegistered(bool registered) =>
      _s.write(key: _pushRegistered, value: registered ? 'yes' : 'no');

  /// Ends the local session. The install ID and [readPushRegistered] stay.
  Future<void> clearSession() async {
    await _s.delete(key: _refreshToken);
    await _s.delete(key: _accessToken);
    await _s.delete(key: _accessTokenAt);
    await _s.delete(key: _cachedMe);
  }

  /// A random ID for this installation, sent in the device headers.
  Future<String> installId() async {
    final existing = await _s.read(key: _installId);
    if (existing != null) return existing;
    final id = const Uuid().v4();
    await _s.write(key: _installId, value: id);
    return id;
  }
}
