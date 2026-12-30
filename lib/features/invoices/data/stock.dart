import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import 'order_repository.dart' show unsentProvider;

/// What a distributor can still supply (docs/api/stock.md "App
/// implementation"): the figures last read, less this phone's unsent orders.
class AvailableStock {
  const AvailableStock(this._qty, this.readAt);
  final Map<String, int> _qty;
  final DateTime readAt;

  /// Never below 0. Null for a product the figures don't know (added
  /// since): the server decides then.
  int? of(String productId) => _qty[productId]?.clamp(0, 1 << 31);

  /// Null when this distributor's stock was never read. [editing] is an
  /// unsent order being changed: it doesn't count against itself.
  static AvailableStock? from(
    List<StockRow> saved,
    List<OutboxEntry> unsent,
    String distributorId, {
    String? editing,
  }) {
    if (saved.isEmpty) return null;
    final qty = {for (final s in saved) s.productId: s.qty};
    for (final o in unsent) {
      if (o.kind != 'invoice' || o.id == editing) continue;
      final body = jsonDecode(o.payload) as Map<String, dynamic>;
      if (body['distributorId'] != distributorId) continue;
      for (final i in (body['items'] as List).cast<Map<String, dynamic>>()) {
        final id = i['productId'] as String;
        final left = qty[id];
        if (left != null) qty[id] = left - (i['qty'] as num).toInt();
      }
    }
    return AvailableStock(qty, saved.first.readAt);
  }

  /// The same, read once from the phone's database right now.
  static Future<AvailableStock?> read(
    AppDatabase db,
    String distributorId, {
    String? editing,
  }) async => from(
    await _saved(db, distributorId).get(),
    await db.select(db.outbox).get(),
    distributorId,
    editing: editing,
  );
}

SimpleSelectStatement<$DistributorStockTable, StockRow> _saved(
  AppDatabase db,
  String distributorId,
) =>
    db.select(db.distributorStock)
      ..where((s) => s.distributorId.equals(distributorId));

final _savedStockProvider = StreamProvider.autoDispose
    .family<List<StockRow>, String>(
      (ref, id) => _saved(ref.watch(databaseProvider), id).watch(),
    );

/// Live: changes as orders are saved, sent and refused. No value while
/// loading; a null value when the stock was never read.
final availableStockProvider = Provider.autoDispose
    .family<
      AsyncValue<AvailableStock?>,
      ({String distributorId, String? editing})
    >((ref, q) {
      final unsent = ref.watch(unsentProvider);
      return ref
          .watch(_savedStockProvider(q.distributorId))
          .when(
            data: (saved) => unsent.hasValue
                ? AsyncData(
                    AvailableStock.from(
                      saved,
                      unsent.value!,
                      q.distributorId,
                      editing: q.editing,
                    ),
                  )
                : const AsyncLoading(),
            error: AsyncError.new,
            loading: AsyncLoading.new,
          );
    });

/// What the server found short when it refused [entry]; empty otherwise.
List<ShortProduct> shortProductsOf(OutboxEntry? entry) {
  final json = entry?.shortProducts;
  if (json == null) return const [];
  return (jsonDecode(json) as List)
      .map(ShortProduct.tryParse)
      .nonNulls
      .toList();
}
