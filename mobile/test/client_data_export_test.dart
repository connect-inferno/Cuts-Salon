import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/appointment.dart';

import 'package:mobile/data/client_data_export.dart';
import 'package:mobile/data/client_package.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/data/privacy_notice.dart';
import 'package:mobile/widgets/csv_export.dart';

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

Bill _bill(String inv, DateTime at, List<BillItem> items, double total) => Bill(
      id: inv,
      invoiceNumber: inv,
      customerId: 'c1',
      branchId: 'br1',
      subTotal: total,
      discountAmount: 0,
      taxAmount: 0,
      finalAmount: total,
      paymentMethod: 'UPI',
      amountPaid: total,
      status: 'COMPLETED',
      createdAt: at,
      items: items,
    );

void main() {
  final priya = Customer(
    id: 'c1',
    name: 'Priya Sharma',
    phone: '9876543210',
    email: 'priya@example.com',
    gender: 'FEMALE',
    isVip: false,
    branchId: 'b1',
    visitCount: 2,
    totalSpent: 1100,
    birthday: '03-14',
    whatsappOptIn: true,
    notes: 'Allergic to ammonia',
  );

  test("a client's copy has their details, every bill line oldest first, and packages", () {
    final csv = toCsv(clientDataRows(
      priya,
      [
        _bill('INV-0009', DateTime(2026, 11, 20), [_line('Hair spa', 800)], 800),
        _bill('INV-0002', DateTime(2026, 10, 1), [_line('Haircut', 300)], 300),
      ],
      [
        ClientPackage(
          id: 'p',
          customerId: 'c1',
          paidAmount: 5000,
          creditValue: 6000,
          balance: 4200,
          paymentMethod: 'UPI',
          soldAt: DateTime(2026, 10, 1),
          expiresAt: DateTime(2027, 4, 1),
        ),
      ],
      salonName: 'Cuts',
      now: DateTime(2026, 12, 5),
    ));
    expect(csv, contains('Data held by Cuts about this client'));
    for (final s in ['Priya Sharma', '9876543210', 'priya@example.com', 'Allergic to ammonia', 'Agreed']) {
      expect(csv, contains(s));
    }
    expect(csv, contains('Gender,Female'));
    expect(csv, isNot(contains('FEMALE')));
    expect(csv.indexOf('INV-0002'), lessThan(csv.indexOf('INV-0009')));
    expect(csv, contains('2026-10-01,INV-0002,Haircut,1,300.00,300.00,UPI'));
    expect(csv, contains('4200.00,2027-04-01'));
  });

  test('a client with no packages gets no packages section', () {
    final csv = toCsv(clientDataRows(priya, const [], const [], salonName: 'Cuts', now: DateTime(2026, 12, 5)));
    expect(csv, isNot(contains('Package bought')));
  });

  test('appointments are in the export, oldest first, with plain status words', () {
    Appointment a(DateTime at, String status, String notes) => Appointment(
        customerId: 'c', employeeId: 'e', branchId: 'b', startAt: at,
        serviceIds: const ['s1', 's2'], serviceNames: const ['Haircut', 'Beard Trim'], status: status, notes: notes);
    final csv = toCsv(clientDataRows(priya, const [], const [], salonName: 'Cuts', now: DateTime(2026, 12, 5), appointments: [
      a(DateTime(2026, 12, 20, 15, 30), kAppointmentCancelled, ''),
      a(DateTime(2026, 11, 2, 10), kAppointmentDone, 'First visit'),
    ]));
    expect(csv, contains('Appointment,Time,Services,Status,Notes'));
    expect(csv, contains('2026-11-02,10:00 AM,"Haircut, Beard Trim",Done,First visit'));
    expect(csv.indexOf('2026-11-02'), lessThan(csv.indexOf('2026-12-20')));
    expect(csv, contains('Cancelled'));
    expect(csv, isNot(contains('CANCELLED')));
  });

  test('the notice names the salon and the rights', () {
    final t = privacyNoticeText('Cuts');
    expect(t, startsWith('Cuts keeps'));
    expect(t, contains('copy'));
    expect(t, contains('delete'));
  });
}
