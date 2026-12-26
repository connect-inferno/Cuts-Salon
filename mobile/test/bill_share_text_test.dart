import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/models.dart';
import 'package:mobile/firebase/firestore_app_data.dart';
import 'package:mobile/firebase/firestore_models.dart';
import 'package:mobile/widgets/bill_history_view.dart';

BillItem _line(String name, double price, {int qty = 1}) => BillItem(
      id: name,
      type: 'SERVICE',
      serviceName: name,
      quantity: qty,
      unitPrice: price,
      discountAmount: 0,
      employeeId: 'e1',
      calculatedCommission: 0,
    );

Bill _bill({required double paid}) => Bill(
      id: 'b1',
      invoiceNumber: 'INV-0016',
      customerId: 'c1',
      customerName: 'Priya',
      branchId: 'br1',
      subTotal: 800,
      discountAmount: 0,
      taxAmount: 0,
      finalAmount: 800,
      paymentMethod: paid >= 800 ? 'UPI' : 'PENDING',
      amountPaid: paid,
      status: 'COMPLETED',
      createdAt: DateTime(2026, 11, 13, 12, 49),
      items: [_line('Haircut', 300), _line('Hair spa', 250, qty: 2)],
    );

void main() {
  test('a bill sent on WhatsApp lists the lines and says paid or owed', () {
    final paid = billShareText(_bill(paid: 800), 'Cuts', ['Haircut', 'Hair spa'], '13 Nov 2026');
    expect(paid, contains('Thank you for visiting Cuts!'));
    expect(paid, contains('Bill INV-0016 - 13 Nov 2026'));
    expect(paid, contains('\nHaircut  ₹300\nHair spa x2  ₹500\nTotal  ₹800\n'));
    expect(paid, contains('Paid by UPI'));
    final owed = billShareText(_bill(paid: 300), '', ['Haircut', 'Hair spa'], '13 Nov 2026');
    expect(owed, isNot(contains('Thank you')));
    expect(owed, contains('₹500 due'));
  });

  test('a service shared by two stylists is one line at its full price', () {
    BillItem half(String who, double price) => BillItem(
          id: who,
          type: 'SERVICE',
          serviceId: 's1',
          serviceName: 'Majirel',
          quantity: 1,
          unitPrice: price,
          discountAmount: 0,
          employeeId: who,
          employeeName: who,
          calculatedCommission: 10,
        );
    final bill = Bill(
      id: 'b3',
      invoiceNumber: 'INV-0049',
      customerId: 'c1',
      branchId: 'br1',
      subTotal: 801,
      discountAmount: 0,
      taxAmount: 0,
      finalAmount: 801,
      paymentMethod: 'UPI',
      amountPaid: 801,
      status: 'COMPLETED',
      items: [_line('Haircut', 300), half('Ravi', 251), half('Meena', 250)],
    );
    expect(bill.lines.length, 2);
    expect(bill.lines.last.employeeName, 'Ravi & Meena');
    expect(bill.whatDone, 'Haircut, Majirel');
    expect(bill.itemCount, 2);
    final text = billShareText(bill, 'Cuts', [for (final i in bill.lines) i.serviceName!], '23 Dec 2026');
    expect('Majirel'.allMatches(text).length, 1);
    expect(text, contains('Majirel  ₹501'));
    expect(bill.lines.last.unitPrice, 501);
    expect(bill.items.length, 3); // each stylist's own line, for commission
  });

  test('older bills lose a category that only repeats the name', () {
    String? read(String name) => billItemFromFS(FSBillItem(
          id: 'i',
          type: 'SERVICE',
          serviceName: name,
          quantity: 1,
          unitPrice: 300,
          discountAmount: 0,
          employeeId: 'e',
          calculatedCommission: 0,
        )).serviceName;
    expect(read('Haircut (Haircut)'), 'Haircut');
    expect(read('Haircut (Haircut) - Long'), 'Haircut - Long');
    expect(read('Regular (Clean Up)'), 'Regular (Clean Up)');
  });

  test("a GST-registered salon's bill carries its GSTIN", () {
    final text = billShareText(_bill(paid: 800), 'Cuts', ['Haircut', 'Hair spa'], '13 Nov 2026', gstin: '27AAPFU0939F1ZV');
    expect(text, contains('GSTIN 27AAPFU0939F1ZV'));
    expect(billShareText(_bill(paid: 800), 'Cuts', ['Haircut', 'Hair spa'], '13 Nov 2026'), isNot(contains('GSTIN')));
  });

  test('a bill with GST goes out as a tax invoice', () {
    final taxed = Bill(
      id: 'b2',
      invoiceNumber: 'INV-0020',
      customerId: 'c1',
      branchId: 'br1',
      subTotal: 300,
      discountAmount: 0,
      taxAmount: 54,
      finalAmount: 354,
      paymentMethod: 'UPI',
      amountPaid: 354,
      status: 'COMPLETED',
      items: [_line('Haircut', 300)],
    );
    final text = billShareText(taxed, 'Cuts', ['Haircut'], '5 Dec 2026',
        gstin: '27AAPFU0939F1ZV', address: 'Shop 12, Pune');
    expect(text, contains('Tax Invoice'));
    expect(text, contains('Shop 12, Pune'));
    expect(text, contains('Invoice INV-0020'));
    expect(text, contains('SAC 9997'));
    expect(text, contains('Haircut  ₹300'));
    expect(text, contains('CGST  ₹27'));
    expect(text, contains('SGST  ₹27'));
    expect(text, isNot(contains('GST  ₹54')));
  });

  test('a bill without GST stays a plain bill', () {
    final text = billShareText(_bill(paid: 800), 'Cuts', ['Haircut', 'Hair spa'], '13 Nov 2026');
    expect(text, isNot(contains('Tax Invoice')));
    expect(text, isNot(contains('SAC')));
    expect(text, contains('Bill INV-0016'));
  });
}
