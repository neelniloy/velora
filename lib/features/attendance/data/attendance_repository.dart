import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/location/quick_fix.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import '../../../core/sync/sync_engine.dart';
import 'attendance_models.dart';

/// Check-in and check-out (docs/api/attendance.md): saved on the phone with
/// the selfie first, then sent by the sync engine. Plus the history.
class AttendanceRepository {
  AttendanceRepository(this._db, this._api, this._engine);

  final AppDatabase _db;
  final ApiClient _api;
  final SyncEngine _engine;

  /// Queues a mark. [selfie] is the camera's file; it's moved into the
  /// app's own folder until it has been sent.
  Future<String> saveMark({
    required String userId,
    required MarkKind kind,
    required String selfie,
    required GpsFix fix,
    required DateTime recordedAt,
  }) async {
    final id = const Uuid().v4();
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/selfies',
    );
    await dir.create(recursive: true);
    final path = '${dir.path}/$id.jpg';
    await File(selfie).copy(path);
    unawaited(File(selfie).delete().catchError((_) => File(selfie)));

    await _db
        .into(_db.outbox)
        .insert(
          OutboxCompanion.insert(
            id: id,
            kind: kind.outboxKind,
            payload: jsonEncode({
              'id': id,
              'recordedAt': recordedAt.toUtc().toIso8601String(),
              'lat': fix.lat,
              'lng': fix.lng,
              'accuracyM': fix.accuracyM,
              'isMocked': fix.isMocked,
              'selfiePath': path,
            }),
            createdAt: DateTime.now(),
            userId: Value(userId),
          ),
        );
    // Tracking starts and stops from the screen (it may need to ask for
    // permissions): see startMark.
    unawaited(_engine.kick());
    return id;
  }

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
    ref.watch(syncEngineProvider),
  ),
);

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
