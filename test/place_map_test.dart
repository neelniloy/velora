import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/theme/app_colors.dart';
import 'package:velora/core/widgets/place_map.dart';

Widget _app(Override google) => ProviderScope(
  overrides: [google],
  child: const MaterialApp(
    home: Scaffold(
      body: SizedBox(
        height: 200,
        child: PlaceMap(
          lat: 23.76756,
          lng: 90.35356,
          color: AppColors.danger,
          semanticLabel: 'Map of where the alert started',
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('no Google Maps key: OpenStreetMap with its credit', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(googleMapsProvider.overrideWith((ref) async => false)),
    );
    await tester.pump();
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
  });

  testWidgets('while the key check runs: neither map', (tester) async {
    final never = Completer<bool>();
    await tester.pumpWidget(
      _app(googleMapsProvider.overrideWith((ref) => never.future)),
    );
    await tester.pump();
    expect(find.text('© OpenStreetMap contributors'), findsNothing);
  });
}
