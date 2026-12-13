import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../auth/session_controller.dart';
import '../data/attendance_models.dart';
import '../data/attendance_repository.dart';

/// The missed check-out popup (BR-11.9, attendance.md "App implementation"):
/// above every screen and before any other popup, it can't be closed until
/// the user says when they left and why. Shown when
/// `GET /attendance/me/blocking` returns a day: at app start, and again after
/// a check-in answered `409 MISSED_CHECKOUT_PENDING`.
class MissedCheckoutLayer extends ConsumerWidget {
  const MissedCheckoutLayer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final active =
        session is SignedIn &&
        !session.me.mustChangePassword &&
        session.me.can('attendance.self');
    final day = active ? ref.watch(blockingDayProvider).value : null;
    return Stack(
      children: [
        child,
        if (day != null)
          Positioned.fill(
            child: PopScope(
              canPop: false,
              // Its own navigator, for the time picker above the router;
              // the app's hero controller belongs to the router's.
              child: HeroControllerScope.none(
                child: Navigator(
                  onGenerateRoute: (_) => MaterialPageRoute(
                    builder: (_) =>
                        MissedCheckoutView(key: ValueKey(day.id), day: day),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class MissedCheckoutView extends ConsumerStatefulWidget {
  const MissedCheckoutView({super.key, required this.day});
  final AttendanceDay day;

  @override
  ConsumerState<MissedCheckoutView> createState() => _MissedState();
}

class _MissedState extends ConsumerState<MissedCheckoutView> {
  final _reason = TextEditingController();
  TimeOfDay? _time;
  List<String> _suggestions = const [];
  bool _busy = false;
  String? _timeError, _reasonError, _error;

  AttendanceDay get _day => widget.day;

  /// Check-in on the missed day, Dhaka wall clock.
  TimeOfDay? get _inTime {
    final at = _day.checkIn?.at;
    if (at == null) return null;
    final d = fmt.toDhaka(at);
    return TimeOfDay(hour: d.hour, minute: d.minute);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(attendanceRepositoryProvider);
    final draft = await repo.checkoutDraft(_day.id);
    if (!mounted) return;
    if (draft != null) {
      setState(() {
        _reason.text = draft['reason'] as String? ?? '';
        _time = _parse(draft['time'] as String?);
      });
    }
    // The form works without them.
    try {
      final s = await repo.checkoutSuggestions();
      if (mounted) setState(() => _suggestions = s.take(3).toList());
    } catch (_) {}
  }

  static TimeOfDay? _parse(String? hhmm) {
    if (hhmm == null || hhmm.length != 5) return null;
    final h = int.tryParse(hhmm.substring(0, 2));
    final m = int.tryParse(hhmm.substring(3));
    return h == null || m == null ? null : TimeOfDay(hour: h, minute: m);
  }

  static String _hhmm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  void _saveDraft() => unawaited(
    ref.read(attendanceRepositoryProvider).saveCheckoutDraft(_day.id, {
      'reason': _reason.text,
      if (_time != null) 'time': _hhmm(_time!),
    }),
  );

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 18, minute: 0),
      helpText: 'When did you leave?',
    );
    if (t == null || !mounted) return;
    setState(() {
      _time = t;
      _timeError = _checkTime(t);
    });
    _saveDraft();
  }

  String? _checkTime(TimeOfDay t) {
    final inT = _inTime;
    if (inT == null) return null;
    final after = t.hour * 60 + t.minute > inT.hour * 60 + inT.minute;
    return after
        ? null
        : 'Choose a time after your check-in (${fmt.time(_day.checkIn!.at)}).';
  }

  bool get _ready =>
      _time != null &&
      _checkTime(_time!) == null &&
      _reason.text.trim().length >= 10 &&
      !_busy;

  Future<void> _submit() async {
    final time = _time;
    if (time == null) return;
    setState(() {
      _busy = true;
      _error = _timeError = _reasonError = null;
    });
    final repo = ref.read(attendanceRepositoryProvider);
    try {
      await repo.requestCheckout(
        attendanceId: _day.id,
        checkOutTime: _hhmm(time),
        reason: _reason.text,
      );
      await _done(repo);
    } on ApiException catch (e) {
      if (!mounted) return;
      // Fixed meanwhile (another phone, an admin): nothing left to do.
      if (e.code == 'NOT_MISSED_CHECKOUT' ||
          e.code == 'REQUEST_ALREADY_PENDING') {
        await _done(repo);
        return;
      }
      setState(() {
        _busy = false;
        if (e.isRetryable) {
          _error = "No connection. Try again when you're online.";
        } else if (e.code == 'BREAK_OUTSIDE_SESSION') {
          _timeError = 'A break started after that time. Choose a later time.';
        } else if (e.fieldErrors.isNotEmpty) {
          _timeError = e.fieldErrors['checkOutTime'];
          _reasonError = e.fieldErrors['reason'];
          if (_timeError == null && _reasonError == null) {
            _error = e.fieldErrors.values.first;
          }
        } else {
          _error = e.message ?? "Couldn't send it. Try again.";
        }
      });
    }
  }

  Future<void> _done(AttendanceRepository repo) async {
    await repo.saveCheckoutDraft(_day.id, null);
    ref.invalidate(attendanceMonthProvider(_day.date.substring(0, 7)));
    ref.invalidate(attendanceMonthProvider(fmt.apiMonth(DateTime.now())));
    ref.invalidate(blockingDayProvider);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final day = fmt.date(_day.date);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x5,
                    Space.x6,
                    Space.x5,
                    Space.x4,
                  ),
                  children: [
                    const Center(
                      child: IconCircle(
                        icon: AppIcons.attendance,
                        color: AppColors.warning,
                        background: AppColors.warningTint,
                        size: 56,
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    Text(
                      'You forgot to check out on $day',
                      style: AppText.title,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: Space.x2),
                    Text(
                      [
                        if (_day.checkIn != null)
                          'You checked in at ${fmt.time(_day.checkIn!.at)}.',
                        'Say when you left and why, then you can check in today.',
                      ].join(' '),
                      style: AppText.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: Space.x6),
                    Text('When did you leave on $day?', style: AppText.label),
                    const SizedBox(height: Space.x2),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _pickTime,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(Sizes.buttonLg),
                        alignment: Alignment.centerLeft,
                        foregroundColor: AppColors.fg,
                        side: BorderSide(
                          color: _timeError != null
                              ? AppColors.danger
                              : AppColors.borderStrong,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Radii.tile),
                        ),
                      ),
                      icon: const Icon(Icons.schedule, size: Sizes.icon),
                      label: Text(
                        _time == null
                            ? 'Choose the time'
                            : fmt.clock(_hhmm(_time!)),
                      ),
                    ),
                    if (_timeError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: Space.x1),
                        child: Text(
                          _timeError!,
                          style: AppText.caption.copyWith(
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                    const SizedBox(height: Space.x5),
                    TextField(
                      controller: _reason,
                      enabled: !_busy,
                      maxLength: 500,
                      minLines: 2,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) {
                        setState(() => _reasonError = null);
                        _saveDraft();
                      },
                      decoration: InputDecoration(
                        labelText: 'Reason',
                        helperText: 'At least 10 characters',
                        errorText: _reasonError,
                      ),
                    ),
                    if (_reason.text.isEmpty && _suggestions.isNotEmpty) ...[
                      const SizedBox(height: Space.x2),
                      Wrap(
                        spacing: Space.x2,
                        runSpacing: Space.x2,
                        children: [
                          for (final s in _suggestions)
                            ActionChip(
                              label: Text(s),
                              onPressed: () {
                                setState(() => _reason.text = s);
                                _saveDraft();
                              },
                            ),
                        ],
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: Space.x4),
                      Text(
                        _error!,
                        style: AppText.caption.copyWith(
                          color: AppColors.danger,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  Space.x5,
                  Space.x2,
                  Space.x5,
                  bottom + Space.x4,
                ),
                child: FilledButton(
                  onPressed: _ready ? _submit : null,
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size.fromHeight(Sizes.buttonLg),
                  ),
                  child: Text(_busy ? 'Sending…' : 'Submit'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
