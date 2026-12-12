import 'dart:convert';

import 'package:dio/dio.dart' show DioMediaType, FormData, MultipartFile;
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/location/quick_fix.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import 'attendance_models.dart';

/// Check-in, check-out, breaks and missed check-outs
/// (docs/api/attendance.md), sent at the tap. Plus the history.
class AttendanceRepository {
  AttendanceRepository(this._db, this._api);

  final AppDatabase _db;
  final ApiClient _api;

  /// Sends a check-in or check-out now (docs/api/attendance.md: online
  /// only, the server stamps its own time). [id] is made once per tap: a
  /// retry after a lost answer sends the same one and gets the stored day.
  /// [selfie] may be null only for Admin and Super Admin.
  Future<AttendanceDay> sendMark({
    required String id,
    required MarkKind kind,
    required GpsFix fix,
    String? selfie,
    String? notes,
  }) async {
    fmt.initFormats();
    final form = FormData.fromMap({
      'id': id,
      'date': fmt.apiDate(DateTime.now()),
      'lat': '${fix.lat}',
      'lng': '${fix.lng}',
      'accuracyM': '${fix.accuracyM}',
      'isMocked': '${fix.isMocked}',
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      if (selfie != null)
        'selfie': await MultipartFile.fromFile(
          selfie,
          filename: 'selfie.jpg',
          contentType: DioMediaType('image', 'jpeg'),
        ),
    });
    final res = await _api.post<Map<String, dynamic>>(
      kind == MarkKind.checkIn
          ? '/attendance/check-in'
          : '/attendance/check-out',
      body: form,
    );
    return AttendanceDay.fromJson(res.data);
  }

  /// Start or end a break today. Returns the day.
  Future<AttendanceDay> breakNow({required bool start}) async {
    fmt.initFormats();
    final res = await _api.post<Map<String, dynamic>>(
      '/attendance/breaks/${start ? 'start' : 'end'}',
      body: {'date': fmt.apiDate(DateTime.now())},
    );
    return AttendanceDay.fromJson(res.data);
  }

  /// Explains a late (`late`) or early check-out (`early_check_out`) day.
  Future<AttendanceDay> reason(String date, String kind, String reason) async {
    final res = await _api.put<Map<String, dynamic>>(
      '/attendance/me/days/$date/reason',
      body: {'kind': kind, 'reason': reason.trim()},
    );
    return AttendanceDay.fromJson(res.data);
  }

  /// The missed check-out that blocks check-in (BR-11.9), or null.
  Future<AttendanceDay?> blocking() async {
    final res = await _api.get<Map<String, dynamic>>('/attendance/me/blocking');
    final day = res.data['day'];
    return day is Map ? AttendanceDay.fromJson(day.cast()) : null;
  }

  /// At most 3 one-tap reasons for the missed check-out form.
  Future<List<String>> checkoutSuggestions() async {
    final res = await _api.get<Map<String, dynamic>>(
      '/attendance/checkout-requests/suggestions',
    );
    return [for (final r in (res.data['reasons'] as List? ?? const [])) '$r'];
  }

  /// Fixes a missed check-out (applied at once, reviewed later).
  /// [checkOutTime] is `HH:mm` on the missed day.
  Future<void> requestCheckout({
    required String attendanceId,
    required String checkOutTime,
    required String reason,
  }) async {
    await _api.post<Map<String, dynamic>>(
      '/attendance/checkout-requests',
      body: {
        'attendanceId': attendanceId,
        'checkOutTime': checkOutTime,
        'reason': reason.trim(),
      },
    );
  }

  /// The typed missed check-out form, kept until it has been sent.
  Future<Map<String, dynamic>?> checkoutDraft(String attendanceId) async {
    final s = await _db.readMeta('attendance.checkoutDraft.$attendanceId');
    return s == null ? null : jsonDecode(s) as Map<String, dynamic>;
  }

  Future<void> saveCheckoutDraft(
    String attendanceId,
    Map<String, dynamic>? draft,
  ) => draft == null
      ? _db.deleteMeta('attendance.checkoutDraft.$attendanceId')
      : _db.writeMeta(
          'attendance.checkoutDraft.$attendanceId',
          jsonEncode(draft),
        );

  /// The user's days in [month] (`YYYY-MM`). Offline, the last copy saved.
  Future<({List<AttendanceDay> days, DateTime? savedAt})> month(
    String month,
  ) async {
    final key = 'attendance.me.$month';
    final dates = datesOfMonth(month);
    try {
      final res = await _api.get<List<dynamic>>(
        '/attendance/me',
        query: {'from': dates.first, 'to': dates.last, 'limit': 100},
      );
      await _db.writeMeta(
        key,
        jsonEncode({
          'at': DateTime.now().toUtc().toIso8601String(),
          'data': res.data,
        }),
      );
      return (days: _days(res.data), savedAt: null);
    } on ApiException catch (e) {
      if (!e.isRetryable) rethrow;
      final saved = await _db.readMeta(key);
      if (saved == null) rethrow;
      final m = jsonDecode(saved) as Map<String, dynamic>;
      return (
        days: _days(m['data'] as List),
        savedAt: DateTime.parse(m['at'] as String),
      );
    }
  }

  static List<AttendanceDay> _days(List<dynamic> rows) => [
    for (final r in rows) AttendanceDay.fromJson(r as Map<String, dynamic>),
  ];

  /// Working days for [year]; the default (Friday off) when it can't be
  /// read, e.g. without `attendance.view`.
  Future<WorkCalendar> calendar(int year) async {
    final key = 'attendance.calendar.$year';
    try {
      final res = await _api.get<Map<String, dynamic>>(
        '/settings/calendar',
        query: {'year': year},
      );
      await _db.writeMeta(key, jsonEncode(res.data));
      return WorkCalendar.fromJson(res.data);
    } catch (_) {
      final saved = await _db.readMeta(key);
      if (saved == null) return WorkCalendar.fallback;
      return WorkCalendar.fromJson(jsonDecode(saved) as Map<String, dynamic>);
    }
  }

  /// A selfie (`in` or `out`), in memory only.
  Future<Uint8List> selfie(String dayId, String which) async =>
      Uint8List.fromList(await _api.bytes('/attendance/$dayId/selfie/$which'));
}

final attendanceRepositoryProvider = Provider<AttendanceRepository>(
  (ref) => AttendanceRepository(
    ref.watch(databaseProvider),
    ref.watch(apiClientProvider),
  ),
);

/// The missed check-out that blocks check-in, checked at app start and
/// after a `409 MISSED_CHECKOUT_PENDING`. Null when nothing blocks or the
/// check couldn't be made (offline: check-in needs the server anyway).
final blockingDayProvider = FutureProvider.autoDispose<AttendanceDay?>((
  ref,
) async {
  try {
    return await ref.watch(attendanceRepositoryProvider).blocking();
  } on ApiException catch (e) {
    if (e.isRetryable || e.statusCode == 403) return null;
    rethrow;
  }
});

/// Check-ins and check-outs waiting on this phone, oldest first.
final pendingMarksProvider = StreamProvider.autoDispose<List<PendingMark>>((
  ref,
) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.outbox)
        ..where((o) => o.kind.isIn(['check_in', 'check_out']))
        ..orderBy([(o) => OrderingTerm.asc(o.createdAt)]))
      .watch()
      .map((rows) => rows.map(PendingMark.fromOutbox).nonNulls.toList());
});

final attendanceMonthProvider = FutureProvider.autoDispose
    .family<({List<AttendanceDay> days, DateTime? savedAt}), String>(
      (ref, month) => ref.watch(attendanceRepositoryProvider).month(month),
    );

final workCalendarProvider = FutureProvider.autoDispose
    .family<WorkCalendar, int>(
      (ref, year) => ref.watch(attendanceRepositoryProvider).calendar(year),
    );

final selfieProvider = FutureProvider.autoDispose
    .family<Uint8List, (String, String)>(
      (ref, k) => ref.watch(attendanceRepositoryProvider).selfie(k.$1, k.$2),
    );

/// Today, from this month's server days and the phone's unsent marks.
final todayAttendanceProvider =
    Provider.autoDispose<AsyncValue<TodayAttendance>>((ref) {
      final now = DateTime.now();
      final today = fmt.apiDate(now);
      final month = ref.watch(attendanceMonthProvider(fmt.apiMonth(now)));
      final pending = ref.watch(pendingMarksProvider).value ?? const [];
      AttendanceDay? day(List<AttendanceDay> ds) =>
          ds.where((d) => d.date == today).firstOrNull;
      return switch (month) {
        AsyncData(:final value) => AsyncData(
          todayAttendance(
            server: day(value.days),
            pending: pending,
            today: today,
          ),
        ),
        // Offline with nothing saved: the phone's own marks still count.
        AsyncError(:final error, :final stackTrace) =>
          pending.any((p) => p.date == today)
              ? AsyncData(
                  todayAttendance(server: null, pending: pending, today: today),
                )
              : AsyncError(error, stackTrace),
        _ => const AsyncLoading(),
      };
    });
