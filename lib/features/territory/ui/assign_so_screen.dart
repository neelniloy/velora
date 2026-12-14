import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../data/sales_officers.dart';

/// Where an SO goes: a distributor they sell for (drives sales and scope),
/// or an area they work in (drives zone exit). docs/api/territory.md.
enum AssignTo { distributor, area }

/// Assign an SO to a distributor or post one to an area
/// (`assignments.manage`): the SO, and the start date (today by default,
/// never later). Asks before saving; pops `true` once saved.
class AssignSoScreen extends ConsumerStatefulWidget {
  const AssignSoScreen({
    super.key,
    required this.to,
    required this.placeName,
    required this.currentIds,
    required this.assign,
  });

  final AssignTo to;
  final String placeName;

  /// SOs already there: shown, but not offered again.
  final Set<String> currentIds;

  /// Sends it: `soId` and `startsOn` (`YYYY-MM-DD`).
  final Future<void> Function(String soId, String startsOn) assign;

  @override
  ConsumerState<AssignSoScreen> createState() => _AssignSoScreenState();
}

class _AssignSoScreenState extends ConsumerState<AssignSoScreen> {
  late final String _today = fmt.apiDate(DateTime.now());
  late String _date = _today;
  SalesOfficer? _so;
  bool _submitted = false;
  bool _saving = false;
  String? _problem;
  Map<String, String> _server = const {};

  bool get _area => widget.to == AssignTo.area;

  Future<void> _pickSo() async {
    final picked = await showModalBottomSheet<SalesOfficer>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bg,
      builder: (_) => SoPickerSheet(
        currentIds: widget.currentIds,
        currentLabel: _area ? 'Posted here now' : 'Serves it now',
        selected: _so?.id,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _so = picked;
      _server = {..._server}..remove('soId');
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_date),
      firstDate: DateTime(2025),
      lastDate: DateTime.parse(_today),
      helpText: 'Starts on',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = fmt.apiDate(picked);
      _server = {..._server}..remove('startsOn');
    });
  }

  Future<bool> _confirm(SalesOfficer so) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            _area
                ? 'Post ${so.name} to ${widget.placeName}?'
                : 'Assign ${so.name} to ${widget.placeName}?',
          ),
          content: Text(
            [
              'From ${_date == _today ? 'today, ' : ''}${fmt.date(_date)}.',
              _area
                  ? '${so.name} must stay inside this area during work hours, '
                        'or a zone-exit alert follows.'
                  : '${so.name} sells for ${widget.placeName}: their invoices, '
                        'primary sales and collections for it count from then.',
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Check again'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(_area ? 'Post' : 'Assign'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _save() async {
    setState(() {
      _submitted = true;
      _problem = null;
      _server = const {};
    });
    final so = _so;
    if (so == null) {
      setState(() => _problem = 'Pick a Sales Officer.');
      return;
    }
    if (!await _confirm(so) || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.assign(so.id, _date);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      final place = widget.placeName;
      setState(() {
        _server = switch (e.code) {
          'ALREADY_ASSIGNED' => {
            'soId': _area
                ? '${so.name} is already posted to $place.'
                : '${so.name} already serves $place.',
          },
          'NOT_A_SALES_OFFICER' => {
            'soId': '${so.name} is no longer an active Sales Officer.',
          },
          _ => {
            for (final f in e.fieldErrors.entries)
              if (f.key == 'startsOn' || f.key == 'soId') f.key: f.value,
          },
        };
        _problem = switch (e.code) {
          'CONFLICT' when _server.isEmpty =>
            'Not saved. $place is inactive, so nobody can be '
                '${_area ? 'posted to it' : 'assigned to it'}.',
          'NOT_FOUND' =>
            'Not saved. ${so.name} or $place is no longer in your area.',
          _ when _server.isNotEmpty =>
            'Not saved. Check the fields marked in red.',
          _ => 'Not saved. ${friendlyError(e)}',
        };
      });
    } catch (e) {
      if (mounted) setState(() => _problem = 'Not saved. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final soError =
        _server['soId'] ??
        (_submitted && _so == null ? 'Pick a Sales Officer.' : null);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: WarmBackground(
          child: Column(
            children: [
              SoftHeader(title: _area ? 'Post an SO' : 'Assign an SO'),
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
                      _area
                          ? 'The SO works in ${widget.placeName} and must stay '
                                'inside its boundary during work hours.'
                          : 'The SO sells for ${widget.placeName}.',
                      style: AppText.caption,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: Space.x3),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Sales Officer', style: AppText.label),
                          const SizedBox(height: Space.x2),
                          ChoiceField(
                            text: _so?.name ?? 'Pick a Sales Officer',
                            placeholder: _so == null,
                            semanticLabel: _so == null
                                ? 'Sales Officer: pick one'
                                : 'Sales Officer ${_so!.name}, change',
                            onTap: _saving ? null : _pickSo,
                          ),
                          if (soError != null) ...[
                            const SizedBox(height: Space.x2),
                            _FieldError(soError),
                          ],
                          const SizedBox(height: Space.x5),
                          Text('Starts on', style: AppText.label),
                          const SizedBox(height: Space.x2),
                          ChoiceField(
                            icon: AppIcons.calendar,
                            text: _date == _today
                                ? 'Today, ${fmt.date(_date)}'
                                : fmt.date(_date),
                            semanticLabel:
                                'Starts on ${fmt.date(_date)}, change',
                            onTap: _saving ? null : _pickDate,
                          ),
                          if (_server['startsOn'] case final e?) ...[
                            const SizedBox(height: Space.x2),
                            _FieldError(e),
                          ],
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
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size.fromHeight(56),
                    ),
                    child: Text(
                      _saving ? 'Saving…' : (_area ? 'Post SO' : 'Assign SO'),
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

/// A tappable field showing the current choice.
class ChoiceField extends StatelessWidget {
  const ChoiceField({
    super.key,
    required this.text,
    required this.semanticLabel,
    this.onTap,
    this.icon,
    this.placeholder = false,
  });
  final String text;
  final String semanticLabel;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool placeholder;

  @override
  Widget build(BuildContext context) => SoftCard(
    color: AppColors.panel,
    padding: const EdgeInsets.all(Space.x4),
    onTap: onTap,
    semanticLabel: semanticLabel,
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: Sizes.iconSm, color: AppColors.textSecondary),
          const SizedBox(width: Space.x3),
        ],
        Expanded(
          child: Text(
            text,
            style: placeholder
                ? AppText.body.copyWith(color: AppColors.textTertiary)
                : AppText.body,
          ),
        ),
        if (onTap != null)
          const Icon(
            AppIcons.chevronRight,
            size: Sizes.iconSm,
            color: AppColors.textTertiary,
          ),
      ],
    ),
  );
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: AppText.caption.copyWith(color: AppColors.danger));
}

/// Active SOs in scope to pick from, searched on the server (name, phone
/// or employee code). SOs already there are listed but can't be picked.
class SoPickerSheet extends ConsumerStatefulWidget {
  const SoPickerSheet({
    super.key,
    required this.currentIds,
    required this.currentLabel,
    this.selected,
  });
  final Set<String> currentIds;
  final String currentLabel;
  final String? selected;

  @override
  ConsumerState<SoPickerSheet> createState() => _SoPickerSheetState();
}

class _SoPickerSheetState extends ConsumerState<SoPickerSheet> {
  String _q = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _search(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _q = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(activeSalesOfficersProvider(_q.trim()));
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.75,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.x4),
                child: Text('Sales Officer', style: AppText.headline),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.x4,
                  Space.x3,
                  Space.x4,
                  Space.x2,
                ),
                child: SearchPill(
                  hint: 'Search name or phone',
                  onChanged: _search,
                ),
              ),
              Expanded(
                child: switch (list) {
                  AsyncData(:final value) when value.isEmpty => Padding(
                    padding: const EdgeInsets.all(Space.x4),
                    child: Text(
                      _q.trim().isEmpty
                          ? 'No active Sales Officers in your area.'
                          : 'Nobody matches.',
                      style: AppText.caption,
                    ),
                  ),
                  AsyncData(:final value) => ListView(
                    children: [
                      for (final so in value)
                        () {
                          final here = widget.currentIds.contains(so.id);
                          return ListTile(
                            enabled: !here,
                            title: Text(so.name, style: AppText.body),
                            subtitle: Text(
                              here ? widget.currentLabel : so.phone,
                              style: AppText.caption.copyWith(
                                fontFeatures: AppText.tabular,
                              ),
                            ),
                            trailing: so.id == widget.selected
                                ? const Icon(
                                    AppIcons.check,
                                    color: AppColors.primary,
                                  )
                                : null,
                            onTap: here
                                ? null
                                : () => Navigator.pop(context, so),
                          );
                        }(),
                    ],
                  ),
                  AsyncError(:final error) => Padding(
                    padding: const EdgeInsets.all(Space.x4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            friendlyError(error),
                            style: AppText.caption,
                          ),
                        ),
                        TextButton(
                          onPressed: () => ref.invalidate(
                            activeSalesOfficersProvider(_q.trim()),
                          ),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                  _ => const Padding(
                    padding: EdgeInsets.all(Space.x4),
                    child: LinearProgressIndicator(color: AppColors.primary),
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
