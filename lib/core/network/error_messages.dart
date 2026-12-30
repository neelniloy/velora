import 'api_exception.dart';

/// The app's own wording for API error codes (docs/api/README.md "Common
/// error codes"; each module doc lists its own extras: add them here as
/// each screen is built). Say what happened and what to do next.
///
/// Since D-071 the server's `message` is written for users on every 4xx, so
/// a code that isn't listed here falls back to it. On 5xx the message is
/// always generic, so the app uses its own.
const _messages = <String, String>{
  // App-side (no response from the server)
  ApiException.network:
      'No internet connection. Check your connection and try again.',
  ApiException.timeout: 'The server took too long to answer. Try again.',

  // Sign-in and session
  'UNAUTHENTICATED': 'Your session has ended. Please sign in again.',
  'INVALID_CREDENTIALS': 'Wrong phone number or password.',
  'ACCOUNT_PENDING':
      'Your account is waiting for admin approval. Try again once it\'s approved.',
  'ACCOUNT_INACTIVE': 'Your account isn\'t active. Ask your admin to check it.',
  'TOO_MANY_ATTEMPTS':
      'Too many wrong attempts. Your account is locked for 15 minutes.',
  'PASSWORD_CHANGE_REQUIRED': 'Change your password to continue.',
  'TWO_FACTOR_SETUP_REQUIRED': 'Set up two-factor login to continue.',
  'INVALID_TWO_FACTOR_CODE':
      'That code isn\'t right or was already used. Check the app and try again.',
  'TWO_FACTOR_CHALLENGE_EXPIRED': 'That took too long. Please sign in again.',

  // General
  'FORBIDDEN': 'You don\'t have access to this.',
  'NOT_FOUND': 'This item no longer exists, or it isn\'t in your area.',
  'PAYLOAD_TOO_LARGE': 'That\'s too large to send. Try a smaller file.',

  // Offline sync (docs/mobile/offline-sync.md)
  'CLIENT_TIME_OUT_OF_RANGE':
      'Your phone\'s date or time is wrong, or this is more than 7 days old. '
      'Set your phone to automatic time.',
  'PRODUCT_INACTIVE':
      'A product in this invoice is no longer sold. Edit the invoice.',
  'DISTRIBUTOR_NOT_ASSIGNED':
      'You\'re no longer assigned to this distributor. Ask your admin.',
  'NO_SO_FOR_DISTRIBUTOR':
      'No Sales Officer under you serves this distributor.',
  'SO_AMBIGUOUS':
      'Several Sales Officers under you serve this distributor. Ask your admin.',
  'ORDER_TAKING_NOT_ALLOWED': 'Admins can\'t take orders.',

  // Attendance
  'ALREADY_CHECKED_IN': 'You\'ve already checked in today.',
  'ALREADY_CHECKED_OUT': 'You\'ve already checked out today.',
  'NOT_CHECKED_IN': 'You haven\'t checked in today.',
  'SELFIE_REQUIRED': 'Take a selfie to check in.',
  'INVALID_SELFIE': 'That photo didn\'t work. Take the selfie again.',
  'WEB_ATTENDANCE_NOT_ALLOWED': 'Check in from the app.',

  // Leave (docs/api/leave.md). LEAVE_INSUFFICIENT_BALANCE and
  // LEAVE_NOT_CANCELLABLE keep the server's text: it has the figures.
  'LEAVE_TYPE_INACTIVE': 'This leave type is no longer used. Pick another.',
  'LEAVE_PAST_DATE': 'This leave type can\'t start before today.',
  'LEAVE_OVERLAP':
      'You already have a waiting or approved request on one of these days.',
  'LEAVE_DOCUMENTS_REQUIRED': 'Add a document for this leave.',
  'INVALID_ATTACHMENT':
      'One of the files can\'t be used. Send PDF, Word, JPEG, PNG or WebP.',
  'LEAVE_NOT_PENDING':
      'This request was already decided or cancelled, so it can\'t be changed.',
  'LEAVE_SELF_DECISION': 'Someone else has to decide your own request.',
  'PAYROLL_MONTH_LOCKED':
      'The payslip for that month is closed. Ask the office to reopen it first.',
};

/// The sentence to show for [error].
String friendlyError(Object error) {
  if (error is ApiException) {
    if (error.code == 'TOO_MANY_REQUESTS') {
      final s = error.retryAfterSeconds;
      return s == null
          ? 'Too many attempts. Wait a minute and try again.'
          : 'Too many attempts. Try again in ${_wait(s)}.';
    }
    final own = _messages[error.code];
    if (own != null) return own;

    final status = error.statusCode;
    final msg = error.message;
    if (status != null &&
        status >= 400 &&
        status < 500 &&
        msg != null &&
        msg.trim().isNotEmpty) {
      return msg; // written for users (D-071)
    }
    if (status == 403) return _messages['FORBIDDEN']!;
    if (error.isRetryable) {
      return 'Something went wrong on our side. Try again in a moment.';
    }
  }
  return 'Something went wrong. Try again.';
}

String _wait(int seconds) {
  if (seconds < 60) return '$seconds seconds';
  final m = (seconds / 60).ceil();
  return m == 1 ? '1 minute' : '$m minutes';
}
