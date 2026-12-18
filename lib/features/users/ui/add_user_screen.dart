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
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../../roles/data/roles.dart';
import '../data/add_user.dart';
import '../data/user_detail.dart';

/// Add a person (`users.create`, docs/api/users-roles.md "App
/// implementation"): a role below the creator's, a manager above that role,
/// and a temporary password they change at first sign-in. An Admin's new
/// user is active at once; anyone else's waits for approval. Pops with the
/// new user once its password has been shown.
class AddUserScreen extends ConsumerStatefulWidget {
  const AddUserScreen({super.key});

  @override
  ConsumerState<AddUserScreen> createState() => _AddUserScreenState();
}

class _AddUserScreenState extends ConsumerState<AddUserScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController(text: makeTempPassword());
  Role? _role;
  Manager? _manager;

  /// A role or manager picked by hand (the automatic picks don't count
  /// as something to lose).
  bool _picked = false;
  bool _submitted = false;
  bool _saving = false;
  String? _problem;

  /// Server-side field errors from the last try, by field.
  Map<String, String> _server = const {};

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _code, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _dirty =>
      _name.text.trim().isNotEmpty ||
      _phone.text.isNotEmpty ||
      _email.text.trim().isNotEmpty ||
      _code.text.trim().isNotEmpty ||
      _picked;

  String? get _nameError {
    final n = _name.text.trim();
    if (n.isEmpty) return 'Enter their full name.';
    if (n.length > 100) return 'Use at most 100 characters.';
    return null;
  }

  String? get _phoneError {
    final p = _phone.text;
    if (p.isEmpty) return 'Enter their mobile number. It is their sign-in.';
    return bdMobileError(p);
  }

  String? get _emailError {
    final e = _email.text.trim();
    if (e.isEmpty) return null;
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)
        ? null
        : 'Enter an email like name@example.com, or leave it empty.';
  }

  String? get _passwordError {
    final p = _password.text;
    if (p.length < 8) return 'Use at least 8 characters.';
    if (p.length > 128) return 'Use at most 128 characters.';
    return null;
  }

  String? get _roleError => _role == null ? 'Pick a role.' : null;
  String? get _managerError =>
      _manager == null ? 'Pick who they report to.' : null;

  bool get _valid =>
      _nameError == null &&
      _phoneError == null &&
      _emailError == null &&
      _passwordError == null &&
      _roleError == null &&
      _managerError == null;

  void _pickRole(Role r, List<Manager> managers, String meId) {
    setState(() {
      _role = r;
      _server = {..._server}..remove('roleId');
      // Keep the manager only if they're still above the role; otherwise
      // the creator, when they can be.
      if (_manager != null && _manager!.level <= r.level) _manager = null;
      _manager ??= managers
          .where((m) => m.id == meId && m.level > r.level)
          .firstOrNull;
    });
  }

  Future<void> _save(bool approvedAtOnce) async {
    setState(() {
      _submitted = true;
      _problem = null;
      _server = const {};
    });
    if (!_valid) {
      setState(() => _problem = 'Check the fields marked in red.');
      return;
    }
    setState(() => _saving = true);
    try {
      final user = await ref
          .read(addUserRepositoryProvider)
          .create(
            NewUser(
              name: _name.text.trim(),
              phone: _phone.text,
              password: _password.text,
              roleId: _role!.id,
              reportsTo: _manager!.id,
              email: _email.text.trim().isEmpty ? null : _email.text.trim(),
              employeeCode: _code.text.trim().isEmpty
                  ? null
                  : _code.text.trim(),
            ),
          );
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _CreatedScreen(user: user, password: _password.text),
        ),
      );
      if (mounted) Navigator.of(context).pop(user);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _server = switch (e.code) {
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
          'INVALID_MANAGER' => {
            'reportsTo':
                'They can no longer be a manager here. Pick someone else.',
          },
          'ROLE_LEVEL_NOT_ALLOWED' => {
            'roleId': 'You can only add roles below your own.',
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

  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Discard this person?'),
          content: const Text("The details you've typed will be lost."),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      ) ??
      false;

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
        _picked = true;
        _manager = picked;
        _server = {..._server}..remove('reportsTo');
      });
    }
  }

  String? _err(String field, String? local) =>
      _server[field] ?? (_submitted ? local : null);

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
    final eligible = [
      for (final m in managers)
        if (_role == null || m.level > _role!.level) m,
    ];
    // Only one role below mine (an ASM adds SOs): pick it.
    if (_role == null && roles.length == 1 && managersAsync.hasValue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _role == null) _pickRole(roles.single, managers, me.id);
      });
    }
    final approvedAtOnce = me.role.level >= 90;

    return PopScope(
      canPop: !_dirty || _saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: WarmBackground(
          child: Column(
            children: [
              const SoftHeader(title: 'Add a person'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x2,
                    Space.x4,
                    Space.x6,
                  ),
                  children: [
                    Text(
                      approvedAtOnce
                          ? 'They can sign in as soon as you save.'
                          : 'An Admin approves them before they can sign in.',
                      style: AppText.caption,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: Space.x3),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppTextField(
                            label: 'Full name',
                            controller: _name,
                            errorText: _err('name', _nameError),
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: Space.x4),
                          AppTextField(
                            label: 'Mobile number',
                            hint: '01711000000',
                            helper:
                                'They sign in with it. It can’t be changed later.',
                            controller: _phone,
                            keyboardType: TextInputType.phone,
                            inputFormatters: const [BdMobileFormatter()],
                            errorText: _err('phone', _phoneError),
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => setState(
                              () => _server = {..._server}..remove('phone'),
                            ),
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
                            AsyncValue(:final value?) when roles.isEmpty =>
                              Text(
                                value.data.isEmpty
                                    ? 'No roles loaded.'
                                    : 'There are no roles below yours to add.',
                                style: AppText.caption,
                              ),
                            AsyncValue(hasValue: true) => Wrap(
                              spacing: Space.x2,
                              runSpacing: Space.x2,
                              children: [
                                for (final r in roles)
                                  PillChip(
                                    label: r.name,
                                    selected: _role?.id == r.id,
                                    onTap: () {
                                      _picked = true;
                                      _pickRole(r, managers, me.id);
                                    },
                                  ),
                              ],
                            ),
                            AsyncError(:final error) => _Retry(
                              message: friendlyError(error),
                              onRetry: () => ref.invalidate(rolesProvider),
                            ),
                            _ => const LinearProgressIndicator(
                              color: AppColors.primary,
                            ),
                          },
                          if (_err('roleId', _roleError) case final e?) ...[
                            const SizedBox(height: Space.x2),
                            _FieldError(e),
                          ],
                          const SizedBox(height: Space.x5),
                          Text('Reports to', style: AppText.label),
                          const SizedBox(height: Space.x2),
                          switch (managersAsync) {
                            AsyncData() => SoftCard(
                              color: AppColors.panel,
                              padding: const EdgeInsets.all(Space.x4),
                              onTap: _role == null
                                  ? null
                                  : () => _chooseManager(eligible),
                              semanticLabel: _manager == null
                                  ? 'Reports to: pick someone'
                                  : 'Reports to ${_manager!.name}',
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _role == null
                                          ? 'Pick a role first'
                                          : _manager == null
                                          ? 'Pick someone'
                                          : '${_manager!.name} (${_manager!.roleName})',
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
                            AsyncError(:final error) => _Retry(
                              message: friendlyError(error),
                              onRetry: () => ref.invalidate(managersProvider),
                            ),
                            _ => const LinearProgressIndicator(
                              color: AppColors.primary,
                            ),
                          },
                          if (_err('reportsTo', _managerError)
                              case final e?) ...[
                            const SizedBox(height: Space.x2),
                            _FieldError(e),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppTextField(
                            label: 'Temporary password',
                            helper:
                                'Give it to them. They choose their own at first sign-in.',
                            controller: _password,
                            errorText: _err('password', _passwordError),
                            onChanged: (_) => setState(() {}),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => setState(
                                () => _password.text = makeTempPassword(),
                              ),
                              icon: const Icon(AppIcons.refresh, size: 18),
                              label: const Text('Make a new one'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppTextField(
                            label: 'Email (optional)',
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            errorText: _err('email', _emailError),
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => setState(
                              () => _server = {..._server}..remove('email'),
                            ),
                          ),
                          const SizedBox(height: Space.x4),
                          AppTextField(
                            label: 'Employee code (optional)',
                            hint: 'SO-0042',
                            controller: _code,
                            errorText: _err('employeeCode', null),
                            onChanged: (_) => setState(
                              () =>
                                  _server = {..._server}
                                    ..remove('employeeCode'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_problem != null) ...[
                      const SizedBox(height: Space.x4),
                      FormErrorBox(_problem!),
                    ],
                  ],
                ),
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: Space.x4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                  child: FilledButton(
                    onPressed: _saving ? null : () => _save(approvedAtOnce),
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: Text(
                      _saving
                          ? 'Saving…'
                          : approvedAtOnce
                          ? 'Add'
                          : 'Send for approval',
                    ),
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

class _FieldError extends StatelessWidget {
  const _FieldError(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: AppText.caption.copyWith(color: AppColors.danger));
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(message, style: AppText.caption)),
      TextButton(onPressed: onRetry, child: const Text('Try again')),
    ],
  );
}

/// The people someone may report to (add and edit), with a search when there are
/// many.
class ManagerSheet extends StatefulWidget {
  const ManagerSheet({
    super.key,
    required this.managers,
    required this.selected,
  });
  final List<Manager> managers;
  final Manager? selected;

  @override
  State<ManagerSheet> createState() => _ManagerSheetState();
}

class _ManagerSheetState extends State<ManagerSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final shown = [
      for (final m in widget.managers)
        if (q.isEmpty || m.name.toLowerCase().contains(q)) m,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                child: Text('Reports to', style: AppText.headline),
              ),
              if (widget.managers.length > 8)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x4,
                    Space.x3,
                    Space.x4,
                    0,
                  ),
                  child: SearchPill(
                    hint: 'Search by name',
                    onChanged: (v) => setState(() => _q = v),
                  ),
                ),
              const SizedBox(height: Space.x2),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Space.x4),
                  child: Text(
                    widget.managers.isEmpty
                        ? 'Nobody active above this role in your area.'
                        : 'Nobody matches.',
                    style: AppText.caption,
                  ),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final m in shown)
                      ListTile(
                        title: Text(m.name, style: AppText.body),
                        subtitle: Text(m.roleName, style: AppText.caption),
                        trailing: m.id == widget.selected?.id
                            ? const Icon(
                                AppIcons.check,
                                color: AppColors.primary,
                              )
                            : null,
                        onTap: () => Navigator.pop(context, m),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The new user and their temporary password, shown once: the creator
/// passes it on.
class _CreatedScreen extends StatelessWidget {
  const _CreatedScreen({required this.user, required this.password});
  final UserDetail user;
  final String password;

  String get _message =>
      'Velora sign-in for ${user.name}\n'
      'Mobile: ${user.phone}\n'
      'Temporary password: $password\n'
      'You will choose your own password at first sign-in.';

  @override
  Widget build(BuildContext context) {
    final pending = user.status == 'pending';
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(Space.x5),
            children: [
              const SizedBox(height: Space.x6),
              IconCircle(
                icon: pending ? AppIcons.attendance : AppIcons.check,
                background: pending
                    ? AppColors.warningTint
                    : AppColors.successTint,
                size: 72,
              ),
              const SizedBox(height: Space.x4),
              Text(
                pending ? 'Sent for approval' : '${user.name} is added',
                style: AppText.headline,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Space.x2),
              Text(
                pending
                    ? '${user.name} can sign in once an Admin approves them. You get a notification then.'
                    : '${user.name} can sign in now.',
                style: AppText.body.copyWith(color: AppColors.textSecondary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Space.x5),
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Mobile number', style: AppText.label),
                    Text(user.phone, style: AppText.bodyStrong),
                    const SizedBox(height: Space.x3),
                    Text('Temporary password', style: AppText.label),
                    SelectableText(
                      password,
                      style: AppText.headline.copyWith(
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                    const SizedBox(height: Space.x2),
                    Text(
                      "Give these to them. The password isn't shown again.",
                      style: AppText.caption,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.x4),
              AdaptiveRow(
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: password));
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(content: Text('Password copied')),
                        );
                    },
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: const Icon(AppIcons.copy, size: 18),
                    label: const Text('Copy'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => SharePlus.instance.share(
                      ShareParams(text: _message, subject: 'Velora sign-in'),
                    ),
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: const Icon(AppIcons.share, size: 18),
                    label: const Text('Share'),
                  ),
                ],
              ),
              const SizedBox(height: Space.x4),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  shape: const StadiumBorder(),
                  minimumSize: const Size.fromHeight(56),
                ),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
