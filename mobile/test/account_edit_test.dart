import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/features/owner/widgets/owner_profile_view.dart';

void main() {
  test('the owner edits their own name and phone', () {
    final ok = checkAccountEdit('  amit   Lad ', '+91 79723 94120');
    expect(ok.error, isNull);
    expect(ok.name, 'amit Lad');
    expect(ok.phone, '7972394120');
    // Phone is optional.
    expect(checkAccountEdit('Amit', '').error, isNull);
    expect(checkAccountEdit('   ', '7972394120').error, 'Enter your name.');
    expect(checkAccountEdit('Amit', '12345').error, contains('10-digit'));
  });
}
