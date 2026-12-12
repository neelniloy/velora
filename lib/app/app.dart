import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../features/attendance/ui/missed_checkout_layer.dart';
import '../features/push/buzzer_layer.dart';
import '../features/tracking/ui/alarm_layer.dart';
import 'router.dart';

class VeloraApp extends ConsumerWidget {
  const VeloraApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Velora',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      // Light only in V1: don't follow the system dark setting.
      themeMode: ThemeMode.light,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) {
        // Respect the system font size, capped where layouts would break
        // (the guide asks for at least 130 %).
        final mq = MediaQuery.of(context);
        // Dark status bar icons on the light screens by default; emerald
        // screens (splash, alarm, hero) set light icons themselves.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
          ),
          child: MediaQuery(
            data: mq.copyWith(
              textScaler: mq.textScaler.clamp(maxScaleFactor: 1.4),
            ),
            child: BuzzerLayer(
              child: AlarmLayer(child: MissedCheckoutLayer(child: child!)),
            ),
          ),
        );
      },
    );
  }
}
