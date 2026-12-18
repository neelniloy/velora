import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/format/phone.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/retry_message.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/models/me.dart';
import '../../auth/session_controller.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../../roles/data/roles.dart';
import '../data/add_user.dart';
import '../data/approvals.dart';
import '../data/edit_user.dart';
import '../data/user_detail.dart';
import '../data/users_list.dart';
import 'add_user_screen.dart' show ManagerSheet;
import 'user_photo.dart';

/// Whether [me] may edit [u] here: `users.update`, on someone with a lower
/// role (users-roles.md "Edit user screen"). Nobody edits a Super Admin.
bool canEditUser(Me me, UserDetail u) =>
    me.can('users.update') && me.id != u.id && u.roleLevel < me.role.level;

/// Edit a person (`PATCH /users/:id`): photo (saved at once), name, phone
/// (the Super Admin only; it's their sign-in), email, employee code, role
/// and manager; and Reset password and Deactivate / Activate. Sends only
/// what changed. Pops with the saved user.
class EditUserScreen extends ConsumerWidget {
  const EditUserScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userDetailProvider(id));
    if (user.value case final u?) return _Form(key: ValueKey(id), user: u);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Edit person'),
            Expanded(
              child: user.hasError
                  ? RetryMessage(
                      message: friendlyError(user.error!),
                      onRetry: () => ref.invalidate(userDetailProvider(id)),
                    )
                  : const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({super.key, required this.user});
  final UserDetail user;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  UserDetail get _u => widget.user;
  late final _name = TextEditingController(text: _u.name);
  late final _phone = TextEditingController(text: _u.phone);
  late final _email = TextEditingController(text: _u.email ?? '');
  late final _code = TextEditingController(text: _u.employeeCode ?? '');
  late String? _roleId = _u.roleId;
  late int _roleLevel = _u.roleLevel;

  /// Their manager now; the level is known once the list has loaded.
  late Manager? _manager = _u.reportsToId == null
      ? null
      : Manager(_u.reportsToId!, _u.reportsTo ?? '', '', 1 << 30);

  /// Photo, status and password changes are saved at once: the list and
  /// details are re-read when this screen closes.
  bool _changedElsewhere = false;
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

  Me? get _me => switch (ref.read(sessionProvider)) {
    SignedIn(:final me) => me,
    _ => null,
  };

  bool get _canPhone => _me?.can('security.manage') ?? false;

  String? _clean(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  /// Only what changed, as the API takes it.
  Map<String, Object?> get _body => {
    if (_name.text.trim() != _u.name) 'name': _name.text.trim(),
    if (_canPhone && _phone.text != _u.phone) 'phone': _phone.text,
    if (_clean(_email) != _u.email) 'email': _clean(_email),
    if (_clean(_code) != _u.employeeCode) 'employeeCode': _clean(_code),
    if (_roleId != null && _roleId != _u.roleId) 'roleId': _roleId,
    if (_manager != null && _manager!.id != _u.reportsToId)
      'reportsTo': _manager!.id,
  };

  bool get _dirty => _body.isNotEmpty;

  Map<String, String?> get _local => {
    'name': switch (_name.text.trim()) {
      '' => 'Enter their full name.',
      final n when n.length > 100 => 'Use at most 100 characters.',
      _ => null,
    },
    'phone': _canPhone
        ? (_phone.text.isEmpty
              ? 'Enter their mobile number. It is their sign-in.'
              : bdMobileError(_phone.text))
        : null,
    'email': switch (_email.text.trim()) {
      '' => null,
      final e when !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e) =>
        'Enter an email like name@example.com, or leave it empty.',
      _ => null,
    },
    'reportsTo': _manager == null && _u.reportsToId != null
        ? 'Pick who they report to.'
        : null,
  };

  String? _err(String f) => _server[f] ?? (_submitted ? _local[f] : null);

  void _clear(String f) => setState(() => _server = {..._server}..remove(f));

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  void _pickRole(Role r) => setState(() {
    _roleId = r.id;
    _roleLevel = r.level;
    _server = {..._server}..remove('roleId');
    // A manager who no longer outranks the role goes.
    if (_manager != null && _manager!.level <= r.level) _manager = null;
  });

  Future<void> _chooseManager(List<Manager> eligible) async {
    final picked = await showModalBottomSheet<Manager>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bg,
      builder: (_) => ManagerSheet(managers: eligible, selected: _manager),
    );
    if (picked != null) {
      setState(() {
        _manager = picked;
        _server = {..._server}..remove('reportsTo');
      });
    }
  }

  Future<bool> _ask(String title, String text, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  void _refreshLists() {
    ref.invalidate(userDetailProvider(_u.id));
    ref.invalidate(usersFirstPageProvider);
    ref.invalidate(userCountsProvider);
    ref.invalidate(pendingCountProvider);
  }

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
    if (body.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final newPhone = body.containsKey('phone');
    if (newPhone &&
        !await _ask(
          'Change their sign-in number?',
          "They'll be signed out on every device and must log in with the "
              'new number.',
          'Change',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      final saved = await ref
          .read(editUserRepositoryProvider)
          .update(_u.id, body);
      _refreshLists();
      if (!mounted) return;
      _say(
        newPhone
            ? 'Saved. ${saved.name} is signed out everywhere and logs in '
                  'with ${saved.phone}.'
            : 'Saved.',
      );
      Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _server = switch (e.code) {
          'PHONE_TAKEN' => {
            'phone': 'Someone already signs in with this number.',
          },
          'FORBIDDEN' when e.fieldErrors.containsKey('phone') => {
            'phone': 'Only a Super Admin can change the phone number.',
          },
          'CONFLICT' => {
            for (final f in e.fieldErrors.keys)
              f: f == 'email'
                  ? 'Someone already has this email.'
                  : f == 'employeeCode'
                  ? 'Someone already has this employee code.'
                  : e.fieldErrors[f]!,
          },
          'INVALID_MANAGER' => {
            'reportsTo':
                'They can no longer be a manager here. Pick someone else.',
          },
          'HIERARCHY_CONFLICT' => {
            'roleId':
                'Someone who reports to them would be at or above this '
                'role. Move them first.',
          },
          'ROLE_LEVEL_NOT_ALLOWED' => {
            'roleId': 'You can only give roles below your own.',
          },
          _ => e.fieldErrors,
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

  Future<void> _resetPassword() async {
    final password = makeTempPassword();
    if (!await _ask(
      'Set a temporary password?',
      '${_u.name} is signed out everywhere and chooses their own password '
          'at the next sign-in. A lockout is cleared too.',
      'Set password',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      await ref.read(editUserRepositoryProvider).resetPassword(_u.id, password);
      _changedElsewhere = true;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Text('Temporary password'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Give it to ${_u.name}:', style: AppText.body),
              const SizedBox(height: Space.x3),
              SelectableText(
                password,
                style: AppText.headline.copyWith(
                  fontFeatures: AppText.tabular,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => SharePlus.instance.share(
                ShareParams(
                  text:
                      'Velora sign-in: ${_u.phone}\n'
                      'Temporary password: $password',
                ),
              ),
              child: const Text('Share'),
            ),
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: password));
                if (c.mounted) {
                  ScaffoldMessenger.of(c).showSnackBar(
                    const SnackBar(content: Text('Password copied.')),
                  );
                }
              },
              child: const Text('Copy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) _say('Not set. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setActive(bool active) async {
    final ok = active
        ? await _ask(
            'Activate ${_u.name}?',
            'They can sign in again.',
            'Activate',
          )
        : await _ask(
            'Deactivate ${_u.name}?',
            "They're signed out at once and can't sign in until someone "
                'activates them.',
            'Deactivate',
          );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      final saved = await ref
          .read(editUserRepositoryProvider)
          .setActive(_u.id, active: active);
      _refreshLists();
      if (!mounted) return;
      _say(active ? '${saved.name} is active.' : '${saved.name} is inactive.');
      Navigator.of(context).pop(saved);
    } catch (e) {
      if (mounted) _say('Not changed. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _fieldError(String? e) => e == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: Space.x2),
          child: Text(
            e,
            style: AppText.caption.copyWith(color: AppColors.danger),
          ),
        );

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final rolesAsync = ref.watch(rolesProvider);
    final managersAsync = ref.watch(managersProvider);
    final roles = [
      for (final r in rolesAsync.value?.data ?? const <Role>[])
        if (r.level < me.role.level) r,
    ]..sort((a, b) => b.level.compareTo(a.level));
    final managers = managersAsync.value ?? const <Manager>[];
    // The real level of their manager, once known.
    if (_manager case final m? when m.level == 1 << 30) {
      final known = managers.where((x) => x.id == m.id).firstOrNull;
      if (known != null) _manager = known;
    }
    final eligible = [
      for (final m in managers)
        if (m.level > _roleLevel && m.id != _u.id) m,
    ];
    final canStatus = me.can('users.deactivate');

    return PopScope(
      canPop: !_dirty || _saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          if (_changedElsewhere) _refreshLists();
          return;
        }
        if (await _ask(
              'Discard your changes?',
              "What you've changed will be lost.",
              'Discard',
            ) &&
            context.mounted) {
          if (_changedElsewhere) _refreshLists();
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: WarmBackground(
          child: Column(
            children: [
              const SoftHeader(title: 'Edit person'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    Space.x6,
                  ),
                  children: [
                    EditablePhoto(
                      name: _u.name,
                      avatarUrl: _u.avatarUrl,
                      userId: _u.id,
                      onSaved: (_) => _changedElsewhere = true,
                    ),
                    const SizedBox(height: Space.x3),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppTextField(
                            label: 'Full name',
                            controller: _name,
                            errorText: _err('name'),
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => _clear('name'),
                          ),
                          const SizedBox(height: Space.x4),
                          AppTextField(
                            label: 'Mobile number',
                            hint: '01711000000',
                            helper: _canPhone
                                ? 'Their sign-in. A new number signs them out '
                                      'everywhere.'
                                : 'Only a Super Admin can change the phone '
                                      'number.',
                            controller: _phone,
                            readOnly: !_canPhone,
                            keyboardType: TextInputType.phone,
                            inputFormatters: const [BdMobileFormatter()],
                            errorText: _err('phone'),
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => _clear('phone'),
                          ),
                          const SizedBox(height: Space.x4),
                          AppTextField(
                            label: 'Email (optional)',
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            errorText: _err('email'),
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => _clear('email'),
                          ),
                          const SizedBox(height: Space.x4),
                          AppTextField(
                            label: 'Employee code (optional)',
                            hint: 'SO-0042',
                            controller: _code,
                            errorText: _err('employeeCode'),
                            onChanged: (_) => _clear('employeeCode'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Role', style: AppText.label),
                          const SizedBox(height: Space.x2),
                          switch (rolesAsync) {
                            AsyncValue(hasValue: true) => Wrap(
                              spacing: Space.x2,
                              runSpacing: Space.x2,
                              children: [
                                for (final r in roles)
                                  PillChip(
                                    label: r.name,
                                    selected: _roleId == r.id,
                                    onTap: () => _pickRole(r),
                                  ),
                              ],
                            ),
                            AsyncError(:final error) => Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    friendlyError(error),
                                    style: AppText.caption,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      ref.invalidate(rolesProvider),
                                  child: const Text('Try again'),
                                ),
                              ],
                            ),
                            _ => const LinearProgressIndicator(
                              color: AppColors.primary,
                            ),
                          },
                          _fieldError(_err('roleId')),
                          const SizedBox(height: Space.x5),
                          Text('Reports to', style: AppText.label),
                          const SizedBox(height: Space.x2),
                          SoftCard(
                            color: AppColors.panel,
                            padding: const EdgeInsets.all(Space.x4),
                            onTap: managersAsync.hasValue
                                ? () => _chooseManager(eligible)
                                : null,
                            semanticLabel: _manager == null
                                ? 'Reports to: pick someone'
                                : 'Reports to ${_manager!.name}',
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _manager == null
                                        ? 'Pick someone'
                                        : _manager!.roleName.isEmpty
                                        ? _manager!.name
                                        : '${_manager!.name} '
                                              '(${_manager!.roleName})',
                                    style: _manager == null
                                        ? AppText.body.copyWith(
                                            color: AppColors.textTertiary,
                                          )
                                        : AppText.body,
                                  ),
                                ),
                                const Icon(
                                  AppIcons.chevronRight,
                                  size: Sizes.iconSm,
                                  color: AppColors.textTertiary,
                                ),
                              ],
                            ),
                          ),
                          _fieldError(_err('reportsTo')),
                        ],
                      ),
                    ),
                    if (_problem != null) ...[
                      const SizedBox(height: Space.x4),
                      FormErrorBox(_problem!),
                    ],
                    const SectionHeader(title: 'Sign-in'),
                    SoftCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(
                              AppIcons.key,
                              color: AppColors.primary,
                            ),
                            title: Text(
                              'Set a temporary password',
                              style: AppText.body,
                            ),
                            subtitle: Text(
                              'For a forgotten password or a lockout',
                              style: AppText.caption,
                            ),
                            enabled: !_saving,
                            onTap: _resetPassword,
                          ),
                          if (canStatus && _u.status == 'active') ...[
                            const Divider(height: 1, indent: Space.x4),
                            ListTile(
                              leading: const Icon(
                                AppIcons.userOff,
                                color: AppColors.danger,
                              ),
                              title: Text(
                                'Deactivate',
                                style: AppText.body.copyWith(
                                  color: AppColors.danger,
                                ),
                              ),
                              subtitle: Text(
                                'Signs them out; they can’t sign in',
                                style: AppText.caption,
                              ),
                              enabled: !_saving,
                              onTap: () => _setActive(false),
                            ),
                          ],
                          if (canStatus && _u.status == 'inactive') ...[
                            const Divider(height: 1, indent: Space.x4),
                            ListTile(
                              leading: const Icon(
                                AppIcons.check,
                                color: AppColors.primary,
                              ),
                              title: Text('Activate', style: AppText.body),
                              subtitle: Text(
                                'They can sign in again',
                                style: AppText.caption,
                              ),
                              enabled: !_saving,
                              onTap: () => _setActive(true),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: Space.x4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: Text(_saving ? 'Saving…' : 'Save'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
