import 'dart:math' as math;

/// The [items] whose [fields] contain every word of [query]. When nothing
/// does, the ones that nearly do, so "hiarcut" still finds "Haircut" - and a
/// search that was spelled right never shows near misses.
///
/// [exact] replaces the plain match, for a search with rules of its own.
List<T> forgivingSearch<T>(
  Iterable<T> items,
  String query,
  List<String> Function(T) fields, {
  bool Function(T)? exact,
}) {
  final words = _words(query);
  if (words.isEmpty) return items.toList();
  final found = items.where(exact ?? (item) {
    final text = fields(item).join(' ').toLowerCase();
    return words.every(text.contains);
  }).toList();
  if (found.isNotEmpty) return found;
  return items.where((item) {
    final have = [for (final f in fields(item)) ..._words(f)];
    return words.every((w) => have.any((h) => _near(w, h)));
  }).toList();
}

List<String> _words(String s) => s.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.isNotEmpty).toList();

/// One slip in a word of 4+ letters, two in 8+. Never in a number: a phone or
/// bill number one digit off is someone else's. A half-typed word is checked
/// against the start of the real one.
bool _near(String typed, String word) {
  if (typed == word || word.startsWith(typed)) return true;
  if (typed.length < 4 || RegExp(r'\d').hasMatch(typed)) return false;
  final slips = typed.length >= 8 ? 2 : 1;
  for (var n = typed.length - slips; n <= typed.length + slips; n++) {
    if (n <= word.length && _distance(typed, word.substring(0, n)) <= slips) return true;
  }
  return false;
}

/// Letters added, dropped, changed, or two neighbours swapped.
int _distance(String a, String b) {
  final d = [
    for (var i = 0; i <= a.length; i++) [for (var j = 0; j <= b.length; j++) i == 0 ? j : (j == 0 ? i : 0)],
  ];
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      d[i][j] = [d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)].reduce(math.min);
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
        d[i][j] = math.min(d[i][j], d[i - 2][j - 2] + 1);
      }
    }
  }
  return d[a.length][b.length];
}
