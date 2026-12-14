import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/format/format.dart' as fmt;
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../../invoices/data/order_repository.dart'
    show categoriesProvider, productsProvider;
import '../data/product_admin.dart' show AdminProduct;
import 'product_form_screen.dart';

/// The product price list, from the phone's offline catalog (synced from
/// `GET /products`, active products only): search by name, brand or SKU,
/// filter by category. Prices are the server's; nothing is calculated here.
/// With `products.manage`: add a product, tap one to edit it, and see the
/// inactive ones (product_form_screen.dart).
class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key});

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsState();
}

class _ProductsState extends ConsumerState<ProductsScreen> {
  final _searchText = TextEditingController();
  String _search = '';
  String? _categoryId;

  @override
  void dispose() {
    _searchText.dispose();
    super.dispose();
  }

  bool _matches(ProductRow p) {
    if (_categoryId != null && p.categoryId != _categoryId) return false;
    if (_search.isEmpty) return true;
    final s = _search.toLowerCase();
    return [
      p.name,
      p.brand,
      p.sku,
    ].whereType<String>().any((t) => t.toLowerCase().contains(s));
  }

  Future<void> _refresh() async {
    try {
      await ref.read(syncEngineProvider).refreshReference();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(productsProvider);
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final all = products.value ?? const <ProductRow>[];
    final count = <String?, int>{null: all.length};
    for (final p in all) {
      count[p.categoryId] = (count[p.categoryId] ?? 0) + 1;
    }
    final shown = all.where(_matches).toList();
    final session = ref.watch(sessionProvider);
    final canManage = session is SignedIn && session.me.can('products.manage');

    Future<void> open(Widget screen) async {
      final saved = await Navigator.of(
        context,
      ).push(MaterialPageRoute<Object?>(builder: (_) => screen));
      if (saved is AdminProduct && context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('${saved.name} saved')));
      }
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(
              title: 'Products',
              trailing: canManage
                  ? CircleIconButton(
                      icon: AppIcons.plus,
                      tooltip: 'Add product',
                      onPressed: () => open(const ProductFormScreen()),
                    )
                  : null,
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: _refresh,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    MediaQuery.paddingOf(context).bottom + Space.x8,
                  ),
                  children: [
                    SearchPill(
                      hint: 'Name, brand or SKU',
                      controller: _searchText,
                      onChanged: (t) => setState(() => _search = t.trim()),
                    ),
                    const SizedBox(height: Space.x3),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (id, label) in [
                            (null, 'All'),
                            for (final c in categories)
                              if ((count[c.id] ?? 0) > 0) (c.id, c.name),
                          ]) ...[
                            PillChip(
                              label: label,
                              count: count[id] ?? 0,
                              selected: _categoryId == id,
                              onTap: () => setState(() => _categoryId = id),
                            ),
                            const SizedBox(width: Space.x2),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x3),
                    if (products.isLoading && all.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(Space.x12),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: AppColors.primary,
                          ),
                        ),
                      )
                    else if (shown.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: Space.x8),
                        child: Column(
                          children: [
                            Text(
                              all.isEmpty
                                  ? 'No products yet'
                                  : 'No products found',
                              style: AppText.bodyStrong,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: Space.x1),
                            Text(
                              all.isEmpty
                                  ? 'The price list loads when the phone is '
                                        'online. Pull down to try now.'
                                  : 'Nothing matches "$_search".',
                              style: AppText.caption,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      )
                    else
                      for (final p in shown) ...[
                        _ProductRow(
                          p: p,
                          onTap: canManage
                              ? () => open(ProductFormScreen(id: p.id))
                              : null,
                        ),
                        const SizedBox(height: Space.x2),
                      ],
                    if (canManage)
                      Center(
                        child: TextButton(
                          onPressed: () => open(const InactiveProductsScreen()),
                          child: const Text('See inactive products'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.p, this.onTap});
  final ProductRow p;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final sub = [
      p.brand,
      p.unit,
      p.sku,
    ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    return SoftCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, style: AppText.bodyStrong),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(sub, style: AppText.caption),
                ],
                Text(p.categoryName, style: AppText.caption),
              ],
            ),
          ),
          const SizedBox(width: Space.x3),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                fmt.money(p.invoicePrice),
                style: AppText.bodyStrong.copyWith(
                  fontFeatures: AppText.tabular,
                ),
              ),
              // Only when it differs (the server may sell at MRP).
              if (p.mrp != p.invoicePrice)
                Text(
                  'MRP ${fmt.money(p.mrp)}',
                  style: AppText.caption.copyWith(
                    fontFeatures: AppText.tabular,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
