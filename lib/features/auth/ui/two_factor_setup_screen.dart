import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/code_input.dart';
import '../data/auth_repository.dart';
import '../session_controller.dart';
import 'auth_scaffold.dart';

/// Two-factor setup (design guide §13.2, D-065): install an authenticator,
/// scan the QR code or copy the key, enter a code, then save the 10
/// recovery codes. While it's required there's no way past this screen
/// except logging out; while optional there's "Skip for now".
class TwoFactorSetupScreen extends ConsumerStatefulWidget {
  const TwoFactorSetupScreen({super.key});

  @override
  ConsumerState<TwoFactorSetupScreen> createState() =>
      _TwoFactorSetupScreenState();
}

class _TwoFactorSetupScreenState extends ConsumerState<TwoFactorSetupScreen> {
  final _code = TextEditingController();
  TwoFactorSetup? _setup;
  Uint8List? _qr;
  List<String>? _recoveryCodes;
  bool _saved = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await ref.read(authRepositoryProvider).startTwoFactorSetup();
      final b64 = s.qrPngDataUrl.substring(s.qrPngDataUrl.indexOf(',') + 1);
      setState(() {
        _setup = s;
        _qr = base64Decode(b64);
      });
    } catch (e) {
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enable(String code) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final codes = await ref
          .read(sessionProvider.notifier)
          .enableTwoFactor(code);
      setState(() => _recoveryCodes = codes);
    } on ApiException catch (e) {
      setState(
        () => _error = e.code != 'INVALID_TWO_FACTOR_CODE'
            ? friendlyError(e)
            : 'That code isn\'t right. Check the app and try again.',
      );
      _code.clear();
    } catch (e) {
      setState(() => _error = friendlyError(e));
      _code.clear();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _skip() async {
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).skipTwoFactor();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _copy(String text, String what) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$what copied')));
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final required = session is SignedIn && session.me.twoFactor.required;

    return AuthScaffold(
      title: _recoveryCodes == null
          ? 'Set Up Two-factor Login'
          : 'Save Your Recovery Codes',
      intro: _recoveryCodes == null
          ? 'Two-factor login keeps your account safe even if someone learns your password.'
          : 'Each code works once if you lose your phone. They won\'t be shown again.',
      leading: TextButton(
        onPressed: () => ref.read(sessionProvider.notifier).logout(),
        child: const Text('Log Out'),
      ),
      child: _recoveryCodes != null
          ? _recoveryStep()
          : _setupSteps(required: required),
    );
  }

  Widget _setupSteps({required bool required}) {
    final s = _setup;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Step(
          n: 1,
          text:
              'Install an authenticator app, such as Google Authenticator '
              'or Microsoft Authenticator.',
        ),
        const _Step(
          n: 2,
          text:
              'In the app, add an account and scan this QR code. '
              'Or copy the key and enter it by hand.',
        ),
        if (s == null && _busy)
          const Padding(
            padding: EdgeInsets.all(Space.x6),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        if (_qr != null) ...[
          Center(
            child: Container(
              padding: const EdgeInsets.all(Space.x2),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(Radii.card),
              ),
              child: Image.memory(
                _qr!,
                width: 180,
                height: 180,
                semanticLabel: 'QR code for your authenticator app',
              ),
            ),
          ),
          const SizedBox(height: Space.x3),
          Container(
            padding: const EdgeInsets.only(left: Space.x3),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(Radii.control),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    s!.secret,
                    style: AppText.body.copyWith(
                      fontFamily: 'monospace',
                      color: AppColors.fg,
                    ),
                  ),
                ),
                AppButton(
                  label: 'Copy',
                  variant: ButtonVariant.link,
                  size: ButtonSize.sm,
                  expand: false,
                  onPressed: () => _copy(s.secret, 'Key'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.x4),
          const _Step(n: 3, text: 'Enter the 6-digit code the app shows.'),
          CodeInput(
            controller: _code,
            hasError: _error != null,
            enabled: !_busy,
            onCompleted: _enable,
          ),
        ],
        const SizedBox(height: Space.x4),
        if (_error != null) ...[
          FormErrorBox(_error!),
          const SizedBox(height: Space.x3),
          if (s == null)
            AppButton(
              label: 'Try Again',
              variant: ButtonVariant.outline,
              onPressed: _start,
            ),
        ],
        if (!required) ...[
          const SizedBox(height: Space.x2),
          AppButton(
            label: 'Skip for now',
            variant: ButtonVariant.link,
            onPressed: _busy ? null : _skip,
          ),
        ],
      ],
    );
  }

  Widget _recoveryStep() {
    final codes = _recoveryCodes!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(Space.x4),
          decoration: BoxDecoration(
            color: AppColors.surfaceSubtle,
            borderRadius: BorderRadius.circular(Radii.control),
          ),
          child: GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 4,
            children: [
              for (final c in codes)
                Center(
                  child: Text(
                    c,
                    style: AppText.bodyStrong.copyWith(
                      fontFamily: 'monospace',
                      fontFeatures: AppText.tabular,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.x3),
        // TODO(share): add Download/Share (share_plus) next to Copy.
        AppButton(
          label: 'Copy Codes',
          variant: ButtonVariant.outline,
          size: ButtonSize.md,
          onPressed: () => _copy(codes.join('\n'), 'Recovery codes'),
        ),
        const SizedBox(height: Space.x3),
        CheckboxListTile(
          value: _saved,
          onChanged: (v) => setState(() => _saved = v ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text('I\'ve saved these codes', style: AppText.body),
        ),
        const SizedBox(height: Space.x2),
        AppButton(
          label: 'Continue',
          onPressed: _saved
              ? () => ref.read(sessionProvider.notifier).reloadMe()
              : null,
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.n, required this.text});
  final int n;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.primarySubtle,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$n',
              style: AppText.label.copyWith(color: AppColors.primary),
            ),
          ),
          const SizedBox(width: Space.x3),
          Expanded(child: Text(text, style: AppText.body)),
        ],
      ),
    );
  }
}
