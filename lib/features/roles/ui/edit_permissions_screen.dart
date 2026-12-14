import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../data/roles.dart';
import 'roles_screen.dart' show groupLabel;

/// Edit a role's permissions (`roles.manage`, `PUT /roles/:id/permissions`,
/// docs/api/users-roles.md): a checklist grouped as the catalog groups
/// them. Only for roles below mine. I can add only permissions I hold
/// myself ([mine]); removing is always allowed. Asks before saving, with
/// what changes; Back asks before discarding. Pops with the saved role.
class EditPermissionsScreen extends ConsumerStatefulWidget {
  const EditPermissionsScreen({
    super.key,
    required this.role,
    required this.catalog,
    required this.mine,
  });

  final RoleDetail role;
  final List<Permission> catalog;

  /// The permissions I hold.
  final Set<String> mine;

  @override
  ConsumerState<EditPermissionsScreen> createState() => _EditPermissionsState();
}

class _EditPermissionsState extends ConsumerState<EditPermissionsScreen> {
  late final Set<String> _before = widget.role.permissions.toSet();
  late final Set<String> _on = {..._before};
  bool _saving = false;
  String? _problem;

  /// Codes the server refused to grant, marked on their line.
  Set<String> _refused = const {};

  List<String> get _added => [
    for (final c in _on)
      if (!_before.contains(c)) c,
  ]..sort();
  List<String> get _removed => [
    for (final c in _before)
      if (!_on.contains(c)) c,
  ]..sort();
  bool get _dirty => _added.isNotEmpty || _removed.isNotEmpty;

  bool _canAdd(String code) => widget.mine.contains(code);

  void _toggle(String code, bool on) => setState(() {
    on ? _on.add(code) : _on.remove(code);
    _problem = null;
  });

  String _label(String code) {
    final p = widget.catalog.where((p) => p.code == code).firstOrNull;
    final d = p?.description;
    return d == null || d.isEmpty ? code : d;
  }

  Future<bool> _confirm() async {
    final r = widget.role.role;
    final added = _added;
    final removed = _removed;
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('Save ${r.name}’s permissions?'),
            content: SingleChildScrollView(
              child: Text(
                [
                  if (added.isNotEmpty)
                    'Adds:\n${added.map((c) => '• ${_label(c)}').join('\n')}',
                  if (removed.isNotEmpty)
                    'Removes:\n'
                        '${removed.map((c) => '• ${_label(c)}').join('\n')}',
                  r.userCount == 0
                      ? 'Nobody has this role yet.'
                      : 'The ${r.userCount} '
                            '${r.userCount == 1 ? 'person' : 'people'} with '
                            'this role get the change on their next action in '
                            'the app or on the web.',
                ].join('\n\n'),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Check again'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Save'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _save() async {
    if (!_dirty) {
      Navigator.of(context).pop();
      return;
    }
    if (!await _confirm() || !mounted) return;
    setState(() {
      _saving = true;
      _problem = null;
      _refused = const {};
    });
    try {
      final saved = await ref
          .read(rolesRepositoryProvider)
          .setPermissions(widget.role.role.id, [..._on]..sort());
      ref
        ..invalidate(roleProvider(widget.role.role.id))
        ..invalidate(rolesProvider);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.code == 'PERMISSION_NOT_GRANTABLE') {
          // `details` lists each code, in the field or the message.
          final known = {for (final p in widget.catalog) p.code};
          _refused = {
            for (final d in e.details)
              for (final t in [d.field, d.message])
                if (known.contains(t)) t,
          };
        }
        _problem = switch (e.code) {
          'PERMISSION_NOT_GRANTABLE' =>
            'Not saved. You can only add permissions you have yourself'
                '${_refused.isEmpty ? '' : ': untick those marked in red'}.',
          'ROLE_LEVEL_NOT_ALLOWED' =>
            'Not saved. You can only change roles below your own.',
          'VALIDATION_ERROR' =>
            'Not saved. The server no longer knows some of these permissions. '
                'Go back and open the role again.',
          _ => 'Not saved. ${friendlyError(e)}',
        };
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
          title: const Text('Discard these changes?'),
          content: const Text('The permissions stay as they were.'),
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

  @override
  Widget build(BuildContext context) {
    final groups = groupPermissions(widget.role.permissions, widget.catalog);
    final added = _added.length;
    final removed = _removed.length;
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
              SoftHeader(title: widget.role.role.name),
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
                      'You can add only permissions you have yourself. '
                      'Removing is always allowed.',
                      style: AppText.caption,
                      textAlign: TextAlign.center,
                    ),
                    if (_problem != null) ...[
                      const SizedBox(height: Space.x3),
                      FormErrorBox(_problem!),
                    ],
                    for (final g in groups) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Space.x1,
                          Space.x5,
                          Space.x1,
                          Space.x2,
                        ),
                        child: Semantics(
                          header: true,
                          child: Text(
                            '${groupLabel(g.name).toUpperCase()} · '
                            '${g.all.where((p) => _on.contains(p.code)).length}'
                            ' OF ${g.all.length}',
                            style: AppText.overline,
                          ),
                        ),
                      ),
                      SoftCard(
                        padding: const EdgeInsets.symmetric(vertical: Space.x1),
                        child: Column(
                          children: [
                            for (final p in g.all)
                              _Line(
                                p: p,
                                on: _on.contains(p.code),
                                // Held now, or mine to give.
                                enabled:
                                    !_saving &&
                                    (_on.contains(p.code) || _canAdd(p.code)),
                                note: _refused.contains(p.code)
                                    ? 'You can’t give this one'
                                    : !_canAdd(p.code)
                                    ? (_before.contains(p.code)
                                          ? 'Not yours to give back once removed'
                                          : 'You don’t have this one')
                                    : null,
                                refused: _refused.contains(p.code),
                                onChanged: (v) => _toggle(p.code, v),
                              ),
                          ],
                        ),
                      ),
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
                    onPressed: _saving || !_dirty ? null : _save,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: Text(
                      _saving
                          ? 'Saving…'
                          : !_dirty
                          ? 'No changes'
                          : 'Save · ${[if (added > 0) '+$added', if (removed > 0) '−$removed'].join(' ')}',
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

class _Line extends StatelessWidget {
  const _Line({
    required this.p,
    required this.on,
    required this.enabled,
    required this.onChanged,
    this.note,
    this.refused = false,
  });
  final Permission p;
  final bool on;
  final bool enabled;
  final String? note;
  final bool refused;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final desc = p.description;
    return CheckboxListTile(
      value: on,
      onChanged: enabled ? (v) => onChanged(v ?? false) : null,
      activeColor: AppColors.primary,
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.x3),
      title: Text(
        desc == null || desc.isEmpty ? p.code : desc,
        style: AppText.body.copyWith(
          color: enabled ? AppColors.fg : AppColors.mutedFg,
        ),
      ),
      subtitle: Text(
        [p.code, ?note].join(' · '),
        style: AppText.caption.copyWith(
          fontSize: 12,
          color: refused ? AppColors.danger : AppColors.mutedFg,
        ),
      ),
    );
  }
}
