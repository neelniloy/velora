import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';

enum ButtonVariant { primary, outline, ghost, destructive, link }

enum ButtonSize { lg, md, sm }

/// The one button (design guide §8). Only one `primary` per screen. A
/// labelled button's icon goes after the text. While [loading] it keeps its
/// width, shows a spinner and can't be tapped again (no double submit).
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = ButtonVariant.primary,
    this.size = ButtonSize.lg,
    this.icon,
    this.loading = false,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final ButtonVariant variant;
  final ButtonSize size;
  final IconData? icon;
  final bool loading;
  final bool expand;

  double get _height => switch (size) {
    ButtonSize.lg => Sizes.buttonLg,
    ButtonSize.md => Sizes.buttonMd,
    ButtonSize.sm => Sizes.buttonSm,
  };

  @override
  Widget build(BuildContext context) {
    final (bg, pressedBg, fg, border) = switch (variant) {
      ButtonVariant.primary => (
        AppColors.primary,
        AppColors.primaryPressed,
        AppColors.onPrimary,
        null,
      ),
      ButtonVariant.outline => (
        AppColors.surface,
        AppColors.muted,
        AppColors.fg,
        AppColors.borderStrong,
      ),
      ButtonVariant.ghost => (
        Colors.transparent,
        AppColors.muted,
        AppColors.fg,
        null,
      ),
      ButtonVariant.destructive => (
        AppColors.dangerTint,
        const Color(0xFFF9DADA),
        AppColors.danger,
        null,
      ),
      ButtonVariant.link => (
        Colors.transparent,
        AppColors.muted,
        AppColors.primary,
        null,
      ),
    };
    final disabled = onPressed == null || loading;

    final content = loading
        ? SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.button.copyWith(
                    color: fg,
                    fontSize: size == ButtonSize.sm ? 13 : 15,
                  ),
                ),
              ),
              if (icon != null) ...[
                const SizedBox(width: Space.x2),
                Icon(icon, size: Sizes.icon, color: fg),
              ],
            ],
          );

    final button = Semantics(
      button: true,
      enabled: !disabled,
      label: loading ? '$label, in progress' : null,
      child: Opacity(
        opacity: onPressed == null ? 0.4 : 1,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.control),
            side: border == null ? BorderSide.none : BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: disabled ? null : onPressed,
            highlightColor: pressedBg,
            splashColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: _height, minWidth: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                child: Center(widthFactor: 1, child: content),
              ),
            ),
          ),
        ),
      ),
    );

    // Small buttons still get a 48 px touch area.
    final touch = size == ButtonSize.sm
        ? ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Sizes.touchTarget),
            child: Center(widthFactor: 1, child: button),
          )
        : button;

    return expand ? SizedBox(width: double.infinity, child: touch) : touch;
  }
}
