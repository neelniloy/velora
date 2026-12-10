import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/money_math.dart';

void main() {
  test('paisa round trip without floats', () {
    expect(toPaisa('750.00'), 75000);
    expect(toPaisa('0.1'), 10);
    expect(toPaisa('108'), 10800);
    expect(
      fromPaisa(toPaisa('0.10') * 3),
      '0.30',
    ); // 0.1 * 3 is 0.30000000000000004 in floats
    expect(fromPaisa(toPaisa('1234.56') * 100000), '123456000.00');
    expect(fromPaisa(-5), '-0.05');
  });
}
