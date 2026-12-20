import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/client_package.dart';
import 'package:mobile/data/day_closing.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/data/staff_advance.dart';
import 'package:mobile/features/closing/daily_closing_page.dart';

final day = DateTime(2026, 12, 19);
final noon = DateTime(2026, 12, 19, 12);
final before = DateTime(2026, 12, 10, 12);

Bill bill(String id, {String method = 'CASH', double total = 500, double? paid, double package = 0,
        Map<String, double> later = const {}, DateTime? at, String branch = 'br1', String status = 'COMPLETED'}) =>
    Bill(
      id: id, invoiceNumber: 'INV-$id', customerId: 'c', customerName: 'Client $id', branchId: branch,
      subTotal: total, discountAmount: 0, taxAmount: 0, finalAmount: total, paymentMethod: method,
      amountPaid: paid ?? total, packageAmount: package, laterPaymentsByMethod: later,
      status: status, createdAt: at ?? noon, items: const [],
    );

DayClosing close({String? branch}) => dayClosing(
      day: day,
      branchId: branch,
      bills: [
        bill('cash'), // 500 cash
        bill('split', method: 'UPI', total: 900, later: {'CASH': 300}), // 600 UPI + 300 cash
        bill('credit', method: 'UPI', total: 1000, package: 600), // 400 UPI, 600 is no money
        bill('unpaid', method: 'PENDING', paid: 0),
        bill('old', at: before, method: 'PENDING', total: 700, later: {'CASH': 700}), // due paid today
        bill('other', branch: 'br2', total: 50),
        bill('gone', status: kBillCancelled, total: 9999),
      ],
      payments: [
        (billId: 'split', amount: 300, method: 'CASH'),
        (billId: 'old', amount: 700, method: 'CASH'),
        (billId: 'gone', amount: 111, method: 'CASH'),
        (billId: 'notMine', amount: 222, method: 'CASH'),
      ],
      packages: [
        ClientPackage(id: 'p', customerId: 'c', branchId: 'br1', paidAmount: 5000, creditValue: 6000,
            balance: 6000, paymentMethod: 'UPI', soldAt: noon, expiresAt: DateTime(2027)),
      ],
      expenses: [
        Expense(id: 'e1', title: 'Tea', amount: 100, category: 'MISC', date: day, branchId: 'br1'),
        Expense(id: 'e2', title: 'Power', amount: 2000, category: 'UTILITIES', date: day, method: 'UPI'),
        Expense(id: 'e3', title: 'Old', amount: 5, category: 'MISC', date: before),
      ],
      advances: [
        StaffAdvance(employeeId: 's', branchId: 'br1', amount: 200, method: 'CASH', createdAt: noon),
      ],
    );

void main() {
  test('counts every rupee of the day once, under how it was paid', () {
    final c = close();
    expect(c.total(method: 'CASH', out: false), 500 + 300 + 700 + 50);
    expect(c.total(method: 'UPI', out: false), 600 + 400 + 5000);
    expect(c.total(kind: MoneyKind.due), 700);
    expect(c.left('CASH'), 1550 - 100 - 200);
    expect(c.left('UPI'), 6000 - 2000);
  });

  test("one branch leaves out the others' money and unbranched expenses", () {
    final c = close(branch: 'br1');
    expect(c.left('CASH'), 1500 - 300);
    expect(c.total(kind: MoneyKind.expense), 100);
  });

  testWidgets('says how far the counted drawer is off, on a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opening = TextEditingController(), counted = TextEditingController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (_, set) => ClosingFigures(
                closing: close(), opening: opening, counted: counted, onCount: () => set(() {})),
          ),
        ),
      ),
    ));
    expect(find.text('₹1,250'), findsWidgets);
    await tester.enterText(find.byKey(const Key('closingOpening')), '500');
    await tester.enterText(find.byKey(const Key('closingCounted')), '1700');
    await tester.pump();
    expect(find.text('Short by'), findsOneWidget);
    expect(find.text('₹50'), findsWidgets);
    await tester.enterText(find.byKey(const Key('closingCounted')), '1750');
    await tester.pump();
    expect(find.text('It matches'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
