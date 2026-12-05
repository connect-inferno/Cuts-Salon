import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/app_data.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/firebase/salon_firestore.dart';
import 'package:mobile/widgets/load_older_attendance.dart';

class _StubApp extends AppDataNotifier {
  @override
  Future<AppData> build() async => AppData(
        branches: const [],
        employees: const [],
        customers: const [],
        categories: const [],
        services: const [],
        inventory: const [],
        bills: const [],
        salesTargets: const [],
        commissions: const [],
        attendance: const <AttendanceRecord>[],
        dashboard: null,
        settings: SalonSettings(salonName: 'S', gstRate: 0, lateAttendancePenalty: 0),
      );
}

void main() {
  testWidgets('an empty attendance list says how far back it looked, and offers older days', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [appDataProvider.overrideWith(_StubApp.new)],
      child: const MaterialApp(home: Scaffold(body: NoRecentAttendance())),
    ));
    await tester.pumpAndSettle();
    final from = SalonFirestore.attendanceWindowStart(DateTime.now());
    expect(find.textContaining('No attendance since ${from.day} '), findsOneWidget);
    // Not "no records yet": older days may exist, so the button is offered.
    expect(find.text('Load older days'), findsOneWidget);
  });
}
