import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/code_input.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../../auth/ui/auth_scaffold.dart';
import '../../auth/ui/two_factor_setup_screen.dart';

/// More → Two-factor (docs/api/auth.md "Two-factor login"): whether it's
/// on, how many recovery codes are left, and the changes this user may
/// make: turn it on, make new recovery codes, and turn it off only while
/// it isn't required of them.
class TwoFactorSettingsScreen extends ConsumerWidget {
  const TwoFactorSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final tf = session.me.twoFactor;
    final offline = session.offline;
    final lowCodes = tf.enabled && tf.recoveryCodesLeft <= 3;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Two-factor login'),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  Space.x4,
                  Space.x2,
                  Space.x4,
                  MediaQuery.paddingOf(context).bottom + Space.x8,
                ),
                children: [
                  SoftCard(
                    padding: const EdgeInsets.all(Space.x5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IconCircle(
                              icon: AppIcons.shield,
                              color: tf.enabled
                                  ? StatusTone.success.fg
                                  : StatusTone.neutral.fg,
                              background: tf.enabled
                                  ? StatusTone.success.tint
                                  : StatusTone.neutral.tint,
                            ),
                            const SizedBox(width: Space.x3),
                            Expanded(
                              child: Text(
                                tf.enabled ? 'On' : 'Off',
                                style: AppText.cardTitle,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.x3),
                        Text(
                          tf.enabled
                              ? 'Signing in asks for a 6-digit code from your '
                                    'authenticator app after your password.'
                              : 'Signing in asks only for your password. '
                                    'Turn this on so a stolen password '
                                    'isn\'t enough to get in.',
                          style: AppText.body,
                        ),
                        const SizedBox(height: Space.x2),
                        Text(
                          tf.required
                              ? 'Your company requires it for your account.'
                              : 'Optional for your account.',
                          style: AppText.caption,
                        ),
                      ],
                    ),
                  ),
                  if (tf.enabled) ...[
                    const SizedBox(height: Space.x3),
                    SoftCard(
                      padding: const EdgeInsets.all(Space.x5),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Recovery codes', style: AppText.cardTitle),
                          const SizedBox(height: Space.x2),
                          Text(
                            tf.recoveryCodesLeft == 1
                                ? '1 code left.'
                                : '${tf.recoveryCodesLeft} codes left.',
                            style: AppText.bodyStrong.copyWith(
                              color: lowCodes ? AppColors.danger : null,
                            ),
                          ),
                          const SizedBox(height: Space.x1),
                          Text(
                            lowCodes
                                ? 'Make new codes soon: each one works once, '
                                      'and they\'re how you sign in if you '
                                      'lose your phone.'
                                : 'Each code works once, if you lose the '
                                      'phone with your authenticator app.',
                            style: AppText.caption,
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: Space.x5),
                  if (offline) ...[
                    Text(
                      'You\'re offline. Connect to the internet to change '
                      'this.',
                      style: AppText.caption,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: Space.x3),
                  ],
                  if (!tf.enabled)
                    AppButton(
                      label: 'Turn On',
                      icon: AppIcons.shield,
                      onPressed: offline
                          ? null
                          : () => context.push(Routes.twoFactorTurnOn),
                    ),
                  if (tf.enabled)
                    AppButton(
                      label: 'Make New Recovery Codes',
                      variant: ButtonVariant.outline,
                      onPressed: offline ? null : () => _newCodes(context, ref),
                    ),
                  if (tf.enabled && !tf.required) ...[
                    const SizedBox(height: Space.x3),
                    AppButton(
                      label: 'Turn Off',
                      variant: ButtonVariant.destructive,
                      onPressed: offline ? null : () => _turnOff(context, ref),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _newCodes(BuildContext context, WidgetRef ref) async {
    final codes = await showCodeSheet<List<String>>(
      context,
      title: 'Make new recovery codes',
      body:
          'Enter the 6-digit code from your authenticator app. Your old '
          'recovery codes will stop working.',
      submit: (code) =>
          ref.read(sessionProvider.notifier).newRecoveryCodes(code),
    );
    if (codes == null || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => NewRecoveryCodesScreen(codes)),
    );
  }

  Future<void> _turnOff(BuildContext context, WidgetRef ref) async {
    final done = await showCodeSheet<bool>(
      context,
      title: 'Turn off two-factor login?',
      body:
          'Signing in will ask only for your password. Enter the 6-digit '
          'code from your authenticator app to confirm.',
      submit: (code) async {
        await ref.read(sessionProvider.notifier).disableTwoFactor(code);
        return true;
      },
    );
    if (done == true && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Two-factor login is off')),
        );
    }
  }
}

/// New recovery codes, shown once. The old ones already stopped working,
/// so the only way out is Continue after "I've saved these codes".
class NewRecoveryCodesScreen extends ConsumerWidget {
  const NewRecoveryCodesScreen(this.codes, {super.key});
  final List<String> codes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopScope(
      canPop: false,
      child: AuthScaffold(
        title: 'Save Your New Recovery Codes',
        intro:
            'Your old codes no longer work. Each new code works once if you '
            'lose your phone. They won\'t be shown again.',
        child: RecoveryCodesPanel(
          codes: codes,
          onContinue: () async {
            // The count of codes left catches up on the next profile load
            // if this one fails; the codes are saved either way.
            try {
              await ref.read(sessionProvider.notifier).reloadMe();
            } catch (_) {}
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
      ),
    );
  }
}

/// A bottom sheet asking for the 6-digit code, then running [submit] with
/// it. A wrong code is said in the sheet and can be typed again; the sheet
/// closes with [submit]'s result, or null if dismissed.
Future<T?> showCodeSheet<T>(
  BuildContext context, {
  required String title,
  required String body,
  required Future<T> Function(String code) submit,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: AppColors.surface,
  builder: (_) => _CodeSheet<T>(title: title, body: body, submit: submit),
);

class _CodeSheet<T> extends StatefulWidget {
  const _CodeSheet({
    required this.title,
    required this.body,
    required this.submit,
  });

  final String title;
  final String body;
  final Future<T> Function(String code) submit;

  @override
  State<_CodeSheet<T>> createState() => _CodeSheetState<T>();
}

class _CodeSheetState<T> extends State<_CodeSheet<T>> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _go(String code) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.submit(code);
      if (mounted) Navigator.of(context).pop(r);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e is ApiException && e.code == 'INVALID_TWO_FACTOR_CODE'
            ? 'That code isn\'t right. Check the app and try again.'
            : friendlyError(e),
      );
      _code.clear();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.x5,
        0,
        Space.x5,
        MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.paddingOf(context).bottom +
            Space.x5,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: AppText.title),
            const SizedBox(height: Space.x2),
            Text(widget.body, style: AppText.body),
            const SizedBox(height: Space.x5),
            CodeInput(
              controller: _code,
              hasError: _error != null,
              enabled: !_busy,
              onCompleted: _go,
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: Space.x4),
                child: Center(
                  child: SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: Space.x4),
              FormErrorBox(_error!),
            ],
          ],
        ),
      ),
    );
  }
}
