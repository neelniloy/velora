import 'package:flutter/material.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';

/// Products an order asks more of than the distributor holds.
class ShortProductsList extends StatelessWidget {
  const ShortProductsList(this.products, {super.key, this.color});
  final List<ShortProduct> products;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, p) in products.indexed) ...[
        if (i > 0) const SizedBox(height: Space.x2),
        Text(p.productName, style: AppText.label.copyWith(color: color)),
        Text(
          '${p.available <= 0 ? 'None' : fmt.number(p.available)} available'
          ' · ${fmt.number(p.requested)} ordered',
          style: AppText.caption.copyWith(
            color: color,
            fontFeatures: AppText.tabular,
          ),
        ),
      ],
    ],
  );
}

/// A synced invoice the distributor couldn't fully cover (BR-12.4).
const shortStockPill = StatusPill(
  label: 'Short stock',
  tone: StatusTone.warning,
  icon: AppIcons.warning,
);
