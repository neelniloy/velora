import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/app_colors.dart';
import '../theme/app_icons.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';

/// Google Play's "prominent disclosure" for location (User Data policy):
/// shown in the app right before the system asks for location, or before
/// the settings page for "Allow all the time". It says what is collected,
/// when (also in the background for tracked staff) and what for. True only
/// when the user taps Continue; then the system prompt may follow.
Future<bool> showLocationNotice(
  BuildContext context, {
  required bool tracked,
}) async {
  // May be called from initState, before the first frame.
  await SchedulerBinding.instance.endOfFrame;
  if (!context.mounted) return false;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: AppColors.bg,
    builder: (c) => LocationNotice(tracked: tracked),
  );
  return ok ?? false;
}

class LocationNotice extends StatelessWidget {
  const LocationNotice({super.key, required this.tracked});

  /// Field tracking applies to this user: the background part is shown.
  final bool tracked;

  static const title = 'Velora uses your location';

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.x6,
          Space.x6,
          Space.x6,
          Space.x6,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: Icon(AppIcons.field, color: AppColors.primary, size: 32),
            ),
            const SizedBox(height: Space.x3),
            Text(title, style: AppText.headline),
            const SizedBox(height: Space.x3),
            Text(
              'Velora collects your location to record where you check in '
              'and check out, where the outlets you add are, and where your '
              'invoices are made.',
              style: AppText.body,
            ),
            if (tracked) ...[
              const SizedBox(height: Space.x3),
              Text(
                'On work days, from your check-in until you check out or '
                'work hours end, Velora also collects your location in the '
                'background, even when the app is closed or not in use. '
                'Your managers see this route, and it is used to check that '
                "you're in your area and to alert you if you stay in one "
                'place too long.',
                style: AppText.bodyStrong,
              ),
              const SizedBox(height: Space.x3),
              Text(
                'Velora does not collect your location outside work hours or '
                'after you check out.',
                style: AppText.body,
              ),
            ],
            const SizedBox(height: Space.x6),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Continue'),
            ),
            const SizedBox(height: Space.x2),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Not now'),
            ),
          ],
        ),
      ),
    );
  }
}
