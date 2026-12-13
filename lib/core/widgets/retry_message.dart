import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';

/// A short message centred in the space left, with "Try again" when
/// [onRetry] is set: a list's error or empty state.
class RetryMessage extends StatelessWidget {
  const RetryMessage({
    super.key,
    required this.message,
    this.title,
    this.onRetry,
  });

  final String? title;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: Space.x4,
      vertical: Space.x8,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null) ...[
          Text(title!, style: AppText.bodyStrong, textAlign: TextAlign.center),
          const SizedBox(height: Space.x1),
        ],
        Text(message, style: AppText.caption, textAlign: TextAlign.center),
        if (onRetry != null) ...[
          const SizedBox(height: Space.x4),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size(0, Sizes.touchTarget),
            ),
            child: const Text('Try again'),
          ),
        ],
      ],
    ),
  );
}

/// The emerald spinner, padded, for a list still loading.
class LoadingBlock extends StatelessWidget {
  const LoadingBlock({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(Space.x12),
    child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
  );
}
