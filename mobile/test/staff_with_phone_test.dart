import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/models.dart';

EmployeeProfile _e(String id, String phone, {bool active = true}) => EmployeeProfile(
      id: id, userId: id, email: '', name: id, phone: phone, roleTitle: 'Stylist', active: active,
      baseSalary: 0, serviceCommissionPct: 0, productCommissionPct: 0, branchId: 'b1',
    );

void main() {
  test('finds a removed person however their number was typed', () {
    final staff = [_e('gone', '79-72959746', active: false), _e('none', '')];
    expect(staffWithPhone(staff, '+91 7972959746')?.id, 'gone');
    expect(staffWithPhone(staff, '9999999999'), isNull);
    // The phone is optional: two people without one are not the same person.
    expect(staffWithPhone(staff, ''), isNull);
  });

  test('someone still on the team comes before someone removed', () {
    final staff = [_e('gone', '7972959746', active: false), _e('here', '7972959746')];
    expect(staffWithPhone(staff, '7972959746')?.id, 'here');
  });
}
