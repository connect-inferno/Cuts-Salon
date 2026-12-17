// Who the front desk can bill and book (EmployeeProfile.worksAt).
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/models.dart';

EmployeeProfile _e(String role, String branchId) => EmployeeProfile(
      id: 'x',
      userId: 'x',
      email: '',
      name: 'X',
      phone: '',
      roleTitle: '',
      active: true,
      baseSalary: 0,
      serviceCommissionPct: 0,
      productCommissionPct: 0,
      branchId: branchId,
      role: role,
    );

void main() {
  test('the owner works at every branch, even with none on their record', () {
    expect(_e('OWNER', '').worksAt('b1'), isTrue);
    expect(_e('OWNER', 'b2').worksAt('b1'), isTrue);
  });

  test('anyone else only at their own; no branch means the whole salon', () {
    expect(_e('EMPLOYEE', 'b1').worksAt('b1'), isTrue);
    expect(_e('EMPLOYEE', 'b2').worksAt('b1'), isFalse);
    expect(_e('EMPLOYEE', 'b2').worksAt(null), isTrue);
  });
}
