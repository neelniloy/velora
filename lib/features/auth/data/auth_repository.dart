import '../../../core/network/api_client.dart';
import '../models/me.dart';

/// Result of `POST /auth/login`: a session, or a two-factor challenge.
sealed class LoginResult {
  const LoginResult();
}

class LoginSession extends LoginResult {
  const LoginSession(this.me);
  final Me me;
}

class LoginChallenge extends LoginResult {
  const LoginChallenge(this.challengeToken, this.expiresAt);

  /// Single use; kept in memory only.
  final String challengeToken;
  final DateTime expiresAt;
}

class TwoFactorSetup {
  const TwoFactorSetup(this.secret, this.otpauthUri, this.qrPngDataUrl);
  final String secret;
  final String otpauthUri;
  final String qrPngDataUrl;
}

/// The auth endpoints (server docs: api/auth.md).
class AuthRepository {
  AuthRepository(this._api);
  final ApiClient _api;

  Future<LoginResult> login(String phone, String password) async {
    final r = await _api.post<Map<String, dynamic>>(
      '/auth/login',
      body: {'phone': phone, 'password': password},
    );
    final d = r.data;
    if (d['twoFactorRequired'] == true) {
      return LoginChallenge(
        d['challengeToken'] as String,
        DateTime.now().add(Duration(seconds: (d['expiresIn'] as num).toInt())),
      );
    }
    return LoginSession(await _acceptTokens(d));
  }

  /// Second login step: a 6-digit [code] or a [recoveryCode].
  Future<Me> verifyTwoFactor(
    String challengeToken, {
    String? code,
    String? recoveryCode,
  }) async {
    final r = await _api.post<Map<String, dynamic>>(
      '/auth/2fa/verify',
      body: {
        'challengeToken': challengeToken,
        'code': ?code,
        'recoveryCode': ?recoveryCode,
      },
    );
    return _acceptTokens(r.data);
  }

  Future<Me> _acceptTokens(Map<String, dynamic> d) async {
    await _api.setTokens(
      TokenPair(d['accessToken'] as String, d['refreshToken'] as String?),
    );
    return Me.fromJson((d['user'] as Map).cast());
  }

  Future<Me> me() async {
    final r = await _api.get<Map<String, dynamic>>('/auth/me');
    return Me.fromJson(r.data);
  }

  Future<void> changePassword(String current, String next) => _api.post<void>(
    '/auth/change-password',
    body: {'currentPassword': current, 'newPassword': next},
  );

  Future<TwoFactorSetup> startTwoFactorSetup() async {
    final r = await _api.post<Map<String, dynamic>>('/auth/2fa/setup');
    return TwoFactorSetup(
      r.data['secret'] as String,
      r.data['otpauthUri'] as String,
      r.data['qrCode'] as String,
    );
  }

  /// Turns two-factor on. Returns the recovery codes, shown once.
  Future<List<String>> enableTwoFactor(String code) async {
    final r = await _api.post<Map<String, dynamic>>(
      '/auth/2fa/enable',
      body: {'code': code},
    );
    return (r.data['recoveryCodes'] as List).cast<String>();
  }

  Future<void> skipTwoFactor() => _api.post<void>('/auth/2fa/skip');

  /// 10 new recovery codes, shown once; the old ones stop working.
  Future<List<String>> newRecoveryCodes(String code) async {
    final r = await _api.post<Map<String, dynamic>>(
      '/auth/2fa/recovery-codes',
      body: {'code': code},
    );
    return (r.data['recoveryCodes'] as List).cast<String>();
  }

  /// Only when two-factor isn't required of this user (else 403).
  Future<void> disableTwoFactor(String code) =>
      _api.post<void>('/auth/2fa/disable', body: {'code': code});

  /// Best effort: the local session ends even if this fails.
  /// TODO(push): call `DELETE /devices/:token` first, so this phone stops
  /// getting pushes (auth.md "POST /auth/logout"), once FCM is set up.
  Future<void> logout() async {
    try {
      await _api.post<void>('/auth/logout');
    } catch (_) {}
    await _api.clearTokens();
  }
}
