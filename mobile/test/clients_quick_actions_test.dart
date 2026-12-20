import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/router.dart' show openedPage;
import 'package:mobile/data/birthday.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/features/owner/widgets/owner_customers_employees_tab.dart';
import 'package:mobile/widgets/ds.dart';

class _StubAppData extends AppDataNotifier {
  _StubAppData(this._data);
  final AppData _data;

  @override
  Future<AppData> build() async => _data;
}

AppData _clientsSampleData() {
  final today = DateTime.now();
  final todayBirthday = birthdayKey(today.month, today.day);
  return AppData(
    branches: [
      Branch(
        id: 'b1',
        name: 'Main',
        address: '1 Main Rd',
        phone: '9876543210',
        active: true,
        employeeCount: 1,
        customerCount: 2,
        monthlyRevenue: 5330,
      ),
    ],
    employees: const [],
    customers: [
      Customer(
        id: 'c1',
        name: 'Am La',
        phone: '9623047200',
        isVip: false,
        branchId: 'b1',
        birthday: todayBirthday,
        outstandingBalance: 5130,
      ),
      Customer(
        id: 'c2',
        name: 'Sarthak Patil',
        phone: '9766491532',
        isVip: false,
        branchId: 'b1',
        outstandingBalance: 500,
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
        createdAt: today,
        items: const [],
      ),
      Bill(
        id: 'bill2',
        invoiceNumber: 'INV-0040',
        customerId: 'c2',
        customerName: 'Sarthak Patil',
        branchId: 'b1',
        subTotal: 500,
        discountAmount: 0,
        taxAmount: 0,
        finalAmount: 500,
        paymentMethod: 'PENDING',
        amountPaid: 0,
        status: 'ACTIVE',
        createdAt: today,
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
  testWidgets('Clients page renders Dues and Birthdays action buttons without overflow and opens sub-pages', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: OwnerCustomersTab()),
        ),
        GoRoute(
          path: '/page',
          builder: (_, state) => openedPage(state.extra)!,
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDataProvider.overrideWith(() => _StubAppData(_clientsSampleData())),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('clientsDuesButton')), findsOneWidget);
    expect(find.byKey(const ValueKey('clientsBirthdaysButton')), findsOneWidget);
    expect(find.text('Dues'), findsNWidgets(2)); // the button and the filter
    expect(find.text('₹5,630'), findsOneWidget);
    expect(find.text('Birthdays'), findsOneWidget);
    expect(find.text('1 today'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('clientsDuesButton')));
    await tester.pumpAndSettle();
    expect(find.text('Money due from clients'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('clientsBirthdaysButton')));
    await tester.pumpAndSettle();
    expect(find.text('Birthdays'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets("a client's circle flies from the list into their page", (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: OwnerCustomersTab())),
      GoRoute(path: '/page', builder: (_, state) => openedPage(state.extra)!),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDataProvider.overrideWith(() => _StubAppData(_clientsSampleData()))],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Am La').first);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final sizes = tester.widgetList<DsAvatar>(find.byType(DsAvatar)).map((a) => a.size);
    final drawn = find.byType(DsAvatar).evaluate().map((e) => e.size!.width);
    expect(sizes, contains(48));
    expect(drawn.any((w) => w > 34 && w < 48), isTrue, reason: 'mid-flight: $drawn');
  });
}
