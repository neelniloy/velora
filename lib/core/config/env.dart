/// Build-time configuration: the only place the server addresses live.
/// Each value can be overridden with `--dart-define` (see README).
abstract final class Env {
  /// The server's base host. It's a temporary address until the real domain
  /// arrives (Q-017): then change only this line, e.g. to `velora.com.bd`.
  static const _host = '200.97.182.142.sslip.io';

  /// API root including `/api/v1`. Demo data until launch.
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://api.$_host/api/v1',
  );

  /// Our self-hosted GlitchTip DSN (D-026, D-050). It's a public client key,
  /// not a secret. Pass `--dart-define=SENTRY_DSN=` (empty) to turn
  /// reporting off.
  static const sentryDsn = String.fromEnvironment(
    'SENTRY_DSN',
    defaultValue: 'https://f14b64d1b517452f90759b152d02433f@errors.$_host/3',
  );

  /// `production`, `staging` or `development`; tags error reports.
  static const environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'development',
  );
}
