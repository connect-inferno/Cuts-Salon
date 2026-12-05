import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/models.dart';
import 'package:mobile/features/owner/widgets/owner_customers_employees_tab.dart';

Bill _visit(List<String> staff) => Bill(
      id: staff.join(),
      invoiceNumber: 'INV',
      customerId: 'c1',
      branchId: 'b1',
      subTotal: 100,
      discountAmount: 0,
      taxAmount: 0,
      finalAmount: 100,
      paymentMethod: 'CASH',
      amountPaid: 100,
      status: 'COMPLETED',
      items: [
        for (final s in staff)
          BillItem(id: s, type: 'SERVICE', quantity: 1, unitPrice: 100, discountAmount: 0, employeeId: s, calculatedCommission: 0),
      ],
    );

void main() {
  const names = {'a': 'Amit', 'r': 'Rahul'};
  test('the client is usually with whoever did the most visits', () {
    final usual = usualStylist([_visit(['a']), _visit(['a', 'a']), _visit(['r']), _visit(['a', 'r'])], names);
    // Two lines by Amit on one bill still count as one visit.
    expect(usual, (name: 'Amit', visits: 3, total: 4));
  });

  test('one visit is not a habit, and removed staff are not named', () {
    expect(usualStylist([_visit(['a'])], names), isNull);
    expect(usualStylist([_visit(['x']), _visit(['x'])], names), isNull);
    expect(usualStylist(const [], names), isNull);
  });
}
