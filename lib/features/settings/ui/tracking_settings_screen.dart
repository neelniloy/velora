import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/retry_message.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/ui/auth_scaffold.dart' show FormErrorBox;
import '../data/settings.dart';
import '../data/settings_edit.dart';

/// Edit field tracking settings (`tracking.settings`, D-075,
/// docs/api/tracking.md): the company's (`/settings/tracking`), or one
/// SO's own ([userId], `/users/:id/tracking-settings`) where each field is
/// either the SO's own value or the company's, and can go back to the
/// company's one by one or all at once. Pops with true once saved.
class TrackingSettingsScreen extends ConsumerWidget {
  const TrackingSettingsScreen({super.key, this.userId, this.userName});

  /// Null: the company settings.
  final String? userId;
  final String? userName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = userId;
    final company = ref.watch(globalTrackingProvider);
    final own = id == null ? null : ref.watch(soTrackingProvider(id));
    final title = id == null ? 'Field tracking' : 'Tracking: ${userName ?? ''}';
    final error = company.error ?? own?.error;
    if (company.value case final c? when own == null || own.hasValue) {
      return _Form(
        userId: id,
        title: title,
        company: c,
        initial: own?.value ?? c,
      );
    }
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(title: title),
            Expanded(
              child: error != null
                  ? RetryMessage(
                      message: friendlyError(error),
                      onRetry: () {
                        ref.invalidate(globalTrackingProvider);
                        if (id != null) ref.invalidate(soTrackingProvider(id));
                      },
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

/// A number field's rule (settings-audit.md "Tracking settings").
class _Num {
  const _Num(this.key, this.label, this.min, this.max, this.unit);
  final String key;
  final String label;
  final int min;
  final int max;
  final String unit;
}

const _numbers = [
  _Num('inactivityMinutes', 'Alarm when still for', 1, 240, 'min'),
  _Num('radiusM', 'Counts as still within', 10, 1000, 'm'),
  _Num('pingIntervalS', 'Location every', 15, 600, 'seconds'),
  _Num('signalLostMinutes', 'Signal lost after', 1, 240, 'min'),
  _Num('escalationTimeoutMinutes', 'Escalation wait per level', 1, 60, 'min'),
];

/// Company-only fields: an SO can't have their own.
const _globalOnly = {'signalLostMinutes', 'escalationTimeoutMinutes'};

/// Saturday first, as the work week runs here.
const _week = [6, 7, 1, 2, 3, 4, 5];

class _Form extends ConsumerStatefulWidget {
  const _Form({
    required this.userId,
    required this.title,
    required this.company,
    required this.initial,
  });

  final String? userId;
  final String title;
  final TrackingSettings company;
  final TrackingSettings initial;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late List<int> _days = [...widget.initial.workDays];
  late String _start = widget.initial.workStart;
  late String _end = widget.initial.workEnd;
  late final Map<String, TextEditingController> _n = {
    for (final f in _fields)
      f.key: TextEditingController(text: '${widget.initial[f.key] ?? ''}'),
  };

  /// Per SO: fields put back on the company value (sent as null).
  final _reset = <String>{};
  bool _submitted = false;
  bool _saving = false;
  String? _problem;
  Map<String, String> _server = const {};

  bool get _perSo => widget.userId != null;
  List<_Num> get _fields => [
    for (final f in _numbers)
      if (!_perSo || !_globalOnly.contains(f.key)) f,
  ];

  @override
  void dispose() {
    for (final c in _n.values) {
      c.dispose();
    }
    super.dispose();
  }

  Object? _value(String key) => switch (key) {
    'workDays' => _week.where(_days.contains).toList()..sort(),
    'workStart' => _start,
    'workEnd' => _end,
    _ => int.tryParse(_n[key]!.text),
  };

  List<String> get _keys => [
    'workDays',
    'workStart',
    'workEnd',
    for (final f in _fields) f.key,
  ];

  static bool _same(Object? a, Object? b) => a is List && b is List
      ? (List.of(a)..sort()).join(',') == (List.of(b)..sort()).join(',')
      : a == b;

  /// What the API gets: the changed fields, and per SO a null for each own
  /// value put back on the company's.
  Map<String, Object?> get _body => {
    for (final k in _keys)
      if (_reset.contains(k) && widget.initial.isOwn(k))
        k: null
      else if (!_reset.contains(k) && !_same(_value(k), widget.initial[k]))
        k: _value(k),
  };

  bool get _dirty => _body.isNotEmpty;

  /// Shown as own: the SO's value now, or about to be.
  bool _isOwn(String k) =>
      _perSo &&
      !_reset.contains(k) &&
      (widget.initial.isOwn(k) || !_same(_value(k), widget.initial[k]));

  Map<String, String?> get _local => {
    'workDays': _days.isEmpty ? 'Pick at least one day.' : null,
    'workEnd': _start.compareTo(_end) >= 0
        ? 'The day must end after it starts (no overnight shift).'
        : null,
    for (final f in _fields)
      f.key: switch (int.tryParse(_n[f.key]!.text)) {
        null => 'Enter a whole number.',
        final v when v < f.min || v > f.max =>
          'Enter ${f.min} to ${f.max} ${f.unit}.',
        _ => null,
      },
  };

  String? _err(String f) => _server[f] ?? (_submitted ? _local[f] : null);

  void _edited(String k) => setState(() {
    _reset.remove(k);
    _server = {..._server}..remove(k);
  });

  void _useCompany(String k) => setState(() {
    _reset.add(k);
    _server = {..._server}..remove(k);
    final c = widget.company;
    switch (k) {
      case 'workDays':
        _days = [...c.workDays];
      case 'workStart':
        _start = c.workStart;
      case 'workEnd':
        _end = c.workEnd;
      default:
        _n[k]!.text = '${c[k] ?? ''}';
    }
  });

  Future<void> _pickTime(bool start) async {
    final v = start ? _start : _end;
    final parts = v.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? 9,
        minute: int.tryParse(parts.last) ?? 0,
      ),
    );
    if (picked == null) return;
    final hhmm =
        '${picked.hour.toString().padLeft(2, '0')}:'
        '${picked.minute.toString().padLeft(2, '0')}';
    _edited(start ? 'workStart' : 'workEnd');
    setState(() => start ? _start = hhmm : _end = hhmm);
  }

  void _saved(TrackingSettings _) {
    ref.invalidate(settingsGroupProvider('tracking'));
    ref.invalidate(globalTrackingProvider);
    if (widget.userId case final id?) ref.invalidate(soTrackingProvider(id));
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
    await _send(() {
      final repo = ref.read(settingsEditRepositoryProvider);
      return widget.userId == null
          ? repo.saveTracking(body)
          : repo.saveSoTracking(widget.userId!, body);
    });
  }

  Future<void> _clearAll() async {
    final ok =
        await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Use the company settings?'),
            content: const Text(
              'Every setting of their own is removed. Their phone gets the '
              'company settings at once.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Use company settings'),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok || !mounted) return;
    await _send(
      () => ref
          .read(settingsEditRepositoryProvider)
          .clearSoTracking(widget.userId!),
    );
  }

  Future<void> _send(Future<TrackingSettings> Function() call) async {
    setState(() => _saving = true);
    try {
      _saved(await call());
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              _perSo
                  ? 'Saved. Their phone gets it at once.'
                  : 'Saved. Every tracked phone gets it at once.',
            ),
          ),
        );
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _server = e.fieldErrors;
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
          title: const Text('Discard your changes?'),
          content: const Text("What you've changed will be lost."),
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

  /// Per SO, under a field: own or company, and the way back.
  Widget _source(String k, String companyValue) {
    if (!_perSo) return const SizedBox.shrink();
    final own = _isOwn(k);
    return Row(
      children: [
        Expanded(
          child: Text(
            own ? 'Own setting · company: $companyValue' : 'Company setting',
            style: AppText.caption.copyWith(
              color: own ? AppColors.primary : AppColors.textTertiary,
            ),
          ),
        ),
        if (own)
          TextButton(
            onPressed: () => _useCompany(k),
            child: const Text('Use company'),
          ),
      ],
    );
  }

  /// Per SO, under the hours: one line for start and end together.
  Widget _hoursSource(TrackingSettings c) {
    if (!_perSo) return const SizedBox.shrink();
    final own = _isOwn('workStart') || _isOwn('workEnd');
    return Padding(
      padding: const EdgeInsets.only(top: Space.x2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              own
                  ? 'Own setting · company: ${fmt.clock(c.workStart)} – '
                        '${fmt.clock(c.workEnd)}'
                  : 'Company setting',
              style: AppText.caption.copyWith(
                color: own ? AppColors.primary : AppColors.textTertiary,
              ),
            ),
          ),
          if (own)
            TextButton(
              onPressed: () {
                _useCompany('workStart');
                _useCompany('workEnd');
              },
              child: const Text('Use company'),
            ),
        ],
      ),
    );
  }

  Widget _errorText(String? e) => e == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: Space.x2),
          child: Text(
            e,
            style: AppText.caption.copyWith(color: AppColors.danger),
          ),
        );

  Widget _timeButton(String label, String value, bool start) => Expanded(
    child: SoftCard(
      color: AppColors.panel,
      padding: const EdgeInsets.all(Space.x3),
      onTap: () => _pickTime(start),
      semanticLabel: '$label ${fmt.clock(value)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppText.caption),
          const SizedBox(height: 2),
          Text(
            fmt.clock(value),
            style: AppText.bodyStrong.copyWith(fontFeatures: AppText.tabular),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.company;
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
              SoftHeader(title: widget.title),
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
                      _perSo
                          ? 'Only for this person. Anything not their own '
                                'follows the company settings.'
                          : 'For every tracked person without a setting of '
                                'their own.',
                      style: AppText.caption,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: Space.x3),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Work days', style: AppText.label),
                          const SizedBox(height: Space.x2),
                          Wrap(
                            spacing: Space.x2,
                            runSpacing: Space.x2,
                            children: [
                              for (final d in _week)
                                PillChip(
                                  label: fmt.weekdays([d]),
                                  selected: _days.contains(d),
                                  onTap: () {
                                    _edited('workDays');
                                    setState(
                                      () => _days.contains(d)
                                          ? _days.remove(d)
                                          : _days.add(d),
                                    );
                                  },
                                ),
                            ],
                          ),
                          _errorText(_err('workDays')),
                          if (_perSo) const SizedBox(height: Space.x2),
                          _source('workDays', fmt.weekdays(c.workDays)),
                          const SizedBox(height: Space.x4),
                          Text('Work hours', style: AppText.label),
                          const SizedBox(height: Space.x2),
                          Row(
                            children: [
                              _timeButton('Starts', _start, true),
                              const SizedBox(width: Space.x3),
                              _timeButton('Ends', _end, false),
                            ],
                          ),
                          _errorText(_err('workStart') ?? _err('workEnd')),
                          _hoursSource(c),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, f) in _fields.indexed) ...[
                            if (i > 0) const SizedBox(height: Space.x4),
                            AppTextField(
                              label: f.label,
                              controller: _n[f.key],
                              suffixText: f.unit,
                              helper: '${f.min} to ${f.max}',
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(4),
                              ],
                              textInputAction: TextInputAction.next,
                              errorText: _err(f.key),
                              onChanged: (_) => _edited(f.key),
                            ),
                            _source(f.key, '${c[f.key] ?? '–'} ${f.unit}'),
                          ],
                        ],
                      ),
                    ),
                    if (_perSo && widget.initial.hasOwn) ...[
                      const SizedBox(height: Space.x4),
                      OutlinedButton(
                        onPressed: _saving ? null : _clearAll,
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          minimumSize: const Size.fromHeight(Sizes.touchTarget),
                          side: const BorderSide(color: AppColors.borderStrong),
                          foregroundColor: AppColors.fg,
                        ),
                        child: const Text('Use company settings for all'),
                      ),
                    ],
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
