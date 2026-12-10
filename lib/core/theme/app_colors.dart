import 'package:flutter/painting.dart';

/// Colour tokens from docs/design-guide.md §3. They match the web's
/// `tokens.css`. Screens use only these names, never a raw hex.
abstract final class AppColors {
  // Brand (from the client, D-069)
  static const emerald = Color(0xFF064E3B);
  static const champagneGold = Color(0xFFC9A45C);
  static const warmIvory = Color(0xFFF7F4EC);
  static const deepCharcoal = Color(0xFF202B26);
  static const softSage = Color(0xFFDDE8DF);

  // Surfaces
  static const bg = Color(0xFFFCFBF8);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceSubtle = Color(0xFFF6F9F7);
  static const muted = Color(0xFFE4ECE7);
  static const thumb = Color(0xFFE8EFE9);

  // Soft style (reference UI, 10/12): warm canvas, white cards, inner panels
  static const canvasTop = Color(0xFFF3EBDC); // top of the warm page wash
  static const panel = Color(0xFFF5F3EE); // tiles and boxes inside a card
  static const hairline = Color(0xFFEDE9E1); // the faintest card edge
  static const navBar = Color(0xFF064E3B); // floating tab bar
  static const navInactive = Color(0xB3FFFFFF); // white 70% on emerald

  // Text, strongest first
  static const fg = Color(0xFF202B26);
  static const text = Color(0xFF323D38);
  static const textLabel = Color(0xFF404B45);
  static const textSecondary = Color(0xFF515C56);
  static const textTertiary = Color(0xFF606B65);
  static const mutedFg = Color(0xFF808984);
  static const placeholder = Color(0xFFA7AEA9);

  // Borders
  static const border = Color(0xFFE2E8E4);
  static const borderStrong = Color(0xFFD3DCD6);
  static const borderFocus = Color(0xFF064E3B);
  static const focusRing = Color(0x1F064E3B); // rgba(6,78,59,0.12)

  // Primary and secondary
  static const primary = Color(0xFF064E3B);
  static const primaryPressed = Color(0xFF0A6049);
  static const onPrimary = Color(0xFFFFFFFF);
  static const primarySubtle = Color(0xFFDDE8DF);
  static const secondary = Color(0xFFC9A45C); // decorative only, never text
  static const secondaryStrong = Color(0xFF8A6A2C); // gold that must be read
  static const secondarySubtle = Color(0xFFF6EFDF);

  // Status: colour on its tint
  static const success = Color(0xFF16A34A);
  static const successTint = Color(0xFFECFBF1);
  static const warning = Color(0xFFF97316);
  static const warningTint = Color(0xFFFFF4E9);
  static const danger = Color(0xFFDC2626);
  static const dangerTint = Color(0xFFFDEEEE);
  static const neutral = Color(0xFF808984);
  static const neutralDot = Color(0xFFBAC1BC);
  static const neutralTint = Color(0xFFE4ECE7);
  static const info = Color(0xFF2563EB);
  static const infoTint = Color(0xFFEAF0FD);
  static const alert = Color(0xFFEF4444);

  // Overlays and dark surfaces
  static const backdrop = Color(0x59202B26); // rgba(32,43,38,0.35)
  static const toast = Color(0xF714201B); // rgba(20,32,27,0.97)
  static const toastSuccess = Color(0xFF34C759);
  static const toastError = Color(0xFFFF453A);
  static const tooltip = Color(0xFF14201B);
  static const chartBar = Color(0xFFD8E3DC);
  static const chartBarPressed = Color(0xFFB9CCC0);
  static const chartActive = Color(0xFF064E3B);
  static const chartGrid = Color(0xFFEBF0EC);
  static const figureCents = Color(0xFFA1A8A3);
  static const up = Color(0xFF16A34A);
  static const down = Color(0xFFDC2626);

  static const heroGradient = [
    Color(0xFF02231B),
    Color(0xFF064E3B),
    Color(0xFF13664D),
    Color(0xFF4F8A6E),
    Color(0xFFA9C7B2),
    Color(0xFFDDE8DF),
    Color(0xFFFCFBF8),
  ];
}

/// Icon-tile accents for KPI cards (design guide §3). One per metric,
/// the same everywhere that metric appears.
enum AccentColor {
  green(Color(0xFF064E3B), Color(0xFFDDE8DF)),
  gold(Color(0xFF8A6A2C), Color(0xFFF6EFDF)),
  blue(Color(0xFF2563EB), Color(0xFFEAF0FD)),
  teal(Color(0xFF0EA5B7), Color(0xFFE7F6F8)),
  violet(Color(0xFF8B5CF6), Color(0xFFF3EFFE)),
  orange(Color(0xFFF97316), Color(0xFFFFF1E7)),
  pink(Color(0xFFEC4899), Color(0xFFFDEDF5)),
  red(Color(0xFFEF4444), Color(0xFFFDEEEE));

  const AccentColor(this.icon, this.tint);
  final Color icon;
  final Color tint;
}

/// Badge variants (design guide §8, §12).
enum StatusTone {
  success(AppColors.success, AppColors.successTint, AppColors.success),
  warning(AppColors.warning, AppColors.warningTint, AppColors.warning),
  danger(AppColors.danger, AppColors.dangerTint, AppColors.danger),
  neutral(AppColors.neutral, AppColors.neutralTint, AppColors.neutralDot),
  info(AppColors.info, AppColors.infoTint, AppColors.info);

  const StatusTone(this.fg, this.tint, this.dot);
  final Color fg;
  final Color tint;
  final Color dot;
}
