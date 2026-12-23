// The service menu is read from the device when it can't have changed. Prices
// come from it, so anything uncertain must mean a full read.

import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/firebase/salon_firestore.dart';

void main() {
  final edited = DateTime(2026, 12, 20, 9);
  final now = DateTime(2026, 12, 23, 18);
  final note = menuReadNote(edited, DateTime(2026, 12, 23, 10));

  test('read today and not edited since: the device copy is used', () {
    expect(menuCacheTrusted(note, edited, now), isTrue);
    expect(menuCacheTrusted(menuReadNote(null, now), null, now), isTrue, reason: 'a menu never edited in the app');
  });

  test('never read, edited since, or read on another day: read it again', () {
    expect(menuCacheTrusted(null, edited, now), isFalse);
    expect(menuCacheTrusted(note, DateTime(2026, 12, 23, 11), now), isFalse);
    expect(menuCacheTrusted(note, null, now), isFalse);
    expect(menuCacheTrusted(note, edited, DateTime(2026, 12, 24, 0, 1)), isFalse);
  });
}
