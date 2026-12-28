import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/app_data.dart';
import 'package:mobile/data/appointment.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/features/appointments/appointments_page.dart' show bookingStatus;
import 'package:mobile/features/employee/front_desk_home.dart';
import 'package:mobile/firebase/firestore_models.dart' show FSAttendanceRecord;

final now = DateTime(2026, 12, 8, 15);

Bill bill(String id, {String branch = 'br1', DateTime? at, String method = 'CASH', double total = 500, double? paid,
        double package = 0, String customer = 'c1'}) =>
    Bill(
      id: id,
      invoiceNumber: id,
      customerId: customer,
      branchId: branch,
      subTotal: total,
      discountAmount: 0,
      taxAmount: 0,
      finalAmount: total,
      paymentMethod: method,
      amountPaid: paid ?? total,
      packageAmount: package,
      status: 'COMPLETED',
      createdAt: at ?? now.subtract(const Duration(hours: 1)),
      items: const [],
    );

Customer client(String id, {String? birthday, String branch = 'br1'}) =>
    Customer(id: id, name: 'Client $id', phone: '9876500001', isVip: false, branchId: branch, birthday: birthday);

AppData data({List<Bill> bills = const [], List<Customer> customers = const []}) => AppData(
      branches: const [],
      employees: const [],
      customers: customers,
      categories: const [],
      services: const [],
      inventory: const [],
      bills: bills,
      salesTargets: const [],
      commissions: const [],
      attendance: const [],
      dashboard: null,
      settings: null,
    );

void main() {
  test('the team list says what the owner marked, or the clock times', () {
    String pill(String status, {DateTime? clockIn, DateTime? clockOut}) => inTodayPill(FSAttendanceRecord(
          id: 'r',
          employeeId: 'e',
          date: DateTime(2026, 12, 28),
          clockIn: clockIn,
          clockOut: clockOut,
          status: status,
          confirmed: true,
          confirmedBy: 'o',
        )).text;
    final nine = DateTime(2026, 12, 28, 9, 5), six = DateTime(2026, 12, 28, 18);
    expect(inTodayPill(null).text, 'Not in yet');
    expect(pill(''), 'Not in yet');
    expect(pill('PRESENT'), 'Present');
    expect(pill('LATE'), 'Late');
    expect(pill('ABSENT'), 'Absent');
    expect(pill('LEAVE'), 'On leave');
    expect(pill('PRESENT', clockIn: nine), 'In since 9:05 AM');
    expect(pill('PRESENT', clockIn: nine, clockOut: six), 'Left 6:00 PM');
  });

  test('dues count her branch only, each client once', () {
    final d = deskToday(
      data(bills: [
        bill('a', total: 500, paid: 200, customer: 'c1'),
        bill('b', total: 300, paid: 0, customer: 'c1', at: DateTime(2026, 11, 2)),
        bill('c', total: 400, paid: 100, customer: 'c2'),
        bill('d', branch: 'br2', total: 900, paid: 0),
      ]),
      'br1',
      now,
    );
    expect(d.owed, 300 + 300 + 300);
    expect(d.owingClients, 2);
  });

  testWidgets('her Home shows dues but not the money taken today', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var opened = 0;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: FrontDeskToday(
            state: data(bills: [bill('a', total: 2800, at: DateTime.now()), bill('b', total: 500, paid: 200)]),
            branchId: 'br1',
            onOpenDues: () => opened++,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('2,800'), findsNothing);
    expect(find.textContaining('Paid on'), findsNothing);
    await tester.tap(find.textContaining('300 due from 1 client'));
    expect(opened, 1);
    expect(tester.takeException(), isNull);
  });

  test("birthdays are today's, at her branch", () {
    final d = deskToday(
      data(customers: [
        client('a', birthday: '12-08'),
        client('b', birthday: '12-09'),
        client('c', birthday: '12-08', branch: 'br2'),
        client('d'),
      ]),
      'br1',
      now,
    );
    expect(d.birthdays.map((c) => c.id), ['a']);
  });

  test('a booking is late 15 minutes after its start, while still booked', () {
    Appointment at(DateTime t, [String status = kAppointmentBooked]) => Appointment(
          customerId: 'c',
          employeeId: 'e',
          branchId: 'br1',
          startAt: t,
          serviceIds: const ['s'],
          serviceNames: const ['Haircut'],
          status: status,
        );
    expect(isLate(at(now.subtract(const Duration(minutes: 10))), now), isFalse);
    expect(isLate(at(now.subtract(const Duration(minutes: 20))), now), isTrue);
    expect(isLate(at(now.subtract(const Duration(minutes: 20)), kAppointmentDone), now), isFalse);

    // Each status has its own word and its own colour.
    final late = now.subtract(const Duration(minutes: 20));
    final shown = [
      bookingStatus(at(now), now),
      bookingStatus(at(late), now),
      bookingStatus(at(late, kAppointmentDone), now),
      bookingStatus(at(late, kAppointmentCancelled), now),
    ];
    expect([for (final s in shown) s.$1], ['Booked', 'Late', 'Done', 'Cancelled']);
    expect({for (final s in shown) s.$2}, hasLength(4));
  });
}
