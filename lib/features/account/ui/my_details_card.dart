import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/phone.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/soft.dart';
import '../../auth/models/me.dart';
import '../../auth/session_controller.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../../users/data/edit_user.dart';

/// The Super Admin's own name, phone, email and employee code (`PATCH
/// /users/me`, BR-1.11): nobody else can edit a Super Admin. A new phone
/// asks for their password and signs out their other devices.
class MyDetailsCard extends ConsumerStatefulWidget {
  const MyDetailsCard({super.key, required this.me});
  final Me me;

  @override
  ConsumerState<MyDetailsCard> createState() => _MyDetailsCardState();
}

class _MyDetailsCardState extends ConsumerState<MyDetailsCard> {
  Me get _me => widget.me;
  late final _name = TextEditingController(text: _me.name);
  late final _phone = TextEditingController(text: _me.phone);
  late final _email = TextEditingController(text: _me.email ?? '');
  late final _code = TextEditingController(text: _me.employeeCode ?? '');
  bool _submitted = false;
  bool _saving = false;
  String? _problem;
  Map<String, String> _server = const {};

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _clean(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  Map<String, Object?> get _body => {
    if (_name.text.trim() != _me.name) 'name': _name.text.trim(),
    if (_phone.text != _me.phone) 'phone': _phone.text,
    if (_clean(_email) != _me.email) 'email': _clean(_email),
    if (_clean(_code) != _me.employeeCode) 'employeeCode': _clean(_code),
  };

  Map<String, String?> get _local => {
    'name': switch (_name.text.trim()) {
      '' => 'Enter your full name.',
      final n when n.length > 100 => 'Use at most 100 characters.',
      _ => null,
    },
    'phone': _phone.text.isEmpty
        ? 'Enter your mobile number. It is your sign-in.'
        : bdMobileError(_phone.text),
    'email': switch (_email.text.trim()) {
      '' => null,
      final e when !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e) =>
        'Enter an email like name@example.com, or leave it empty.',
      _ => null,
    },
  };

  String? _err(String f) => _server[f] ?? (_submitted ? _local[f] : null);

  void _edited(String f) => setState(() {
    _server = {..._server}..remove(f);
  });

  /// The password for a new sign-in number, or null when cancelled.
  Future<String?> _askPassword() => showDialog<String>(
    context: context,
    builder: (_) => const _PasswordDialog(),
  );

  Future<void> _save() async {
    setState(() {
      _submitted = true;
      _problem = null;
      _server = const {};
    });
    if (_local.values.any((e) => e != null)) {
      setState(() => _problem = 'Check the fields marked in red.');
      return;
    }
    final body = _body;
    if (body.isEmpty) return;
    final newPhone = body.containsKey('phone');
    if (newPhone) {
      final password = await _askPassword();
      if (password == null || !mounted) return;
      body['currentPassword'] = password;
    }
    setState(() => _saving = true);
    try {
      await ref.read(editUserRepositoryProvider).updateMe(body);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              newPhone ? 'Saved. Your other devices are signed out.' : 'Saved.',
            ),
          ),
        );
      // A new profile rebuilds this card with the saved values.
      await ref.read(sessionProvider.notifier).reloadMe().catchError((_) {});
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _server = switch (e.code) {
          'INVALID_CREDENTIALS' => {
            'phone': "That password isn't right. The number wasn't changed.",
          },
          'PHONE_TAKEN' => {
            'phone': 'Someone already signs in with this number.',
          },
          'CONFLICT' => {
            for (final f in e.fieldErrors.keys)
              f: f == 'email'
                  ? 'Someone already has this email.'
                  : f == 'employeeCode'
                  ? 'Someone already has this employee code.'
                  : e.fieldErrors[f]!,
          },
          _ => {
            for (final f in e.fieldErrors.entries)
              (f.key == 'currentPassword' ? 'phone' : f.key): f.value,
          },
        };
        _problem = _server.isNotEmpty
            ? 'Not saved. Check the fields marked in red.'
            : 'Not saved. ${friendlyError(e)}';
      });
    } catch (e) {
      if (mounted) setState(() => _problem = 'Not saved. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dirty = _body.isNotEmpty;
    return SoftCard(
      padding: const EdgeInsets.all(Space.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('My details', style: AppText.cardTitle),
          const SizedBox(height: Space.x4),
          AppTextField(
            label: 'Full name',
            controller: _name,
            errorText: _err('name'),
            textInputAction: TextInputAction.next,
            onChanged: (_) => _edited('name'),
          ),
          const SizedBox(height: Space.x4),
          AppTextField(
            label: 'Mobile number',
            helper: 'Your sign-in. A new number asks for your password.',
            controller: _phone,
            keyboardType: TextInputType.phone,
            inputFormatters: const [BdMobileFormatter()],
            errorText: _err('phone'),
            textInputAction: TextInputAction.next,
            onChanged: (_) => _edited('phone'),
          ),
          const SizedBox(height: Space.x4),
          AppTextField(
            label: 'Email (optional)',
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            errorText: _err('email'),
            textInputAction: TextInputAction.next,
            onChanged: (_) => _edited('email'),
          ),
          const SizedBox(height: Space.x4),
          AppTextField(
            label: 'Employee code (optional)',
            controller: _code,
            errorText: _err('employeeCode'),
            onChanged: (_) => _edited('employeeCode'),
          ),
          if (_problem != null) ...[
            const SizedBox(height: Space.x4),
            FormErrorBox(_problem!),
          ],
          const SizedBox(height: Space.x4),
          FilledButton(
            onPressed: _saving || !dirty ? null : _save,
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size.fromHeight(Sizes.touchTarget),
            ),
            child: Text(_saving ? 'Saving…' : 'Save my details'),
          ),
        ],
      ),
    );
  }
}

/// Asks the Super Admin's password before their sign-in number changes.
/// Owns its text field, so it lives until the dialog has closed.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _c.text.isEmpty ? null : _c.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Change your sign-in number?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Your other devices are signed out. Enter your password to go '
            'on.',
            style: AppText.body,
          ),
          const SizedBox(height: Space.x3),
          AppTextField(
            label: 'Your password',
            controller: _c,
            obscure: true,
            autofocus: true,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _done(),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _done, child: const Text('Change')),
    ],
  );
}
