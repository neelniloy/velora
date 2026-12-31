import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart' show DioMediaType, FormData, MultipartFile;
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../format/format.dart' as fmt;

import '../db/app_database.dart';
import '../network/api_client.dart';
import '../network/api_exception.dart';
import '../network/error_messages.dart';
import '../../features/tracking/data/tracking_upload.dart';
import 'reference_sync.dart';

/// Sends the outbox to the server (docs/mobile/offline-sync.md):
/// - one run at a time;
/// - check-ins before check-outs, then outlets before invoices, oldest
///   first;
/// - the record's UUID is never regenerated, so a resend can't duplicate;
/// - network trouble, 5xx or 429: stays pending, retried with backoff;
/// - a business error (4xx with a code): failed, shown in "Needs attention".
///
/// Runs when the user signs in, the network returns, the app comes to the
/// foreground, a record is saved, and on its retry timer. Only the signed-in
/// user's own rows are sent.
class SyncEngine {
  SyncEngine({required AppDatabase db, required ApiClient api})
    : _db = db,
      _api = api,
      reference = ReferenceSync(db, api),
      tracking = TrackingUploader(db, api);

  final AppDatabase _db;
  final ApiClient _api;
  final ReferenceSync reference;

  /// Field-tracking pings and alerts left on the phone (the tracking
  /// service sends them while it runs; this catches what it left behind).
  final TrackingUploader tracking;

  static const _order = [
    'check_in',
    'check_out',
    'outlet',
    'invoice',
    'alert',
    'alert_response',
  ];
  static const _paths = {
    'check_in': '/attendance/check-in',
    'check_out': '/attendance/check-out',
    'outlet': '/outlets',
    'invoice': '/invoices',
  };

  /// Kinds sent as multipart with the selfie file named in `selfiePath`.
  static const _attendance = {'check_in', 'check_out'};
  static const backoff = [
    Duration(seconds: 5),
    Duration(seconds: 30),
    Duration(minutes: 2),
    Duration(minutes: 10),
    Duration(minutes: 30),
  ];

  String? _userId;
  bool _running = false;
  bool _again = false;

  /// The row being sent now.
  String? _claimed;
  Timer? _retry;
  Timer? _refTimer;
  StreamSubscription<List<ConnectivityResult>>? _conn;

  /// Distributors whose stock is kept on the phone.
  List<String> _stockOf = const [];

  /// Distributors an order was sent to, or refused for, in this run.
  final Set<String> _stockMoved = {};

  /// More than this (a manager's whole area) and only the ones whose stock
  /// was opened before are kept fresh on their own.
  static const _maxStock = 10;

  /// Called when a session starts (or resumes). A different user than the
  /// last one on this phone gets a fresh catalog and outlet list.
  /// [stockOf]: the distributors this user takes orders for; empty when
  /// they may not see stock.
  Future<void> start(String userId, {List<String> stockOf = const []}) async {
    _stockOf = stockOf;
    if (_userId != userId) {
      _userId = userId;
      if (await _db.readMeta('owner') != userId) {
        await _db.clearReferenceData();
        await _db.writeMeta('owner', userId);
      }
      _conn ??= Connectivity().onConnectivityChanged.listen((r) {
        if (!r.contains(ConnectivityResult.none)) {
          unawaited(resumeSending());
          unawaited(refreshReference());
        }
      });
      _refTimer ??= Timer.periodic(
        const Duration(minutes: 30),
        (_) => unawaited(refreshReference()),
      );
    }
    unawaited(refreshReference());
    unawaited(resumeSending());
  }

  /// Tests: act for [userId] without the connectivity listener and timers.
  @visibleForTesting
  void debugSetUser(String userId, {List<String> stockOf = const []}) {
    _userId = userId;
    _stockOf = stockOf;
  }

  /// Tests: is a send still going on (and using the database)?
  @visibleForTesting
  bool get debugRunning => _running;

  void stop() {
    _userId = null;
    _retry?.cancel();
    _refTimer?.cancel();
    _refTimer = null;
    _conn?.cancel();
    _conn = null;
  }

  /// The user's distributors changed while signed in.
  void setStockOf(List<String> distributorIds) => _stockOf = distributorIds;

  /// Catalog, outlets and stock; failures (usually offline) are ignored
  /// here.
  Future<void> refreshReference() async {
    if (_userId == null) return;
    try {
      await reference.syncAll();
    } catch (_) {}
    var ids = _stockOf;
    if (ids.length > _maxStock) {
      final opened = await _savedStock();
      ids = ids.where(opened.contains).toList();
    }
    for (final id in ids) {
      if (!await refreshStock(id)) return;
    }
  }

  /// Reads [distributorId]'s stock again. False when it couldn't: the saved
  /// figures stay as they were.
  Future<bool> refreshStock(String distributorId) async {
    if (!_stockOf.contains(distributorId)) return false;
    try {
      await reference.stock(distributorId);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Set<String>> _savedStock() async {
    final id = _db.distributorStock.distributorId;
    final rows = await (_db.selectOnly(
      _db.distributorStock,
      distinct: true,
    )..addColumns([id])).get();
    return {for (final r in rows) r.read(id)!};
  }

  /// After a run: the server's figures replace the ones worked out here.
  Future<void> _refreshMovedStock() async {
    final ids = _stockMoved.toList();
    _stockMoved.clear();
    for (final id in ids) {
      if (_userId == null || !await refreshStock(id)) return;
    }
  }

  /// The network is back, or the app was opened again: what only waits
  /// because there was no network goes now, not when its retry time (up to
  /// 30 minutes) comes. Rows the server itself put off keep theirs.
  Future<void> resumeSending() async {
    final uid = _userId;
    if (uid == null) return;
    await (_db.update(_db.outbox)..where(
          (o) =>
              o.status.equals('pending') &
              o.userId.equals(uid) &
              o.lastErrorCode.isIn(const [
                ApiException.network,
                ApiException.timeout,
              ]),
        ))
        // From the start: the first try can come before the network is
        // really usable.
        .write(
          const OutboxCompanion(attempts: Value(0), nextAttemptAt: Value(null)),
        );
    await kick();
  }

  /// "Sync now": everything pending is due immediately.
  Future<void> syncNow() async {
    await (_db.update(_db.outbox)..where((o) => o.status.equals('pending')))
        .write(const OutboxCompanion(nextAttemptAt: Value(null)));
    await kick();
  }

  /// A failed row goes back in the queue (after the SO fixed the cause).
  Future<void> retry(String id) async {
    await _db.transaction(() async {
      await (_db.update(_db.outbox)..where((o) => o.id.equals(id))).write(
        const OutboxCompanion(
          status: Value('pending'),
          attempts: Value(0),
          nextAttemptAt: Value(null),
          lastErrorCode: Value(null),
          lastErrorMessage: Value(null),
          shortProducts: Value(null),
        ),
      );
      await (_db.update(
        _db.localInvoices,
      )..where((i) => i.id.equals(id))).write(
        const LocalInvoicesCompanion(
          syncStatus: Value('pending'),
          errorMessage: Value(null),
        ),
      );
    });
    await kick();
  }

  /// The SO chose to delete an unsent record. Returns false (and deletes
  /// nothing) if it is being sent at this moment.
  Future<bool> discard(String id) => _db.transaction(() async {
    final row = await (_db.select(
      _db.outbox,
    )..where((o) => o.id.equals(id))).getSingleOrNull();
    final n = await (_db.delete(
      _db.outbox,
    )..where((o) => o.id.equals(id) & o.status.isNotValue('sending'))).go();
    if (n == 0) return false;
    if (row != null) await _deleteSelfie(row);
    await (_db.delete(_db.localInvoices)..where((i) => i.id.equals(id))).go();
    await (_db.delete(
      _db.outlets,
    )..where((o) => o.id.equals(id) & o.pendingSync.equals(true))).go();
    return true;
  });

  /// The background job (app closed): one pass over what is due for
  /// [userId], with no listeners or timers. Rows are claimed one by one,
  /// so the app sending at the same moment can't send a row twice.
  ///
  /// With a [limit] (iOS gives the job about 30 s) the pass stops there: no
  /// new row is started, and the one being sent goes back in the queue. Its
  /// UUID makes the resend safe if the server already has it.
  Future<void> drainOnce(String userId, {Duration? limit}) async {
    _userId = userId;
    final pass = _pass(userId);
    try {
      await (limit == null ? pass : pass.timeout(limit));
    } on TimeoutException {
      _userId = null;
      final id = _claimed;
      if (id != null) await _unclaim(id);
    } finally {
      _userId = null;
    }
  }

  Future<void> _pass(String userId) async {
    await _drain();
    if (_userId == userId) await _sendTracking(userId);
  }

  Future<void> _unclaim(String id) =>
      (_db.update(_db.outbox)
            ..where((o) => o.id.equals(id) & o.status.equals('sending')))
          .write(const OutboxCompanion(status: Value('pending')));

  /// Whether [userId] has anything this engine sends that is due now:
  /// outbox rows, or field-tracking data still on the phone.
  Future<bool> hasDue(String userId, {DateTime? now}) async {
    if (await tracking.hasWaiting(userId)) return true;
    final at = now ?? DateTime.now();
    final rows =
        await (_db.select(_db.outbox)..where(
              (o) =>
                  o.status.equals('pending') &
                  o.userId.equals(userId) &
                  o.kind.isIn(_paths.keys),
            ))
            .get();
    return rows.any(
      (r) => r.nextAttemptAt == null || !r.nextAttemptAt!.isAfter(at),
    );
  }

  /// Drains what is due. Concurrent calls fold into one more pass.
  Future<void> kick() async {
    if (_userId == null) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _drain();
        // Inside the loop: a record saved meanwhile still gets its pass.
        final uid = _userId;
        if (uid != null) await _sendTracking(uid);
      } while (_again);
    } finally {
      _running = false;
      await _scheduleRetry();
    }
    await _refreshMovedStock();
  }

  /// Best effort: anything left waits for the next run.
  Future<void> _sendTracking(String userId) async {
    try {
      if (await tracking.hasWaiting(userId)) {
        await tracking.sendAll(userId: userId);
      }
    } catch (e) {
      debugPrint('sync: tracking: $e');
    }
  }

  Future<void> _drain() async {
    final uid = _userId;
    if (uid == null) return;
    final rows = await (_db.select(
      _db.outbox,
    )..where((o) => o.status.equals('pending') & o.userId.equals(uid))).get();
    final now = DateTime.now();
    final due =
        rows
            .where(
              (r) => r.nextAttemptAt == null || !r.nextAttemptAt!.isAfter(now),
            )
            .toList()
          ..sort((a, b) {
            final k = _rank(a.kind).compareTo(_rank(b.kind));
            return k != 0 ? k : a.createdAt.compareTo(b.createdAt);
          });

    // Outlets still waiting (or failed) hold back invoices that use them.
    final waitingOutlets =
        (await (_db.select(
                  _db.outbox,
                )..where((o) => o.kind.equals('outlet') & o.userId.equals(uid)))
                .get())
            .map((o) => o.id)
            .toSet();
    // A check-out waits for the check-in still on this phone.
    var checkInWaiting = await _hasCheckIn(uid);

    for (final row in due) {
      if (_userId != uid) return; // signed out mid-run
      final path = _paths[row.kind];
      if (path == null) continue; // alerts: sent by the tracking module
      final body = jsonDecode(row.payload) as Map<String, dynamic>;
      if (row.kind == 'invoice' && waitingOutlets.contains(body['outletId'])) {
        continue;
      }
      if (row.kind == 'check_out' && checkInWaiting) continue;

      // Claim it atomically: if the SO deleted it meanwhile, skip.
      _claimed = row.id;
      final claimed =
          await (_db.update(
                _db.outbox,
              )..where((o) => o.id.equals(row.id) & o.status.equals('pending')))
              .write(const OutboxCompanion(status: Value('sending')));
      if (claimed == 0) {
        _claimed = null;
        continue;
      }
      if (_userId != uid) return _unclaim(row.id); // stopped meanwhile
      try {
        final res = await _api.post<Map<String, dynamic>>(
          path,
          body: _attendance.contains(row.kind) ? await _multipart(body) : body,
        );
        await _onSent(row, res.data);
        if (row.kind == 'outlet') waitingOutlets.remove(row.id);
        if (row.kind == 'check_in') checkInWaiting = await _hasCheckIn(uid);
      } on ApiException catch (e) {
        final stop = await _onError(row, e);
        if (stop) return;
      } on PathNotFoundException {
        await _fail(
          row,
          'SELFIE_MISSING',
          'The selfie for this was lost. Delete it and do it again.',
        );
      } catch (e) {
        // Not an API error (bad payload, bug): park it where the SO sees it.
        await _fail(row, 'APP_ERROR', "This record couldn't be sent.");
        debugPrint('sync: ${row.kind} ${row.id}: $e');
      } finally {
        _claimed = null;
      }
    }
  }

  Future<void> _onSent(OutboxEntry row, Map<String, dynamic> data) =>
      _db.transaction(() async {
        switch (row.kind) {
          case 'invoice':
            await (_db.update(
              _db.localInvoices,
            )..where((i) => i.id.equals(row.id))).write(
              LocalInvoicesCompanion(
                syncStatus: const Value('synced'),
                invoiceNo: Value(data['invoiceNo'] as String?),
                total: Value(data['total'] as String),
                itemCount: Value((data['itemCount'] as num).toInt()),
                stockShort: Value(data['stockShort'] == true),
                errorMessage: const Value(null),
              ),
            );
            await _takeFromStock(row);
          case 'outlet':
            await _db
                .into(_db.outlets)
                .insertOnConflictUpdate(outletFromJson(data));
          case 'check_in' || 'check_out':
            await _deleteSelfie(row);
        }
        await (_db.delete(_db.outbox)..where((o) => o.id.equals(row.id))).go();
      });

  /// The order left the queue, so its quantities come off the saved stock:
  /// otherwise they'd seem to come back until the next refresh.
  Future<void> _takeFromStock(OutboxEntry row) async {
    final body = jsonDecode(row.payload) as Map<String, dynamic>;
    final distributorId = body['distributorId'] as String;
    _stockMoved.add(distributorId);
    final s = _db.distributorStock;
    for (final i in (body['items'] as List).cast<Map<String, dynamic>>()) {
      await (_db.update(s)..where(
            (t) =>
                t.distributorId.equals(distributorId) &
                t.productId.equals(i['productId'] as String),
          ))
          .write(
            DistributorStockCompanion.custom(
              qty: s.qty - Constant((i['qty'] as num).toInt()),
            ),
          );
    }
  }

  /// Returns true when the run should stop (we're offline or signed out).
  Future<bool> _onError(OutboxEntry row, ApiException e) async {
    final sessionTrouble =
        e.statusCode == 401 ||
        e.code == 'UNAUTHENTICATED' ||
        e.code == 'TOKEN_EXPIRED';
    if (e.isRetryable || sessionTrouble) {
      final n = row.attempts + 1;
      await (_db.update(_db.outbox)..where((o) => o.id.equals(row.id))).write(
        OutboxCompanion(
          status: const Value('pending'),
          attempts: Value(n),
          lastErrorCode: Value(e.code),
          nextAttemptAt: Value(
            DateTime.now().add(backoff[(n - 1).clamp(0, backoff.length - 1)]),
          ),
        ),
      );
      return sessionTrouble ||
          e.code == ApiException.network ||
          e.code == ApiException.timeout;
    }

    // Someone else owns this UUID (shouldn't happen): new id, send again.
    if (e.code == 'INVOICE_ID_CONFLICT' && row.kind == 'invoice') {
      await _reassignInvoiceId(row);
      _again = true;
      return false;
    }
    if (e.code == 'ATTENDANCE_ID_CONFLICT' && _attendance.contains(row.kind)) {
      await _reassignId(row);
      _again = true;
      return false;
    }

    // The day already has this mark (sent from elsewhere, or an earlier
    // copy): nothing left to send.
    if ((e.code == 'ALREADY_CHECKED_IN' && row.kind == 'check_in') ||
        (e.code == 'ALREADY_CHECKED_OUT' && row.kind == 'check_out')) {
      await _deleteSelfie(row);
      await (_db.delete(_db.outbox)..where((o) => o.id.equals(row.id))).go();
      return false;
    }

    // Only a changed order gets past this one. The phone's figures were
    // old: read them again after this run.
    if (e.code == 'STOCK_INSUFFICIENT' && row.kind == 'invoice') {
      _stockMoved.add(
        (jsonDecode(row.payload) as Map)['distributorId'] as String,
      );
      await _fail(
        row,
        e.code,
        "The distributor doesn't hold enough of this order. Edit it to lower "
        'the quantities, then it is sent again.',
        short: e.shortProducts,
      );
      return false;
    }

    // Which field the server refused, and why: without it a failed row
    // only says "Some fields are not valid" and can't be fixed.
    final fields = [
      for (final d in e.details)
        if (d.field.isNotEmpty) '${d.field}: ${d.message}' else d.message,
    ].where((f) => f.trim().isNotEmpty);
    await _fail(
      row,
      e.code,
      fields.isEmpty
          ? friendlyError(e)
          : '${friendlyError(e)} (${fields.join('; ')})',
    );
    return false;
  }

  Future<void> _fail(
    OutboxEntry row,
    String code,
    String message, {
    List<ShortProduct> short = const [],
  }) => _db.transaction(() async {
    await (_db.update(_db.outbox)..where((o) => o.id.equals(row.id))).write(
      OutboxCompanion(
        status: const Value('failed'),
        attempts: Value(row.attempts + 1),
        lastErrorCode: Value(code),
        lastErrorMessage: Value(message),
        shortProducts: Value(
          short.isEmpty
              ? null
              : jsonEncode([for (final p in short) p.toJson()]),
        ),
      ),
    );
    await (_db.update(
      _db.localInvoices,
    )..where((i) => i.id.equals(row.id))).write(
      LocalInvoicesCompanion(
        syncStatus: const Value('failed'),
        errorMessage: Value(message),
      ),
    );
  });

  Future<void> _reassignInvoiceId(OutboxEntry row) => _db.transaction(() async {
    final id = const Uuid().v4();
    final body = jsonDecode(row.payload) as Map<String, dynamic>..['id'] = id;
    await (_db.delete(_db.outbox)..where((o) => o.id.equals(row.id))).go();
    await _db
        .into(_db.outbox)
        .insert(
          row.copyWith(id: id, payload: jsonEncode(body), status: 'pending'),
        );
    await (_db.update(_db.localInvoices)..where((i) => i.id.equals(row.id)))
        .write(LocalInvoicesCompanion(id: Value(id)));
  });

  Future<void> _reassignId(OutboxEntry row) => _db.transaction(() async {
    final id = const Uuid().v4();
    final body = jsonDecode(row.payload) as Map<String, dynamic>..['id'] = id;
    await (_db.delete(_db.outbox)..where((o) => o.id.equals(row.id))).go();
    await _db
        .into(_db.outbox)
        .insert(
          row.copyWith(id: id, payload: jsonEncode(body), status: 'pending'),
        );
  });

  Future<bool> _hasCheckIn(String uid) async =>
      (await (_db.select(_db.outbox)
            ..where((o) => o.kind.equals('check_in') & o.userId.equals(uid))
            ..limit(1))
          .getSingleOrNull()) !=
      null;

  /// The check-in / check-out body as multipart, with the selfie file.
  static Future<FormData> _multipart(Map<String, dynamic> body) async {
    final path = body['selfiePath'] as String;
    if (!await File(path).exists()) {
      throw PathNotFoundException(path, const OSError());
    }
    fmt.initFormats(); // the Dhaka day below; a no-op once loaded
    return FormData.fromMap({
      for (final e in body.entries)
        if (e.key == 'recordedAt')
          // Marks saved before 12/12 carry microseconds.
          e.key: fmt.apiInstant(DateTime.parse(e.value as String))
        else if (e.key != 'selfiePath')
          e.key: '${e.value}',
      // The Dhaka day the mark belongs to: the server checks it since
      // 12/12 (`date: must be a valid ISO 8601 date string` without it).
      if (body['date'] == null && body['recordedAt'] is String)
        'date': fmt.apiDate(DateTime.parse(body['recordedAt'] as String)),
      'selfie': await MultipartFile.fromFile(
        path,
        filename: 'selfie.jpg',
        contentType: DioMediaType('image', 'jpeg'),
      ),
    });
  }

  static Future<void> _deleteSelfie(OutboxEntry row) async {
    if (!_attendance.contains(row.kind)) return;
    final path = (jsonDecode(row.payload) as Map)['selfiePath'] as String?;
    if (path == null) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }

  /// One timer for the earliest pending retry.
  Future<void> _scheduleRetry() async {
    _retry?.cancel();
    final uid = _userId;
    if (uid == null) return;
    final next =
        await (_db.select(_db.outbox)
              ..where(
                (o) =>
                    o.status.equals('pending') &
                    o.userId.equals(uid) &
                    o.nextAttemptAt.isNotNull(),
              )
              ..orderBy([(o) => OrderingTerm.asc(o.nextAttemptAt)])
              ..limit(1))
            .getSingleOrNull();
    if (next == null) return;
    final wait = next.nextAttemptAt!.difference(DateTime.now());
    _retry = Timer(
      wait.isNegative ? Duration.zero : wait,
      () => unawaited(kick()),
    );
  }

  static int _rank(String kind) {
    final i = _order.indexOf(kind);
    return i < 0 ? _order.length : i;
  }
}
