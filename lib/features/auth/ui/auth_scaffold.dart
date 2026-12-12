import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/velora_wordmark.dart';

/// The sign-in pages (design guide §13.2) in the app's soft style: warm
/// ivory wash, wordmark on top, the form in a white soft card. Top left:
/// the circle Back button ([onBack]) or a "Log Out" pill ([onLogOut]) for
/// steps that can't be skipped.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.title,
    required this.child,
    this.intro,
    this.onBack,
    this.backTooltip = 'Back',
    this.onLogOut,
  });

  final String title;
  final String? intro;
  final Widget child;
  final VoidCallback? onBack;
  final String backTooltip;
  final VoidCallback? onLogOut;

  @override
  Widget build(BuildContext context) {
    final hasBar = onBack != null || onLogOut != null;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: WarmBackground(
          child: SafeArea(
            child: Column(
              children: [
                if (hasBar)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.x4,
                      Space.x2,
                      Space.x4,
                      0,
                    ),
                    child: Row(
                      children: [
                        if (onBack != null)
                          CircleIconButton(
                            icon: Platform.isIOS
                                ? AppIcons.backIos
                                : AppIcons.backAndroid,
                            tooltip: backTooltip,
                            onPressed: onBack,
                          ),
                        const Spacer(),
                        if (onLogOut != null) _LogOutPill(onLogOut!),
                      ],
                    ),
                  ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        Space.x4,
                        Space.x2,
                        Space.x4,
                        Space.x6,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Column(
                          children: [
                            SizedBox(height: hasBar ? Space.x2 : Space.x8),
                            const VeloraWordmark(height: 80),
                            const SizedBox(height: Space.x8),
                            SoftCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Semantics(
                                    header: true,
                                    child: Text(title, style: AppText.title),
                                  ),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Log Out" as a white pill: the way out of a step that can't be skipped.
class _LogOutPill extends StatelessWidget {
  const _LogOutPill(this.onPressed);
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: const StadiumBorder(side: BorderSide(color: AppColors.hairline)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Sizes.circleButton),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  AppIcons.logOut,
                  size: Sizes.iconSm,
                  color: AppColors.danger,
                ),
                const SizedBox(width: Space.x2),
                Text(
                  'Log Out',
                  style: AppText.label.copyWith(color: AppColors.danger),
                ),
              ],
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
