import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/features/invoices/ui/add_outlet_screen.dart';

/// Location is off: the screen's GPS request on open fails quietly.
void _locationOff() {
  for (final name in [
    'flutter.baseflow.com/geolocator',
    'flutter.baseflow.com/geolocator_android',
  ]) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          MethodChannel(name),
          (call) async =>
              call.method == 'isLocationServiceEnabled' ? false : null,
        );
  }
}

/// A home page with a button that opens Add outlet; the result lands in
/// [popped] when the screen closes.
Future<void> _open(
  WidgetTester tester, {
  String initialName = '',
  List<bool>? popped,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<Object?>(
                    builder: (_) => AddOutletScreen(
                      distributorId: 'd1',
                      initialName: initialName,
                    ),
                  ),
                );
                popped?.add(true);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  expect(find.text('Add outlet'), findsOneWidget);
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Back'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(_locationOff);

  testWidgets('Back with nothing typed closes without asking', (tester) async {
    await _open(tester);
    await _back(tester);
    expect(find.text('Add outlet'), findsNothing);
    expect(find.text('Discard this outlet?'), findsNothing);
  });

  testWidgets('the name brought from the search alone is not asked about', (
    tester,
  ) async {
    await _open(tester, initialName: 'Rupali');
    await _back(tester);
    expect(find.text('Add outlet'), findsNothing);
  });

  testWidgets('Back after typing asks; Keep editing keeps the details', (
    tester,
  ) async {
    await _open(tester);
    await tester.enterText(find.byType(TextField).at(1), 'Karim');
    await tester.pump();
    await _back(tester);
    expect(find.text('Discard this outlet?'), findsOneWidget);

    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Add outlet'), findsOneWidget);
    expect(find.text('Karim'), findsOneWidget);
  });

  testWidgets('Discard closes the screen', (tester) async {
    final popped = <bool>[];
    await _open(tester, initialName: 'Rupali', popped: popped);
    await tester.enterText(find.byType(TextField).first, 'Rupali Store');
    await tester.pump();
    await _back(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Add outlet'), findsNothing);
    expect(popped, [true]);
  });
}
