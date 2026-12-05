// The two read savings: attendance loads a date window at sign-in, and
// Reports takes finished months from the device's cache only when that is
// safe.

import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/firebase/salon_firestore.dart';

void main() {
  group('attendance window', () {
    test('starts on the 1st of last month', () {
      expect(SalonFirestore.attendanceWindowStart(DateTime(2026, 12, 5)), DateTime(2026, 11, 1));
      expect(SalonFirestore.attendanceWindowStart(DateTime(2026, 12, 31, 23)), DateTime(2026, 11, 1));
    });

    test('crosses the year in January', () {
      expect(SalonFirestore.attendanceWindowStart(DateTime(2027, 1, 2)), DateTime(2026, 12, 1));
    });

    test('always covers yesterday, so a night shift still open is loaded', () {
      for (final now in [DateTime(2026, 12, 1, 1), DateTime(2027, 3, 1, 0, 30)]) {
        final yesterday = DateTime(now.year, now.month, now.day - 1);
        expect(SalonFirestore.attendanceWindowStart(now).isAfter(yesterday), isFalse);
      }
    });
  });

  group('Reports month cache', () {
    test('first visit: nothing settled, everything from the server', () {
      final plan = monthCachePlan(settledThrough: null, settledKeys: const {}, fromKey: '2026-01');
      expect(plan.cachedThrough, isNull);
    });

    test('settled months come from the cache, and all of them must be there', () {
      final plan = monthCachePlan(
        settledThrough: '2026-11',
        settledKeys: {'2025-12', '2026-03', '2026-11'},
        fromKey: '2026-01',
      );
      expect(plan.cachedThrough, '2026-11');
      // 2025-12 is outside this year's window, so it isn't required.
      expect(plan.mustHave, {'2026-03', '2026-11'});
    });

    test('a settled point older than the window gives no shortcut', () {
      final plan = monthCachePlan(settledThrough: '2025-06', settledKeys: {'2025-06'}, fromKey: '2026-01');
      expect(plan.cachedThrough, isNull);
    });

    test('the server is asked from the month after the settled one', () {
      expect(monthAfterKey('2026-11'), DateTime(2026, 12, 1));
      expect(monthAfterKey('2026-12'), DateTime(2027, 1, 1));
    });
  });
}
