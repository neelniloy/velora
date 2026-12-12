import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/location/quick_fix.dart';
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
/// time. Saved on the phone first; pops with the time it was recorded.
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
  DateTime? _takenAt;
  bool _shooting = false;

  GpsFix? _fix;
  DateTime? _fixAt;
  FixProblem? _problem;
  bool _locating = false;
  bool _saving = false;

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

  Future<void> _startCamera() async {
    final gen = ++_camGen;
    setState(() => _camState = _Cam.starting);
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
        opening?.dispose().ignore();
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
      opening?.dispose().ignore();
      if (gen != _camGen || !mounted) return;
      setState(() => _camState = _Cam.failed);
    }
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final r = await requestFix(timeLimit: const Duration(seconds: 20));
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
      setState(() {
        _photo = photo;
        _takenAt = DateTime.now();
      });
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
    setState(() {
      _photo = null;
      _takenAt = null;
    });
  }

  Future<void> _use() async {
    final session = ref.read(sessionProvider);
    final photo = _photo, fix = _fix, at = _takenAt;
    if (session is! SignedIn || photo == null || fix == null || at == null) {
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(attendanceRepositoryProvider)
          .saveMark(
            userId: session.me.id,
            kind: widget.kind,
            selfie: photo.path,
            fix: fix,
            recordedAt: at,
          );
      if (mounted) Navigator.of(context).pop(at);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast("Couldn't save it on this phone. Try again.");
    }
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
              'Waiting for your location before saving.',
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
                child: Text(_saving ? 'Saving…' : title),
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
