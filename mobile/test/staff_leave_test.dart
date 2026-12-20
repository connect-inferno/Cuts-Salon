import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/app_data.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/appointments_provider.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/data/staff_leave.dart';
import 'package:mobile/features/appointments/appointments_page.dart';
import 'package:mobile/features/auth/auth_provider.dart';
import 'package:mobile/features/auth/auth_state.dart';
import 'package:mobile/features/owner/widgets/staff_leave_page.dart';

class _StubApp extends AppDataNotifier {
  @override
  Future<AppData> build() async {
    final soon = DateTime.now().add(const Duration(days: 5));
    return AppData(
      branches: const [],
      employees: [
        EmployeeProfile(
          id: 'p', userId: 'p', email: 'p@x.test', name: 'Priya', phone: '', roleTitle: 'Stylist', active: true,
          baseSalary: 0, serviceCommissionPct: 0, productCommissionPct: 0, branchId: 'b1',
        ),
      ],
      customers: const [],
      categories: const [],
      services: const [],
      inventory: const [],
      bills: const [],
      salesTargets: const [],
      commissions: const [],
      attendance: [
        AttendanceRecord(id: 'x', employeeId: 'p', date: DateTime(soon.year, soon.month, soon.day), status: kUnpaidLeave),
      ],
      dashboard: null,
      settings: SalonSettings(
          salonName: 'S', gstRate: 0, lateAttendancePenalty: 0, holidays: [SalonHoliday(ymd(soon), 'Diwali')]),
    );
  }
}

class _Owner extends AuthController {
  @override
  AuthState build() => AuthState(userId: 'o', role: 'OWNER');
}

void main() {
  AttendanceRecord rec(String who, DateTime day, String status) =>
      AttendanceRecord(id: '$who$day', employeeId: who, date: day, status: status);

  test('unpaid leave cuts a day of that month; a full month is the whole salary', () {
    expect(unpaidLeaveCut(15000, 2, year: 2026, month: 11), 1000);
    expect(unpaidLeaveCut(15000, 28, year: 2027, month: 2), 15000);
    expect(unpaidLeaveCut(0, 5, year: 2026, month: 12), 0);
  });

  test('payroll takes off confirmed unpaid leave and late days of that month only', () {
    final e = EmployeeProfile(
      id: 'p', userId: 'p', email: 'p@x.test', name: 'P', phone: '', roleTitle: '', active: true,
      baseSalary: 15000, serviceCommissionPct: 0, productCommissionPct: 0, branchId: 'b1',
    );
    AttendanceRecord day(int month, int d, String status, {String who = 'p', bool confirmed = true}) =>
        AttendanceRecord(
            id: '$who$month$d', employeeId: who, date: DateTime(2026, month, d), status: status, confirmed: confirmed);
    final cut = payCutFor(e, [
      for (final d in [22, 23, 24]) day(12, d, kUnpaidLeave),
      day(12, 1, 'LATE'),
      day(12, 2, 'LATE', confirmed: false),
      day(12, 3, kPaidLeave),
      day(12, 4, kWeekOff),
      day(12, 5, 'ABSENT'),
      day(11, 30, kUnpaidLeave),
      day(12, 22, kUnpaidLeave, who: 'q'),
    ], latePenalty: 50, year: 2026, month: 12);
    expect(cut, closeTo(15000 / 31 * 3 + 50, 0.01));
  });

  test('turning up on a day off counts as present', () {
    final at = DateTime(2026, 12, 20, 10);
    expect(effectiveStatus(kUnpaidLeave, at), 'PRESENT');
    expect(effectiveStatus('', at), 'PRESENT');
    expect(effectiveStatus('LATE', at), 'LATE');
    expect(effectiveStatus(kUnpaidLeave, null), kUnpaidLeave);
  });

  test('leave days join into spells, split by gap, kind and person', () {
    final spells = leaveSpells([
      rec('a', DateTime(2027, 1, 1), kPaidLeave),
      rec('a', DateTime(2026, 12, 31), kPaidLeave),
      rec('a', DateTime(2027, 1, 2), kUnpaidLeave),
      rec('a', DateTime(2027, 1, 5), kUnpaidLeave),
      rec('b', DateTime(2027, 1, 1), kPaidLeave),
      rec('b', DateTime(2027, 1, 2), 'PRESENT'),
    ]);
    expect([for (final s in spells) '${s.employeeId} ${s.status} ${s.days}'],
        unorderedEquals(['a LEAVE 2', 'a UNPAID_LEAVE 1', 'a UNPAID_LEAVE 1', 'b LEAVE 1']));
  });

  testWidgets('the page lists booked leave and holidays, and the form opens, on a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDataProvider.overrideWith(_StubApp.new)],
      child: const MaterialApp(home: Scaffold(body: StaffLeavePage())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Priya'), findsOneWidget);
    expect(find.textContaining('Unpaid leave'), findsOneWidget);
    expect(find.text('Diwali'), findsOneWidget);
    await tester.tap(find.text('+ Add leave'));
    await tester.pumpAndSettle();
    // Nothing to save until a person and days are chosen.
    expect(tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('booking a stylist on leave warns, on that day only, and still lets you book', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    for (final (ahead, warns) in [(5, true), (6, false)]) {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          authControllerProvider.overrideWith(_Owner.new),
          appDataProvider.overrideWith(_StubApp.new),
          appointmentsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => openAppointmentForm(context, day: DateTime(now.year, now.month, now.day + ahead)),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('is off that day'), findsNothing);
      await tester.tap(find.text('Priya'));
      await tester.pumpAndSettle();
      expect(find.text('Priya is off that day (on leave). You can still book.'), warns ? findsOneWidget : findsNothing);
      expect(tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed, isNotNull);
    }
  });

  test('a holiday matches its own day only', () {
    final s = SalonSettings(
        salonName: 'x', gstRate: 0, lateAttendancePenalty: 0, holidays: const [SalonHoliday('2026-12-25', 'Christmas')]);
    expect(holidayOn(s, DateTime(2026, 12, 25, 18))?.name, 'Christmas');
    expect(holidayOn(s, DateTime(2026, 12, 26)), isNull);
  });
}
