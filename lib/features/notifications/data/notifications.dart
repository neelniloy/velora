import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../auth/session_controller.dart';

/// One inbox item (`GET /notifications`, docs/api/notifications.md).
class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.data,
    required this.readAt,
    required this.createdAt,
  });

  final String id;
  final String type;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final DateTime? readAt;
  final DateTime createdAt;

  bool get unread => readAt == null;

  AppNotification read(DateTime at) => AppNotification(
    id: id,
    type: type,
    title: title,
    body: body,
    data: data,
    readAt: readAt ?? at,
    createdAt: createdAt,
  );

  /// `data` values may come as strings (push) or JSON types (inbox).
  String? str(String key) {
    final v = data[key];
    return v == null ? null : '$v';
  }

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: j['id'] as String,
    type: j['type'] as String? ?? '',
    title: j['title'] as String? ?? '',
    body: j['body'] as String? ?? '',
    data: (j['data'] as Map?)?.cast<String, dynamic>() ?? const {},
    readAt: DateTime.tryParse(j['readAt'] as String? ?? ''),
    createdAt: DateTime.parse(j['createdAt'] as String),
  );
}

/// Where tapping a notification goes, from its type and data.
sealed class NotificationTarget {
  const NotificationTarget();
}

class OpenRoute extends NotificationTarget {
  const OpenRoute(this.path);
  final String path;
}

/// No screen for it (yet, or not for this user): show the text.
class ShowText extends NotificationTarget {
  const ShowText();
}

/// [can] answers permission checks; [routes] builds the paths.
NotificationTarget targetOf(
  AppNotification n, {
  required bool Function(String permission) can,
  required String Function(String? month) targets,
  required String approvals,
  required String Function(String id) fieldAlert,
  required String Function(String id) announcement,
  String Function(String date)? attendance,
  String Function(String id)? user,
  String Function(String id)? leave,
}) {
  switch (n.type) {
    case 'target_assigned':
      return can('targets.view')
          ? OpenRoute(targets(n.str('month')))
          : const ShowText();
    case 'user_pending_approval':
      return can('users.approve') && can('users.view')
          ? OpenRoute(approvals)
          : const ShowText();
    case 'field_alert_buzzer':
    case 'field_alert_info':
    case 'field_alert_resolved':
      final id = n.str('alertId');
      return id != null && can('tracking.view')
          ? OpenRoute(fieldAlert(id))
          : const ShowText();
    case 'announcement':
      final id = n.str('announcementId');
      return id != null ? OpenRoute(announcement(id)) : const ShowText();
    case 'checkout_request_approved':
    case 'checkout_request_rejected':
      // The employee's own day: approved keeps their time, rejected sets
      // the admin's.
      final date = n.str('date');
      return date != null &&
              date.length >= 7 &&
              attendance != null &&
              can('attendance.self')
          ? OpenRoute(attendance(date))
          : const ShowText();
    case 'user_approved':
    case 'super_admin_created':
      final id = n.str('userId');
      return id != null && user != null && can('users.view')
          ? OpenRoute(user(id))
          : const ShowText();
    case 'leave_submitted':
    case 'leave_approved':
    case 'leave_rejected':
      final id = n.str('applicationId');
      final may = n.type == 'leave_submitted' ? 'leave.manage' : 'leave.apply';
      return id != null && leave != null && can(may)
          ? OpenRoute(leave(id))
          : const ShowText();
    default:
      // checkout_request_submitted: reviewing requests is on the web.
      return const ShowText();
  }
}

class NotificationsPage {
  const NotificationsPage(this.rows, this.total);
  final List<AppNotification> rows;
  final int total;
}

class NotificationsRepository {
  NotificationsRepository(this._api);
  final ApiClient _api;
  static const pageSize = 20;

  Future<NotificationsPage> page(int page, {bool unreadOnly = false}) async {
    final res = await _api.get<List<dynamic>>(
      '/notifications',
      query: {
        'page': page,
        'limit': pageSize,
        if (unreadOnly) 'unread': 'true',
      },
    );
    final rows = [
      for (final j in res.data) AppNotification.fromJson((j as Map).cast()),
    ];
    return NotificationsPage(
      rows,
      (res.meta?['total'] as num?)?.toInt() ?? rows.length,
    );
  }

  Future<int> unreadCount() async {
    final res = await _api.get<Map<String, dynamic>>(
      '/notifications/unread-count',
    );
    return (res.data['count'] as num?)?.toInt() ?? 0;
  }

  Future<void> markRead(String id) =>
      _api.post<Object?>('/notifications/$id/read');

  /// Returns how many were unread.
  Future<int> markAllRead() async {
    final res = await _api.post<Map<String, dynamic>>(
      '/notifications/read-all',
    );
    return (res.data['count'] as num?)?.toInt() ?? 0;
  }
}

final notificationsRepositoryProvider = Provider(
  (ref) => NotificationsRepository(ref.watch(apiClientProvider)),
);

/// The bell's count: read on start and on resume, and set again after
/// reading (never guessed).
final unreadCountProvider = FutureProvider<int>((ref) {
  ref.watch(currentUserIdProvider);
  return ref.read(notificationsRepositoryProvider).unreadCount();
});
