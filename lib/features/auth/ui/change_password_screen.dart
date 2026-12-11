import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../session_controller.dart';
import 'auth_scaffold.dart';

/// Change password: forced on first login (`mustChangePassword`), or from
/// More › Change Password. Rules are listed with live ticks (§13.2).
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key, this.forced = false});

  /// Forced: no way back except logging out.
  final bool forced;

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _tried = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void initState() {
    super.initState();
    for (final c in [_current, _next, _confirm]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  // Server rule (ChangePasswordDto): 8 to 128 characters, different from
  // the current one.
  List<(String, bool)> get _rules => [
    ('8 to 128 characters', _next.text.length >= 8 && _next.text.length <= 128),
    (
      'Different from your current password',
      _next.text.isNotEmpty && _next.text != _current.text,
    ),
    (
      'Both new passwords match',
      _next.text.isNotEmpty && _next.text == _confirm.text,
    ),
  ];

  Future<void> _submit() async {
    setState(() {
      _tried = true;
      _error = null;
      _fieldErrors = const {};
    });
    if (_current.text.isEmpty || _rules.any((r) => !r.$2)) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(sessionProvider.notifier)
          .changePassword(_current.text, _next.text);
      if (mounted && !widget.forced && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } on ApiException catch (e) {
      setState(() {
        _fieldErrors = e.fieldErrors;
        _error = e.fieldErrors.isNotEmpty
            ? null
            : e.code == 'INVALID_CREDENTIALS'
            ? 'Your current password isn\'t right.'
            : friendlyError(e);
      });
    } catch (e) {
      setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Change Password',
      intro: widget.forced
          ? 'Choose a new password before you continue.'
          : null,
      leading: widget.forced
          ? TextButton(
              onPressed: () => ref.read(sessionProvider.notifier).logout(),
              child: const Text('Log Out'),
            )
          // Opened from More: a way back besides the system gesture.
          : Navigator.of(context).canPop()
          ? const BackButton()
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            label: 'Current password',
            controller: _current,
            obscure: true,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.password],
            errorText:
                _fieldErrors['currentPassword'] ??
                (_tried && _current.text.isEmpty
                    ? 'Enter your current password.'
                    : null),
          ),
          const SizedBox(height: Space.x4),
          AppTextField(
            label: 'New password',
            controller: _next,
            obscure: true,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            errorText: _fieldErrors['newPassword'],
          ),
          const SizedBox(height: Space.x4),
          AppTextField(
            label: 'Confirm new password',
            controller: _confirm,
            obscure: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: Space.x3),
          for (final (label, ok) in _rules)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.x1),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    ok ? AppIcons.check : AppIcons.minus,
                    size: Sizes.iconSm,
                    color: ok
                        ? AppColors.success
                        : (_tried ? AppColors.danger : AppColors.mutedFg),
                  ),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: Text(
                      label,
                      style: AppText.caption.copyWith(
                        color: ok ? AppColors.text : AppColors.mutedFg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: Space.x4),
          if (_error != null) ...[
            FormErrorBox(_error!),
            const SizedBox(height: Space.x4),
          ],
          AppButton(
            label: 'Change Password',
            loading: _busy,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
