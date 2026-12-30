import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../config/env.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';

/// The user's company of the group (docs/api/auth.md "GET /auth/me"): its
/// logo with the name beside it, or the name alone when it has none or it
/// can't load. A wide logo keeps its shape. Kept on disk: a new logo gets a
/// new URL.
class CompanyBrand extends StatelessWidget {
  const CompanyBrand({
    super.key,
    required this.name,
    required this.logoUrl,
    this.light = false,
    this.centered = false,
  });

  final String name;

  /// A path under the API base, or null.
  final String? logoUrl;

  /// For emerald backgrounds: white text, and the logo on a white tile
  /// (most logos are drawn for white paper).
  final bool light;
  final bool centered;

  /// Kept on disk by URL. Replaced in tests (no plugins there).
  @visibleForTesting
  static ImageProvider Function(String url) imageFor =
      CachedNetworkImageProvider.new;

  static const _height = 28.0;
  static const _maxWidth = 120.0;

  @override
  Widget build(BuildContext context) {
    final logo = logoUrl;
    Widget? image;
    if (logo != null && logo.isNotEmpty) {
      image = Image(
        image: imageFor(
          logo.startsWith('http') ? logo : '${Env.apiBaseUrl}$logo',
        ),
        height: _height,
        fit: BoxFit.contain,
        frameBuilder: (_, child, frame, sync) =>
            frame == null && !sync ? const SizedBox.shrink() : _tile(child),
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return Semantics(
      label: name,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: centered ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (image != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxWidth),
              child: image,
            ),
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.label.copyWith(
                color: light ? AppColors.onPrimary : AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(Widget child) => Padding(
    padding: const EdgeInsets.only(right: Space.x2),
    child: light
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(Radii.chip),
            ),
            child: Padding(
              padding: const EdgeInsets.all(Space.x1),
              child: child,
            ),
          )
        : child,
  );
}
