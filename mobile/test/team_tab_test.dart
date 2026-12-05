// The Team tab on a phone: today's status as a word on each row, no
// filter chips that would read 0, and no search box for a small team.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/app_data.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/features/owner/widgets/owner_customers_employees_tab.dart';

EmployeeProfile _e(String id, String name, String role) => EmployeeProfile(
      id: id,
      userId: id,
      email: '$id@x.test',
      name: name,
      phone: '9876500000',
      roleTitle: role,
      active: true,
      baseSalary: 0,
      serviceCommissionPct: 0,
      productCommissionPct: 0,
      branchId: 'b1',
    );

class _StubApp extends AppDataNotifier {
  _StubApp(this.staff);
  final int staff;
  @override
  Future<AppData> build() async {
    final now = DateTime.now();
    return AppData(
      branches: [Branch(id: 'b1', name: 'Main', active: true, employeeCount: 2, customerCount: 0, monthlyRevenue: 0)],
      employees: [
        _e('e1', 'Amit Lad', 'Owner'),
        _e('e2', 'Priya', 'Hair Stylist'),
        for (var i = 3; i <= staff; i++) _e('e$i', 'Person $i', 'Hair Stylist'),
      ],
      customers: const [],
      categories: const [],
      services: const [],
      inventory: const [],
      bills: const [],
      salesTargets: const [],
      commissions: const [],
      // Priya came in late today; Amit has no record yet.
      attendance: [
        AttendanceRecord(id: 'a', employeeId: 'e2', date: DateTime(now.year, now.month, now.day), status: 'LATE'),
      ],
      dashboard: null,
      settings: SalonSettings(salonName: 'S', gstRate: 0, lateAttendancePenalty: 0),
    );
  }
}

Future<void> _pump(WidgetTester tester, {int staff = 2}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [appDataProvider.overrideWith(() => _StubApp(staff))],
    child: const MaterialApp(home: Scaffold(body: OwnerEmployeesTab())),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets("each row says today's status in a word", (tester) async {
    await _pump(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Not in yet'), findsOneWidget);
    expect(find.text('Late'), findsOneWidget);
    // A late arrival is in: the chip and the header count them.
    expect(find.text('In today'), findsOneWidget);
    expect(find.textContaining('1 in today'), findsOneWidget);
  });

  testWidgets('no chip that would say 0, and no search for two people', (tester) async {
    await _pump(tester);
    expect(find.text('Reception'), findsNothing);
    expect(find.text('Stylists'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('search appears once the team is too long to scan', (tester) async {
    await _pump(tester, staff: 8);
    expect(find.byType(TextField), findsOneWidget);
  });
}
