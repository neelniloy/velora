import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/features/payslips/data/payslips.dart';
import 'package:velora/features/payslips/ui/payslip_detail_screen.dart';

/// Overtime (BR-9.8) and deduction days (BR-11.13) on My payslips, drawn
/// on a 360 dp phone with the app's real fonts.
void main() {
  setUpAll(() async {
    for (final (family, files) in [
      ('Poppins', ['Poppins-Regular', 'Poppins-Medium', 'Poppins-SemiBold']),
      ('HindSiliguri', ['HindSiliguri-Regular', 'HindSiliguri-Medium']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(rootBundle.load('assets/fonts/$f.ttf'));
      }
      await loader.load();
    }
  });

  /// A payslip as a version before overtime and penalties saved it.
  const old = <String, dynamic>{
    'id': 'p1',
    'run': {'id': 'r1', 'month': '2026-11'},
    'basic': '20000.00',
    'components': [
      {'kind': 'allowance', 'name': 'House rent', 'amount': '8000.00'},
    ],
    'gross': '28000.00',
    'deductions': '0.00',
    'workingDays': 26,
    'attendanceThrough': '2026-11-30',
    'absentDates': ['2026-11-12', '2026-11-20'],
    'dayRate': '983.33',
    'absenceDeduction': '1966.66',
    'net': '26033.34',
    'paidAmount': '0.00',
    'due': '26033.34',
    'paymentStatus': 'unpaid',
    'payments': <Object>[],
  };
  const threeLate = ['2026-11-03', '2026-11-04', '2026-11-05'];

  Future<void> pump(
    WidgetTester tester,
    Map<String, dynamic> changes, {
    double scale = 1,
  }) async {
    // Tall enough for the whole list to be built.
    tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final slip = Payslip.fromJson({...old, ...changes});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          payslipProvider('p1').overrideWith((ref) async => Saved(slip)),
        ],
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Poppins'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const PayslipDetailScreen(id: 'p1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gross'), findsOneWidget);
  }

  group('Overtime', () {
    testWidgets('shown with its hours, above Gross', (tester) async {
      await pump(tester, {'overtimeMinutes': 750, 'overtimePay': '1250.00'});
      final line = find.text('Overtime · 12h 30m');
      expect(line, findsOneWidget);
      expect(find.text('৳ 1,250.00'), findsOneWidget);
      final y = tester.getTopLeft(line).dy;
      expect(y, greaterThan(tester.getTopLeft(find.text('House rent')).dy));
      expect(y, lessThan(tester.getTopLeft(find.text('Gross')).dy));
    });

    testWidgets('hidden when nothing is paid for it', (tester) async {
      await pump(tester, {'overtimeMinutes': 90, 'overtimePay': '0.00'});
      expect(find.textContaining('Overtime'), findsNothing);
    });

    testWidgets('an amount set by hand has no hours', (tester) async {
      await pump(tester, {'overtimeMinutes': 0, 'overtimePay': '500.00'});
      expect(find.text('Overtime'), findsOneWidget);
    });
  });

  group('Deduction days', () {
    testWidgets('an old saved copy: a day each, no overtime', (tester) async {
      await pump(tester, const {});
      expect(find.text('2 days × ৳ 983.33'), findsOneWidget);
      expect(find.textContaining('Overtime'), findsNothing);
    });

    testWidgets('penalty 3 with late days', (tester) async {
      await pump(tester, {
        'absentPenaltyDays': 3,
        'lateDates': threeLate,
        'lateRule': 3,
        'lateDeductDays': 1,
        'lateDeductionDays': 1,
        'deductionDays': 7,
      });
      expect(
        find.text('2 absent × 3 + 1 for 3 late = 7 days\n৳ 983.33 a day'),
        findsOneWidget,
      );
      expect(
        find.textContaining("every 3 late days cost a day's pay"),
        findsOneWidget,
      );
    });

    testWidgets('penalty 1 leaves out the ×', (tester) async {
      await pump(tester, {
        'absentPenaltyDays': 1,
        'lateDates': threeLate,
        'lateRule': 3,
        'lateDeductDays': 1,
        'lateDeductionDays': 1,
        'deductionDays': 3,
      });
      expect(
        find.text('2 absent + 1 for 3 late = 3 days\n৳ 983.33 a day'),
        findsOneWidget,
      );
    });

    testWidgets('penalty 2.5, no late days', (tester) async {
      await pump(tester, {'absentPenaltyDays': 2.5, 'deductionDays': 5});
      expect(
        find.text('2 absent × 2.5 = 5 days\n৳ 983.33 a day'),
        findsOneWidget,
      );
    });

    testWidgets('halves are kept, late days past the last set not counted', (
      tester,
    ) async {
      await pump(tester, {
        'absentDates': <String>[],
        'lateDates': [...threeLate, '2026-11-18'],
        'lateRule': 3,
        'lateDeductDays': 1.5,
        'lateDeductionDays': 1.5,
        'lateDaysUntilNext': 2,
        'deductionDays': 1.5,
      });
      expect(
        find.text('1.5 for 3 late = 1.5 days\n৳ 983.33 a day'),
        findsOneWidget,
      );
      expect(
        find.textContaining("every 3 late days cost 1.5 days' pay"),
        findsOneWidget,
      );
      expect(find.textContaining('4 late days'), findsOneWidget);
    });

    testWidgets('half a day for late days', (tester) async {
      await pump(tester, {
        'lateDates': threeLate,
        'lateRule': 3,
        'lateDeductDays': 0.5,
        'lateDeductionDays': 0.5,
        'deductionDays': 2.5,
      });
      expect(
        find.text('2 absent + 0.5 for 3 late = 2.5 days\n৳ 983.33 a day'),
        findsOneWidget,
      );
      expect(find.textContaining("half a day's pay"), findsOneWidget);
    });
  });

  testWidgets('fits at 1.4× text on a 360 dp phone', (tester) async {
    await pump(tester, {
      'overtimeMinutes': 6150,
      'overtimePay': '125000.00',
      'absentPenaltyDays': 2.5,
      'lateDates': threeLate,
      'lateRule': 3,
      'lateDeductDays': 1.5,
      'lateDeductionDays': 1.5,
      'deductionDays': 6.5,
      'absenceDeduction': '106391.65',
    }, scale: 1.4);
    expect(find.text('Overtime · 102h 30m'), findsOneWidget);
    expect(
      find.textContaining('2 absent × 2.5 + 1.5 for 3 late = 6.5 days'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
