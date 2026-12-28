import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/text_case.dart';

String typed(String text) => const CapitalizeFirst()
    .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)))
    .text;

void main() {
  test('the first letter becomes a capital, the rest stays as typed', () {
    expect(typed('priya'), 'Priya');
    expect(typed('regular client'), 'Regular client');
    expect(typed('iPhone'), 'IPhone');
    expect(typed('Already'), 'Already');
    expect(typed(''), '');
    expect(typed('9 am'), '9 am');
  });

  test("a person's name is saved with a capital on every word", () {
    expect(titleName('  neha  kale '), 'Neha Kale');
    expect(titleName(''), '');
  });
}
