import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/location/quick_fix.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/soft.dart';
import '../../../core/widgets/soft_header.dart';
import '../../auth/session_controller.dart';
import '../data/order_repository.dart';

/// Add an outlet on the phone (POST /outlets, offline-first). The GPS fix is
/// taken when the screen opens; the outlet can be saved without one.
class AddOutletScreen extends ConsumerStatefulWidget {
  const AddOutletScreen({
    super.key,
    required this.distributorId,
    this.initialName = '',
  });

  final String distributorId;
  final String initialName;

  @override
  ConsumerState<AddOutletScreen> createState() => _AddOutletState();
}

enum _Gps { working, ok, failed }

class _AddOutletState extends ConsumerState<AddOutletScreen>
    with WidgetsBindingObserver {
  late final _name = TextEditingController(text: widget.initialName);
  final _owner = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();

  _Gps _gps = _Gps.working;
  GpsFix? _fix;
  FixProblem? _problem;
  bool _saving = false;
  bool _submitted = false;

  static final _bdMobile = RegExp(r'^01[3-9]\d{8}$');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _locate();
  }

  /// Back from the system settings: try again if location was the problem.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _gps == _Gps.failed) _locate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final c in [_name, _owner, _phone, _address]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() => _gps = _Gps.working);
    final r = await requestFix();
    if (!mounted) return;
    setState(() {
      _fix = r.fix;
      _problem = r.problem;
      _gps = r.fix != null ? _Gps.ok : _Gps.failed;
    });
  }

  String? get _nameError {
    final n = _name.text.trim();
    if (n.isEmpty) return 'Enter the outlet name.';
    if (n.length > 150) return 'Use at most 150 characters.';
    return null;
  }

  String? get _phoneError {
    final p = _phone.text.trim();
    if (p.isEmpty) return null;
    return _bdMobile.hasMatch(p)
        ? null
        : 'Enter an 11-digit mobile number, like 01711000000.';
  }

  Future<void> _save() async {
    setState(() => _submitted = true);
    if (_nameError != null || _phoneError != null) return;
    final session = ref.read(sessionProvider);
    if (session is! SignedIn) return;
    setState(() => _saving = true);
    try {
      final row = await ref
          .read(orderRepositoryProvider)
          .addOutlet(
            userId: session.me.id,
            distributorId: widget.distributorId,
            name: _name.text,
            ownerName: _owner.text,
            phone: _phone.text,
            address: _address.text,
            fix: _fix,
          );
      if (mounted) Navigator.of(context).pop(row);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Couldn't save on this phone. Check free storage."),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: WarmBackground(
        child: Column(
          children: [
            const SoftHeader(title: 'Add outlet'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  Space.x4,
                  Space.x2,
                  Space.x4,
                  Space.x6,
                ),
                children: [
                  SoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppTextField(
                          label: 'Outlet name',
                          controller: _name,
                          errorText: _submitted ? _nameError : null,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: Space.x4),
                        AppTextField(
                          label: 'Owner name (optional)',
                          controller: _owner,
                          textInputAction: TextInputAction.next,
                          inputFormatters: [
                            LengthLimitingTextInputFormatter(100),
                          ],
                        ),
                        const SizedBox(height: Space.x4),
                        AppTextField(
                          label: 'Mobile (optional)',
                          controller: _phone,
                          hint: '01XXXXXXXXX',
                          keyboardType: TextInputType.phone,
                          errorText: _submitted ? _phoneError : null,
                          textInputAction: TextInputAction.next,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(11),
                          ],
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: Space.x4),
                        AppTextField(
                          label: 'Address (optional)',
                          controller: _address,
                          textInputAction: TextInputAction.done,
                          inputFormatters: [
                            LengthLimitingTextInputFormatter(300),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.x4),
                  _LocationCard(
                    state: _gps,
                    fix: _fix,
                    problem: _problem,
                    onRetry: _locate,
                  ),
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
                    _gps == _Gps.working
                        ? 'Save without waiting'
                        : 'Save outlet',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LocationCard extends StatelessWidget {
  const _LocationCard({
    required this.state,
    required this.fix,
    required this.problem,
    required this.onRetry,
  });

  final _Gps state;
  final GpsFix? fix;
  final FixProblem? problem;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final (
      IconData icon,
      StatusTone tone,
      String title,
      String body,
    ) = switch (state) {
      _Gps.working => (
        AppIcons.field,
        StatusTone.neutral,
        'Getting location…',
        'Stand at the outlet for a few seconds.',
      ),
      _Gps.ok => (
        AppIcons.field,
        StatusTone.success,
        'Location recorded',
        'Accurate to about ${fix!.accuracyM} m.',
      ),
      _Gps.failed => (
        AppIcons.gpsOff,
        StatusTone.warning,
        switch (problem) {
          FixProblem.serviceOff => 'Location is turned off',
          FixProblem.denied ||
          FixProblem.deniedForever => 'Location permission is off',
          _ => "Couldn't get a location",
        },
        'You can still save the outlet without it.',
      ),
    };

    return SoftCard(
      padding: const EdgeInsets.all(Space.x4),
      child: Row(
        children: [
          state == _Gps.working
              ? const SizedBox.square(
                  dimension: 44,
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  ),
                )
              : IconCircle(icon: icon, color: tone.fg, background: tone.tint),
          const SizedBox(width: Space.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.bodyStrong),
                Text(body, style: AppText.caption),
              ],
            ),
          ),
          if (state == _Gps.failed)
            TextButton(
              onPressed: switch (problem) {
                FixProblem.serviceOff => Geolocator.openLocationSettings,
                FixProblem.deniedForever => Geolocator.openAppSettings,
                _ => onRetry,
              },
              child: Text(switch (problem) {
                FixProblem.serviceOff || FixProblem.deniedForever => 'Settings',
                _ => 'Try again',
              }),
            ),
        ],
      ),
    );
  }
}
