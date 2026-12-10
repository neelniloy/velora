import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../config/env.dart';
import '../network/api_exception.dart';

/// Error reporting to our self-hosted GlitchTip (D-026, D-050).
///
/// Privacy rules from the server team. Each one is enforced here, not left
/// to callers:
/// - `sendDefaultPii` is off; the user is the ID only (no name, phone, email).
/// - No location, tokens or request/response bodies, ever.
/// - A failed API call carries its `X-Request-Id`, to find the server log.
abstract final class ErrorReporting {
  static bool get enabled => Env.sentryDsn.isNotEmpty;

  static void configure(SentryFlutterOptions o) {
    o.dsn = Env.sentryDsn;
    o.environment = Env.environment;
    o.sendDefaultPii = false;
    o.attachScreenshot = false;
    o.attachViewHierarchy = false;
    o.maxRequestBodySize = MaxRequestBodySize.never;
    o.beforeBreadcrumb = _scrubBreadcrumb;
    o.beforeSend = scrubEvent;
  }

  /// Sets the signed-in user for reports: the ID and nothing else.
  static void setUser(String? userId) => Sentry.configureScope(
    (s) => s.setUser(userId == null ? null : SentryUser(id: userId)),
  );

  @visibleForTesting
  static SentryEvent? scrubEvent(SentryEvent event, Hint hint) {
    final user = event.user;
    event.user = user?.id == null ? null : SentryUser(id: user!.id);
    // Request details may hold bodies, cookies or headers with tokens.
    event.request = null;

    final ex = event.throwable;
    if (ex is ApiException) {
      event.tags = {
        ...?event.tags,
        'api.code': ex.code,
        if (ex.statusCode != null) 'api.status': '${ex.statusCode}',
        if (ex.requestId != null) 'request_id': ex.requestId!,
      };
      event.contexts['api'] = {
        'request_id': ex.requestId,
        'method': ex.method,
        'path': ex.path, // no query string
        'status': ex.statusCode,
        'code': ex.code,
      };
    }
    return event;
  }

  static Breadcrumb? _scrubBreadcrumb(Breadcrumb? crumb, Hint hint) {
    if (crumb == null) return null;
    if (crumb.type == 'http') {
      // Method, path and status only: no query strings, headers or bodies.
      final d = crumb.data;
      crumb.data = {
        'method': d?['method'],
        'url': (d?['url'] as String?)?.split('?').first,
        'status_code': d?['status_code'],
      };
    }
    return crumb;
  }
}

/// Reports [e] when it's a server or contract fault (with its request ID),
/// then returns it for the caller to throw. Expected failures pass through.
ApiException reportApiFailure(ApiException e) {
  if (ErrorReporting.enabled && e.shouldReport) {
    Sentry.captureException(e);
  }
  return e;
}
