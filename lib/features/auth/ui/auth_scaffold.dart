import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/velora_wordmark.dart';

/// Ivory page, wordmark on top, a white card holding the form (design guide
/// §13.2). Shared by every sign-in step.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.title,
    required this.child,
    this.intro,
    this.leading,
  });

  final String title;
  final String? intro;
  final Widget child;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: leading == null
          ? null
          : AppBar(
              leading: leading,
              // Room for a text button ("Log Out") without wrapping.
              leadingWidth: leading is TextButton ? 120 : null,
              automaticallyImplyLeading: false,
            ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.x4),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                children: [
                  const SizedBox(height: Space.x6),
                  const VeloraWordmark(height: 80),
                  const SizedBox(height: Space.x8),
                  Container(
                    padding: const EdgeInsets.all(Space.x5),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(Radii.card),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(title, style: AppText.title),
                        if (intro != null) ...[
                          const SizedBox(height: Space.x1),
                          Text(
                            intro!,
                            style: AppText.body.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: Space.x5),
                        child,
                      ],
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

/// Error box shown above a form's button.
class FormErrorBox extends StatelessWidget {
  const FormErrorBox(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(Space.x3),
        decoration: BoxDecoration(
          color: AppColors.dangerTint,
          borderRadius: BorderRadius.circular(Radii.control),
        ),
        child: Text(
          message,
          style: AppText.body.copyWith(color: AppColors.danger),
        ),
      ),
    );
  }
}
