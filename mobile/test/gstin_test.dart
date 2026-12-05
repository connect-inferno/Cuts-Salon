import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/gstin.dart';

void main() {
  test('real-format GSTINs pass, typed any way', () {
    // Valid check characters (GSTN mod-36).
    expect(gstinProblem('27AAPFU0939F1ZV'), isNull);
    expect(gstinProblem('29AAGCB7383J1Z4'), isNull);
    expect(gstinProblem(' 27aapfu0939f1zv '), isNull);
    expect(normalizeGstin(' 27aapfu 0939f1zv'), '27AAPFU0939F1ZV');
  });

  test('a typo in any character is caught by the check character', () {
    expect(gstinProblem('27AAPFU0939F1ZW'), contains('typo'));
    expect(gstinProblem('27AAPFU0938F1ZV'), contains('typo'));
  });

  test('wrong length, format or state code say what is wrong', () {
    expect(gstinProblem(''), 'Enter your GSTIN');
    expect(gstinProblem('27AAPFU0939F1Z'), contains('15 characters'));
    expect(gstinProblem('27AAPFU0939F1AV'), contains('format'));
    expect(gstinProblem('00AAPFU0939F1ZV'), contains('state code'));
  });

  test('GST splits into CGST and SGST that add back exactly', () {
    expect(splitGst(54), (cgst: 27.0, sgst: 27.0));
    // An odd paisa goes to SGST; the two always make the whole.
    final odd = splitGst(53.01);
    expect(odd.cgst + odd.sgst, closeTo(53.01, 0.0001));
    expect(splitGst(0), (cgst: 0.0, sgst: 0.0));
  });

  test('each half of the rate reads cleanly', () {
    expect(halfRateLabel(18), '9');
    expect(halfRateLabel(5), '2.5');
    expect(halfRateLabel(28), '14');
  });
}
