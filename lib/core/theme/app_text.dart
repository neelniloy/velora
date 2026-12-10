import 'package:flutter/painting.dart';

import 'app_colors.dart';

/// Type scale from docs/design-guide.md §4. Poppins, with Hind Siliguri as
/// the fallback so the ৳ sign draws.
abstract final class AppText {
  static const fontFamily = 'Poppins';
  static const _fallback = ['HindSiliguri'];
  static const tabular = [FontFeature.tabularFigures()];

  static TextStyle _s(
    double size,
    double lineHeight,
    FontWeight weight, {
    double letterSpacingEm = 0,
    Color color = AppColors.fg,
  }) => TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: _fallback,
    fontSize: size,
    height: lineHeight / size,
    fontWeight: weight,
    letterSpacing: letterSpacingEm * size,
    color: color,
  );

  static final display = _s(28, 34, FontWeight.w600, letterSpacingEm: -0.02);
  static final title = _s(22, 28, FontWeight.w500, letterSpacingEm: -0.02);
  static final headline = _s(18, 24, FontWeight.w500, letterSpacingEm: -0.01);
  static final cardTitle = _s(16, 22, FontWeight.w500);
  static final body = _s(15, 22, FontWeight.w400, color: AppColors.text);
  static final bodyStrong = _s(15, 22, FontWeight.w500);
  static final label = _s(13, 18, FontWeight.w500, color: AppColors.textLabel);
  static final caption = _s(13, 18, FontWeight.w400, color: AppColors.mutedFg);

  /// Use with `.toUpperCase()` on the text.
  static final overline = _s(
    11,
    14,
    FontWeight.w500,
    letterSpacingEm: 0.06,
    color: AppColors.mutedFg,
  );

  static final figureL = _s(
    32,
    38,
    FontWeight.w600,
    letterSpacingEm: -0.02,
  ).copyWith(fontFeatures: tabular);
  static final figureM = _s(
    24,
    30,
    FontWeight.w600,
    letterSpacingEm: -0.02,
  ).copyWith(fontFeatures: tabular);
  static final button = _s(15, 20, FontWeight.w500);
}
