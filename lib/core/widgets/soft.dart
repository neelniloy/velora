// The soft visual style from the reference UI (10/12/2026): white rounded
// cards on a warm ivory wash, circular icon buttons, pill chips and tiles.
// Brand colours stay the client's (emerald primary, gold only as a tint).
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_icons.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';

/// The page background: a faint champagne wash at the top fading to ivory.
class WarmBackground extends StatelessWidget {
  const WarmBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, 0.45],
          colors: [AppColors.canvasTop, AppColors.bg],
        ),
      ),
      child: child,
    );
  }
}

/// White card with large radius and a faint shadow. Tappable when [onTap]
/// is set (ripple stays inside the rounded shape).
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(Space.x5),
    this.color = AppColors.surface,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(Radii.cardLg);
    return Semantics(
      label: semanticLabel,
      button: onTap != null,
      // With a label, it replaces the children's text for screen readers.
      excludeSemantics: semanticLabel != null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: Shadows.card,
        ),
        child: Material(
          color: color,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: const BorderSide(color: AppColors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// A 48 dp white circle with one icon; optional red dot for "something new".
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.dot = false,
    this.dark = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool dot;

  /// Emerald circle with a white icon (for the one action next to a search).
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        container: true,
        button: true,
        label: tooltip,
        child: Material(
          color: dark ? AppColors.primary : AppColors.surface,
          shape: CircleBorder(
            side: dark
                ? BorderSide.none
                : const BorderSide(color: AppColors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox.square(
              dimension: Sizes.circleButton,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(
                    icon,
                    size: Sizes.icon,
                    color: dark
                        ? AppColors.onPrimary
                        : onPressed == null
                        ? AppColors.textTertiary
                        : AppColors.fg,
                  ),
                  if (dot)
                    Positioned(
                      top: 12,
                      right: 13,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: AppColors.alert,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.surface,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round tile holding an icon, used at the top of overview cards.
class IconCircle extends StatelessWidget {
  const IconCircle({
    super.key,
    required this.icon,
    this.color = AppColors.fg,
    this.background = AppColors.surface,
    this.size = 44,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: background,
          shape: BoxShape.circle,
          border: background == AppColors.surface
              ? Border.all(color: AppColors.hairline)
              : null,
        ),
        child: Icon(icon, size: Sizes.icon, color: color),
      ),
    );
  }
}

/// Title on the left, optional quiet action ("See all") on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.action,
    this.onAction,
  });
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: Space.x6, bottom: Space.x3),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: AppText.headline),
            ),
          ),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.mutedFg,
                minimumSize: const Size(48, 40),
                padding: const EdgeInsets.symmetric(horizontal: Space.x2),
              ),
              child: Text(
                action!,
                style: AppText.label.copyWith(color: AppColors.mutedFg),
              ),
            ),
        ],
      ),
    );
  }
}

/// True when body text (14) is drawn at 1.25× or more. Side-by-side
/// layouts switch to stacked ones then. Measured at body size because
/// Android 14+ scales large text less than small text.
bool isLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(14) >= 14 * 1.25;

/// Children side by side sharing the width (by [flex]), or stacked full
/// width at large text sizes, for pairs of buttons or cards whose labels
/// would otherwise be cut or wrapped mid-word.
class AdaptiveRow extends StatelessWidget {
  const AdaptiveRow({
    super.key,
    required this.children,
    this.gap = Space.x3,
    this.flex,
    this.crossAxisAlignment = CrossAxisAlignment.center,
  });

  final List<Widget> children;
  final double gap;
  final List<int>? flex;

  /// Alignment when side by side.
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    if (isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) SizedBox(height: gap),
            c,
          ],
        ],
      );
    }
    return Row(
      crossAxisAlignment: crossAxisAlignment,
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(flex: flex?[i] ?? 1, child: c),
        ],
      ],
    );
  }
}

/// A list row's text with a figure on the right (amount, status); at large
/// text sizes the figure moves under the text, so the text keeps the full
/// width instead of being cut to a few letters.
class AdaptiveTrailing extends StatelessWidget {
  const AdaptiveTrailing({
    super.key,
    required this.main,
    required this.trailing,
    this.crossAxisAlignment = CrossAxisAlignment.center,
  });

  final Widget main;
  final Widget trailing;

  /// Alignment when side by side.
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    if (isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          main,
          const SizedBox(height: Space.x2),
          trailing,
        ],
      );
    }
    return Row(
      crossAxisAlignment: crossAxisAlignment,
      children: [
        Expanded(child: main),
        const SizedBox(width: Space.x3),
        trailing,
      ],
    );
  }
}

/// A label and its value: label in a fixed column on the left, or above
/// the value at large text sizes (the fixed column would leave the value
/// a narrow strip).
class FactRow extends StatelessWidget {
  const FactRow({
    super.key,
    required this.label,
    required this.value,
    this.labelWidth = 112,
    this.labelStyle,
    this.valueStyle,
  });

  final String label;
  final String value;
  final double labelWidth;
  final TextStyle? labelStyle;
  final TextStyle? valueStyle;

  @override
  Widget build(BuildContext context) {
    final k = Text(label, style: labelStyle ?? AppText.caption);
    final v = Text(value, style: valueStyle ?? AppText.body);
    if (isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [k, v],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: labelWidth, child: k),
        // A label that fills its column must not touch the value.
        const SizedBox(width: Space.x2),
        Expanded(child: v),
      ],
    );
  }
}

/// A small figure tile: label over a big value. [highlight] paints it in the
/// champagne tint for the one figure that matters most in a group.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.highlight = false,
    this.inline = false,
  });

  final String label;
  final String value;
  final bool highlight;

  /// Label and value on one line (label left, value right): used when the
  /// tiles are stacked at large text sizes.
  final bool inline;

  static TextStyle _labelStyle(bool highlight) => AppText.caption.copyWith(
    fontSize: 12,
    color: highlight ? AppColors.secondaryStrong : AppColors.textTertiary,
  );

  static const _padding = EdgeInsets.fromLTRB(
    Space.x3,
    Space.x3,
    Space.x2,
    Space.x3,
  );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label, $value',
      excludeSemantics: true,
      child: Container(
        padding: inline
            ? const EdgeInsets.symmetric(
                horizontal: Space.x4,
                vertical: Space.x3,
              )
            : _padding,
        decoration: BoxDecoration(
          color: highlight ? AppColors.secondarySubtle : AppColors.panel,
          borderRadius: BorderRadius.circular(Radii.tile),
        ),
        child: inline
            ? Row(
                children: [
                  Expanded(child: Text(label, style: _labelStyle(highlight))),
                  const SizedBox(width: Space.x3),
                  // A long amount shrinks rather than overflowing.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(value, maxLines: 1, style: _valueStyle),
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _labelStyle(highlight),
                  ),
                  const SizedBox(height: Space.x1),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value, maxLines: 1, style: _valueStyle),
                  ),
                ],
              ),
      ),
    );
  }

  static final _valueStyle = AppText.headline.copyWith(
    fontSize: 19,
    fontWeight: FontWeight.w600,
    fontFeatures: AppText.tabular,
  );
}

/// Stat tiles side by side; stacked one per line, label left and value
/// right, when a label would not fit its tile at the phone's text size
/// (e.g. "Collection" in a third of a small phone at the largest font).
class StatTileRow extends StatelessWidget {
  const StatTileRow({super.key, required this.tiles, this.flex});

  final List<StatTile> tiles;

  /// Width shares when side by side; equal when null.
  final List<int>? flex;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, c) {
        final gaps = Space.x2 * (tiles.length - 1);
        final shares = flex ?? List.filled(tiles.length, 1);
        final total = shares.fold<int>(0, (a, b) => a + b);
        var fits = true;
        for (var i = 0; i < tiles.length; i++) {
          final t = tiles[i];
          final width = (c.maxWidth - gaps) * shares[i] / total;
          // Measured as the Text widget draws it: merged into the
          // inherited default style; 2 dp spare for rounding.
          final label = TextPainter(
            text: TextSpan(
              text: t.label,
              style: DefaultTextStyle.of(
                context,
              ).style.merge(StatTile._labelStyle(t.highlight)),
            ),
            textScaler: scaler,
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();
          if (label.width + StatTile._padding.horizontal + 2 > width) {
            fits = false;
          }
          label.dispose();
        }
        if (!fits) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, t) in tiles.indexed) ...[
                if (i > 0) const SizedBox(height: Space.x2),
                StatTile(
                  label: t.label,
                  value: t.value,
                  highlight: t.highlight,
                  inline: true,
                ),
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, t) in tiles.indexed) ...[
              if (i > 0) const SizedBox(width: Space.x2),
              Expanded(flex: shares[i], child: t),
            ],
          ],
        );
      },
    );
  }
}

/// Status pill: text on its tint, with an icon so colour isn't the only cue.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  final String label;
  final StatusTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 6),
      decoration: BoxDecoration(
        color: tone.tint,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: tone.fg),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: tone.fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Gold-tinted tag (e.g. "Distributor"): decorative gold on its tint, text
/// in the readable dark gold.
class GoldTag extends StatelessWidget {
  const GoldTag({super.key, required this.label, this.icon});
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.secondarySubtle,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: AppColors.secondary),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: AppText.caption.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.secondaryStrong,
            ),
          ),
        ],
      ),
    );
  }
}

/// Filter chip with an optional count bubble. Selected = emerald pill.
class PillChip extends StatelessWidget {
  const PillChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.onPrimary : AppColors.fg;
    return Semantics(
      button: true,
      selected: selected,
      label: count == null ? label : '$label, $count',
      excludeSemantics: true,
      child: Material(
        color: selected ? AppColors.primary : AppColors.surface,
        shape: StadiumBorder(
          side: selected
              ? BorderSide.none
              : const BorderSide(color: AppColors.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Sizes.touchTarget),
            child: Padding(
              padding: EdgeInsets.only(
                left: Space.x4,
                right: count == null ? Space.x4 : 6,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: AppText.label.copyWith(color: fg)),
                  if (count != null) ...[
                    const SizedBox(width: Space.x2),
                    Container(
                      constraints: const BoxConstraints(minWidth: 30),
                      height: 30,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: Space.x2),
                      decoration: BoxDecoration(
                        color: selected ? AppColors.secondary : AppColors.panel,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '$count',
                        style: AppText.caption.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? AppColors.deepCharcoal
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// White pill search field with an emerald filter button beside it.
class SearchPill extends StatelessWidget {
  const SearchPill({
    super.key,
    required this.hint,
    this.controller,
    this.onChanged,
    this.onFilter,
  });

  final String hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onFilter;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(color: AppColors.hairline),
            ),
            padding: const EdgeInsets.symmetric(horizontal: Space.x5),
            child: Row(
              children: [
                const Icon(
                  AppIcons.search,
                  size: Sizes.icon,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: Space.x3),
                Expanded(
                  child: TextField(
                    controller: controller,
                    onChanged: onChanged,
                    style: AppText.body,
                    decoration: InputDecoration(
                      hintText: hint,
                      hintStyle: AppText.body.copyWith(
                        color: AppColors.placeholder,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isCollapsed: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (onFilter != null) ...[
          const SizedBox(width: Space.x3),
          SizedBox.square(
            dimension: 56,
            child: Material(
              color: AppColors.primary,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onFilter,
                child: Tooltip(
                  message: 'Filters',
                  child: const Icon(
                    AppIcons.filter,
                    color: AppColors.onPrimary,
                    size: Sizes.icon,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Thin rounded progress bar. [value] is 0–1 (clamped); over-achievement
/// fills the bar and the caller shows the real percent beside it.
class ThinProgress extends StatelessWidget {
  const ThinProgress({
    super.key,
    required this.value,
    this.color = AppColors.primary,
    this.height = 6,
  });

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.pill),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: AppColors.muted),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.isNaN ? 0 : value.clamp(0, 1),
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    );
  }
}
