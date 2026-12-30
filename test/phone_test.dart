import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/format/phone.dart';

void main() {
  group('BD mobile rule', () {
    test('accepts 01[3-9] + 8 digits', () {
      for (final p in [
        '01711000000',
        '01836471925',
        '01300000000',
        '01999999999',
      ]) {
        expect(isBdMobile(p), isTrue, reason: p);
        expect(bdMobileError(p), isNull, reason: p);
      }
    });
    test('rejects other numbers with a field error', () {
      expect(bdMobileError('0183647192'), contains('11 digits'));
      expect(bdMobileError('01236471925'), contains('11-digit'));
      expect(bdMobileError('11836471925'), contains('starts with 01'));
      expect(bdMobileError('8801836471925'), isNotNull);
    });
    test('empty is left to the form', () {
      expect(bdMobileError(''), isNull);
    });
  });

  group('BdMobileFormatter', () {
    String fmt(String typed) => const BdMobileFormatter()
        .formatEditUpdate(
          TextEditingValue.empty,
          TextEditingValue(
            text: typed,
            selection: TextSelection.collapsed(offset: typed.length),
          ),
        )
        .text;

    test('stops at 11 digits', () {
      expect(fmt('018364719251234'), '01836471925');
    });
    test('drops spaces, dashes and other characters', () {
      expect(fmt('01836-471 925'), '01836471925');
      expect(fmt('0183a6471925'), '01836471925');
    });
    test('turns a +880 number into 01…', () {
      expect(fmt('+8801836471925'), '01836471925');
      expect(fmt('+880 1836-471925'), '01836471925');
      expect(fmt('8801836471925'), '01836471925');
    });
    testWidgets('typed one key at a time, +880 and 880 end as 01…', (
      tester,
    ) async {
      final field = TextEditingController();
      addTearDown(field.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(
              controller: field,
              inputFormatters: const [BdMobileFormatter()],
            ),
          ),
        ),
      );
      await tester.showKeyboard(find.byType(TextField));
      for (final typed in [
        '+8801711000000',
        '8801711000000',
        '+880 1711-000000',
        '01711000000',
      ]) {
        field.clear();
        for (final key in typed.split('')) {
          final text = field.text + key;
          tester.testTextInput.updateEditingValue(
            TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            ),
          );
          await tester.pump();
        }
        expect(field.text, '01711000000', reason: typed);
        expect(field.selection.baseOffset, 11, reason: typed);
      }
    });
    test('leaves a valid number untouched', () {
      expect(fmt('01836471925'), '01836471925');
    });
  });
}
