import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/features/tracking/ui/full_screen_prompt.dart';

/// Lets drift's real async work finish between frames.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(fmt.initFormats);
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  /// Pumps a button that runs the prompt; returns how often settings opened.
  Future<List<int>> run(
    WidgetTester tester, {
    required bool allowed,
    DateTime? now,
    double scale = 1,
  }) async {
    final opened = [0];
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 740),
            textScaler: TextScaler.linear(scale),
          ),
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => askFullScreenAlarm(
                    context,
                    db,
                    canFullScreen: () async => allowed,
                    openSettings: () async => opened[0]++,
                    now: now ?? DateTime(2026, 12, 12, 14),
                  ),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await settle(tester);
    return opened;
  }

  testWidgets('already allowed: asks nothing', (tester) async {
    await run(tester, allowed: true);
    expect(find.text('Let the field alarm wake your phone'), findsNothing);
  });

  for (final scale in [1.0, 1.4]) {
    testWidgets('not allowed: Allow opens the setting (text ×$scale)', (
      tester,
    ) async {
      final opened = await run(tester, allowed: false, scale: scale);
      expect(find.text('Let the field alarm wake your phone'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Allow'));
      await settle(tester);
      expect(opened[0], 1);
      expect(find.text('Let the field alarm wake your phone'), findsNothing);
    });
  }

  testWidgets('asks once a day', (tester) async {
    final opened = await run(tester, allowed: false);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(opened[0], 0);

    await run(tester, allowed: false); // same day
    expect(find.text('Let the field alarm wake your phone'), findsNothing);

    await run(tester, allowed: false, now: DateTime(2026, 12, 13, 9));
    expect(find.text('Let the field alarm wake your phone'), findsOneWidget);
  });
}
