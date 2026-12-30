import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money_math.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';

/// A product on the primary sale form: its DP now, and what the company
/// holds ([stock] null for anyone who may not see it).
class SaleProduct {
  const SaleProduct({
    required this.id,
    required this.name,
    required this.sku,
    required this.unit,
    required this.dp,
    this.stock,
  });

  final String id;
  final String name;
  final String? sku;
  final String unit;
  final String dp;
  final int? stock;
}

/// The most one line takes (docs/api/primary-sales-collections.md).
const maxSaleQty = 1000000;

/// The most lines one primary sale takes.
const maxSaleLines = 200;

/// Active products at DP (`GET /products`: the offline catalog holds only
/// the invoice price) with the company's stock (`GET /stock/company`,
/// Admins only: a `403` leaves the figures out). Always live: a sale is
/// recorded online anyway.
final saleProductsProvider = FutureProvider.autoDispose<List<SaleProduct>>((
  ref,
) async {
  final api = ref.watch(apiClientProvider);
  final res = await Future.wait<Object?>([_products(api), _companyStock(api)]);
  final products = res[0] as List<Map<String, dynamic>>;
  final stock = res[1] as Map<String, int>?;
  return [
    for (final p in products)
      if (p['isActive'] != false)
        SaleProduct(
          id: p['id'] as String,
          name: p['name'] as String? ?? '',
          sku: p['sku'] as String?,
          unit: p['unit'] as String? ?? '',
          dp: p['dp'] as String? ?? '0.00',
          stock: stock == null ? null : stock[p['id']] ?? 0,
        ),
  ]..sort((a, b) => a.name.compareTo(b.name));
});

Future<List<Map<String, dynamic>>> _products(ApiClient api) async =>
    (await api.get<List<dynamic>>(
      '/products',
      query: {'isActive': true, 'limit': 0},
    )).data.cast<Map<String, dynamic>>();

Future<Map<String, int>?> _companyStock(ApiClient api) async {
  try {
    final res = await api.get<List<dynamic>>(
      '/stock/company',
      query: {'limit': 0},
    );
    return {
      for (final r in res.data.cast<Map<String, dynamic>>())
        (r['product'] as Map)['id'] as String: (r['qty'] as num).toInt(),
    };
  } on ApiException catch (e) {
    if (e.statusCode == 403) return null;
    rethrow;
  }
}

/// What the picked products come to at today's DP, for show: the server
/// prices the sale when it's recorded.
String saleEstimate(Iterable<(SaleProduct, int)> lines) => fromPaisa(
  lines.fold(0, (sum, line) => sum + toPaisa(line.$1.dp) * line.$2),
);
