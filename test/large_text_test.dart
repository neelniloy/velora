import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/theme/app_icons.dart';
import 'package:velora/core/widgets/floating_nav_bar.dart';
import 'package:velora/core/widgets/soft.dart';

/// Layouts at the largest text the app allows (1.4×) on a 360 dp phone,
/// drawn with the app's real fonts so widths match the phone.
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
    await load('HindSiliguri', ['HindSiliguri-Regular', 'HindSiliguri-Medium']);
  });

  /// [inset]: the screen's side padding plus the card's.
  Future<void> pump(
    WidgetTester tester,
    double scale,
    Widget child, {
    double inset = 0,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Poppins'),
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 740),
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(
            body: Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: child,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('StatTileRow', () {
    const tiles = [
      StatTile(label: 'Primary', value: '৳ 6.5L'),
      StatTile(label: 'Secondary', value: '৳ 4.5L', highlight: true),
      StatTile(label: 'Collection', value: '৳ 4.6L'),
    ];
    // Home: 24 dp screen padding and a 12 dp card padding each side.
    const inset = 36.0;

    testWidgets('side by side at normal size', (tester) async {
      await pump(tester, 1.0, const StatTileRow(tiles: tiles), inset: inset);
      expect(
        tester.getTopLeft(find.text('Primary')).dy,
        tester.getTopLeft(find.text('Collection')).dy,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('stacked, labels whole, at 1.4×', (tester) async {
      await pump(tester, 1.4, const StatTileRow(tiles: tiles), inset: inset);
      final a = tester.getTopLeft(find.text('Primary'));
      final b = tester.getTopLeft(find.text('Collection'));
      expect(b.dy, greaterThan(a.dy));
      // Value on the same line as its label.
      expect(
        tester.getCenter(find.text('৳ 4.6L')).dy,
        closeTo(tester.getCenter(find.text('Collection')).dy, 4),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('AdaptiveRow', () {
    Widget buttons() => AdaptiveRow(
      flex: const [3, 2],
      children: [
        FilledButton(onPressed: () {}, child: const Text('New Invoice')),
        OutlinedButton(onPressed: () {}, child: const Text('Outlets')),
      ],
    );

    testWidgets('a row at normal size', (tester) async {
      await pump(tester, 1.0, buttons(), inset: 48);
      expect(
        tester.getTopLeft(find.text('New Invoice')).dy,
        tester.getTopLeft(find.text('Outlets')).dy,
      );
    });

    testWidgets('stacked full width at 1.4×', (tester) async {
      await pump(tester, 1.4, buttons(), inset: 48);
      final a = tester.getRect(find.byType(FilledButton));
      final b = tester.getRect(find.byType(OutlinedButton));
      expect(b.top, greaterThan(a.bottom));
      expect(a.width, b.width);
      expect(tester.takeException(), isNull);
    });
  });

  group('FloatingNavBar on a 360 dp phone', () {
    const so = ['Home', 'Invoices', 'Outlets', 'Attendance', 'More'];
    const manager = ['Home', 'Reports', 'Field', 'Invoices', 'More'];

    for (final labels in [so, manager]) {
      final items = [
        for (final l in labels) FloatingNavItem(icon: AppIcons.home, label: l),
      ];
      for (final scale in [1.0, 1.4]) {
        for (final (i, label) in labels.indexed) {
          testWidgets('$label whole at $scale×', (tester) async {
            await pump(
              tester,
              scale,
              Align(
                alignment: Alignment.bottomCenter,
                child: FloatingNavBar(
                  items: items,
                  selectedIndex: i,
                  onSelected: (_) {},
                ),
              ),
            );
            final text = tester.renderObject<RenderParagraph>(find.text(label));
            expect(
              text.size.width,
              greaterThanOrEqualTo(
                text.getMaxIntrinsicWidth(double.infinity) - 0.5,
              ),
              reason: '$label is cut',
            );
            // Every tab keeps a 48 dp touch target.
            final tabs = find.descendant(
              of: find.byType(FloatingNavBar),
              matching: find.byType(InkWell),
            );
            for (var j = 0; j < labels.length; j++) {
              expect(
                tester.getSize(tabs.at(j)).width,
                greaterThanOrEqualTo(48),
              );
            }
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });
}
