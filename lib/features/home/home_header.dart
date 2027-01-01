import 'package:flutter/material.dart';

import '../../core/format/format.dart' as fmt;
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/company_brand.dart';
import '../auth/models/me.dart';
import '../notifications/ui/notifications_screen.dart';

/// The top of a light Home: the company's logo and the bell, then who is
/// signed in, with the company's name under theirs.
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, required this.me});
  final Me me;

  (String, IconData) _greeting() {
    final h = fmt.dhakaNow().hour;
    if (h < 12) return ('Good morning', AppIcons.morning);
    if (h < 17) return ('Good afternoon', AppIcons.morning);
    if (h < 20) return ('Good evening', AppIcons.evening);
    return ('Good night', AppIcons.night);
  }

  String get _initials {
    final parts = me.name.trim().split(RegExp(r'\s+'));
    final a = parts.first.isNotEmpty ? parts.first[0] : '';
    final b = parts.length > 1 && parts.last.isNotEmpty ? parts.last[0] : '';
    return (a + b).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final (greeting, icon) = _greeting();
    final company = me.company;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (company != null) ...[
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: CompanyBrand(
                    name: company.name,
                    logoUrl: company.logoUrl,
                  ),
                ),
              ),
              const SizedBox(width: Space.x3),
              const NotificationBell(),
            ],
          ),
          const SizedBox(height: Space.x5),
        ],
        Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  _initials,
                  style: AppText.cardTitle.copyWith(
                    color: AppColors.onPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: Space.x3),
            Expanded(
              child: Semantics(
                header: true,
                label: '$greeting, ${me.firstName}',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 15, color: AppColors.textTertiary),
                        const SizedBox(width: Space.x1),
                        Flexible(
                          child: Text(
                            greeting,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(
                              color: AppColors.textTertiary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      me.firstName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.title.copyWith(fontSize: 24, height: 1.25),
                    ),
                    // Without a logo the name is at the top already.
                    if (company != null && CompanyBrand.has(company.logoUrl))
                      Text(
                        company.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.label.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (company == null) const NotificationBell(),
          ],
        ),
      ],
    );
  }
}
