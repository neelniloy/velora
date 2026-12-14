import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';

/// `GET /products/:id` and every product write (docs/api/products.md),
/// for the admin screens. Money and percentages stay strings.
class AdminProduct {
  const AdminProduct({
    required this.id,
    required this.name,
    required this.brand,
    required this.sku,
    required this.unit,
    required this.categoryId,
    required this.categoryName,
    required this.mrp,
    required this.tpPctOverride,
    required this.dpPctOverride,
    required this.tpPct,
    required this.dpPct,
    required this.tp,
    required this.dp,
    required this.invoicePrice,
    required this.isActive,
  });

  final String id;
  final String name;
  final String? brand;
  final String? sku;
  final String unit;
  final String categoryId;
  final String categoryName;
  final String mrp;
  final String? tpPctOverride;
  final String? dpPctOverride;
  final String tpPct;
  final String dpPct;
  final String tp;
  final String dp;
  final String invoicePrice;
  final bool isActive;

  factory AdminProduct.fromJson(Map<String, dynamic> j) {
    final cat = (j['category'] as Map?) ?? const {};
    String? s(Object? v) => v == null ? null : '$v';
    return AdminProduct(
      id: j['id'] as String,
      name: j['name'] as String? ?? '',
      brand: j['brand'] as String?,
      sku: j['sku'] as String?,
      unit: j['unit'] as String? ?? '',
      categoryId: cat['id'] as String? ?? '',
      categoryName: cat['name'] as String? ?? '',
      mrp: s(j['mrp']) ?? '0.00',
      tpPctOverride: s(j['tpPctOverride']),
      dpPctOverride: s(j['dpPctOverride']),
      tpPct: s(j['tpPct']) ?? '0.00',
      dpPct: s(j['dpPct']) ?? '0.00',
      tp: s(j['tp']) ?? '0.00',
      dp: s(j['dp']) ?? '0.00',
      invoicePrice: s(j['invoicePrice']) ?? '0.00',
      isActive: j['isActive'] as bool? ?? true,
    );
  }
}

/// The global TP and DP percentages and which price invoices use
/// (`GET /settings/pricing`, `products.view`).
class PricingSettings {
  const PricingSettings(this.tpPct, this.dpPct, this.invoicePriceType);
  final String tpPct;
  final String dpPct;
  final String invoicePriceType;

  factory PricingSettings.fromJson(Map<String, dynamic> j) => PricingSettings(
    '${j['tpPct'] ?? '0.00'}',
    '${j['dpPct'] ?? '0.00'}',
    j['invoicePriceType'] as String? ?? 'TP',
  );
}

/// Create and edit products (`products.manage`). Online only: the
/// offline catalog is refreshed after each write.
class ProductAdminRepository {
  ProductAdminRepository(this._api);
  final ApiClient _api;

  Future<AdminProduct> get(String id) async => AdminProduct.fromJson(
    (await _api.get<Map<String, dynamic>>('/products/$id')).data,
  );

  /// `POST /products` with `categoryId, name, brand, sku, unit, mrp,
  /// tpPctOverride, dpPctOverride`.
  Future<AdminProduct> create(Map<String, Object?> body) async =>
      AdminProduct.fromJson(
        (await _api.post<Map<String, dynamic>>('/products', body: body)).data,
      );

  /// `PATCH /products/:id` with only the fields that changed; `null`
  /// clears `brand`, `sku` and the overrides.
  Future<AdminProduct> update(String id, Map<String, Object?> changes) async =>
      AdminProduct.fromJson(
        (await _api.patch<Map<String, dynamic>>(
          '/products/$id',
          body: changes,
        )).data,
      );

  /// Inactive products (the offline catalog keeps only active ones), by
  /// name. One page of 100.
  Future<List<AdminProduct>> inactive() async {
    final res = await _api.get<List<dynamic>>(
      '/products',
      query: {'isActive': false, 'sort': 'name', 'limit': 100},
    );
    return [
      for (final r in res.data)
        if (r is Map) AdminProduct.fromJson(r.cast()),
    ];
  }

  Future<PricingSettings> pricing() async => PricingSettings.fromJson(
    (await _api.get<Map<String, dynamic>>('/settings/pricing')).data,
  );
}

final productAdminRepositoryProvider = Provider(
  (ref) => ProductAdminRepository(ref.watch(apiClientProvider)),
);

final adminProductProvider = FutureProvider.autoDispose
    .family<AdminProduct, String>(
      (ref, id) => ref.watch(productAdminRepositoryProvider).get(id),
    );

final inactiveProductsProvider = FutureProvider.autoDispose<List<AdminProduct>>(
  (ref) => ref.watch(productAdminRepositoryProvider).inactive(),
);

final pricingSettingsProvider = FutureProvider.autoDispose<PricingSettings>(
  (ref) => ref.watch(productAdminRepositoryProvider).pricing(),
);
