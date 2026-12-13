import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/phone.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../session_controller.dart';
import 'auth_scaffold.dart';

/// Phone number + password (D-038 / Q-019).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void initState() {
    super.initState();
    final s = ref.read(sessionProvider);
    if (s is SignedOut) _error = s.message;
  }

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  /// A field's error goes once the person types in it.
  void _clearFieldError(String field) {
    if (!_fieldErrors.containsKey(field)) return;
    setState(() => _fieldErrors = {..._fieldErrors}..remove(field));
  }

  Future<void> _submit() async {
    final phone = _phone.text.trim();
    final password = _password.text;
    final phoneError = phone.isEmpty
        ? 'Enter your phone number.'
        : bdMobileError(phone);
    setState(() {
      _fieldErrors = {
        'phone': ?phoneError,
        if (password.isEmpty) 'password': 'Enter your password.',
      };
      _error = null;
    });
    if (_fieldErrors.isNotEmpty) return;

    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).login(phone, password);
      TextInput.finishAutofillContext();
    } on ApiException catch (e) {
      setState(() {
        _error = friendlyError(e);
        _fieldErrors = e.fieldErrors;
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
      title: 'Sign In',
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              label: 'Phone number',
              hint: '01711000000',
              controller: _phone,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.telephoneNumber],
              inputFormatters: const [BdMobileFormatter()],
              errorText: _fieldErrors['phone'],
              onChanged: (_) => _clearFieldError('phone'),
            ),
            const SizedBox(height: Space.x4),
            AppTextField(
              label: 'Password',
              controller: _password,
              obscure: true,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) => _submit(),
              errorText: _fieldErrors['password'],
              onChanged: (_) => _clearFieldError('password'),
            ),
            const SizedBox(height: Space.x5),
            if (_error != null) ...[
              FormErrorBox(_error!),
              const SizedBox(height: Space.x4),
            ],
            AppButton(label: 'Sign In', loading: _busy, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}
