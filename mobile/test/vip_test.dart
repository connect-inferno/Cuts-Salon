import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/data/vip.dart';

Customer _c({bool vip = false, double spent = 0, DateTime? erasedAt}) =>
    Customer(id: 'c', name: 'A', phone: '9', isVip: vip, branchId: 'b', totalSpent: spent, erasedAt: erasedAt);

SalonSettings _s(double from) => SalonSettings(salonName: 'S', gstRate: 0, lateAttendancePenalty: 0, vipSpendFrom: from);

void main() {
  test('the owner marking a client makes them VIP', () {
    expect(isVipClient(_c(vip: true), null), isTrue);
    expect(isVipClient(_c(), null), isFalse);
  });

  test('spending the VIP amount makes them VIP automatically', () {
    expect(isVipClient(_c(spent: 10000), _s(10000)), isTrue);
    expect(isVipClient(_c(spent: 9999), _s(10000)), isFalse);
  });

  test('no amount set means nobody is VIP by spend', () {
    expect(isVipClient(_c(spent: 999999), _s(0)), isFalse);
  });

  test('an erased client is never badged', () {
    expect(isVipClient(_c(vip: true, erasedAt: DateTime(2026)), _s(1)), isFalse);
  });
}
