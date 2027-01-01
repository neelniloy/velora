import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../config/env.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';

/// The logo of the user's company of the group (docs/api/auth.md "GET
/// /auth/me"), or its name when it has none or it can't load. Every logo
/// fits the same box and keeps its shape, and the box is there before the
/// logo is, so nothing moves. Kept on disk: a new logo gets a new URL.
class CompanyBrand extends StatelessWidget {
  const CompanyBrand({
    super.key,
    required this.name,
    required this.logoUrl,
    this.light = false,
    this.height = 40,
    this.alignment = Alignment.centerLeft,
  });

  final String name;

  /// A path under the API base, or null.
  final String? logoUrl;

  /// For emerald backgrounds: a white name, and the logo on a white tile
  /// (most logos are drawn for white paper).
  final bool light;

  /// The logo's; the tile around it comes on top.
  final double height;
  final Alignment alignment;

  /// Kept on disk by URL. Replaced in tests (no plugins there).
  @visibleForTesting
  static ImageProvider Function(String url) imageFor =
      CachedNetworkImageProvider.new;

  /// A wide logo (4 : 1) is a little lower than a compact one.
  static const maxWidth = 160.0;

  static bool has(String? logoUrl) => logoUrl != null && logoUrl.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final logo = logoUrl;
    return Semantics(
      label: name,
      excludeSemantics: true,
      child: !has(logo)
          ? _name()
          : Align(
              alignment: alignment,
              widthFactor: 1,
              heightFactor: 1,
              child: Image(
                image: imageFor(
                  logo!.startsWith('http') ? logo : '${Env.apiBaseUrl}$logo',
                ),
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                frameBuilder: (_, child, frame, sync) => frame == null && !sync
                    ? SizedBox(height: light ? height + Space.x4 : height)
                    : _tile(
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: maxWidth,
                            minHeight: height,
                            maxHeight: height,
                          ),
                          child: child,
                        ),
                      ),
                errorBuilder: (_, _, _) => _name(),
              ),
            ),
    );
  }

  Widget _name() => Text(
    name,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: AppText.headline.copyWith(
      color: light ? AppColors.onPrimary : AppColors.primary,
    ),
  );

  Widget _tile(Widget child) => light
      ? DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(Radii.card),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.x3,
              vertical: Space.x2,
            ),
            child: child,
          ),
        )
      : child;
}
