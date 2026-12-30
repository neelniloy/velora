import 'package:flutter/material.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/qty_control.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../data/sale_products.dart';

/// Pick the products of a primary sale and how many of each. Every change
/// goes to [onChanged] at once, so Back keeps what was picked.
class SaleProductPicker extends StatefulWidget {
  const SaleProductPicker({
    super.key,
    required this.products,
    required this.qty,
    required this.onChanged,
  });

  final List<SaleProduct> products;
  final Map<String, int> qty;
  final void Function(String productId, int qty) onChanged;

  @override
  State<SaleProductPicker> createState() => _SaleProductPickerState();
}

class _SaleProductPickerState extends State<SaleProductPicker> {
  late final Map<String, int> _qty = {...widget.qty};
  String _search = '';

  void _set(SaleProduct p, int q) {
    if (q > 0 && !_qty.containsKey(p.id) && _qty.length >= maxSaleLines) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('One sale takes at most $maxSaleLines products.'),
          ),
        );
      return;
    }
    setState(() => q <= 0 ? _qty.remove(p.id) : _qty[p.id] = q);
    widget.onChanged(p.id, q);
  }

  @override
  Widget build(BuildContext context) {
    final s = _search.trim().toLowerCase();
    final shown = [
      for (final p in widget.products)
        if (s.isEmpty ||
            p.name.toLowerCase().contains(s) ||
            (p.sku?.toLowerCase().contains(s) ?? false))
          p,
    ];
    final n = _qty.length;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Products'),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x4,
                Space.x2,
                Space.x4,
                Space.x3,
              ),
              child: SearchPill(
                hint: 'Search products',
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(Space.x4),
                      child: Text(
                        widget.products.isEmpty
                            ? 'There are no active products.'
                            : 'Nothing matches.',
                        style: AppText.caption,
                      ),
                    )
                  : ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(
                        Space.x4,
                        0,
                        Space.x4,
                        Space.x4,
                      ),
                      itemCount: shown.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: Space.x3),
                      itemBuilder: (_, i) => SoftCard(
                        padding: const EdgeInsets.fromLTRB(
                          Space.x4,
                          Space.x3,
                          Space.x2,
                          Space.x3,
                        ),
                        child: SaleProductLine(
                          product: shown[i],
                          qty: _qty[shown[i].id] ?? 0,
                          onChanged: (q) => _set(shown[i], q),
                        ),
                      ),
                    ),
            ),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: Space.x4),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.x4,
                  Space.x2,
                  Space.x4,
                  0,
                ),
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size.fromHeight(56),
                  ),
                  child: Text(
                    n == 0
                        ? 'Done'
                        : 'Done · $n ${n == 1 ? 'product' : 'products'}',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One product with its DP, the company's stock (when the user may see it)
/// and the quantity. More than the company holds is only pointed out here:
/// the figure may be old, and the server decides.
class SaleProductLine extends StatelessWidget {
  const SaleProductLine({
    super.key,
    required this.product,
    required this.qty,
    required this.onChanged,
    this.error,
  });

  final SaleProduct product;
  final int qty;
  final ValueChanged<int> onChanged;

  /// What the server said about this line.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final stock = p.stock;
    final short = stock != null && qty > stock;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          p.name,
          style: AppText.bodyStrong.copyWith(fontSize: 14, height: 1.35),
        ),
        const SizedBox(height: 2),
        Text(
          [
            'DP ${fmt.money(p.dp)}',
            if (qty > 0) fmt.money(saleEstimate([(p, qty)])),
          ].join('  ·  '),
          style: AppText.caption.copyWith(fontFeatures: AppText.tabular),
        ),
        if (error != null || stock != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (error != null || short) ...[
                const Padding(
                  padding: EdgeInsets.only(top: 3),
                  child: Icon(
                    AppIcons.error,
                    size: 14,
                    color: AppColors.danger,
                  ),
                ),
                const SizedBox(width: Space.x1),
              ],
              Expanded(
                child: Text(
                  error ?? 'Company stock: ${fmt.number(stock)}',
                  style: AppText.caption.copyWith(
                    fontFeatures: AppText.tabular,
                    color: error != null || short ? AppColors.danger : null,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
    final control = QtyControl(
      name: p.name,
      qty: qty,
      onChanged: onChanged,
      max: maxSaleQty,
    );
    // Large text with the stepper showing: stepper under the name.
    if (qty > 0 && isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          details,
          const SizedBox(height: Space.x2),
          Align(alignment: Alignment.centerRight, child: control),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: details),
        const SizedBox(width: Space.x2),
        control,
      ],
    );
  }
}
