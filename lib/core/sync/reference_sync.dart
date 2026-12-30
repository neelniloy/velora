import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../network/api_client.dart';

/// Keeps the offline catalog and outlets current (offline-sync.md "Delta
/// sync for reference data"). The first run downloads everything; later
/// runs ask only for changes since the server's last `serverTime`, never the
/// phone's clock.
class ReferenceSync {
  ReferenceSync(this._db, this._api);

  final AppDatabase _db;
  final ApiClient _api;

  static const _kProducts = 'since.products';
  static const _kCategories = 'since.categories';
  static const _kOutlets = 'since.outlets';

  /// Each table separately, so one failure doesn't stop the others. Throws
  /// the first error after trying all three (callers usually ignore it).
  Future<void> syncAll() async {
    Object? first;
    for (final step in [categories, products, outlets]) {
      try {
        await step();
      } catch (e) {
        first ??= e;
      }
    }
    if (first != null) throw first;
  }

  Future<bool> get hasCatalog async =>
      (await _db.select(_db.products).get()).isNotEmpty;

  // `/categories` is one page already and rejects `limit` (400).
  Future<void> categories() =>
      _delta(_kCategories, '/categories', paged: false, (rows, full) async {
        await _db.batch((b) {
          if (full) b.deleteAll(_db.categories);
          for (final r in rows) {
            if (r['isActive'] == false) {
              b.deleteWhere(
                _db.categories,
                (c) => c.id.equals(r['id'] as String),
              );
            } else {
              b.insert(
                _db.categories,
                CategoriesCompanion.insert(
                  id: r['id'] as String,
                  name: r['name'] as String,
                  sortOrder: Value((r['sortOrder'] as num?)?.toInt() ?? 0),
                ),
                mode: InsertMode.insertOrReplace,
              );
            }
          }
        });
      });

  Future<void> products() => _delta(_kProducts, '/products', (
    rows,
    full,
  ) async {
    await _db.batch((b) {
      if (full) b.deleteAll(_db.products);
      for (final r in rows) {
        if (r['isActive'] == false) {
          b.deleteWhere(_db.products, (p) => p.id.equals(r['id'] as String));
        } else {
          final cat = r['category'] as Map<String, dynamic>;
          b.insert(
            _db.products,
            ProductsCompanion.insert(
              id: r['id'] as String,
              name: r['name'] as String,
              brand: Value(r['brand'] as String?),
              sku: Value(r['sku'] as String?),
              unit: r['unit'] as String,
              categoryId: cat['id'] as String,
              categoryName: cat['name'] as String,
              mrp: r['mrp'] as String,
              invoicePrice: r['invoicePrice'] as String,
            ),
            mode: InsertMode.insertOrReplace,
          );
        }
      }
    });
  });

  /// Outlets in scope. Rows added on this phone and not yet synced
  /// (`pendingSync`) are never touched here.
  Future<void> outlets() => _delta(_kOutlets, '/outlets', (rows, full) async {
    await _db.batch((b) {
      if (full) {
        b.deleteWhere(_db.outlets, (o) => o.pendingSync.equals(false));
      }
      for (final r in rows) {
        if (r['isActive'] == false) {
          b.deleteWhere(_db.outlets, (o) => o.id.equals(r['id'] as String));
        } else {
          b.insert(
            _db.outlets,
            outletFromJson(r),
            mode: InsertMode.insertOrReplace,
          );
        }
      }
    });
  });

  /// What [distributorId] holds now, every product in one answer
  /// (docs/api/stock.md "App implementation"). Replaces the saved figures.
  Future<void> stock(String distributorId) async {
    final res = await _api.get<List<dynamic>>(
      '/stock/distributors/$distributorId',
      query: {'limit': 0},
    );
    final readAt = DateTime.now();
    await _db.transaction(() async {
      await (_db.delete(
        _db.distributorStock,
      )..where((s) => s.distributorId.equals(distributorId))).go();
      await _db.batch(
        (b) => b.insertAll(_db.distributorStock, [
          for (final r in res.data.cast<Map<String, dynamic>>())
            DistributorStockCompanion.insert(
              distributorId: distributorId,
              productId: (r['product'] as Map)['id'] as String,
              qty: (r['qty'] as num).toInt(),
              readAt: readAt,
            ),
        ], mode: InsertMode.insertOrReplace),
      );
    });
  }

  Future<void> _delta(
    String key,
    String path,
    Future<void> Function(List<Map<String, dynamic>> rows, bool full) apply, {
    bool paged = true,
  }) async {
    final since = await _db.readMeta(key);
    final res = await _api.get<List<dynamic>>(
      path,
      query: {
        if (paged) 'limit': 0,
        if (since != null) ...{'updatedSince': since, 'includeInactive': true},
      },
    );
    await apply(res.data.cast<Map<String, dynamic>>(), since == null);
    final serverTime = res.meta?['serverTime'] as String?;
    if (serverTime != null) await _db.writeMeta(key, serverTime);
  }
}

/// Server outlet object → local row (also used after an outlet syncs).
OutletsCompanion outletFromJson(Map<String, dynamic> r) {
  final dist = r['distributor'] as Map<String, dynamic>;
  final area = r['area'] as Map<String, dynamic>?;
  return OutletsCompanion.insert(
    id: r['id'] as String,
    distributorId: dist['id'] as String,
    name: r['name'] as String,
    ownerName: Value(r['ownerName'] as String?),
    phone: Value(r['phone'] as String?),
    address: Value(r['address'] as String?),
    areaName: Value(area?['name'] as String?),
    lat: Value((r['lat'] as num?)?.toDouble()),
    lng: Value((r['lng'] as num?)?.toDouble()),
    pendingSync: const Value(false),
  );
}
