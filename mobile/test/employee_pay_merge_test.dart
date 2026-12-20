import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/firebase/firestore_app_data.dart';
import 'package:mobile/firebase/firestore_models.dart';

void main() {
  const payDoc = FSEmployeePay(baseSalary: 20000, serviceCommissionPct: 10, productCommissionPct: 5);

  test('moved salon: pay comes from the employeePay doc', () {
    final p = mergePay(legacy: const {}, payDoc: payDoc);
    expect(p.baseSalary, 20000);
    expect(p.serviceCommissionPct, 10);
    expect(p.productCommissionPct, 5);
  });

  test('not moved yet: pay comes from the roster doc', () {
    final p = mergePay(legacy: const {'baseSalary': 15000, 'serviceCommissionPct': 8, 'productCommissionPct': 3});
    expect(p.baseSalary, 15000);
    expect(p.serviceCommissionPct, 8);
    expect(p.productCommissionPct, 3);
  });

  test('a field left on the roster doc (old app edit) wins, field by field', () {
    final p = mergePay(legacy: const {'baseSalary': 25000}, payDoc: payDoc);
    expect(p.baseSalary, 25000);
    expect(p.serviceCommissionPct, 10);
    expect(p.productCommissionPct, 5);
  });

  test('no pay anywhere reads as zero', () {
    final p = mergePay(legacy: const {});
    expect(p.baseSalary, 0);
    expect(p.serviceCommissionPct, 0);
    expect(p.productCommissionPct, 0);
  });

  test('pay counts as set only once a pay doc or old roster pay exists', () {
    FSEmployee hire([Map<String, double> legacy = const {}]) => FSEmployee(
          id: 'e', userId: 'e', email: '', name: 'Asha', phone: '', roleTitle: 'Stylist', role: 'EMPLOYEE', active: true,
          baseSalary: 0, serviceCommissionPct: 0, productCommissionPct: 0, branchId: 'b1', legacyPay: legacy);
    bool missing(FSEmployee e, {bool forOwner = true}) => employeeFromFS(e, canSeePay: true, forOwner: forOwner).payMissing;

    expect(missing(hire().withPay(null)), isTrue);
    expect(missing(hire().withPay(null), forOwner: false), isFalse);
    expect(missing(hire().withPay(const FSEmployeePay(baseSalary: 0, serviceCommissionPct: 0, productCommissionPct: 0))), isFalse);
    expect(missing(hire(const {'baseSalary': 9000}).withPay(null)), isFalse);
    // Pay couldn't be read at all: never a false alarm.
    expect(missing(hire()), isFalse);
  });

  test("staff show their branch's name as it is today, not the saved copy", () {
    final e = FSEmployee(
        id: 'e', userId: 'e', email: '', name: 'Asha', phone: '', roleTitle: 'Stylist', role: 'EMPLOYEE', active: true,
        baseSalary: 0, serviceCommissionPct: 0, productCommissionPct: 0, branchId: 'b1', branchName: 'Main Branch');
    expect(employeeFromFS(e, canSeePay: true, branchNames: {'b1': 'Andheri'}).branchName, 'Andheri');
    expect(employeeFromFS(e, canSeePay: true).branchName, 'Main Branch');
  });
}
