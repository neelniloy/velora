import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart' show DioMediaType, FormData, MultipartFile;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/saved.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart' show StatusTone;

export '../../../core/db/saved.dart' show Saved;

/// Leave (docs/api/leave.md, BR-13): own balances and requests. Reading
/// works from the last saved copy; applying, editing and cancelling need
/// the server.
class LeaveType {
  const LeaveType({
    required this.id,
    required this.name,
    required this.totalDays,
    this.requiresDocuments = false,
    this.documentsFromDays = 1,
    this.allowPastDates = false,
    this.description,
  });

  final String id;
  final String name;
  final int totalDays;
  final bool requiresDocuments;

  /// Documents are required only for leave at least this long.
  final int documentsFromDays;
  final bool allowPastDates;
  final String? description;

  bool documentsRequired(int days) =>
      requiresDocuments && days >= documentsFromDays;

  factory LeaveType.fromJson(Map<String, dynamic> j) => LeaveType(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    totalDays: _int(j['totalDays']),
    requiresDocuments: j['requiresDocuments'] == true,
    documentsFromDays: (j['documentsFromDays'] as num?)?.toInt() ?? 1,
    allowPastDates: j['allowPastDates'] == true,
    description: _text(j['description']),
  );
}

/// One type's days for one year.
class LeaveBalance {
  const LeaveBalance({
    required this.typeId,
    required this.typeName,
    required this.total,
    required this.used,
    required this.available,
    required this.pending,
  });

  final String typeId;
  final String typeName;

  /// Allowed plus carried forward.
  final int total;
  final int used;
  final int available;

  /// Days in requests still waiting. They don't hold days back.
  final int pending;

  factory LeaveBalance.fromJson(Map<String, dynamic> j) {
    final type = (j['leaveType'] as Map?) ?? const {};
    return LeaveBalance(
      typeId: type['id'] as String? ?? '',
      typeName: type['name'] as String? ?? '',
      total: _int(j['totalAllowed']) + _int(j['carryForward']),
      used: _int(j['used']),
      available: _int(j['available']),
      pending: _int(j['pending']),
    );
  }
}

enum LeaveStatus {
  pending('Waiting', StatusTone.warning),
  approved('Approved', StatusTone.success),
  rejected('Rejected', StatusTone.danger),
  cancelled('Cancelled', StatusTone.neutral);

  const LeaveStatus(this.label, this.tone);
  final String label;
  final StatusTone tone;

  static LeaveStatus parse(Object? s) =>
      values.where((v) => v.name == s).firstOrNull ?? pending;
}

class LeaveAttachment {
  const LeaveAttachment({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.size,
  });
  final String id;
  final String name;
  final String mimeType;
  final int size;

  factory LeaveAttachment.fromJson(Map<String, dynamic> j) => LeaveAttachment(
    id: j['id'] as String,
    name: _text(j['originalName']) ?? 'Document',
    mimeType: j['mimeType'] as String? ?? 'application/octet-stream',
    size: _int(j['size']),
  );
}

class LeaveApplication {
  const LeaveApplication({
    required this.id,
    required this.userId,
    required this.userName,
    required this.typeId,
    required this.typeName,
    required this.startDate,
    required this.endDate,
    required this.days,
    required this.year,
    required this.reason,
    required this.status,
    required this.createdAt,
    this.updatedAt,
    this.adminComment,
    this.decidedBy,
    this.decidedAt,
    this.cancelledAt,
    this.cancelReason,
    this.attachments = const [],
  });

  final String id;
  final String userId;
  final String userName;
  final String typeId;
  final String typeName;

  /// `YYYY-MM-DD`, both included.
  final String startDate;
  final String endDate;
  final int days;
  final int year;
  final String reason;
  final LeaveStatus status;
  final String? createdAt;
  final String? updatedAt;
  final String? adminComment;
  final String? decidedBy;
  final String? decidedAt;
  final String? cancelledAt;
  final String? cancelReason;
  final List<LeaveAttachment> attachments;

  Map<int, int> get daysByYear => startDate.isEmpty || endDate.isEmpty
      ? {year: days}
      : leaveDaysByYear(startDate, endDate);

  bool get canEdit => status == LeaveStatus.pending;

  /// Waiting, or approved and not started by [today] (BR-13.4).
  bool canCancel(String today) =>
      status == LeaveStatus.pending ||
      (status == LeaveStatus.approved && startDate.compareTo(today) > 0);

  factory LeaveApplication.fromJson(Map<String, dynamic> j) {
    final user = (j['user'] as Map?) ?? const {};
    final type = (j['leaveType'] as Map?) ?? const {};
    final by = j['decidedBy'];
    return LeaveApplication(
      id: j['id'] as String,
      userId: user['id'] as String? ?? '',
      userName: user['name'] as String? ?? '',
      typeId: type['id'] as String? ?? '',
      typeName: type['name'] as String? ?? '',
      startDate: j['startDate'] as String? ?? '',
      endDate: j['endDate'] as String? ?? '',
      days: _int(j['days']),
      year: _int(j['year']),
      reason: j['reason'] as String? ?? '',
      status: LeaveStatus.parse(j['status']),
      createdAt: j['createdAt'] as String?,
      updatedAt: j['updatedAt'] as String?,
      adminComment: _text(j['adminComment']),
      decidedBy: by is Map ? by['name'] as String? : null,
      decidedAt: j['decidedAt'] as String?,
      cancelledAt: j['cancelledAt'] as String?,
      cancelReason: _text(j['cancelReason']),
      attachments: [
        for (final a in (j['attachments'] as List? ?? const []))
          LeaveAttachment.fromJson((a as Map).cast()),
      ],
    );
  }
}

class LeaveStats {
  const LeaveStats({required this.pending, required this.upcoming});
  final int pending;

  /// Approved and not started yet.
  final int upcoming;

  factory LeaveStats.fromJson(Map<String, dynamic> j) =>
      LeaveStats(pending: _int(j['pending']), upcoming: _int(j['upcoming']));
}

class LeavePage {
  const LeavePage(this.rows, this.total);
  final List<LeaveApplication> rows;
  final int total;
}

int _int(Object? v) => (v as num?)?.toInt() ?? 0;

String? _text(Object? v) {
  final s = (v as String?)?.trim();
  return s == null || s.isEmpty ? null : s;
}

/// Calendar days from [start] to [end] (`YYYY-MM-DD`), both included:
/// weekends and holidays count (BR-13.3).
int leaveDays(String start, String end) =>
    DateTime.parse(
      '${end}T00:00:00Z',
    ).difference(DateTime.parse('${start}T00:00:00Z')).inDays +
    1;

/// The same days by calendar year: each counts against its own year's
/// balance (BR-13.3), so 30 Dec to 3 Jan is 2 + 3.
Map<int, int> leaveDaysByYear(String start, String end) {
  final first = int.parse(start.substring(0, 4));
  final last = int.parse(end.substring(0, 4));
  return {
    for (var y = first; y <= last; y++)
      y: leaveDays(
        y == first ? start : '$y-01-01',
        y == last ? end : '$y-12-31',
      ),
  };
}

String daysText(int n) => '$n day${n == 1 ? '' : 's'}';

// -------------------------------------------------------------- documents

const maxLeaveFiles = 5;
const maxLeaveFileBytes = 5 * 1024 * 1024;

const _mimeTypes = {
  'pdf': 'application/pdf',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
};

/// Null: a kind of file the server doesn't take.
String? leaveMimeType(String name) =>
    _mimeTypes[name.split('.').last.toLowerCase()];

List<String> get leaveFileExtensions => _mimeTypes.keys.toList();
List<String> get leaveFileMimeTypes => _mimeTypes.values.toSet().toList();

/// A file picked on this phone, not sent yet.
class LeaveFile {
  const LeaveFile({required this.path, required this.name, required this.size});
  final String path;
  final String name;
  final int size;

  /// Why the server would refuse it; null when it's fine.
  String? get problem => leaveMimeType(name) == null
      ? '$name can’t be sent. Use PDF, Word, JPEG, PNG or WebP.'
      : size > maxLeaveFileBytes
      ? '$name is over 5 MB. Each file must be 5 MB or less.'
      : null;
}

/// `820 KB`, `1.2 MB`.
String fileSize(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

class LeaveRepository {
  LeaveRepository(this._api, this._db);
  final ApiClient _api;
  final AppDatabase _db;

  static const pageSize = 20;

  /// Up to 25 MB of documents may go over a slow connection.
  static const _uploadTimeout = Duration(minutes: 3);

  static String _path(String id) =>
      '/leave/applications/${Uri.encodeComponent(id)}';

  /// Active types, live: the form can't be sent without the server anyway.
  Future<List<LeaveType>> types() async => [
    for (final j in (await _api.get<List<dynamic>>('/leave/types')).data)
      LeaveType.fromJson((j as Map).cast()),
  ];

  Future<Saved<List<LeaveBalance>>> balance(int year) => cachedFetch(
    _db,
    'leave.balance.$year',
    () async => (await _api.get<List<dynamic>>(
      '/leave/balance',
      query: {'year': year},
    )).data,
    (j) => [
      for (final b in j as List) LeaveBalance.fromJson((b as Map).cast()),
    ],
  );

  /// [year] is `YYYY` or `all`, here and in [mine].
  Future<Saved<LeaveStats>> stats(String year) => cachedFetch(
    _db,
    'leave.stats.$year',
    () async => (await _api.get<Map<String, dynamic>>(
      '/leave/applications/mine/stats',
      query: {'year': year},
    )).data,
    (j) => LeaveStats.fromJson((j as Map).cast()),
  );

  /// Newest applied first. Page 1 is kept for offline.
  Future<Saved<LeavePage>> mine(
    String year,
    LeaveStatus? status, {
    int page = 1,
  }) async {
    final s = status?.name ?? 'all';
    Future<Map<String, dynamic>> fetch() async {
      final res = await _api.get<List<dynamic>>(
        '/leave/applications/mine',
        query: {'year': year, 'status': s, 'page': page, 'limit': pageSize},
      );
      return {'rows': res.data, 'total': res.meta?['total']};
    }

    LeavePage parse(Object? j) {
      final m = (j as Map).cast<String, dynamic>();
      final rows = [
        for (final r in m['rows'] as List)
          LeaveApplication.fromJson((r as Map).cast()),
      ];
      return LeavePage(rows, (m['total'] as num?)?.toInt() ?? rows.length);
    }

    if (page > 1) return Saved(parse(await fetch()));
    return cachedFetch(_db, 'leave.mine.$year.$s', fetch, parse);
  }

  Future<Saved<LeaveApplication>> application(String id) => cachedFetch(
    _db,
    'leave.application.$id',
    () async => (await _api.get<Map<String, dynamic>>(_path(id))).data,
    (j) => LeaveApplication.fromJson((j as Map).cast()),
  );

  static Future<FormData> _form(
    Map<String, String> fields,
    List<LeaveFile> files,
  ) async {
    final form = FormData.fromMap(fields);
    for (final f in files) {
      form.files.add(
        MapEntry(
          'attachments',
          await MultipartFile.fromFile(
            f.path,
            filename: f.name,
            contentType: DioMediaType.parse(
              leaveMimeType(f.name) ?? 'application/octet-stream',
            ),
          ),
        ),
      );
    }
    return form;
  }

  Future<LeaveApplication> apply({
    required String typeId,
    required String startDate,
    required String endDate,
    required String reason,
    List<LeaveFile> files = const [],
  }) async => LeaveApplication.fromJson(
    (await _api.post<Map<String, dynamic>>(
      '/leave/applications',
      body: await _form({
        'leaveTypeId': typeId,
        'startDate': startDate,
        'endDate': endDate,
        'reason': reason,
      }, files),
      sendTimeout: _uploadTimeout,
    )).data,
  );

  /// Only what changed; [keepAttachmentIds] null keeps every document.
  Future<LeaveApplication> update(
    String id, {
    required Map<String, String> changes,
    List<String>? keepAttachmentIds,
    List<LeaveFile> files = const [],
  }) async => LeaveApplication.fromJson(
    (await _api.patch<Map<String, dynamic>>(
      _path(id),
      body: await _form({
        ...changes,
        if (keepAttachmentIds != null)
          'keepAttachmentIds': jsonEncode(keepAttachmentIds),
      }, files),
      sendTimeout: _uploadTimeout,
    )).data,
  );

  Future<LeaveApplication> cancel(String id, {String? reason}) async =>
      LeaveApplication.fromJson(
        (await _api.post<Map<String, dynamic>>(
          '${_path(id)}/cancel',
          body: {'reason': ?reason},
        )).data,
      );

  /// A document, saved to a temp file under its own name.
  Future<File> download(
    String applicationId,
    LeaveAttachment a, {
    Directory? dir,
  }) async {
    final bytes = await _api.bytes(
      '${_path(applicationId)}/attachments/${Uri.encodeComponent(a.id)}',
    );
    final base = dir ?? await getTemporaryDirectory();
    // The name is whatever someone's file was called: no path parts.
    final name = a.name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
    final file = File('${base.path}/leave/${a.id}/$name');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  // What was typed, kept until it has been sent.

  static String _draftKey(String? editId) => 'leave.draft.${editId ?? 'new'}';

  Future<Map<String, dynamic>?> draft(String? editId) async {
    final s = await _db.readMeta(_draftKey(editId));
    return s == null ? null : jsonDecode(s) as Map<String, dynamic>;
  }

  Future<void> saveDraft(String? editId, Map<String, dynamic>? draft) =>
      draft == null
      ? _db.deleteMeta(_draftKey(editId))
      : _db.writeMeta(_draftKey(editId), jsonEncode(draft));
}

final leaveRepositoryProvider = Provider(
  (ref) => LeaveRepository(
    ref.watch(apiClientProvider),
    ref.watch(databaseProvider),
  ),
);

final leaveTypesProvider = FutureProvider.autoDispose<List<LeaveType>>(
  (ref) => ref.watch(leaveRepositoryProvider).types(),
);

final leaveBalanceProvider = FutureProvider.autoDispose
    .family<Saved<List<LeaveBalance>>, int>(
      (ref, year) => ref.watch(leaveRepositoryProvider).balance(year),
    );

final leaveStatsProvider = FutureProvider.autoDispose
    .family<Saved<LeaveStats>, String>(
      (ref, year) => ref.watch(leaveRepositoryProvider).stats(year),
    );

typedef LeaveFilter = ({String year, LeaveStatus? status});

final leaveFirstPageProvider = FutureProvider.autoDispose
    .family<Saved<LeavePage>, LeaveFilter>(
      (ref, f) => ref.watch(leaveRepositoryProvider).mine(f.year, f.status),
    );

final leaveApplicationProvider = FutureProvider.autoDispose
    .family<Saved<LeaveApplication>, String>(
      (ref, id) => ref.watch(leaveRepositoryProvider).application(id),
    );

/// Everything a request shows up in. Read again after one was sent, changed
/// or cancelled here, or decided on the web (a push, or back in the app).
final leaveProviders = [
  leaveBalanceProvider,
  leaveStatsProvider,
  leaveFirstPageProvider,
  leaveApplicationProvider,
];

void refreshLeave(WidgetRef ref) => leaveProviders.forEach(ref.invalidate);
