import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/appointment.dart';

Appointment appt(DateTime at, {String status = kAppointmentBooked, String branch = 'b1'}) => Appointment(
      customerId: 'c',
      employeeId: 'e',
      branchId: branch,
      startAt: at,
      serviceIds: const ['s'],
      serviceNames: const ['Haircut'],
      status: status,
    );

void main() {
  final now = DateTime(2026, 12, 8, 14, 0);

  test('dots only on days with a booking still on', () {
    final days = bookedDays([
      appt(DateTime(2026, 12, 9, 10)),
      appt(DateTime(2026, 12, 9, 15)),
      appt(DateTime(2026, 12, 10, 11), status: kAppointmentCancelled),
    ]);
    expect(days, {DateTime(2026, 12, 9)});
  });

  test('a day lists earliest first, cancelled last', () {
    final list = appointmentsOn([
      appt(DateTime(2026, 12, 9, 15)),
      appt(DateTime(2026, 12, 9, 9), status: kAppointmentCancelled),
      appt(DateTime(2026, 12, 9, 11)),
      appt(DateTime(2026, 12, 10, 8)),
    ], DateTime(2026, 12, 9, 23));
    expect(list.map((a) => a.startAt.hour), [11, 15, 9]);
  });

  test('upcoming keeps an hour of grace, skips done and other branches', () {
    final list = upcomingAppointments([
      appt(DateTime(2026, 12, 8, 13, 30)), // 30 min late: still shown
      appt(DateTime(2026, 12, 8, 12, 0)), // 2h ago: gone
      appt(DateTime(2026, 12, 9, 10), status: kAppointmentDone),
      appt(DateTime(2026, 12, 8, 18), branch: 'b2'),
      appt(DateTime(2026, 12, 8, 16)),
    ], now, branchId: 'b1');
    expect(list.map((a) => a.startAt.hour), [13, 16]);
  });

  test('problem names the first missing field', () {
    expect(appt(now).problem, isNull);
    expect(Appointment(customerId: '', employeeId: 'e', branchId: 'b', startAt: now, serviceIds: const ['s'], serviceNames: const ['x']).problem,
        'Choose a client');
    expect(Appointment(customerId: 'c', employeeId: 'e', branchId: 'b', startAt: now, serviceIds: const [], serviceNames: const []).problem,
        'Add at least one service');
  });

  test('labels', () {
    expect(appointmentTime(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
    expect(appointmentTime(DateTime(2026, 1, 1, 15, 30)), '3:30 PM');
    expect(appointmentDay(DateTime(2026, 12, 8, 9), now), 'Today');
    expect(appointmentDay(DateTime(2026, 12, 9, 9), now), 'Tomorrow');
    expect(appointmentDay(DateTime(2026, 12, 10, 9), now), 'Thu 10 Dec');
  });

  test('round-trips through the stored map', () {
    final a = appt(DateTime(2026, 12, 9, 10, 30));
    final back = Appointment.fromMap('id1', a.toMap());
    expect(back.startAt, a.startAt);
    expect(back.serviceNames, ['Haircut']);
    expect(back.id, 'id1');
  });

  test("a split booking names each service's stylist; a plain one stores no split", () {
    final split = Appointment(
      customerId: 'c',
      employeeId: 'e1',
      branchId: 'b1',
      startAt: now,
      serviceIds: const ['s1', 's2'],
      serviceNames: const ['Haircut', 'Beard'],
      serviceStaff: const {'s2': 'e2'},
    );
    expect(split.staffFor('s1'), 'e1');
    expect(split.staffFor('s2'), 'e2');
    expect(split.toMap()['serviceStaff'], {'s2': 'e2'});
    expect(split.withStatus(kAppointmentDone).serviceStaff, {'s2': 'e2'});
    expect(appt(now).toMap().containsKey('serviceStaff'), isFalse);
  });
}
