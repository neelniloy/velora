import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/theme/app_colors.dart';
import 'package:velora/features/payslips/data/payslips.dart';

void main() {
  final json = {
    'id': 'p1',
    'run': {'id': 'r1', 'month': '2026-11'},
    'user': {'id': 'u1', 'name': 'Arif Hossain', 'role': 'SO'},
    'basic': '20000.00',
    'components': [
      {'kind': 'allowance', 'name': 'House rent', 'amount': '8000.00'},
      {'kind': 'incentive', 'name': 'Sales', 'amount': '1500.00'},
      {'kind': 'deduction', 'name': 'Advance repayment', 'amount': '1000.00'},
    ],
    'gross': '29500.00',
    'deductions': '1000.00',
    'workingDays': 26,
    'attendanceThrough': '2026-11-30',
    'absentDates': ['2026-11-12', '2026-11-20'],
    'dayRate': '983.33',
    'absenceDeduction': '1966.66',
    'net': '26533.34',
    'paidAmount': '15000.00',
    'due': '11533.34',
    'paymentStatus': 'partial',
    'note': '  ',
    'edited': false,
    'lockedAt': null,
    'payments': [
      {
        'id': 'pay2',
        'amount': '15000.00',
        'paidOn': '2026-12-01',
        'method': 'bank',
        'reference': 'TRX-1029',
        'status': 'active',
      },
      {
        'id': 'pay1',
        'amount': '5000.00',
        'paidOn': '2026-11-30',
        'method': 'cash',
        'reference': null,
        'status': 'void',
        'voidReason': 'Wrong amount',
      },
    ],
  };

  test('parses a payslip and splits earnings from deductions', () {
    final p = Payslip.fromJson(json);
    expect(p.month, '2026-11');
    expect(p.earnings.map((c) => c.name), ['House rent', 'Sales']);
    expect(p.deductionParts.single.name, 'Advance repayment');
    expect(p.absentDates, hasLength(2));
    expect(p.net, '26533.34');
    expect(p.status, PayStatus.partial);
    expect(p.note, isNull);
    expect(p.locked, isFalse);
    expect(p.activePayments.map((x) => x.id), ['pay2']);
  });

  test('late days and the late rule are read (BR-11.13)', () {
    final p = Payslip.fromJson({
      ...json,
      'lateDates': ['2026-11-03', '2026-11-04', '2026-11-05', '2026-11-18'],
      'lateRule': 3,
      'lateDeductionDays': 1,
      'lateDaysUntilNext': 2,
      'deductionDays': 3,
    });
    expect(p.lateDates, hasLength(4));
    expect((p.lateRule, p.lateDeductionDays, p.lateDaysUntilNext), (3, 1, 2));
    expect(p.deductionDays, 3);
    // An older payslip without them.
    final old = Payslip.fromJson(json);
    expect(old.lateDates, isEmpty);
    expect(old.lateDeductionDays, 0);
    expect(old.deductionDays, isNull);
  });

  test('payment status labels and tones', () {
    expect(PayStatus.parse('paid').tone, StatusTone.success);
    expect(PayStatus.parse('partial').label, 'Partly paid');
    expect(PayStatus.parse('unpaid').tone, StatusTone.warning);
    expect(PayStatus.parse(null), PayStatus.unpaid);
  });

  test('a list row without payments or components still parses', () {
    final p = Payslip.fromJson({
      'id': 'p2',
      'run': {'month': '2026-12'},
      'basic': '20000.00',
      'net': '20000.00',
      'paymentStatus': 'paid',
      'lockedAt': '2026-12-31T10:00:00.000Z',
    });
    expect(p.components, isEmpty);
    expect(p.payments, isEmpty);
    expect(p.locked, isTrue);
    expect(p.status, PayStatus.paid);
  });
}
