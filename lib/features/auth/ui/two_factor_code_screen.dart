import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/code_input.dart';
import '../session_controller.dart';
import 'auth_scaffold.dart';

/// Second login step: the authenticator code, or a recovery code.
class TwoFactorCodeScreen extends ConsumerStatefulWidget {
  const TwoFactorCodeScreen({super.key});

  @override
  ConsumerState<TwoFactorCodeScreen> createState() =>
      _TwoFactorCodeScreenState();
}

class _TwoFactorCodeScreenState extends ConsumerState<TwoFactorCodeScreen> {
  final _code = TextEditingController();
  final _recovery = TextEditingController();
  bool _useRecovery = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _recovery.dispose();
    super.dispose();
  }

  Future<void> _verify({String? code}) async {
    final recovery = _recovery.text.trim();
    if (_busy) return;
    if (_useRecovery && recovery.isEmpty) {
      setState(() => _error = 'Enter one of your recovery codes.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .verifyTwoFactor(
            code: _useRecovery ? null : code,
            recoveryCode: _useRecovery ? recovery : null,
          );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.code != 'INVALID_TWO_FACTOR_CODE'
            ? friendlyError(e)
            : _useRecovery
            ? 'That recovery code isn\'t right, or it was already used.'
            : 'That code isn\'t right. Check the app and try again.';
      });
      _code.clear();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
      _code.clear();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Two-factor login',
      intro: _useRecovery
          ? 'Enter one of the recovery codes you saved when you set up two-factor login.'
          : 'Enter the 6-digit code from your authenticator app.',
      leading: IconButton(
        tooltip: 'Back to sign in',
        icon: const Icon(AppIcons.backAndroid),
        onPressed: () => ref.read(sessionProvider.notifier).cancelTwoFactor(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_useRecovery)
            AppTextField(
              label: 'Recovery code',
              hint: '7K3QD-M9XWP',
              controller: _recovery,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _verify(),
            )
          else
            CodeInput(
              controller: _code,
              hasError: _error != null,
              enabled: !_busy,
              onCompleted: (c) => _verify(code: c),
            ),
          const SizedBox(height: Space.x5),
          if (_error != null) ...[
            FormErrorBox(_error!),
            const SizedBox(height: Space.x4),
          ],
          if (_useRecovery)
            AppButton(label: 'Verify', loading: _busy, onPressed: _verify)
          else if (_busy)
            const Center(
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          const SizedBox(height: Space.x2),
          AppButton(
            label: _useRecovery
                ? 'Use the authenticator app instead'
                : 'Use a recovery code instead',
            variant: ButtonVariant.link,
            onPressed: () => setState(() {
              _useRecovery = !_useRecovery;
              _error = null;
            }),
          ),
        ],
      ),
    );
  }
}
