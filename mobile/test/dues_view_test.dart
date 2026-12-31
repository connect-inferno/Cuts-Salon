import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/widgets/dues_view.dart';

class _RecordingAppData extends AppDataNotifier {
  _RecordingAppData(this._data);
  final AppData _data;

  String? recordedBillId;
  double? recordedAmount;
  String? recordedMethod;

  @override
  Future<AppData> build() async => _data;

  @override
  Future<void> recordPayment({
    required String billId,
    required double amount,
    required String method,
    String? note,
    DateTime? receivedAt,
  }) async {
    recordedBillId = billId;
    recordedAmount = amount;
    recordedMethod = method;
  }
}

AppData _sampleData() {
  final now = DateTime(2026, 12, 11, 14, 0);
  return AppData(
    branches: const [],
    employees: const [],
    customers: [
      Customer(
        id: 'c1',
        name: 'Am La',
        phone: '9623047200',
        isVip: false,
        branchId: 'b1',
        outstandingBalance: 5130,
      ),
    ],
    categories: const [],
    services: const [],
    inventory: const [],
    bills: [
      Bill(
        id: 'bill1',
        invoiceNumber: 'INV-0041',
        customerId: 'c1',
        customerName: 'Am La',
        branchId: 'b1',
        subTotal: 5330,
        discountAmount: 0,
        taxAmount: 0,
        finalAmount: 5330,
        paymentMethod: 'PENDING',
        amountPaid: 200,
        status: 'ACTIVE',
        createdAt: now,
        items: const [],
      ),
    ],
    salesTargets: const [],
    commissions: const [],
    attendance: const [],
    dashboard: null,
    settings: null,
  );
}

void main() {
  testWidgets('Collect sheet offers Half of remaining dues and submits half amount', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final stub = _RecordingAppData(_sampleData());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDataProvider.overrideWith(() => stub)],
        child: const MaterialApp(home: Scaffold(body: DuesView())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Collect'));
    await tester.pumpAndSettle();

    expect(find.text('Collect ₹5,130'), findsOneWidget);
    expect(find.byKey(const ValueKey('collectAmountFull')), findsOneWidget);
    expect(find.byKey(const ValueKey('collectAmountHalf')), findsOneWidget);
    expect(find.byKey(const ValueKey('collectAmountCustom')), findsOneWidget);
    expect(find.text('₹2,565'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('collectAmountHalf')));
    await tester.pumpAndSettle();

    expect(find.text('Collect ₹2,565'), findsOneWidget);
    expect(find.textContaining('₹2,565 left after'), findsOneWidget);

    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(stub.recordedBillId, 'bill1');
    expect(stub.recordedAmount, 2565.0);
    expect(stub.recordedMethod, 'UPI');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Custom amount validates over-due amount and records arbitrary partial payment', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final stub = _RecordingAppData(_sampleData());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDataProvider.overrideWith(() => stub)],
        child: const MaterialApp(home: Scaffold(body: DuesView())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Collect'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('collectAmountCustom')));
    await tester.pumpAndSettle();

    final field = find.byKey(const ValueKey('collectCustomAmountField'));
    expect(field, findsOneWidget);

    await tester.enterText(field, '6000');
    await tester.pumpAndSettle();
    expect(find.text('Max ₹5,130 due on this bill'), findsOneWidget);

    await tester.enterText(field, '1000');
    await tester.pumpAndSettle();
    expect(find.text('Collect ₹1,000'), findsOneWidget);
    expect(find.textContaining('₹4,130 left after'), findsOneWidget);

    await tester.tap(find.text('Cash'));
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(stub.recordedBillId, 'bill1');
    expect(stub.recordedAmount, 1000.0);
    expect(stub.recordedMethod, 'CASH');
    expect(tester.takeException(), isNull);
  });
}
