import '../../../core/network/api_client.dart';

/// Is the SO still checked in? Asked by the tracking service itself, so a
/// check-out made elsewhere (a manager, another phone) ends tracking with
/// the app closed or in the background: location is never collected after
/// check-out (BR-7.1), and no push has to arrive for it.
class AttendanceCheck {
  AttendanceCheck(this._api, {required this.day, required DateTime startedAt})
    : _last = startedAt;

  final ApiClient _api;

  /// The Dhaka date being tracked.
  final String day;
  DateTime _last;

  static const every = Duration(minutes: 5);

  /// True when the server says the day is checked out, or has no check-in
  /// any more (an admin cleared it). Asks at most once per [every]. No
  /// answer, or no record of the day, is never a reason to stop.
  Future<bool> ended(DateTime now) async {
    if (now.difference(_last) < every) return false;
    _last = now;
    try {
      final r = await _api.get<List<dynamic>>(
        '/attendance/me',
        query: {'from': day, 'to': day, 'limit': 1},
      );
      return r.data.any(
        (d) =>
            d is Map &&
            d['date'] == day &&
            (d['checkOut'] != null || d['status'] == 'not_checked_in'),
      );
    } catch (_) {
      return false; // offline or refused: asked again next time
    }
  }
}
