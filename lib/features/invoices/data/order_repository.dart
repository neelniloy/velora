import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/money_math.dart';
import '../../../core/location/quick_fix.dart';
import '../../../core/providers.dart';
import '../../../core/sync/sync_engine.dart';
import '../../tracking/service/tracking_bus.dart';

/// One line of an order being built: the cached product and a quantity.
class OrderLine {
  const OrderLine(this.product, this.qty);
  final ProductRow product;
  final int qty;

  int get estimatePaisa => toPaisa(product.invoicePrice) * qty;
}

/// Saves outlets and invoices on the phone first (outlets-invoices.md "App
/// implementation"): local row + outbox row in one transaction, then the
/// sync engine sends them when it can.
class OrderRepository {
  OrderRepository(this._db, this._engine);

  final AppDatabase _db;
  final SyncEngine _engine;
  static const _uuid = Uuid();

  /// Returns the new invoice's id. Never waits for the network or GPS.
  Future<String> saveInvoice({
    required String userId,
    required String distributorId,
    required String distributorName,
    required OutletRow outlet,
    required List<OrderLine> lines,
    String? note,
  }) async {
    final id = _uuid.v4();
    final createdAt = DateTime.now().toUtc();
    final cleanNote = note?.trim();
    final payload = {
      'id': id,
      'distributorId': distributorId,
      'outletId': outlet.id,
      'clientCreatedAt': createdAt.toIso8601String(),
      if (cleanNote != null && cleanNote.isNotEmpty) 'note': cleanNote,
      'items': [
        for (final l in lines) {'productId': l.product.id, 'qty': l.qty},
      ],
    };
    final estimate = lines.fold<int>(0, (s, l) => s + l.estimatePaisa);

    await _db.transaction(() async {
      await _db
          .into(_db.localInvoices)
          .insert(
            LocalInvoicesCompanion.insert(
              id: id,
              userId: userId,
              distributorId: distributorId,
              distributorName: distributorName,
              outletId: outlet.id,
              outletName: outlet.name,
              clientCreatedAt: createdAt,
              note: Value(
                cleanNote == null || cleanNote.isEmpty ? null : cleanNote,
              ),
              linesJson: jsonEncode([
                for (final l in lines)
                  {
                    'productId': l.product.id,
                    'name': l.product.name,
                    'unit': l.product.unit,
                    'price': l.product.invoicePrice,
                    'qty': l.qty,
                  },
              ]),
              itemCount: lines.length,
              total: fromPaisa(estimate),
            ),
          );
      await _db
          .into(_db.outbox)
          .insert(
            OutboxCompanion.insert(
              id: id,
              kind: 'invoice',
              payload: jsonEncode(payload),
              createdAt: DateTime.now(),
              userId: Value(userId),
            ),
          );
    });

    // Location is captured silently after saving (BR-4.10): no prompt, no
    // waiting. It's added to the payload if the row hasn't been sent yet;
    // the first send waits for this attempt (at most ~10 s).
    unawaited(_attachFix(id).whenComplete(() => unawaited(_engine.kick())));
    TrackingBus.activity(); // an invoice resets the inactivity timer (BR-7.2)
    return id;
  }

  Future<void> _attachFix(String id) async {
    final fix = await silentFix();
    if (fix == null) return;
    await _db.transaction(() async {
      final row =
          await (_db.select(_db.outbox)
                ..where((o) => o.id.equals(id) & o.status.equals('pending')))
              .getSingleOrNull();
      if (row == null) return;
      final body = jsonDecode(row.payload) as Map<String, dynamic>
        ..addAll(fix.toInvoiceJson());
      await (_db.update(_db.outbox)..where((o) => o.id.equals(id))).write(
        OutboxCompanion(payload: Value(jsonEncode(body))),
      );
    });
  }

  /// Adds an outlet for [distributorId], usable in an order right away.
  Future<OutletRow> addOutlet({
    required String userId,
    required String distributorId,
    required String name,
    String? ownerName,
    String? phone,
    String? address,
    GpsFix? fix,
  }) async {
    final id = _uuid.v4();
    String? clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    final row = OutletRow(
      id: id,
      distributorId: distributorId,
      name: name.trim(),
      ownerName: clean(ownerName),
      phone: clean(phone),
      address: clean(address),
      areaName: null,
      lat: fix?.lat,
      lng: fix?.lng,
      pendingSync: true,
    );
    final payload = {
      'id': id,
      'distributorId': distributorId,
      'name': row.name,
      if (row.ownerName != null) 'ownerName': row.ownerName,
      if (row.phone != null) 'phone': row.phone,
      if (row.address != null) 'address': row.address,
      if (fix != null) ...{'lat': fix.lat, 'lng': fix.lng},
    };
    await _db.transaction(() async {
      await _db.into(_db.outlets).insert(row);
      await _db
          .into(_db.outbox)
          .insert(
            OutboxCompanion.insert(
              id: id,
              kind: 'outlet',
              payload: jsonEncode(payload),
              createdAt: DateTime.now(),
              userId: Value(userId),
            ),
          );
    });
    unawaited(_engine.kick());
    TrackingBus.activity(); // so does a new outlet
    return row;
  }
}

final orderRepositoryProvider = Provider<OrderRepository>(
  (ref) => OrderRepository(
    ref.watch(databaseProvider),
    ref.watch(syncEngineProvider),
  ),
);

// ------------------------------------------------------------ local queries

final categoriesProvider = StreamProvider.autoDispose<List<CategoryRow>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.categories)..orderBy([
        (c) => OrderingTerm.asc(c.sortOrder),
        (c) => OrderingTerm.asc(c.name),
      ]))
      .watch();
});

final productsProvider = StreamProvider.autoDispose<List<ProductRow>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.products,
  )..orderBy([(p) => OrderingTerm.asc(p.name)])).watch();
});

final outletsProvider = StreamProvider.autoDispose
    .family<List<OutletRow>, String>((ref, distributorId) {
      final db = ref.watch(databaseProvider);
      return (db.select(db.outlets)
            ..where((o) => o.distributorId.equals(distributorId))
            ..orderBy([(o) => OrderingTerm.asc(o.name)]))
          .watch();
    });

/// Unsent work for the "Needs attention" / outbox screen: invoices not yet
/// synced (pending or failed) and outlets added offline, with their outbox
/// state.
final unsentProvider = StreamProvider.autoDispose<List<OutboxEntry>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.outbox,
  )..orderBy([(o) => OrderingTerm.asc(o.createdAt)])).watch();
});

final localInvoicesProvider = StreamProvider.autoDispose<List<LocalInvoiceRow>>(
  (ref) {
    final db = ref.watch(databaseProvider);
    return (db.select(
      db.localInvoices,
    )..orderBy([(i) => OrderingTerm.desc(i.clientCreatedAt)])).watch();
  },
);
