import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/network/error_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/retry_message.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../data/leave.dart';

enum LeaveFileSource { camera, gallery, files }

/// Picks documents; empty when cancelled. Photos are shrunk on the phone
/// (still readable), so they stay far below 5 MB. The phone's own picker is
/// used for files: it needs no storage permission. Replaced in tests.
typedef LeaveFilePicker =
    Future<List<LeaveFile>> Function(LeaveFileSource source);

final leaveFilePickerProvider = Provider<LeaveFilePicker>(
  (ref) => (source) async {
    final List<XFile> picked;
    if (source == LeaveFileSource.files) {
      picked = await openFiles(
        acceptedTypeGroups: [
          XTypeGroup(
            label: 'Documents',
            extensions: leaveFileExtensions,
            mimeTypes: leaveFileMimeTypes,
            uniformTypeIdentifiers: const [
              'com.adobe.pdf',
              'com.microsoft.word.doc',
              'org.openxmlformats.wordprocessingml.document',
              'public.jpeg',
              'public.png',
              'org.webmproject.webp',
            ],
          ),
        ],
      );
    } else {
      final f = await ImagePicker().pickImage(
        source: source == LeaveFileSource.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      picked = [?f];
    }
    return [
      for (final f in picked)
        LeaveFile(
          path: f.path,
          name: source == LeaveFileSource.files
              ? f.name
              : photoName(f.name, DateTime.now()),
          size: await f.length(),
        ),
    ];
  },
);

/// The camera and the gallery name photos `scaled_911f7756-1f1b-….jpg`:
/// whoever approves the leave gets a name they can read.
String photoName(String original, DateTime at) {
  final t = fmt.toDhaka(at);
  String two(int n) => '$n'.padLeft(2, '0');
  final dot = original.lastIndexOf('.');
  return 'photo-${fmt.apiDate(at)}-'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}'
      '${dot < 0 ? '.jpg' : original.substring(dot)}';
}

/// Apply for leave, or change a request that's still waiting ([editId]).
/// What's typed is kept on the phone until it has been sent.
class LeaveFormScreen extends ConsumerWidget {
  const LeaveFormScreen({super.key, this.typeId, this.editId});

  /// The type to start with (from its balance card).
  final String? typeId;
  final String? editId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final types = ref.watch(leaveTypesProvider);
    final id = editId;
    final editing = id == null ? null : ref.watch(leaveApplicationProvider(id));

    final Widget body;
    final error = !types.hasValue
        ? types.error
        : editing != null && !editing.hasValue
        ? editing.error
        : null;
    if (types.hasValue && (editing == null || editing.hasValue)) {
      final old = editing?.value?.data;
      body = old != null && !old.canEdit
          ? RetryMessage(
              title: 'This request is ${old.status.label.toLowerCase()}',
              message: 'Only a request still waiting can be changed.',
            )
          : _Form(types: types.requireValue, typeId: typeId, old: old);
    } else if (error != null) {
      body = RetryMessage(
        title: "Couldn't open the form",
        message: friendlyError(error),
        onRetry: () {
          ref.invalidate(leaveTypesProvider);
          if (id != null) ref.invalidate(leaveApplicationProvider(id));
        },
      );
    } else {
      body = const LoadingBlock();
    }
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(title: id == null ? 'Apply for leave' : 'Edit request'),
            Expanded(
              child: body is _Form ? body : SingleChildScrollView(child: body),
            ),
          ],
        ),
      ),
    );
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.types, required this.typeId, required this.old});
  final List<LeaveType> types;
  final String? typeId;
  final LeaveApplication? old;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  // Kept from the start: the last draft is written while disposing.
  late final LeaveRepository _repo = ref.read(leaveRepositoryProvider);
  late final LeaveApplication? _old = widget.old;
  final String _today = fmt.apiDate(DateTime.now());

  late String? _typeId = widget.typeId ?? _old?.typeId;
  late String? _start = _old?.startDate;
  late String? _end = _old?.endDate;
  late final _reason = TextEditingController(text: _old?.reason);
  late List<LeaveAttachment> _kept = [...?_old?.attachments];
  List<LeaveFile> _files = [];

  bool _restored = false;
  bool _submitted = false;
  bool _saving = false;
  bool _done = false;
  String? _problem;
  Map<String, String> _server = const {};
  Timer? _draftTimer;

  @override
  void initState() {
    super.initState();
    _repo;
    unawaited(_restore());
  }

  @override
  void dispose() {
    if (_draftTimer?.isActive ?? false) unawaited(_writeDraft());
    _draftTimer?.cancel();
    _reason.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- draft

  Future<void> _restore() async {
    final Map<String, dynamic>? d;
    try {
      d = await _repo.draft(_old?.id);
    } catch (_) {
      return;
    }
    // A draft of an older version of the request is no use.
    if (d == null || !mounted || d['updatedAt'] != _old?.updatedAt) return;
    // Something was typed before the draft was read: that wins.
    if (_draftTimer != null) return;
    final files = <LeaveFile>[
      for (final f in (d['files'] as List? ?? const []))
        // The phone may have cleared the picked copy meanwhile.
        if (File((f as Map)['path'] as String).existsSync())
          LeaveFile(
            path: f['path'] as String,
            name: f['name'] as String,
            size: f['size'] as int,
          ),
    ];
    final kept = (d['kept'] as List? ?? const []).toSet();
    setState(() {
      _restored = true;
      _typeId = widget.typeId ?? d!['typeId'] as String? ?? _typeId;
      _start = d!['start'] as String? ?? _start;
      _end = d['end'] as String? ?? _end;
      _reason.text = d['reason'] as String? ?? '';
      _files = files;
      _kept = [
        for (final a in _kept)
          if (kept.contains(a.id)) a,
      ];
    });
  }

  Future<void> _writeDraft() => _repo
      .saveDraft(_old?.id, {
        'updatedAt': _old?.updatedAt,
        'typeId': _typeId,
        'start': _start,
        'end': _end,
        'reason': _reason.text,
        'kept': [for (final a in _kept) a.id],
        'files': [
          for (final f in _files)
            {'path': f.path, 'name': f.name, 'size': f.size},
        ],
      })
      .catchError((_) {});

  /// Runs [change] and saves the draft shortly after.
  void _edit(VoidCallback change, [String? field]) {
    setState(() {
      change();
      // It was about what the form held before; a field still wrong stays
      // red.
      _problem = null;
      if (field != null && _server.containsKey(field)) {
        _server = {..._server}..remove(field);
      }
    });
    _draftTimer?.cancel();
    _draftTimer = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_writeDraft()),
    );
  }

  void _startAgain() {
    _draftTimer?.cancel();
    unawaited(_repo.saveDraft(_old?.id, null).catchError((_) {}));
    setState(() {
      _restored = false;
      _submitted = false;
      _problem = null;
      _server = const {};
      _typeId = widget.typeId ?? _old?.typeId;
      _start = _old?.startDate;
      _end = _old?.endDate;
      _reason.text = _old?.reason ?? '';
      _files = [];
      _kept = [...?_old?.attachments];
    });
  }

  // ---------------------------------------------------------------- state

  /// The chosen type. A request may hold one that's inactive now: it stays
  /// unpicked until another is chosen.
  LeaveType? get _type =>
      widget.types.where((t) => t.id == _typeId).firstOrNull;

  int? get _days =>
      _start == null || _end == null ? null : leaveDays(_start!, _end!);

  /// The days asked for in each year they fall in. Without valid dates:
  /// the first day's year (or this one), 0 days.
  Map<int, int> get _byYear => (_days ?? 0) > 0
      ? leaveDaysByYear(_start!, _end!)
      : {int.parse((_start ?? _today).substring(0, 4)): 0};

  int get _fileCount => _kept.length + _files.length;

  bool get _datesOrTypeChanged =>
      _old == null ||
      _typeId != _old.typeId ||
      _start != _old.startDate ||
      _end != _old.endDate;

  String? get _typeError => _type == null ? 'Pick a leave type.' : null;

  String? get _datesError {
    if (_start == null) return 'Pick the first day.';
    if (_end == null) return 'Pick the last day.';
    final n = _days!;
    if (n < 1) return "The last day can't be before the first.";
    if (n > 366) return 'One request can be 366 days at most.';
    if (_datesOrTypeChanged &&
        _type?.allowPastDates == false &&
        _start!.compareTo(_today) < 0) {
      return "${_type!.name} leave can't start before today.";
    }
    return null;
  }

  String? get _reasonError {
    final n = _reason.text.trim().length;
    return n < 10 ? 'Write at least 10 characters.' : null;
  }

  bool get _documentsRequired =>
      (_days ?? 0) > 0 && (_type?.documentsRequired(_days!) ?? false);

  String? get _documentsError => _documentsRequired && _fileCount == 0
      ? '${_type!.name} leave of ${daysText(_days!)} needs a document.'
      : null;

  String? _err(String field, String? local) =>
      _server[field] ?? (_submitted ? local : null);

  // -------------------------------------------------------------- actions

  Future<void> _pickDate({required bool first}) async {
    DateTime d(String s) => DateTime.parse(s);
    final today = d(_today);
    final earliest = first
        ? (_type?.allowPastDates ?? false)
              ? DateTime(today.year - 1, today.month, today.day)
              : today
        : d(_start!);
    final latest = first
        ? DateTime(today.year + 1, 12, 31)
        : DateTime(earliest.year, earliest.month, earliest.day + 365);
    var initial = d((first ? _start : _end) ?? _start ?? _today);
    if (initial.isBefore(earliest)) initial = earliest;
    if (initial.isAfter(latest)) initial = latest;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: earliest,
      lastDate: latest,
      helpText: first ? 'First day of leave' : 'Last day of leave',
    );
    if (picked == null || !mounted) return;
    final s =
        '${picked.year}-${'${picked.month}'.padLeft(2, '0')}-'
        '${'${picked.day}'.padLeft(2, '0')}';
    _edit(() {
      if (first) {
        _start = s;
        if (_end == null || _end!.compareTo(s) < 0) _end = s;
      } else {
        _end = s;
      }
    }, 'dates');
  }

  Future<void> _addFiles() async {
    final source = await showModalBottomSheet<LeaveFileSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.bg,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (source, icon, text) in const [
              (LeaveFileSource.camera, AppIcons.camera, 'Take a photo'),
              (LeaveFileSource.gallery, AppIcons.image, 'Choose a photo'),
              (LeaveFileSource.files, AppIcons.document, 'Choose files'),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(text),
                onTap: () => Navigator.pop(c, source),
              ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final List<LeaveFile> picked;
    try {
      picked = await ref.read(leaveFilePickerProvider)(source);
    } catch (_) {
      if (mounted) {
        setState(
          () => _server = {
            ..._server,
            'attachments': source == LeaveFileSource.camera
                ? "Couldn't open the camera. Allow it in the phone's settings, or choose a file."
                : "Couldn't open that file. Try another.",
          },
        );
      }
      return;
    }
    if (picked.isEmpty || !mounted) return;
    final good = [
      for (final f in picked)
        if (f.problem == null) f,
    ];
    final room = maxLeaveFiles - _fileCount;
    final problems = [
      for (final f in picked) ?f.problem,
      if (good.length > room)
        '$maxLeaveFiles documents at most: ${good.length - room} left out.',
    ];
    _edit(() => _files = [..._files, ...good.take(room)], 'attachments');
    if (problems.isNotEmpty) {
      setState(
        () => _server = {..._server, 'attachments': problems.join('\n')},
      );
    }
  }

  Future<void> _send({required bool over}) async {
    setState(() {
      _submitted = true;
      _problem = null;
      _server = const {};
    });
    if (_typeError != null ||
        _datesError != null ||
        _reasonError != null ||
        _documentsError != null ||
        over) {
      setState(() => _problem = 'Check the fields marked in red.');
      return;
    }
    final old = _old;
    final reason = _reason.text.trim();
    setState(() => _saving = true);
    try {
      if (old == null) {
        await _repo.apply(
          typeId: _typeId!,
          startDate: _start!,
          endDate: _end!,
          reason: reason,
          files: _files,
        );
      } else {
        final changes = {
          if (_typeId != old.typeId) 'leaveTypeId': _typeId!,
          if (_start != old.startDate) 'startDate': _start!,
          if (_end != old.endDate) 'endDate': _end!,
          if (reason != old.reason) 'reason': reason,
        };
        final keep = _kept.length == old.attachments.length
            ? null
            : [for (final a in _kept) a.id];
        if (changes.isNotEmpty || keep != null || _files.isNotEmpty) {
          await _repo.update(
            old.id,
            changes: changes,
            keepAttachmentIds: keep,
            files: _files,
          );
        }
      }
      _draftTimer?.cancel();
      await _repo.saveDraft(old?.id, null).catchError((_) {});
      if (!mounted) return;
      refreshLeave(ref);
      setState(() => _done = true);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(old == null ? 'Request sent' : 'Request changed'),
          ),
        );
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) _refused(e);
    } on FileSystemException {
      if (mounted) {
        setState(() {
          _files = [
            for (final f in _files)
              if (File(f.path).existsSync()) f,
          ];
          _problem =
              'Not sent. The phone removed one of the files. Add it again.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _problem = 'Not sent. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _refused(ApiException e) {
    final text = e.code == 'PAYLOAD_TOO_LARGE'
        ? 'Each file must be 5 MB or less.'
        : friendlyError(e);
    final field = switch (e.code) {
      'LEAVE_TYPE_INACTIVE' => 'type',
      'LEAVE_PAST_DATE' ||
      'LEAVE_OVERLAP' ||
      'LEAVE_INSUFFICIENT_BALANCE' => 'dates',
      'LEAVE_DOCUMENTS_REQUIRED' ||
      'INVALID_ATTACHMENT' ||
      'PAYLOAD_TOO_LARGE' => 'attachments',
      _ => null,
    };
    // What the form showed is out of date.
    if (e.code == 'LEAVE_TYPE_INACTIVE') ref.invalidate(leaveTypesProvider);
    if (e.code == 'LEAVE_INSUFFICIENT_BALANCE') {
      ref.invalidate(leaveBalanceProvider);
    }
    if (e.code == 'LEAVE_NOT_PENDING') refreshLeave(ref);
    setState(() {
      _server = {
        for (final f in e.fieldErrors.entries)
          switch (f.key) {
            'leaveTypeId' => 'type',
            'startDate' || 'endDate' => 'dates',
            'keepAttachmentIds' => 'attachments',
            final k => k,
          }: f.value,
        ?field: text,
      };
      _problem = _server.isNotEmpty
          ? 'Not sent. Check the fields marked in red.'
          // No answer: it may have got through.
          : e.code == ApiException.timeout
          ? 'No answer from the server, so it may have been sent. Check My '
                'requests before you send it again.'
          : 'Not sent. $text';
    });
  }

  // ----------------------------------------------------------------- view

  @override
  Widget build(BuildContext context) {
    final byYear = _byYear;
    final balances = {
      for (final y in byYear.keys)
        y: ref.watch(leaveBalanceProvider(y)).value?.data,
    };
    LeaveBalance? of(int year, String? typeId) =>
        balances[year]?.where((b) => b.typeId == typeId).firstOrNull;
    final type = _type;
    // One year over its own balance is enough: the server refuses it.
    final over = byYear.entries.any((e) {
      final b = of(e.key, type?.id);
      return b != null && e.value > b.available;
    });
    final datesError = _err('dates', _datesError);

    return Column(
      children: [
        Expanded(
          // Built whole (it's short): a field below the screen can show
          // its error as soon as it's scrolled to.
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              Space.x4,
              Space.x2,
              Space.x4,
              Space.x6,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_restored)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.x3),
                    child: SoftCard(
                      color: AppColors.panel,
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.x4,
                        vertical: Space.x2,
                      ),
                      child: AdaptiveTrailing(
                        main: Text(
                          "What you typed last time is still here. It hasn't "
                          'been sent.',
                          style: AppText.caption,
                        ),
                        trailing: TextButton(
                          onPressed: _saving ? null : _startAgain,
                          child: const Text('Start again'),
                        ),
                      ),
                    ),
                  ),
                SoftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Leave type', style: AppText.label),
                      const SizedBox(height: Space.x2),
                      if (widget.types.isEmpty)
                        Text(
                          "HR hasn't set up any leave types.",
                          style: AppText.caption,
                        ),
                      for (final t in widget.types)
                        _TypeRow(
                          type: t,
                          left: {
                            for (final y in byYear.keys)
                              y: ?of(y, t.id)?.available,
                          },
                          crossing: byYear.length > 1,
                          selected: t.id == _typeId,
                          onTap: _saving
                              ? null
                              : () => _edit(() => _typeId = t.id, 'type'),
                        ),
                      if (type?.description case final d?)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.x1),
                          child: Text(d, style: AppText.caption),
                        ),
                      if (_err('type', _typeError) case final e?)
                        _FieldError(e),
                    ],
                  ),
                ),
                const SizedBox(height: Space.x3),
                SoftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AdaptiveRow(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _DateField(
                            label: 'First day',
                            date: _start,
                            onTap: _saving
                                ? null
                                : () => _pickDate(first: true),
                          ),
                          _DateField(
                            label: 'Last day',
                            date: _end,
                            onTap: _saving || _start == null
                                ? null
                                : () => _pickDate(first: false),
                          ),
                        ],
                      ),
                      if (datesError != null)
                        _FieldError(datesError)
                      else if ((_days ?? 0) > 0) ...[
                        const SizedBox(height: Space.x3),
                        ..._daysLines(byYear, type, of),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: Space.x3),
                SoftCard(
                  child: AppTextField(
                    label: 'Reason',
                    controller: _reason,
                    minLines: 3,
                    maxLines: 8,
                    maxLength: 1000,
                    readOnly: _saving,
                    errorText: _err('reason', _reasonError),
                    onChanged: (_) => _edit(() {}, 'reason'),
                  ),
                ),
                const SizedBox(height: Space.x3),
                SoftCard(child: _documents()),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.x4,
              Space.x2,
              Space.x4,
              Space.x3,
            ),
            child: Column(
              children: [
                if (_problem != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.x2),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _problem!,
                        style: AppText.caption.copyWith(
                          color: AppColors.danger,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                AppButton(
                  label: _old == null ? 'Send request' : 'Save changes',
                  loading: _saving,
                  onPressed: widget.types.isEmpty || _done
                      ? null
                      : () => _send(over: over),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// "3 days · 4 of 10 Casual days left after this, once approved.", once
  /// for each year when the dates cross 31 December (M-09).
  List<Widget> _daysLines(
    Map<int, int> byYear,
    LeaveType? type,
    LeaveBalance? Function(int year, String? typeId) of,
  ) {
    final crossing = byYear.length > 1;
    return [
      if (crossing)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.x1),
          child: Text(
            '${daysText(_days!)} in all',
            style: AppText.body.copyWith(fontFeatures: AppText.tabular),
          ),
        ),
      for (final e in byYear.entries)
        ..._yearLines(e.key, e.value, type, of(e.key, type?.id), crossing),
      const SizedBox(height: Space.x1),
      Text(
        [
          'Weekends and holidays count.',
          if (crossing)
            "Each day comes from its own year's balance."
          else if (_start!.substring(0, 4) != _today.substring(0, 4))
            'All of it comes from your ${byYear.keys.single} days.',
        ].join(' '),
        style: AppText.caption,
      ),
    ];
  }

  List<Widget> _yearLines(
    int year,
    int days,
    LeaveType? type,
    LeaveBalance? b,
    bool crossing,
  ) {
    final over = b != null && days > b.available;
    // The request being edited is in `pending` itself.
    final old = _old;
    final others = b == null
        ? 0
        : b.pending -
              (old != null && old.typeId == b.typeId
                  ? old.daysByYear[year] ?? 0
                  : 0);
    final prefix = crossing ? '$year: ' : '';
    return [
      Semantics(
        liveRegion: true,
        child: Text(
          b == null || type == null
              ? '$prefix${daysText(days)}'
              : over
              ? '$prefix${daysText(days)} requested, ${b.available} available'
              : '$prefix${daysText(days)} · ${b.available - days} of '
                    '${b.total} ${type.name} days left after this, once '
                    'approved',
          style: AppText.bodyStrong.copyWith(
            color: over ? AppColors.danger : AppColors.fg,
            fontFeatures: AppText.tabular,
          ),
        ),
      ),
      if (b != null && !over && others > 0 && others + days > b.available)
        Padding(
          padding: const EdgeInsets.only(top: Space.x1),
          child: Text(
            'You already have ${daysText(others)} '
            '${crossing ? 'of $year ' : ''}waiting for approval. '
            "With this it's more than the ${b.available} available, so one "
            'may be refused.',
            style: AppText.caption.copyWith(color: AppColors.secondaryStrong),
          ),
        ),
    ];
  }

  Widget _documents() {
    final locked = _saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Documents (${_documentsRequired ? 'required' : 'optional'})',
          style: AppText.label,
        ),
        const SizedBox(height: Space.x1),
        Text(
          'Up to $maxLeaveFiles files, 5 MB each: PDF, Word or photos.',
          style: AppText.caption,
        ),
        for (final a in _kept)
          _FileRow(
            name: a.name,
            size: a.size,
            onRemove: locked
                ? null
                : () =>
                      _edit(() => _kept = [..._kept]..remove(a), 'attachments'),
          ),
        for (final f in _files)
          _FileRow(
            name: f.name,
            size: f.size,
            onRemove: locked
                ? null
                : () => _edit(
                    () => _files = [..._files]..remove(f),
                    'attachments',
                  ),
          ),
        if (_err('attachments', _documentsError) case final e?) _FieldError(e),
        if (_fileCount < maxLeaveFiles) ...[
          const SizedBox(height: Space.x3),
          OutlinedButton.icon(
            onPressed: locked ? null : _addFiles,
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size.fromHeight(Sizes.touchTarget),
            ),
            icon: const Icon(AppIcons.plus, size: Sizes.icon),
            label: const Text('Add a document'),
          ),
        ],
      ],
    );
  }
}

class _TypeRow extends StatelessWidget {
  const _TypeRow({
    required this.type,
    required this.left,
    required this.crossing,
    required this.selected,
    required this.onTap,
  });
  final LeaveType type;

  /// Days available in each year asked for; a year still unknown is left
  /// out.
  final Map<int, int> left;

  /// The dates are in two years: say which year each figure is for.
  final bool crossing;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.x2),
    child: Semantics(
      inMutuallyExclusiveGroup: true,
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppColors.primarySubtle : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.card),
          side: BorderSide(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Sizes.touchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.x4,
                vertical: Space.x2,
              ),
              child: Row(
                children: [
                  Expanded(child: Text(type.name, style: AppText.body)),
                  if (left.isNotEmpty) ...[
                    const SizedBox(width: Space.x3),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final e in left.entries)
                          Text(
                            '${crossing ? '${e.key}: ' : ''}${e.value} left',
                            style: AppText.label.copyWith(
                              color: e.value <= 0
                                  ? AppColors.danger
                                  : AppColors.textSecondary,
                              fontFeatures: AppText.tabular,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.date,
    required this.onTap,
  });
  final String label;
  final String? date;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: AppText.label),
      const SizedBox(height: Space.x2),
      OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          minimumSize: const Size.fromHeight(Sizes.touchTarget),
          padding: const EdgeInsets.symmetric(horizontal: Space.x3),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            date == null ? 'Pick a date' : fmt.date(date),
            semanticsLabel:
                '$label, ${date == null ? 'pick a date' : fmt.date(date)}',
          ),
        ),
      ),
    ],
  );
}

class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.name,
    required this.size,
    required this.onRemove,
  });
  final String name;
  final int size;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.x2),
    child: Row(
      children: [
        const Icon(AppIcons.document, size: Sizes.icon, color: AppColors.text),
        const SizedBox(width: Space.x3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.body,
              ),
              Text(fileSize(size), style: AppText.caption),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Remove $name',
          onPressed: onRemove,
          icon: const Icon(AppIcons.cancel, size: Sizes.icon),
        ),
      ],
    ),
  );
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.x2),
    child: Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: AppText.caption.copyWith(color: AppColors.danger),
      ),
    ),
  );
}
