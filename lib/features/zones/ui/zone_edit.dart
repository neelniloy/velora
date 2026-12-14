import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/soft.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../data/zones.dart';

// Editing zones and areas (`zones.manage`, docs/api/territory.md "Zones and
// areas"): add, rename, move an area, merge a zone, deactivate and
// reactivate. Every write re-reads the zones list.

void _told(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// The server's `details` for [field], joined.
String? _detail(ApiException e, String field) {
  final m = [
    for (final d in e.details)
      if (d.field == field) d.message,
  ];
  return m.isEmpty ? null : m.join('\n');
}

Future<bool> _ask(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool danger = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: danger
                ? FilledButton.styleFrom(backgroundColor: AppColors.danger)
                : null,
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Runs a write; on success re-reads the zones and says [done]. A refusal
/// is explained with [refused] (null: the general message).
Future<bool> _run(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() write, {
  required String done,
  String? Function(ApiException e)? refused,
}) async {
  try {
    await write();
    ref.invalidate(zonesProvider);
    if (context.mounted) _told(context, done);
    return true;
  } on ApiException catch (e) {
    if (context.mounted) {
      _told(context, refused?.call(e) ?? 'Not saved. ${friendlyError(e)}');
    }
  } catch (e) {
    if (context.mounted) _told(context, 'Not saved. ${friendlyError(e)}');
  }
  return false;
}

/// A name (and for a zone, a code) form in a bottom sheet. [save] throws
/// the server's refusal; its field errors land under the fields. Returns
/// true once saved.
Future<bool> showNameSheet(
  BuildContext context, {
  required String title,
  required String noun,
  required Future<void> Function(String name, String? code) save,
  String? name,
  String? code,
  bool withCode = false,
  String saveLabel = 'Save',
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bg,
      builder: (_) => _NameSheet(
        title: title,
        noun: noun,
        save: save,
        name: name,
        code: code,
        withCode: withCode,
        saveLabel: saveLabel,
      ),
    ) ??
    false;

class _NameSheet extends StatefulWidget {
  const _NameSheet({
    required this.title,
    required this.noun,
    required this.save,
    required this.name,
    required this.code,
    required this.withCode,
    required this.saveLabel,
  });
  final String title;
  final String noun;
  final Future<void> Function(String name, String? code) save;
  final String? name;
  final String? code;
  final bool withCode;
  final String saveLabel;

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _name = TextEditingController(text: widget.name);
  late final _code = TextEditingController(text: widget.code);
  bool _submitted = false;
  bool _saving = false;
  String? _problem;
  Map<String, String> _server = const {};

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _submitted = true;
      _problem = null;
      _server = const {};
    });
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final code = _code.text.trim();
    setState(() => _saving = true);
    try {
      await widget.save(name, code.isEmpty ? null : code);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        final taken = e.code == 'CONFLICT';
        _server = {
          if (_detail(e, 'name') case final m?)
            'name': taken ? 'Another ${widget.noun} already has this name.' : m,
          if (_detail(e, 'code') case final m?)
            'code': taken ? 'Another zone already has this code.' : m,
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
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        Space.x4,
        0,
        Space.x4,
        MediaQuery.viewInsetsOf(context).bottom + Space.x4,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: AppText.headline),
            const SizedBox(height: Space.x4),
            AppTextField(
              label: 'Name',
              controller: _name,
              autofocus: true,
              inputFormatters: [LengthLimitingTextInputFormatter(100)],
              textInputAction: widget.withCode
                  ? TextInputAction.next
                  : TextInputAction.done,
              errorText:
                  _server['name'] ??
                  (_submitted && _name.text.trim().isEmpty
                      ? 'Enter a name.'
                      : null),
              onChanged: (_) =>
                  setState(() => _server = {..._server}..remove('name')),
              onSubmitted: widget.withCode ? null : (_) => _save(),
            ),
            if (widget.withCode) ...[
              const SizedBox(height: Space.x4),
              AppTextField(
                label: widget.code == null ? 'Code (optional)' : 'Code',
                hint: 'Z-01',
                controller: _code,
                inputFormatters: [LengthLimitingTextInputFormatter(20)],
                errorText: _server['code'],
                onChanged: (_) =>
                    setState(() => _server = {..._server}..remove('code')),
                onSubmitted: (_) => _save(),
              ),
            ],
            if (_problem != null) ...[
              const SizedBox(height: Space.x4),
              FormErrorBox(_problem!),
            ],
            const SizedBox(height: Space.x5),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: const Size.fromHeight(Sizes.touchTarget),
              ),
              child: Text(_saving ? 'Saving…' : widget.saveLabel),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Pick one of [zones] (a bottom sheet). Null when dismissed.
Future<Zone?> pickZone(
  BuildContext context, {
  required String title,
  required List<Zone> zones,
}) => showModalBottomSheet<Zone>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: AppColors.bg,
  builder: (c) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(c).height * 0.75,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x4),
            child: Text(title, style: AppText.headline),
          ),
          const SizedBox(height: Space.x2),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final z in zones)
                  ListTile(
                    title: Text(z.name, style: AppText.body),
                    subtitle: Text(
                      [
                        if (z.code != null && z.code!.isNotEmpty) z.code!,
                        '${z.areas.length} '
                            '${z.areas.length == 1 ? 'area' : 'areas'}',
                      ].join(' · '),
                      style: AppText.caption,
                    ),
                    onTap: () => Navigator.pop(c, z),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  ),
);

/// Zones list header: Add zone.
Future<void> addZone(BuildContext context, WidgetRef ref) async {
  final repo = ref.read(zonesRepositoryProvider);
  String? created;
  final ok = await showNameSheet(
    context,
    title: 'New zone',
    noun: 'zone',
    withCode: true,
    saveLabel: 'Add zone',
    save: (name, code) async {
      await repo.createZone(name, code: code);
      created = name;
    },
  );
  if (!ok || !context.mounted) return;
  ref.invalidate(zonesProvider);
  _told(context, 'Zone $created added');
}

enum _ZoneAction { rename, addArea, merge, deactivate, reactivate }

/// The ⋮ on a zone card: rename, add an area, merge, (de)activate.
class ZoneMenu extends ConsumerWidget {
  const ZoneMenu({super.key, required this.zone, required this.all});
  final Zone zone;
  final List<Zone> all;

  List<Zone> get _others => [
    for (final z in all)
      if (z.isActive && z.id != zone.id) z,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      PopupMenuButton<_ZoneAction>(
        tooltip: 'Change ${zone.name}',
        icon: const Icon(
          AppIcons.more,
          size: Sizes.iconSm,
          color: AppColors.textSecondary,
        ),
        onSelected: (a) => _act(context, ref, a),
        itemBuilder: (_) => [
          const PopupMenuItem(value: _ZoneAction.rename, child: Text('Rename')),
          if (zone.isActive) ...[
            const PopupMenuItem(
              value: _ZoneAction.addArea,
              child: Text('Add an area'),
            ),
            if (_others.isNotEmpty)
              const PopupMenuItem(
                value: _ZoneAction.merge,
                child: Text('Merge into another zone'),
              ),
            const PopupMenuItem(
              value: _ZoneAction.deactivate,
              child: Text('Deactivate'),
            ),
          ] else
            const PopupMenuItem(
              value: _ZoneAction.reactivate,
              child: Text('Reactivate'),
            ),
        ],
      );

  Future<void> _act(BuildContext context, WidgetRef ref, _ZoneAction a) async {
    final repo = ref.read(zonesRepositoryProvider);
    final z = zone;
    switch (a) {
      case _ZoneAction.rename:
        final ok = await showNameSheet(
          context,
          title: 'Rename zone',
          noun: 'zone',
          withCode: true,
          name: z.name,
          code: z.code,
          save: (name, code) async {
            final n = name == z.name ? null : name;
            final c = code == null || code == z.code ? null : code;
            if (n != null || c != null) {
              await repo.updateZone(z.id, name: n, code: c);
            }
          },
        );
        if (ok && context.mounted) {
          ref.invalidate(zonesProvider);
          _told(context, 'Zone saved');
        }
      case _ZoneAction.addArea:
        String? created;
        final ok = await showNameSheet(
          context,
          title: 'New area in ${z.name}',
          noun: 'area in ${z.name}',
          saveLabel: 'Add area',
          save: (name, _) async {
            await repo.createArea(z.id, name);
            created = name;
          },
        );
        if (ok && context.mounted) {
          ref.invalidate(zonesProvider);
          _told(context, 'Area $created added to ${z.name}');
        }
      case _ZoneAction.merge:
        final into = await pickZone(
          context,
          title: 'Merge ${z.name} into',
          zones: _others,
        );
        if (into == null || !context.mounted) return;
        final areas = z.areas.length;
        final ok = await _ask(
          context,
          title: 'Merge ${z.name} into ${into.name}?',
          body:
              'Everything in ${z.name} moves to ${into.name}: '
              '$areas ${areas == 1 ? 'area' : 'areas'} and the distributors '
              'in them, with their SOs and sales. Then ${z.name} is '
              'deactivated.\n\nThis can’t be undone from the app.',
          action: 'Merge',
          danger: true,
        );
        if (!ok || !context.mounted) return;
        await _run(
          context,
          ref,
          () => repo.mergeZone(z.id, into.id),
          done: '${z.name} merged into ${into.name}',
          refused: (e) => switch (_detail(e, 'areas')) {
            final clash? =>
              'Not merged: both zones have an area with the same name '
                  '($clash). Rename one first.',
            _ when e.code == 'CONFLICT' =>
              'Not merged: ${into.name} is no longer active.',
            _ => null,
          },
        );
      case _ZoneAction.deactivate:
        final ok = await _ask(
          context,
          title: 'Deactivate ${z.name}?',
          body:
              'It stays on record but is hidden from lists, and nothing new '
              'can be added to it. A zone with active distributors can’t be '
              'deactivated: move them or deactivate them first.',
          action: 'Deactivate',
          danger: true,
        );
        if (!ok || !context.mounted) return;
        await _run(
          context,
          ref,
          () => repo.updateZone(z.id, isActive: false),
          done: '${z.name} deactivated',
          refused: (e) => e.code == 'CONFLICT'
              ? 'Not deactivated: ${z.name} still has active distributors. '
                    'Move them to another zone or deactivate them first.'
              : null,
        );
      case _ZoneAction.reactivate:
        await _run(
          context,
          ref,
          () => repo.updateZone(z.id, isActive: true),
          done: '${z.name} reactivated',
        );
    }
  }
}

enum _AreaAction { rename, move, deactivate, reactivate }

/// The ⋮ on an area's screen: rename, move to another zone, (de)activate.
class AreaMenu extends ConsumerWidget {
  const AreaMenu({
    super.key,
    required this.zone,
    required this.area,
    required this.all,
  });
  final Zone zone;
  final Area area;
  final List<Zone> all;

  List<Zone> get _others => [
    for (final z in all)
      if (z.isActive && z.id != zone.id) z,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      PopupMenuButton<_AreaAction>(
        tooltip: 'Change ${area.name}',
        icon: const Icon(AppIcons.more, color: AppColors.fg),
        onSelected: (a) => _act(context, ref, a),
        itemBuilder: (_) => [
          const PopupMenuItem(value: _AreaAction.rename, child: Text('Rename')),
          if (area.isActive && _others.isNotEmpty)
            const PopupMenuItem(
              value: _AreaAction.move,
              child: Text('Move to another zone'),
            ),
          if (area.isActive)
            const PopupMenuItem(
              value: _AreaAction.deactivate,
              child: Text('Deactivate'),
            )
          else
            const PopupMenuItem(
              value: _AreaAction.reactivate,
              child: Text('Reactivate'),
            ),
        ],
      );

  Future<void> _act(BuildContext context, WidgetRef ref, _AreaAction a) async {
    final repo = ref.read(zonesRepositoryProvider);
    final ar = area;
    switch (a) {
      case _AreaAction.rename:
        final ok = await showNameSheet(
          context,
          title: 'Rename area',
          noun: 'area in ${zone.name}',
          name: ar.name,
          save: (name, _) async {
            if (name != ar.name) await repo.updateArea(ar.id, name: name);
          },
        );
        if (ok && context.mounted) {
          ref.invalidate(zonesProvider);
          _told(context, 'Area saved');
        }
      case _AreaAction.move:
        final to = await pickZone(
          context,
          title: 'Move ${ar.name} to',
          zones: _others,
        );
        if (to == null || !context.mounted) return;
        final ok = await _ask(
          context,
          title: 'Move ${ar.name} to ${to.name}?',
          body:
              '${ar.name} and its distributors move from ${zone.name} to '
              '${to.name}, with their SOs and sales. The boundary and the SOs '
              'posted to it stay as they are.',
          action: 'Move',
        );
        if (!ok || !context.mounted) return;
        await _run(
          context,
          ref,
          () => repo.updateArea(ar.id, zoneId: to.id),
          done: '${ar.name} moved to ${to.name}',
          refused: (e) => e.code != 'CONFLICT'
              ? null
              : _detail(e, 'name') != null
              ? 'Not moved: ${to.name} already has an area called ${ar.name}. '
                    'Rename one first.'
              : 'Not moved: ${to.name} is no longer active.',
        );
      case _AreaAction.deactivate:
        final ok = await _ask(
          context,
          title: 'Deactivate ${ar.name}?',
          body:
              'It stays on record but is hidden from lists. An area with '
              'active distributors or SOs posted to it can’t be deactivated: '
              'move or end those first.',
          action: 'Deactivate',
          danger: true,
        );
        if (!ok || !context.mounted) return;
        await _run(
          context,
          ref,
          () => repo.updateArea(ar.id, isActive: false),
          done: '${ar.name} deactivated',
          refused: (e) => e.code == 'CONFLICT'
              ? 'Not deactivated: ${ar.name} still has active distributors '
                    'or SOs posted to it. Move or end those first.'
              : null,
        );
      case _AreaAction.reactivate:
        await _run(
          context,
          ref,
          () => repo.updateArea(ar.id, isActive: true),
          done: '${ar.name} reactivated',
          refused: (e) => e.code == 'CONFLICT'
              ? 'Not reactivated: ${zone.name} is inactive. Reactivate the '
                    'zone first.'
              : null,
        );
    }
  }
}

/// The circle "+" in the zones header.
class AddZoneButton extends ConsumerWidget {
  const AddZoneButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => CircleIconButton(
    icon: AppIcons.plus,
    tooltip: 'Add zone',
    onPressed: () => addZone(context, ref),
  );
}
