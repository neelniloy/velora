import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/providers.dart';
import '../../invoices/data/invoice_models.dart';
import '../../invoices/data/invoice_repository.dart';

/// Every outlet on this phone (the offline copy of the user's scope plus
/// ones added here and not synced yet), by name.
final allOutletsProvider = StreamProvider.autoDispose<List<OutletRow>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.outlets,
  )..orderBy([(o) => OrderingTerm.asc(o.name.lower())])).watch();
});

/// One outlet from the offline copy; null once it's gone (merged away).
final outletProvider = StreamProvider.autoDispose.family<OutletRow?, String>((
  ref,
  id,
) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.outlets,
  )..where((o) => o.id.equals(id))).watchSingleOrNull();
});

/// When the offline outlet list last heard from the server (its delta
/// `serverTime`), or null if it never has.
final outletsUpdatedAtProvider = FutureProvider.autoDispose<DateTime?>((
  ref,
) async {
  final v = await ref.watch(databaseProvider).readMeta('since.outlets');
  return v == null ? null : DateTime.tryParse(v);
});

/// The outlet's latest invoices from the server (any date), newest first.
final outletInvoicesProvider = FutureProvider.autoDispose
    .family<List<Invoice>, String>(
      (ref, outletId) =>
          ref.watch(invoiceRepositoryProvider).forOutlet(outletId),
    );

/// The Outlets tab's list: [distributorId] (null = all) and a search over
/// name, owner, phone, address and area.
List<OutletRow> filterOutlets(
  List<OutletRow> all, {
  String query = '',
  String? distributorId,
}) {
  final q = query.trim().toLowerCase();
  return [
    for (final o in all)
      if ((distributorId == null || o.distributorId == distributorId) &&
          (q.isEmpty ||
              o.name.toLowerCase().contains(q) ||
              (o.ownerName?.toLowerCase().contains(q) ?? false) ||
              (o.phone?.contains(q) ?? false) ||
              (o.address?.toLowerCase().contains(q) ?? false) ||
              (o.areaName?.toLowerCase().contains(q) ?? false)))
        o,
  ];
}
