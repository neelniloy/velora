import 'package:flutter/material.dart';

import '../../core/format/format.dart' as fmt;
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/company_brand.dart';
import '../auth/models/me.dart';
import '../notifications/ui/notifications_screen.dart';

/// The top of a light Home: the company, then the greeting and the bell.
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (me.company case final c?) ...[
          CompanyBrand(name: c.name, logoUrl: c.logoUrl),
          const SizedBox(height: Space.x3),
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
                  ],
                ),
              ),
            ),
            const NotificationBell(),
          ],
        ),
      ],
    );
  }
}
