import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/data/salary_provider.dart';
import 'package:mobile/features/owner/widgets/salary_slips_card.dart';

final _now = DateTime.now();

SalaryRecord _slip(int month, int year, String status) => SalaryRecord(
      id: '$year-$month', employeeId: 'p', month: month, year: year, baseSalary: 15000,
      commissionEarned: 70, deductions: 1452, totalPaid: 13618, status: status);

class _Slips extends SalaryRecordsNotifier {
  _Slips(this.slips);
  final List<SalaryRecord> slips;
  String? paid;
  @override
  Future<List<SalaryRecord>> build() async => slips;
  @override
  Future<void> markPaid(String id) async => paid = id;
}

class _App extends AppDataNotifier {
  (int, int, String?)? made;
  @override
  Future<AppData> build() => Future.any([]);
  @override
  Future<void> generateSalary({required int month, required int year, String? employeeId}) async =>
      made = (month, year, employeeId);
}

EmployeeProfile _priya({bool payMissing = false}) => EmployeeProfile(
      id: 'p', userId: 'p', email: 'p@x.test', name: 'Priya', phone: '', roleTitle: 'Stylist', active: true,
      baseSalary: 15000, serviceCommissionPct: 0, productCommissionPct: 0, branchId: 'b1', payMissing: payMissing);

Future<(_App, _Slips)> _open(WidgetTester tester, List<SalaryRecord> slips, {bool payMissing = false}) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = _App();
  final notifier = _Slips(slips);
  await tester.pumpWidget(ProviderScope(
    overrides: [appDataProvider.overrideWith(() => app), salaryRecordsProvider.overrideWith(() => notifier)],
    child: MaterialApp(home: Scaffold(body: SalarySlipsCard(employee: _priya(payMissing: payMissing)))),
  ));
  await tester.pumpAndSettle();
  return (app, notifier);
}

void main() {
  testWidgets("makes this month's slip for this person", (tester) async {
    final (app, _) = await _open(tester, const []);
    await tester.tap(find.byKey(const Key('makeSlip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(app.made, (_now.month, _now.year, 'p'));
    expect(find.text('Make salary slip'), findsNothing);
  });

  testWidgets('a paid month cannot be made again', (tester) async {
    await _open(tester, [_slip(_now.month, _now.year, 'PAID')]);
    expect(find.text('Mark paid'), findsNothing);
    await tester.tap(find.byKey(const Key('makeSlip')));
    await tester.pumpAndSettle();
    expect(find.textContaining('already paid'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed, isNull);
  });

  testWidgets('marking paid asks first', (tester) async {
    final (_, slips) = await _open(tester, [_slip(1, 2026, 'DRAFT')]);
    expect(find.textContaining('Leave and late ₹1,452'), findsOneWidget);
    await tester.tap(find.text('Mark paid'));
    await tester.pumpAndSettle();
    expect(slips.paid, isNull);
    await tester.tap(find.text('Not yet'));
    await tester.pumpAndSettle();
    expect(slips.paid, isNull);
    await tester.tap(find.text('Mark paid'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(slips.paid, '2026-1');
  });

  testWidgets('no slip until their pay is set', (tester) async {
    await _open(tester, const [], payMissing: true);
    expect(tester.widget<TextButton>(find.byKey(const Key('makeSlip'))).onPressed, isNull);
    expect(find.textContaining('Set their pay first'), findsOneWidget);
  });
}
