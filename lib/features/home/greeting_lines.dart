import 'package:flutter/material.dart';

import '../../core/format/format.dart' as fmt;
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/company_brand.dart';
import '../auth/models/me.dart';

/// Who is signed in, in two lines over the full width: the greeting and
/// the date, then the person's name and their company's.
class GreetingLines extends StatelessWidget {
  const GreetingLines({super.key, required this.me, this.light = false});
  final Me me;

  /// White, for emerald backgrounds.
  final bool light;

  static (String, IconData) _greeting(DateTime now) => switch (now.hour) {
    < 12 => ('Good morning', AppIcons.morning),
    < 17 => ('Good afternoon', AppIcons.morning),
    < 20 => ('Good evening', AppIcons.evening),
    _ => ('Good night', AppIcons.night),
  };

  @override
  Widget build(BuildContext context) {
    final now = fmt.dhakaNow();
    final (greeting, icon) = _greeting(now);
    final company = me.company;
    final quiet = light ? const Color(0xB3FFFFFF) : AppColors.textTertiary;
    final small = AppText.caption.copyWith(color: quiet);
    return Semantics(
      header: true,
      label: '$greeting, ${me.firstName}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: quiet),
              const SizedBox(width: Space.x1),
              Expanded(
                child: Text(
                  greeting,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
              ),
              const SizedBox(width: Space.x2),
              Text(
                fmt.date(now),
                style: small.copyWith(fontFeatures: AppText.tabular),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (_, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                // The person's name first; the company gets what's left.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: box.maxWidth - Space.x3,
                  ),
                  child: Text(
                    me.firstName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.title.copyWith(
                      color: light ? AppColors.onPrimary : null,
                      fontSize: 24,
                      height: 1.25,
                    ),
                  ),
                ),
                const SizedBox(width: Space.x3),
                // Without a logo the name is at the top already.
                if (company != null && CompanyBrand.has(company.logoUrl))
                  Expanded(
                    child: Text(
                      company.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: AppText.label.copyWith(
                        color: light
                            ? AppColors.onPrimary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
