import 'dart:io' show HttpDate;

/// How far the phone's clock is from the server's, from a response's
/// `Date` header (second precision; good enough for a 5-minute warning).
/// Positive: the phone is ahead. Null when the header is missing or bad.
Duration? skewFrom(String? dateHeader, DateTime phoneNow) {
  if (dateHeader == null) return null;
  try {
    return phoneNow.toUtc().difference(HttpDate.parse(dateHeader));
  } catch (_) {
    return null;
  }
}

/// The server rejects `clientCreatedAt` more than 10 minutes ahead
/// (BR-4.4); the docs ask for a warning past 5 minutes either way.
const clockWarnAfter = Duration(minutes: 5);

bool clockIsOff(Duration? skew) => skew != null && skew.abs() > clockWarnAfter;

/// "12 min ahead", "1 h 5 min behind".
String describeSkew(Duration skew) {
  final m = skew.abs().inMinutes;
  final h = m ~/ 60;
  final size = h == 0
      ? '$m min'
      : (m % 60 == 0 ? '$h h' : '$h h ${m % 60} min');
  return '$size ${skew.isNegative ? 'behind' : 'ahead'}';
}
