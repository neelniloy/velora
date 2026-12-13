import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/location/location_notice.dart';
import 'package:velora/core/theme/app_theme.dart';

// Google Play's "prominent disclosure": before the system asks for
// location, the app says what it collects, when (the background part for
// tracked staff) and why; only Continue goes on to the system prompt.
void main() {
  setUpAll(() async {
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      await loader.load();
    }

    await load('Poppins', [
      'Poppins-Regular',
      'Poppins-Medium',
      'Poppins-SemiBold',
    ]);
  });

  Future<List<bool?>> pump(
    WidgetTester tester, {
    required bool tracked,
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final answers = <bool?>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async =>
                    answers.add(await showLocationNotice(c, tracked: tracked)),
                child: const Text('Ask'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    return answers;
  }

  testWidgets('tracked staff are told about the background part', (
    tester,
  ) async {
    await pump(tester, tracked: true);
    expect(find.text(LocationNotice.title), findsOneWidget);
    expect(find.textContaining('in the background'), findsOneWidget);
    expect(find.textContaining('even when the app is closed'), findsOneWidget);
    expect(find.textContaining('outside work hours'), findsOneWidget);
  });

  testWidgets('staff who are not tracked: no background part', (tester) async {
    await pump(tester, tracked: false);
    expect(find.text(LocationNotice.title), findsOneWidget);
    expect(find.textContaining('in the background'), findsNothing);
  });

  testWidgets('Continue says yes, Not now says no', (tester) async {
    var answers = await pump(tester, tracked: true);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(answers, [true]);

    answers = await pump(tester, tracked: true);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });

  testWidgets('largest text on a 360 dp phone: fits, buttons reachable', (
    tester,
  ) async {
    final answers = await pump(tester, tracked: true, scale: 1.4);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Not now'));
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });
}
