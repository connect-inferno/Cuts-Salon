import 'package:flutter/services.dart';

/// Makes the first letter of a typed name, note or reason a capital, on
/// every keyboard - `textCapitalization` alone only nudges phone keyboards,
/// a laptop ignores it. Use on free-text fields, never on email, password,
/// SKU or search boxes.
class CapitalizeFirst extends TextInputFormatter {
  const CapitalizeFirst();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;
    final first = text[0].toUpperCase();
    // Same length only (e.g. not "ß" -> "SS"), so the cursor stays put.
    if (first == text[0] || first.length != 1) return newValue;
    return newValue.copyWith(text: first + text.substring(1));
  }
}

/// "neha  kale" -> "Neha Kale", for a person's name as it is saved.
String titleName(String raw) => raw
    .trim()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

const kCapitalFirst = <TextInputFormatter>[CapitalizeFirst()];
