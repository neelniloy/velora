import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/format.dart' as f;

void main() {
  setUpAll(f.initFormats);

  group('money', () {
    test('lakh/crore grouping, 2 decimals', () {
      expect(f.money('125000'), '৳ 1,25,000.00');
      expect(f.money('1250.00'), '৳ 1,250.00');
      expect(f.money('12345678.5'), '৳ 1,23,45,678.50');
      expect(f.money('999'), '৳ 999.00');
      expect(f.money('0'), '৳ 0.00');
      expect(f.money('-4500.25'), '-৳ 4,500.25');
    });
    test('rounds half up without floats', () {
      expect(f.money('1.005'), '৳ 1.01');
      expect(f.money('99999.995'), '৳ 1,00,000.00');
      expect(f.money('2.004'), '৳ 2.00');
    });
    test('empty or invalid shows a dash', () {
      expect(f.money(null), '—');
      expect(f.money(''), '—');
      expect(f.money('abc'), '—');
    });
    test('parts for big figures', () {
      final p = f.moneyParts('1842.56')!;
      expect(p.main, '৳ 1,842');
      expect(p.cents, '.56');
    });
    test('compact', () {
      expect(f.moneyCompact('25000'), '৳ 25K');
      expect(f.moneyCompact('250000'), '৳ 2.5L');
      expect(f.moneyCompact('12000000'), '৳ 1.2Cr');
      expect(f.moneyCompact('640'), '৳ 640');
    });
  });

  test('number and percent', () {
    expect(f.number(125000), '1,25,000');
    expect(f.number('42'), '42');
    expect(f.percent('74.1'), '74.10%');
    expect(f.percent(100), '100.00%');
  });

  group('dates in Asia/Dhaka', () {
    // 05:12 UTC is 11:12 am in Dhaka (UTC+6).
    const instant = '2026-12-10T05:12:00.000Z';
    test('date, time, date + time', () {
      expect(f.date(instant), '10/12/2026');
      expect(f.time(instant), '11:12 am');
      expect(f.dateTime(instant), '10/12/2026, 11:12 am');
    });
    test('crosses midnight by Dhaka time, not UTC', () {
      expect(f.date('2026-12-10T19:30:00.000Z'), '11/12/2026');
      expect(f.time('2026-12-10T19:30:00.000Z'), '1:30 am');
      expect(f.time('2026-12-10T06:00:00.000Z'), '12:00 pm');
    });
    test('business dates are not shifted', () {
      expect(f.date('2026-08-20'), '20/08/2026');
      expect(f.shortDate('2026-08-20'), '20 Aug');
      expect(f.shortDate('2026-08-20', withYear: true), '20 Aug, 2026');
    });
    test('month', () {
      expect(f.month('2026-12'), 'December 2026');
    });
    test('duration and relative', () {
      expect(f.duration(const Duration(hours: 8, minutes: 58)), '8h 58m');
      expect(f.duration(const Duration(minutes: 46)), '46m');
      final now = DateTime.utc(2026, 12, 10, 6);
      expect(
        f.relative(now.subtract(const Duration(seconds: 20)), now: now),
        'just now',
      );
      expect(
        f.relative(now.subtract(const Duration(minutes: 5)), now: now),
        '5m ago',
      );
      expect(
        f.relative(now.subtract(const Duration(hours: 2)), now: now),
        '2h ago',
      );
      expect(
        f.relative(now.subtract(const Duration(days: 3)), now: now),
        '07/12/2026',
      );
    });
    test('API date and month use Dhaka', () {
      final late = DateTime.utc(2026, 12, 31, 19); // 1 am on Jan 1 in Dhaka
      expect(f.apiDate(late), '2027-01-01');
      expect(f.apiMonth(late), '2027-01');
    });
  });

  test('apiInstant: UTC with milliseconds, no microseconds', () {
    final t = DateTime.utc(2026, 12, 12, 4, 3, 22, 134, 81);
    expect(f.apiInstant(t), '2026-12-12T04:03:22.134Z');
    expect(
      f.apiInstant(DateTime.utc(2026, 1, 2, 3, 4, 5)),
      '2026-01-02T03:04:05.000Z',
    );
  });
}
