/// A salon's GSTIN as it is stored: upper case, no spaces.
String normalizeGstin(String raw) => raw.replaceAll(RegExp(r'\s'), '').toUpperCase();

/// What is wrong with a GSTIN, in plain words, or null when it is valid.
///
/// A GSTIN is 15 characters: a 2-digit state code, the 10-character PAN,
/// the entity number, a 'Z', and a check character worked out from the
/// first 14 (the GSTN's mod-36 checksum) - so a typo is caught here rather
/// than printed on every bill.
String? gstinProblem(String raw) {
  final g = normalizeGstin(raw);
  if (g.isEmpty) return 'Enter your GSTIN';
  if (g.length != 15) return 'A GSTIN is 15 characters - this has ${g.length}';
  if (!RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$').hasMatch(g)) {
    return "That isn't in the GSTIN format (like 27ABCDE1234F1Z5)";
  }
  final state = int.parse(g.substring(0, 2));
  if (state < 1 || state > 38 && state != 97 && state != 99) return "The first two digits aren't a state code";
  if (_checkChar(g.substring(0, 14)) != g[14]) return 'This GSTIN has a typo - its last character does not match';
  return null;
}

const _alphabet = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';

String _checkChar(String first14) {
  var sum = 0;
  for (var i = 0; i < first14.length; i++) {
    final product = _alphabet.indexOf(first14[i]) * (i.isEven ? 1 : 2);
    sum += product ~/ 36 + product % 36;
  }
  return _alphabet[(36 - sum % 36) % 36];
}

/// The SAC code for salon services ("Other services" heading 9997, which
/// covers hairdressing, beauty and spa work). Four digits is what an
/// invoice needs for a business under the e-invoicing size.
const kSalonServiceSac = '9997';

/// A bill's GST as it must appear on a tax invoice within one state: half
/// CGST, half SGST. The halves always add back to [tax] exactly (any odd
/// paisa goes to SGST).
({double cgst, double sgst}) splitGst(double tax) {
  final cgst = (tax * 50).round() / 100;
  return (cgst: cgst, sgst: double.parse((tax - cgst).toStringAsFixed(2)));
}

/// "9" for 9%, "2.5" for 2.5% - half a GST rate, as the CGST/SGST label shows it.
String halfRateLabel(double rate) {
  final half = rate / 2;
  return half == half.roundToDouble() ? half.toStringAsFixed(0) : half.toStringAsFixed(1);
}
