import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/theme/app_colors.dart';
import 'package:velora/features/targets/data/targets.dart';

Map<String, dynamic> _line(String? pct) => {
  'target': '100.00',
  'achieved': '50.00',
  'remaining': '50.00',
  'pct': pct,
};

Targets _t(String name, String? secondaryPct) => Targets.fromJson({
  'so': {'id': name, 'name': name},
  'month': '2026-12',
  'isSet': true,
  'primary': _line('10.00'),
  'secondary': _line(secondaryPct),
  'collection': _line(null),
  'updatedAt': '2026-12-01T04:00:00.000Z',
});

void main() {
  test('progress colour: < 50 danger, 50–89 warning, ≥ 90 success', () {
    expect(targetTone('49.99'), StatusTone.danger);
    expect(targetTone('50.00'), StatusTone.warning);
    expect(targetTone('89.99'), StatusTone.warning);
    expect(targetTone('90.00'), StatusTone.success);
    expect(targetTone('140.00'), StatusTone.success);
    expect(targetTone(null), StatusTone.neutral);
  });

  test('team: lowest secondary % first, no target last', () {
    final sorted = sortTeam([
      _t('Imran', '80.00'),
      _t('Arif', null),
      _t('Shakil', '12.50'),
      _t('Babul', '80.00'),
    ]);
    expect(sorted.map((t) => t.soName), ['Shakil', 'Babul', 'Imran', 'Arif']);
  });

  test('parses the target object', () {
    final t = _t('Arif', '89.29');
    expect(t.isSet, isTrue);
    expect(t.secondary.pct, '89.29');
    expect(t.collection.pct, isNull);
    expect(t.updatedAt, DateTime.utc(2026, 12, 1, 4));
  });
}
