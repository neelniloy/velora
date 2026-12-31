import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/config/env.dart';
import 'package:velora/features/users/data/edit_user.dart';

/// The server's final address (M-10): what a build without `--dart-define`
/// talks to.
void main() {
  test('API, photos and error reports go to veloraglobal.com.bd', () {
    expect(Env.apiBaseUrl, 'https://api.veloraglobal.com.bd/api/v1');
    expect(
      avatarAddress('/avatars/a.webp'),
      'https://api.veloraglobal.com.bd/api/v1/avatars/a.webp',
    );
    final dsn = Uri.parse(Env.sentryDsn);
    expect(dsn.host, 'errors.veloraglobal.com.bd');
    expect(dsn.userInfo, 'f14b64d1b517452f90759b152d02433f');
    expect(dsn.path, '/3');
  });
}
