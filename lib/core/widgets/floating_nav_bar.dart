import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';
import 'soft.dart';

class FloatingNavItem {
  const FloatingNavItem({required this.icon, required this.label});
  final IconData icon;
  final String label;
}

/// Floating emerald pill tab bar (reference UI). The selected tab becomes a
/// white pill with its label, so the current place is never shown by icon
/// alone; every tab has a screen-reader label and a 48 dp target.
///
/// Use with `Scaffold(extendBody: true)`: the Scaffold then adds the bar's
/// height to `MediaQuery.padding.bottom`, which scrolling screens add to
/// their bottom padding so the last item clears the bar.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<FloatingNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: Sizes.navGap),
      child: Padding(
        // A little more room for the selected label at large text sizes.
        padding: EdgeInsets.symmetric(
          horizontal: isLargeText(context) ? Space.x3 : Space.x4,
        ),
        child: Container(
          height: Sizes.navBar,
          padding: const EdgeInsets.all(Space.x2),
          decoration: BoxDecoration(
            color: AppColors.navBar,
            borderRadius: BorderRadius.circular(Radii.pill),
            boxShadow: Shadows.nav,
          ),
          child: MediaQuery.withClampedTextScaling(
            // Fixed-height bar: its one label grows less than body text.
            maxScaleFactor: 1.2,
            child: LayoutBuilder(
              builder: (context, c) => Row(
                children: [
                  for (final (i, w) in _widths(context, c.maxWidth).indexed)
                    SizedBox(
                      width: w,
                      child: _NavButton(
                        item: items[i],
                        selected: i == selectedIndex,
                        onTap: () => onSelected(i),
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

/// Label text in the selected tab.
TextStyle get _labelStyle => AppText.label.copyWith(
  color: AppColors.primary,
  fontWeight: FontWeight.w600,
);

/// Room around the selected tab's icon and label: icon, gap, side padding
/// and the 2 dp margins.
const _selectedChrome = Sizes.iconBar - 2 + 6 + Space.x4 * 2 + 4;

extension on FloatingNavBar {
  /// The selected tab gets the width its label needs (at least twice an
  /// idle tab's); the others share the rest, never below a touch target.
  List<double> _widths(BuildContext context, double total) {
    final n = items.length;
    final label = TextPainter(
      text: TextSpan(
        text: items[selectedIndex].label,
        style: DefaultTextStyle.of(context).style.merge(_labelStyle),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final need = label.width + _selectedChrome + 2;
    label.dispose();
    final fair = total * 2 / (n + 1);
    final most = total - (n - 1) * Sizes.touchTarget;
    final selected = need.clamp(fair, most < fair ? fair : most);
    final other = (total - selected) / (n - 1);
    return [for (var i = 0; i < n; i++) i == selectedIndex ? selected : other];
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final FloatingNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            splashColor: Colors.white24,
            child: AnimatedContainer(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              height: Sizes.touchTarget,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: selected ? AppColors.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    item.icon,
                    size: Sizes.iconBar - 2,
                    color: selected ? AppColors.primary : AppColors.navInactive,
                  ),
                  if (selected) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: _labelStyle,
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
