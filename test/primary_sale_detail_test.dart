import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/format.dart' as fmt;
import 'package:velora/core/network/api_exception.dart';
import 'package:velora/features/ledger/data/ledger.dart';
import 'package:velora/features/ledger/ui/ledger_screen.dart';

/// Refuses every void because the distributor has sold the goods.
class _Sold implements LedgerRepository {
  @override
  Future<void> voidEntry(LedgerKind kind, String id, String reason) async =>
      throw const ApiException(
        code: 'STOCK_INSUFFICIENT',
        statusCode: 422,
        shortProducts: [
          ShortProduct(
            productId: 'p1',
            productName: 'Choco Cream 100g',
            available: 120,
            requested: 500,
          ),
        ],
      );

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Map<String, dynamic> _sale(List<Object?>? items) => {
  'id': 's1',
  'distributor': {'id': 'd1', 'name': 'ABC Traders'},
  'so': {'id': 'u1', 'name': 'Arif Hossain'},
  'saleDate': '2026-12-10',
  'amount': '51000.00',
  'reference': 'CH-5531',
  'note': null,
  'items': ?items,
  'status': 'active',
  'voidReason': null,
  'recordedBy': {'id': 'a1', 'name': 'Farhana Rahman'},
  'createdAt': '2026-12-10T06:00:00.000Z',
};

const _items = [
  {
    'productId': 'p1',
    'productName': 'Choco Cream 100g',
    'mrp': '120.00',
    'pctApplied': '15.00',
    'unitPrice': '102.00',
    'qty': 500,
    'lineTotal': '51000.00',
  },
];

void main() {
  setUpAll(fmt.initFormats);

  Future<void> pump(
    WidgetTester tester,
    List<Object?>? items, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [ledgerRepositoryProvider.overrideWithValue(_Sold())],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: LedgerEntrySheet(
              entry: LedgerEntry.fromJson(_sale(items), LedgerKind.primary),
              kind: LedgerKind.primary,
              canVoid: true,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets("a sale's products, at the server's prices", (tester) async {
    await pump(tester, _items);
    expect(find.text('1 product'), findsOneWidget);
    expect(find.text('Choco Cream 100g'), findsOneWidget);
    expect(find.text('500 × ${fmt.money('102.00')}'), findsOneWidget);
    // The line's total and the sale's.
    expect(find.text(fmt.money('51000.00')), findsNWidgets(2));
  });

  for (final (name, items) in [
    ('none', <Object?>[]),
    ('no list at all (saved by an older version)', null),
  ]) {
    testWidgets('an old sale with $name shows just the amount', (tester) async {
      await pump(tester, items);
      expect(find.textContaining('product'), findsNothing);
      expect(find.text(fmt.money('51000.00')), findsOneWidget);
    });
  }

  for (final scale in [1.0, 1.4]) {
    testWidgets('void refused: the goods are sold (×$scale)', (tester) async {
      await pump(tester, _items, scale: scale);
      await tester.ensureVisible(find.text('Void Primary sale'));
      await tester.tap(find.text('Void Primary sale'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining("goods go back to the company's stock"),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'Duplicate');
      await tester.tap(find.text('Void Primary sale').last);
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'ABC Traders has already sold some of these goods: '
          'Choco Cream 100g (120 left of 500)',
        ),
        findsOneWidget,
      );
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
