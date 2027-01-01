import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/company_brand.dart';
import '../auth/models/me.dart';
import '../notifications/ui/notifications_screen.dart';
import 'greeting_lines.dart';

/// The top of a light Home: the company's logo and the bell, then who is
/// signed in.
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, required this.me});
  final Me me;

  String get _initials {
    final parts = me.name.trim().split(RegExp(r'\s+'));
    final a = parts.first.isNotEmpty ? parts.first[0] : '';
    final b = parts.length > 1 && parts.last.isNotEmpty ? parts.last[0] : '';
    return (a + b).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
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
            Expanded(child: GreetingLines(me: me)),
            if (company == null) ...[
              const SizedBox(width: Space.x3),
              const NotificationBell(),
            ],
          ],
        ),
      ],
    );
  }
}
