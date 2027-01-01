import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/company_brand.dart';
import '../../../core/widgets/velora_wordmark.dart';
import '../models/me.dart';

/// The company of the profile saved on this phone, if someone is signed in.
final _savedCompanyProvider = FutureProvider.autoDispose<CompanyRef?>((
  ref,
) async {
  final json = await ref.watch(secureStoreProvider).readCachedMe();
  return json == null
      ? null
      : CompanyRef.tryParse((jsonDecode(json) as Map)['company']);
});

/// Emerald, wordmark, a small spinner; text only after 3 s (design guide
/// §13.1). Shown while the saved session is restored, with the user's
/// company under the wordmark (unless it's Velora itself with no logo).
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  bool _slow = false;
  late final Timer _timer = Timer(
    const Duration(seconds: 3),
    () => setState(() => _slow = true),
  );

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final company = ref.watch(_savedCompanyProvider).value;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.primary,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const VeloraWordmark(height: 56, light: true),
              // Velora's own is the wordmark above.
              if (company != null && company.name != 'Velora') ...[
                const SizedBox(height: Space.x6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.x6),
                  child: CompanyBrand(
                    name: company.name,
                    logoUrl: company.logoUrl,
                    light: true,
                    alignment: Alignment.center,
                  ),
                ),
                if (CompanyBrand.has(company.logoUrl)) ...[
                  const SizedBox(height: Space.x2),
                  ExcludeSemantics(
                    child: Text(
                      company.name,
                      style: AppText.label.copyWith(color: AppColors.onPrimary),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: Space.x8),
              const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.onPrimary,
                ),
              ),
              const SizedBox(height: Space.x4),
              AnimatedOpacity(
                opacity: _slow ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Text(
                  'Signing you in…',
                  style: AppText.caption.copyWith(color: AppColors.onPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
