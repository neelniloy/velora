import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/clock_skew.dart';
import '../providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_icons.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text.dart';

/// The phone's clock minus the server's (from every API response), or
/// null before the first response.
class ClockSkewNotifier extends Notifier<Duration?> {
  @override
  Duration? build() {
    final api = ref.watch(apiClientProvider);
    void listen() => state = api.clockSkew.value;
    api.clockSkew.addListener(listen);
    ref.onDispose(() => api.clockSkew.removeListener(listen));
    return api.clockSkew.value;
  }
}

final clockSkewProvider = NotifierProvider<ClockSkewNotifier, Duration?>(
  ClockSkewNotifier.new,
);

/// A red card when the phone's clock is more than 5 minutes off: invoices
/// and check-ins carry the phone's time, and the server rejects times that
/// are too far ahead. Nothing otherwise.
class ClockWarning extends ConsumerWidget {
  const ClockWarning({super.key, this.padding = EdgeInsets.zero});
  final EdgeInsets padding;

  static const _device = MethodChannel('velora/device');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skew = ref.watch(clockSkewProvider);
    if (!clockIsOff(skew)) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(Space.x4),
          decoration: BoxDecoration(
            color: AppColors.dangerTint,
            borderRadius: BorderRadius.circular(Radii.card),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    AppIcons.warning,
                    color: AppColors.danger,
                    size: Sizes.icon,
                  ),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: Text(
                      "Your phone's clock is ${describeSkew(skew!)}",
                      style: AppText.bodyStrong.copyWith(
                        color: AppColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.x2),
              Text(
                'Invoices and check-ins use the phone\'s time, and the '
                'server may reject them. Turn on automatic date and time.',
                style: AppText.body.copyWith(color: AppColors.fg),
              ),
              if (Platform.isAndroid) ...[
                const SizedBox(height: Space.x2),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () =>
                        _device.invokeMethod<bool>('openDateSettings'),
                    child: const Text('Open date & time settings'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
