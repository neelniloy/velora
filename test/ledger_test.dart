import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/features/ledger/data/ledger.dart';

void main() {
  setUpAll(fmt.initFormats);

  test('balance: outstanding, advance, and zero', () {
    final o = balance('140000.00');
    expect(o.label, 'Outstanding');
    expect(o.amount, fmt.money('140000.00'));
    expect(o.advance, isFalse);

    final a = balance('-25000.50');
    expect(a.label, 'Advance');
    expect(a.amount, fmt.money('25000.50'));
    expect(a.advance, isTrue);

    final z = balance('-0.00');
    expect(z.label, 'Outstanding');
    expect(z.amount, fmt.money('0.00'));
  });

  test('query range: whole past month, current month up to today', () {
    final now = DateTime.utc(2026, 12, 11, 6);
    expect(LedgerQuery(LedgerKind.primary, '2026-11', null).range(now), (
      from: '2026-11-01',
      to: '2026-11-30',
    ));
    expect(LedgerQuery(LedgerKind.primary, '2026-02', null).range(now), (
      from: '2026-02-01',
      to: '2026-02-28',
    ));
    expect(LedgerQuery(LedgerKind.collection, '2026-12', 'd1').range(now), (
      from: '2026-12-01',
      to: '2026-12-11',
    ));
    expect(LedgerQuery(LedgerKind.collection, '2026-12', 'd1').params(now), {
      'from': '2026-12-01',
      'to': '2026-12-11',
      'distributorId': 'd1',
    });
    expect(
      LedgerQuery(LedgerKind.primary, '2026-12', null).params(now),
      isNot(contains('distributorId')),
    );
  });

  test('parses a collection with its method and a void sale', () {
    final c = LedgerEntry.fromJson({
      'id': 'c1',
      'distributor': {'id': 'd1', 'name': 'ABC Traders'},
      'so': {'id': 's1', 'name': 'Rahim Uddin'},
      'collectionDate': '2026-12-10',
      'amount': '100000.00',
      'method': 'mobile_banking',
      'reference': 'TRX-9921',
      'note': '',
      'status': 'active',
      'voidReason': null,
      'recordedBy': {'id': 'u1', 'name': 'Admin'},
      'createdAt': '2026-12-10T06:00:00.000Z',
    }, LedgerKind.collection);
    expect(c.date, '2026-12-10');
    expect(c.methodLabel, 'Mobile banking');
    expect(c.note, isNull);
    expect(c.isVoid, isFalse);
    expect(c.soName, 'Rahim Uddin');

    final p = LedgerEntry.fromJson({
      'id': 'p1',
      'distributor': {'id': 'd1', 'name': 'ABC Traders'},
      'so': null,
      'saleDate': '2026-12-09',
      'amount': '250000.00',
      'reference': null,
      'status': 'void',
      'voidReason': 'Duplicate entry',
    }, LedgerKind.primary);
    expect(p.date, '2026-12-09');
    expect(p.methodLabel, isNull);
    expect(p.soName, isNull);
    expect(p.isVoid, isTrue);
    expect(p.voidReason, 'Duplicate entry');
  });
}
