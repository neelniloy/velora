import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';
import 'soft.dart';

/// Screen header from the reference UI: a white circle back button, the
/// title centred, and an optional circle action on the right.
class SoftHeader extends StatelessWidget {
  const SoftHeader({
    super.key,
    required this.title,
    this.onBack,
    this.trailing,
  });

  final String title;

  /// Defaults to `Navigator.maybePop` (which respects `PopScope`).
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.x4,
        MediaQuery.paddingOf(context).top + Space.x2,
        Space.x4,
        Space.x2,
      ),
      child: Row(
        children: [
          CircleIconButton(
            icon: Platform.isIOS ? AppIcons.backIos : AppIcons.backAndroid,
            tooltip: 'Back',
            onPressed: onBack ?? () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                // Two lines at the largest text ("New announcement" was
                // cut to "New announcem…" on a 360 dp phone).
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.headline.copyWith(fontSize: 19),
              ),
            ),
          ),
          trailing ?? const SizedBox(width: Sizes.circleButton),
        ],
      ),
    );
  }
}
