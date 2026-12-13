import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format/format.dart' as fmt;
import '../../../core/location/location_notice.dart';
import '../../../core/location/quick_fix.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/attendance_models.dart';
import '../data/attendance_repository.dart';
import '../../../core/widgets/clock_warning.dart';

/// Check In / Check Out (design guide §13.9, BR-11.2): a selfie from the
/// in-app front camera (no gallery) and an exact GPS fix taken at the same
/// time. Sent at the tap (online only); pops with the server's time.
class AttendanceCaptureScreen extends ConsumerStatefulWidget {
  const AttendanceCaptureScreen({super.key, required this.kind});
  final MarkKind kind;

  @override
  ConsumerState<AttendanceCaptureScreen> createState() => _CaptureState();
}

enum _Cam { starting, ready, denied, failed }

class _CaptureState extends ConsumerState<AttendanceCaptureScreen>
    with WidgetsBindingObserver {
  CameraController? _cam;
  _Cam _camState = _Cam.starting;
  XFile? _photo;
  bool _shooting = false;

  GpsFix? _fix;
  DateTime? _fixAt;
  FixProblem? _problem;
  bool _locating = false;
  bool _saving = false;

  /// One per tap: retries send the same id (D-008).
  String _markId = const Uuid().v4();
  final _notes = TextEditingController();

  /// Admin and Super Admin may skip the selfie (BR-11.2).
  bool get _photoOptional {
    final s = ref.read(sessionProvider);
    return s is SignedIn && s.me.role.level >= 90;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startCamera();
    _locate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cam?.dispose();
    _notes.dispose();
    final p = _photo;
    if (p != null && !_saving) File(p.path).delete().ignore();
    super.dispose();
  }

  /// The camera is released in the background and opened again on return
  /// (also after the user allowed it in Settings). Location is retried too.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      _camGen++; // a start still opening the camera gives it up
      final c = _cam;
      _cam = null;
      c?.dispose();
    } else if (state == AppLifecycleState.resumed) {
      if (_photo == null) _startCamera();
      if (_fix == null && !_locating) _locate();
    }
  }

  /// Bumped on every start and pause: a start overtaken by either (a
  /// permission prompt pauses the app, and it starts again on return)
  /// closes its camera instead of using it.
  int _camGen = 0;

  /// The start in progress. The camera plugin fails ("Null check operator")
  /// when a camera is opened while another is still opening, which the
  /// location and camera prompts of a first check-in cause; so each start
  /// waits for the one before it.
  Future<void>? _camOp;

  Future<void> _startCamera() {
    final gen = ++_camGen;
    setState(() => _camState = _Cam.starting);
    final before = _camOp;
    final op = () async {
      if (before != null) await before;
      if (gen == _camGen && mounted) await _openCamera(gen);
    }();
    _camOp = op;
    return op;
  }

  Future<void> _openCamera(int gen) async {
    CameraController? opening;
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw CameraException('NoCamera', null);
      final front = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cams.first,
      );
      // ResolutionPreset.high is 720p: about 1280 px on the long side, as
      // the API suggests, and far under the 5 MB limit.
      final c = CameraController(
        front,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      opening = c;
      await c.initialize();
      if (!mounted || gen != _camGen) {
        await c.dispose();
        return;
      }
      await _cam?.dispose();
      setState(() {
        _cam = c;
        _camState = _Cam.ready;
      });
    } on CameraException catch (e) {
      if (gen != _camGen) {
        await _close(opening);
        return;
      }
      if (!mounted) return;
      setState(
        () => _camState = e.code.startsWith('CameraAccess')
            ? _Cam.denied
            : _Cam.failed,
      );
    } catch (_) {
      // The plugin can fail oddly when the camera was closed mid-start.
      await _close(opening);
      if (gen != _camGen || !mounted) return;
      setState(() => _camState = _Cam.failed);
    }
  }

  /// Closed before the next start runs (see [_camOp]).
  Future<void> _close(CameraController? c) async {
    try {
      await c?.dispose();
    } catch (_) {}
  }

  /// Play's location notice before the system asks (tracked staff are told
  /// about the background part too).
  Future<bool> _notice() {
    final s = ref.read(sessionProvider);
    return showLocationNotice(
      context,
      tracked: s is SignedIn && s.me.tracking.enabled,
    );
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final r = await requestFix(
      timeLimit: const Duration(seconds: 20),
      beforeAsking: _notice,
    );
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (r.fix != null) {
        _fix = r.fix;
        _fixAt = DateTime.now();
        _problem = null;
      } else {
        _problem = r.problem;
      }
    });
  }

  Future<void> _shoot() async {
    final c = _cam;
    if (c == null || !c.value.isInitialized || _shooting) return;
    setState(() => _shooting = true);
    try {
      final photo = await c.takePicture();
      if (!mounted) return;
      setState(() => _photo = photo);
      // The fix must be from the same moment: refresh one older than a
      // minute.
      if (_fixAt == null ||
          DateTime.now().difference(_fixAt!) > const Duration(minutes: 1)) {
        if (!_locating) _locate();
      }
    } on CameraException {
      if (mounted) _toast("Couldn't take the photo. Try again.");
    } finally {
      if (mounted) setState(() => _shooting = false);
    }
  }

  void _retake() {
    final p = _photo;
    if (p != null) File(p.path).delete().ignore();
    setState(() => _photo = null);
  }

  /// Sends the mark now (online only: the server stamps its own time).
  /// [_markId] stays the same across retries, so a check-in whose answer was
  /// lost isn't recorded twice.
  Future<void> _use() async {
    final photo = _photo, fix = _fix;
    if (fix == null || (photo == null && !_photoOptional)) return;
    setState(() => _saving = true);
    final repo = ref.read(attendanceRepositoryProvider);
    try {
      AttendanceDay day;
      try {
        day = await _send(repo, fix, photo?.path);
      } on ApiException catch (e) {
        if (e.code != 'ATTENDANCE_ID_CONFLICT') rethrow;
        _markId = const Uuid().v4();
        day = await _send(repo, fix, photo?.path);
      }
      _refreshToday();
      if (photo != null) File(photo.path).delete().ignore();
      _photo = null;
      final mark = widget.kind == MarkKind.checkIn ? day.checkIn : day.checkOut;
      if (mounted) Navigator.of(context).pop(mark?.at ?? DateTime.now());
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      switch (e.code) {
        case 'MISSED_CHECKOUT_PENDING':
          // The missed check-out popup takes over (BR-11.9).
          ref.invalidate(blockingDayProvider);
          Navigator.of(context).pop();
        case 'ALREADY_CHECKED_IN' || 'ALREADY_CHECKED_OUT':
          _refreshToday();
          Navigator.of(context).pop();
        default:
          _toast(_problemText(e));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast("Couldn't send it. Try again.");
    }
  }

  Future<AttendanceDay> _send(
    AttendanceRepository repo,
    GpsFix fix,
    String? selfie,
  ) => repo.sendMark(
    id: _markId,
    kind: widget.kind,
    fix: fix,
    selfie: selfie,
    notes: _notes.text,
  );

  void _refreshToday() =>
      ref.invalidate(attendanceMonthProvider(fmt.apiMonth(DateTime.now())));

  String _problemText(ApiException e) {
    final what = widget.kind == MarkKind.checkIn ? 'check-in' : 'check-out';
    if (e.isRetryable) {
      return "No connection. Your $what isn't recorded yet: try again when you're online.";
    }
    return switch (e.code) {
      'NOT_TODAY' =>
        "Your phone's date is wrong. Set it to automatic and try again.",
      'NOT_CHECKED_IN' => "You haven't checked in today.",
      'SELFIE_REQUIRED' => 'A selfie is needed. Take one and try again.',
      'INVALID_SELFIE' => "The photo couldn't be read. Retake it.",
      'PAYLOAD_TOO_LARGE' => 'The photo is too large. Retake it.',
      _ => e.message ?? "Couldn't record your $what. Try again.",
    };
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final title = widget.kind.label;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            SoftHeader(title: title),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  Space.x5,
                  Space.x2,
                  Space.x5,
                  Space.x4,
                ),
                children: [
                  const ClockWarning(
                    padding: EdgeInsets.only(bottom: Space.x4),
                  ),
                  Text(
                    _photo == null
                        ? 'Take a selfie for your ${widget.kind == MarkKind.checkIn ? 'check-in' : 'check-out'}.'
                        : 'Use this photo?',
                    style: AppText.body.copyWith(
                      color: AppColors.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Space.x4),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: AspectRatio(
                        aspectRatio: 3 / 4,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(Radii.cardLg),
                          child: ColoredBox(
                            color: AppColors.deepCharcoal,
                            child: _frame(),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.x4),
                  _LocationRow(
                    fix: _fix,
                    problem: _problem,
                    locating: _locating,
                    onRetry: _locate,
                  ),
                  if (widget.kind == MarkKind.checkOut) ...[
                    const SizedBox(height: Space.x4),
                    TextField(
                      controller: _notes,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 3,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Notes (optional)',
                        counterText: '',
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
              child: _photo == null ? _shutter() : _decision(title),
            ),
          ],
        ),
      ),
    );
  }

  Widget _frame() {
    final photo = _photo;
    if (photo != null) {
      return Image.file(File(photo.path), fit: BoxFit.cover);
    }
    final c = _cam;
    if (_camState == _Cam.ready && c != null && c.value.isInitialized) {
      // The preview reports landscape sizes; fill the 3:4 frame.
      final size = c.value.previewSize;
      return FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: size?.height ?? 720,
          height: size?.width ?? 1280,
          child: CameraPreview(c),
        ),
      );
    }
    if (_camState == _Cam.starting) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.onPrimary),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(Space.x6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(AppIcons.selfie, color: AppColors.onPrimary, size: 40),
          const SizedBox(height: Space.x3),
          Text(
            _camState == _Cam.denied
                ? 'Allow the camera to take your selfie.'
                : "The camera couldn't start.",
            style: AppText.bodyStrong.copyWith(color: AppColors.onPrimary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Space.x4),
          FilledButton(
            onPressed: _camState == _Cam.denied
                ? Geolocator.openAppSettings
                : _startCamera,
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              backgroundColor: AppColors.surface,
              foregroundColor: AppColors.fg,
              minimumSize: const Size(0, Sizes.touchTarget),
            ),
            child: Text(
              _camState == _Cam.denied ? 'Open Settings' : 'Try again',
            ),
          ),
        ],
      ),
    );
  }

  Widget _shutter() {
    if (!_photoOptional) return _shutterButton();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _shutterButton(),
        const SizedBox(height: Space.x2),
        TextButton(
          onPressed: _fix != null && !_saving ? _use : null,
          child: Text(
            _saving
                ? 'Sending…'
                : _fix == null
                ? 'Waiting for your location…'
                : '${widget.kind.label} without a photo',
          ),
        ),
      ],
    );
  }

  Widget _shutterButton() {
    final ready = _camState == _Cam.ready && !_shooting;
    return Center(
      child: Semantics(
        button: true,
        label: 'Take photo',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: ready ? _shoot : null,
          child: Container(
            width: 76,
            height: 76,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: ready ? AppColors.primary : AppColors.borderStrong,
                width: 3,
              ),
            ),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: ready ? AppColors.primary : AppColors.muted,
              ),
              child: _shooting
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.onPrimary,
                      ),
                    )
                  : const Icon(
                      AppIcons.selfie,
                      color: AppColors.onPrimary,
                      size: 28,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _decision(String title) {
    final canUse = _fix != null && !_saving;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_fix == null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x3),
            child: Text(
              'Waiting for your location before sending.',
              style: AppText.caption,
            ),
          ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : _retake,
                style: OutlinedButton.styleFrom(
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, Sizes.buttonLg),
                  side: const BorderSide(color: AppColors.borderStrong),
                  foregroundColor: AppColors.fg,
                ),
                child: const Text('Retake'),
              ),
            ),
            const SizedBox(width: Space.x3),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: canUse ? _use : null,
                style: FilledButton.styleFrom(
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, Sizes.buttonLg),
                ),
                child: Text(_saving ? 'Sending…' : title),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _LocationRow extends StatelessWidget {
  const _LocationRow({
    required this.fix,
    required this.problem,
    required this.locating,
    required this.onRetry,
  });

  final GpsFix? fix;
  final FixProblem? problem;
  final bool locating;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final f = fix;
    final IconData icon;
    final Color fg, bg;
    final String text;
    Widget? action;

    if (f != null) {
      final rough = f.accuracyM > 50;
      icon = AppIcons.field;
      fg = rough ? AppColors.warning : AppColors.success;
      bg = rough ? AppColors.warningTint : AppColors.successTint;
      text = [
        'Location captured ± ${f.accuracyM} m',
        if (locating) 'updating…',
      ].join(' · ');
      if (!locating) action = _refresh(onRetry);
    } else if (locating) {
      icon = AppIcons.field;
      fg = AppColors.textSecondary;
      bg = AppColors.panel;
      text = 'Getting your location…';
    } else {
      icon = AppIcons.gpsOff;
      fg = AppColors.danger;
      bg = AppColors.dangerTint;
      text = switch (problem) {
        FixProblem.serviceOff => 'Location is off. Turn it on to continue.',
        FixProblem.denied => 'Allow location to continue.',
        FixProblem.deniedForever =>
          'Location is blocked for Velora. Allow it in Settings.',
        _ => "Couldn't get your location. Move to an open spot and retry.",
      };
      action = switch (problem) {
        FixProblem.serviceOff => TextButton(
          onPressed: Geolocator.openLocationSettings,
          child: const Text('Turn On'),
        ),
        FixProblem.deniedForever => TextButton(
          onPressed: Geolocator.openAppSettings,
          child: const Text('Settings'),
        ),
        _ => _refresh(onRetry),
      };
    }

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          Space.x3,
          Space.x2,
          Space.x2,
          Space.x2,
        ),
        constraints: const BoxConstraints(minHeight: 56),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(Radii.tile),
        ),
        child: Row(
          children: [
            Icon(icon, size: Sizes.icon, color: fg),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Text(text, style: AppText.caption.copyWith(color: fg)),
            ),
            ?action,
          ],
        ),
      ),
    );
  }

  static Widget _refresh(VoidCallback onTap) => IconButton(
    tooltip: 'Get location again',
    onPressed: onTap,
    icon: const Icon(AppIcons.refresh, size: Sizes.icon),
  );
}
