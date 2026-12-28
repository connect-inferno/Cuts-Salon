// Cancelling a bill from its pop-up: owner only, never without a reason, and
// a cancelled bill shows as such and counts towards nothing.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/app_data.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/features/auth/auth_provider.dart';
import 'package:mobile/features/auth/auth_state.dart';
import 'package:mobile/widgets/bill_history_view.dart';
import 'package:mobile/widgets/ds.dart';

Bill _bill(String no, {bool cancelled = false, List<BillItem> items = const []}) => Bill(
      id: no,
      invoiceNumber: no,
      customerId: 'c1',
      customerName: 'Priya',
      branchId: 'b1',
      subTotal: 500,
      discountAmount: 0,
      taxAmount: 0,
      finalAmount: 500,
      paymentMethod: 'UPI',
      amountPaid: 500,
      status: cancelled ? kBillCancelled : 'COMPLETED',
      cancelReason: cancelled ? 'Billed twice' : null,
      cancelledByName: cancelled ? 'Meera' : null,
      createdAt: DateTime.now(),
      items: items,
    );

final _data = AppData(
  branches: const [],
  employees: const [],
  customers: [Customer(id: 'c1', name: 'Priya', phone: '', isVip: false, branchId: 'b1')],
  categories: const [],
  services: const [],
  inventory: const [],
  bills: [_bill('INV-0001')],
  cancelledBills: [_bill('INV-0002', cancelled: true)],
  salesTargets: const [],
  commissions: const [],
  attendance: const [],
  dashboard: null,
  settings: null,
);

class _Auth extends AuthController {
  _Auth(this.role);
  final String role;
  @override
  AuthState build() => AuthState(userId: 'u1', role: role);
}

class _App extends AppDataNotifier {
  (String, String)? cancelled;
  @override
  Future<AppData> build() async => _data;
  @override
  Future<void> cancelBill(String billId, String reason) async => cancelled = (billId, reason);
}

Future<_App> _open(WidgetTester tester, String role, String invoice) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final app = _App();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authControllerProvider.overrideWith(() => _Auth(role)),
      appDataProvider.overrideWith(() => app),
    ],
    child: MaterialApp(home: Scaffold(body: BillHistoryView(state: _data))),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining(invoice));
  await tester.pumpAndSettle();
  return app;
}

void main() {
  testWidgets('the owner cancels a bill, but not without a reason', (tester) async {
    final app = await _open(tester, 'OWNER', 'INV-0001');
    expect(find.text('Edit bill'), findsOneWidget);
    await tester.ensureVisible(find.text('Cancel bill'));
    await tester.tap(find.text('Cancel bill'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Give the client back'), findsOneWidget);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel bill'));
    await tester.pumpAndSettle();
    expect(app.cancelled, isNull);

    await tester.enterText(find.byType(TextField).last, 'billed twice');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel bill'));
    await tester.pumpAndSettle();
    expect(app.cancelled, ('INV-0001', 'Billed twice'));
  });

  for (final role in ['RECEPTIONIST', 'EMPLOYEE']) {
    testWidgets('a $role has no Edit or Cancel', (tester) async {
      await _open(tester, role, 'INV-0001');
      expect(find.text('Edit bill'), findsNothing);
      expect(find.text('Cancel bill'), findsNothing);
    });
  }

  testWidgets('a cancelled bill says why and offers nothing more', (tester) async {
    await _open(tester, 'OWNER', 'INV-0002');
    expect(find.textContaining('by Meera: Billed twice'), findsOneWidget);
    expect(find.text('Cancel bill'), findsNothing);
    // Only the live bill is in today's money.
    expect(find.text('UPI ₹500', findRichText: true).evaluate().isNotEmpty || find.textContaining('UPI ₹500').evaluate().isNotEmpty, isTrue);
  });

  testWidgets("a cancelled bill isn't one of Today's", (tester) async {
    await _open(tester, 'OWNER', 'INV-0001');
    final today = tester.widgetList<DsFilterChip>(find.byType(DsFilterChip)).firstWhere((c) => c.label == 'Today');
    expect(today.count, 1);
  });

  test('a service done twice says so in the list', () {
    final cut = BillItem(
        id: '1', type: 'SERVICE', serviceId: 's', serviceName: 'Haircut', quantity: 2, unitPrice: 350,
        discountAmount: 0, employeeId: 'e', calculatedCommission: 0);
    expect(_bill('INV-3', items: [cut]).whatDone, 'Haircut ×2');
  });
}
