import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../data/attendance_models.dart';
import '../data/attendance_repository.dart';

/// Reloads this month's days, which today's state is built from. Without
/// [date], today is worked out again too: the app may have been open since
/// yesterday, or last month.
void refreshAttendance(WidgetRef ref, [String? date]) {
  final month = date == null
      ? fmt.apiMonth(DateTime.now())
      : date.substring(0, 7);
  ref.invalidate(attendanceMonthProvider(month));
  if (date == null) ref.invalidate(todayAttendanceProvider);
}

void attendanceToast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Start break / End break while checked in (BR-11.7). Online only.
class BreakButton extends ConsumerStatefulWidget {
  const BreakButton({super.key, required this.onBreak});
  final bool onBreak;

  @override
  ConsumerState<BreakButton> createState() => _BreakButtonState();
}

class _BreakButtonState extends ConsumerState<BreakButton> {
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    try {
      await ref
          .read(attendanceRepositoryProvider)
          .breakNow(start: !widget.onBreak);
      refreshAttendance(ref);
    } on ApiException catch (e) {
      if (!mounted) return;
      // Already in the state asked for (another phone, a lost answer).
      if (e.code == 'ALREADY_ON_BREAK' || e.code == 'NOT_ON_BREAK') {
        refreshAttendance(ref);
      } else {
        attendanceToast(
          context,
          e.isRetryable
              ? "No connection. The break isn't recorded: try again when you're online."
              : switch (e.code) {
                  'NOT_TODAY' =>
                    "Your phone's date is wrong. Set it to automatic and try again.",
                  'ALREADY_CHECKED_OUT' => "You've already checked out.",
                  _ => e.message ?? "Couldn't record the break. Try again.",
                },
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: _busy ? null : _go,
    style: OutlinedButton.styleFrom(
      shape: const StadiumBorder(),
      minimumSize: const Size(0, Sizes.buttonLg),
      padding: const EdgeInsets.symmetric(horizontal: Space.x3),
      side: const BorderSide(color: AppColors.borderStrong),
      foregroundColor: AppColors.fg,
    ),
    // Shrinks rather than cuts off at large text sizes.
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        _busy
            ? '…'
            : widget.onBreak
            ? 'End break'
            : 'Start break',
      ),
    ),
  );
}

/// Which reason a flagged day can take (BR-11.11).
enum ReasonKind { late, earlyCheckOut }

extension ReasonKindApi on ReasonKind {
  String get api => this == ReasonKind.late ? 'late' : 'early_check_out';
  String get title => this == ReasonKind.late
      ? 'Why were you late?'
      : 'Why did you leave early?';
}

/// The reasons [day] can still take or edit, with the current text.
List<(ReasonKind, String?)> reasonsFor(AttendanceDay day) => [
  if (day.flags.late) (ReasonKind.late, day.lateReason),
  if (day.flags.earlyCheckOut)
    (ReasonKind.earlyCheckOut, day.earlyCheckOutReason),
];

/// "Add a reason" for a late or early check-out day. It explains only: the
/// flag and any deduction stay.
Future<void> showReasonSheet(
  BuildContext context,
  WidgetRef ref, {
  required String date,
  required ReasonKind kind,
  String? current,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ReasonSheet(date: date, kind: kind, current: current),
  );
  if (saved == true && context.mounted) {
    refreshAttendance(ref, date);
    attendanceToast(context, 'Reason saved');
  }
}

class _ReasonSheet extends ConsumerStatefulWidget {
  const _ReasonSheet({required this.date, required this.kind, this.current});
  final String date;
  final ReasonKind kind;
  final String? current;

  @override
  ConsumerState<_ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends ConsumerState<_ReasonSheet> {
  late final _text = TextEditingController(text: widget.current ?? '');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(attendanceRepositoryProvider)
          .reason(widget.date, widget.kind.api, _text.text);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.isRetryable
            ? "No connection. Try again when you're online."
            : e.code == 'DAY_NOT_FLAGGED'
            ? "This day doesn't need a reason any more."
            : e.fieldErrors['reason'] ?? e.message ?? "Couldn't save it.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ok = _text.text.trim().isNotEmpty && !_busy;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.x5,
        0,
        Space.x5,
        MediaQuery.viewInsetsOf(context).bottom + Space.x5,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.kind.title, style: AppText.headline),
          const SizedBox(height: Space.x1),
          Text(
            '${fmt.date(DateTime.parse(widget.date))}. A reason explains the day; it doesn\'t remove the mark.',
            style: AppText.caption,
          ),
          const SizedBox(height: Space.x4),
          TextField(
            controller: _text,
            autofocus: true,
            maxLength: 500,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: 'Reason', errorText: _error),
          ),
          const SizedBox(height: Space.x3),
          FilledButton(
            onPressed: ok ? _save : null,
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size.fromHeight(Sizes.buttonLg),
            ),
            child: Text(_busy ? 'Saving…' : 'Save'),
          ),
        ],
      ),
    );
  }
}
