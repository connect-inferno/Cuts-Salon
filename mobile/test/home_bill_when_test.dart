import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/features/owner/widgets/owner_dashboard_tab.dart';

void main() {
  test('a bill on Home says which day it is from', () {
    final now = DateTime(2026, 11, 25, 18);
    expect(billWhenLabel(DateTime(2026, 11, 25, 15, 49), now), '3:49 PM');
    expect(billWhenLabel(DateTime(2026, 11, 24, 0, 5), now), 'Yesterday, 12:05 AM');
    expect(billWhenLabel(DateTime(2026, 11, 3, 12, 0), now), '3 Nov, 12:00 PM');
    expect(billWhenLabel(null, now), '');
  });
}
