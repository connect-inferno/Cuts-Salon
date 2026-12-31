import 'dart:async';

// New Bill and its pick screen: a short bill with an Add services button,
// categories down the side, Gents / Ladies, search, prices settled on the
// bill, package credit, and the branch switch in the header. Pumped on a stub
// snapshot, so no Firebase.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mobile/data/day_closing.dart';
import 'package:mobile/data/app_data.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/router.dart' show openedPage, pushAppRoute;
import 'package:mobile/data/appointment.dart';
import 'package:mobile/data/client_package.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/data/offer.dart';
import 'package:mobile/data/salon_plan.dart';
import 'package:mobile/features/closing/daily_closing_page.dart';
import 'package:mobile/data/staff_advance.dart';
import 'package:mobile/widgets/totals_lock.dart';
import 'package:mobile/widgets/app_dialog.dart';
import 'package:mobile/data/service_menu.dart';
import 'package:mobile/features/appointments/appointments_page.dart';
import 'package:mobile/features/auth/auth_provider.dart';
import 'package:mobile/features/auth/auth_state.dart';
import 'package:mobile/features/employee/employee_dashboard.dart';
import 'package:mobile/features/owner/widgets/staff_advances_page.dart' show StaffAdvancesCard;
import 'package:mobile/features/owner/owner_dashboard.dart';
import 'package:mobile/features/owner/widgets/owner_billing_inventory_expenses_tab.dart';
import 'package:mobile/features/owner/widgets/owner_customers_employees_tab.dart';
import 'package:mobile/widgets/branch_button.dart';

SalonService _svc(String id, String name, String category, {String? audience, double price = 300}) => SalonService(
      id: id,
      name: name,
      price: price,
      categoryId: 'c-$category',
      categoryName: category,
      audience: audience,
    );

Branch _branch(String id, String name) => Branch(
      id: id,
      name: name,
      active: true,
      employeeCount: 1,
      customerCount: 1,
      monthlyRevenue: 0,
    );

AppData _data({
  List<Branch>? branches,
  List<SalonService>? services,
  List<ClientPackage> packages = const [],
  List<InventoryItem> inventory = const [],
  List<Bill> bills = const [],
  bool gst = false,
  List<EmployeeProfile> moreStaff = const [],
  List<Offer> offers = const [],
  SalonPlan plan = SalonPlan.full,
}) =>
    AppData(
      plan: plan,
      branches: branches ?? [_branch('b1', 'Main Branch'), _branch('b2', 'Camp')],
      employees: [
        EmployeeProfile(
          id: 'e1',
          userId: 'e1',
          email: 'e1@x.test',
          name: 'Ravi',
          phone: '9876500002',
          roleTitle: 'Stylist',
          active: true,
          baseSalary: 0,
          serviceCommissionPct: 0,
          productCommissionPct: 0,
          branchId: 'b1',
        ),
        ...moreStaff,
      ],
      customers: [Customer(id: 'c1', name: 'Priya', phone: '9876500001', isVip: false, branchId: 'b1')],
      clientPackages: packages,
      categories: const [],
      services: services ??
          [
            _svc('1', 'Mens Cut', 'Cut with Wash', audience: kAudienceGents),
            _svc('2', 'Eyebrow', 'Threading', audience: kAudienceLadies),
            _svc('3', 'Fruit Facial', 'Facial'),
          ],
      inventory: inventory,
      bills: bills,
      salesTargets: const [],
      commissions: const [],
      attendance: const [],
      dashboard: null,
      settings: gst
          ? SalonSettings(salonName: 'S', gstEnabled: true, gstRate: 18, gstin: '27AAPFU0939F1ZV', lateAttendancePenalty: 0)
          : offers.isEmpty
              ? null
              : SalonSettings(salonName: 'S', gstRate: 0, lateAttendancePenalty: 0, offers: offers),
    );

class _Stub extends AppDataNotifier {
  _Stub(this._data);
  final AppData _data;
  List<BillItemInput>? billed;
  Bill? replaced;
  String? client;
  String? method;
  double? discount, credit;
  Bill? saves; // what a save gives back; none = it fails
  String? reason;
  DateTime? oldDay;
  int reloads = 0;

  @override
  Future<void> refreshBehind() async => reloads++;

  @override
  Future<AppData> build() async => _data;

  @override
  Future<Bill> createBill({
    required String customerId,
    required String branchId,
    required String paymentMethod,
    double? discountAmount,
    required List<BillItemInput> items,
    double? amountPaidNow,
    double packageCredit = 0,
    String? discountReason,
    Bill? replaces,
    String? editReason,
    DateTime? oldDay,
  }) async {
    this.oldDay = oldDay;
    billed = items;
    client = customerId;
    replaced = replaces;
    method = paymentMethod;
    discount = discountAmount;
    credit = packageCredit;
    reason = discountReason;
    return saves ?? (throw Exception('stub: not saved'));
  }

  final marked = <String, String>{};

  @override
  Future<void> markAttendance({required String employeeId, required String date, required String status, String? notes}) async {
    marked[employeeId] = status;
    state = AsyncData(state.value!.copyWith(attendance: [
      ...state.value!.attendance,
      AttendanceRecord(id: employeeId, employeeId: employeeId, date: DateTime.now(), status: status),
    ]));
  }
}

Bill _savedBill() => Bill(
      id: 'n', invoiceNumber: 'INV-0009', customerId: 'c1', branchId: 'b1', subTotal: 300, discountAmount: 0,
      taxAmount: 0, finalAmount: 300, paymentMethod: 'UPI', amountPaid: 300, status: 'COMPLETED',
      createdAt: DateTime(2026, 12, 10, 15), items: const [],
    );

class _Owner extends AuthController {
  @override
  AuthState build() => AuthState(userId: 'o', role: 'OWNER');
}

class _Desk extends AuthController {
  @override
  AuthState build() => AuthState(userId: 'd', role: 'RECEPTIONIST', employeeProfileId: 'd', branchId: 'b1');
}

EmployeeProfile _stylist(String id, String name, {String branch = 'b1'}) => EmployeeProfile(
      id: id,
      userId: id,
      email: '$id@x.test',
      name: name,
      phone: '9876500009',
      roleTitle: 'Stylist',
      active: true,
      baseSalary: 0,
      serviceCommissionPct: 0,
      productCommissionPct: 0,
      branchId: branch,
    );

Future<void> _pump(WidgetTester tester, AppData data,
    {Size size = const Size(390, 844), double sideMenu = 0, String? client, Appointment? appointment, _Stub? stub, Bill? editing}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appDataProvider.overrideWith(() => stub ?? _Stub(data))],
      child: MaterialApp.router(
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => Scaffold(body: Padding(
                padding: EdgeInsets.only(left: sideMenu),
                child: OwnerBillingTab(
                  preselectedCustomerId: client,
                  appointment: appointment,
                  editing: editing,
                  editReason: 'Wrong service',
                ),
              )),
            ),
            // pushAppRoute's stacked page.
            GoRoute(path: '/page', builder: (_, state) => openedPage(state.extra)!),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The owner's (or front desk's) whole screen, tabs and menu included.
Future<void> _pumpOwner(WidgetTester tester, Size size,
    {bool desk = false, _Stub? stub, Map<String, Object> saved = const {}, List<Override> overrides = const []}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(saved);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      ...overrides,
      appDataProvider.overrideWith(() => stub ?? _Stub(_data(moreStaff: [if (desk) _stylist('d', 'Desk')]))),
      authControllerProvider.overrideWith(desk ? _Desk.new : _Owner.new),
    ],
    child: MaterialApp.router(
      routerConfig: GoRouter(routes: [
        GoRoute(path: '/', builder: (_, __) => desk ? const EmployeeDashboard() : const OwnerDashboard()),
        GoRoute(path: '/page', builder: (_, state) => openedPage(state.extra)!),
      ]),
    ),
  ));
  await tester.pump(const Duration(seconds: 1));
}

/// Enough frames for a page or pop-up to open. Not pumpAndSettle: Home's bell
/// keeps blinking.
Future<void> _pickStaff(WidgetTester tester, String name) async {
  await tester.ensureVisible(find.text('Done by'));
  await tester.tap(find.text('Done by'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<void> _go(WidgetTester tester, String tab) async {
  await tester.tap(find.text(tab).last);
  await _settle(tester);
}

/// A tab in the side menu; on a phone the bottom bar calls it Staff.
Future<void> _openStaffWork(WidgetTester tester) async {
  await tester.tap(find.byIcon(PhosphorIconsRegular.listChecks).last);
  await tester.pumpAndSettle();
}

Future<void> _openPicker(WidgetTester tester) async {
  await tester.tap(find.text('Add services'));
  await tester.pumpAndSettle();
}

Future<void> _done(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('pickerDone')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a booking has Call and WhatsApp until it is done', (tester) async {
    Future<void> row(double width, String status) => tester.pumpWidget(ProviderScope(
          overrides: [appDataProvider.overrideWith(() => _Stub(_data()))],
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: AppointmentRow(
                    inCard: true,
                    onStartBill: (_) {},
                    appointment: Appointment(id: 'a', customerId: 'c1', employeeId: 'e1', branchId: 'b1', status: status,
                        startAt: DateTime(2026, 12, 14, 10), serviceIds: const ['1'], serviceNames: const ['Mens Cut']),
                  ),
                ),
              ),
            ),
          ),
        ));
    for (final width in [290.0, 540.0]) {
      await row(width, kAppointmentBooked);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Call Priya'), findsOneWidget);
      expect(find.byTooltip('WhatsApp Priya'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await row(540, kAppointmentDone);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Call Priya'), findsNothing);
  });

  testWidgets('branches open under the button, on a laptop and a phone', (tester) async {
    String? picked = 'b1';
    for (final (size, choice, id) in [(const Size(1400, 900), 'Camp', 'b2'), (const Size(320, 640), 'All branches', null)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (context) => TextButton(
            onPressed: () => pickBranch(
              anchor: context,
              title: 'Select branch',
              branches: [_branch('b1', 'Main Branch'), _branch('b2', 'Camp')],
              value: picked,
              onChanged: (id) => picked = id,
            ),
            child: const Text('Open'),
          )),
        ),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsNothing);
      expect(tester.getTopLeft(find.text('Camp')).dy, greaterThan(tester.getBottomLeft(find.text('Open')).dy));
      expect(find.byType(TextField), findsNothing); // three choices need no search
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      expect(picked, id);
      expect(tester.takeException(), isNull);
    }
  });

  group('an unfinished bill', () {
    for (final (name, size) in const [('phone', Size(390, 844)), ('laptop', Size(1366, 900))]) {
      Future<void> start(WidgetTester tester) async {
        await _pumpOwner(tester, size);
        await _go(tester, 'Billing');
        if (name == 'phone') {
          await _openPicker(tester);
          await tester.tap(find.text('Mens Cut'));
          await tester.pumpAndSettle();
          await _done(tester);
        } else {
          await tester.tap(find.byKey(const Key('tile_1')));
        }
        await _settle(tester);
        expect(find.byTooltip('Remove Mens Cut'), findsOneWidget);
      }

      testWidgets('is still there after another tab, on a $name', (tester) async {
        await start(tester);
        await tester.tap(find.text('History'));
        await _settle(tester);
        for (final other in ['Clients', 'Home']) {
          await _go(tester, other);
          expect(find.byTooltip('Remove Mens Cut'), findsNothing);
          await _go(tester, 'Billing');
          expect(find.byTooltip('Remove Mens Cut'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('never lands on another client, on a $name', (tester) async {
        await start(tester);
        await _go(tester, 'Clients');
        await tester.tap(find.text('Priya').first);
        await _settle(tester);
        await tester.tap(find.textContaining('New bill for'));
        await _settle(tester);
        expect(find.text('Priya'), findsOneWidget);
        expect(find.byTooltip('Remove Mens Cut'), findsNothing);
      });

      testWidgets('can be cleared, on a $name', (tester) async {
        await start(tester);
        await tester.tap(find.byKey(const Key('clearBill')));
        await _settle(tester);
        await tester.tap(find.widgetWithText(ElevatedButton, 'Clear'));
        await _settle(tester);
        expect(find.byTooltip('Remove Mens Cut'), findsNothing);
        await _go(tester, 'Clients');
        await _go(tester, 'Billing');
        expect(find.byTooltip('Remove Mens Cut'), findsNothing);
      });
    }
  });

  testWidgets('a saved bill is gone, even on tapping straight to another tab', (tester) async {
    final stub = _Stub(_data())..saves = _savedBill();
    await _pumpOwner(tester, const Size(1366, 900), stub: stub);
    await _go(tester, 'Clients');
    await tester.tap(find.text('Priya').first);
    await _settle(tester);
    await tester.tap(find.textContaining('New bill for'));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('tile_1')));
    await _settle(tester);
    await tester.tap(find.text('Create bill'));
    await _settle(tester);
    expect(find.text('Bill INV-0009 created'), findsOneWidget);
    await _go(tester, 'Clients'); // the side menu, not New bill
    await _go(tester, 'Billing');
    expect(find.text('Choose a client'), findsWidgets);
    expect(find.byTooltip('Remove Mens Cut'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an advance with no amount says so under its box', (tester) async {
    await _pumpOwner(tester, const Size(1366, 900), desk: true);
    pushAppRoute(tester.element(find.byType(EmployeeDashboard)),
        Scaffold(body: SingleChildScrollView(child: StaffAdvancesCard(employee: _stylist('e1', 'Ravi')))));
    await _settle(tester);
    await tester.tap(find.textContaining('Give advance'));
    await _settle(tester);
    await tester.tap(find.text('Save advance'));
    await _settle(tester);
    expect(find.text('Enter an amount above 0'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await tester.enterText(find.byKey(const Key('advanceAmount')), '300');
    await _settle(tester);
    expect(find.text('Enter an amount above 0'), findsNothing);
  });

  testWidgets('leaving "Bill created" for a menu page leaves an empty New Bill', (tester) async {
    final stub = _Stub(_data())..saves = _savedBill();
    await _pumpOwner(tester, const Size(1366, 900), stub: stub);
    await _go(tester, 'Clients');
    await tester.tap(find.text('Priya').first);
    await _settle(tester);
    await tester.tap(find.textContaining('New bill for'));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('tile_1')));
    await _settle(tester);
    await tester.tap(find.text('Create bill'));
    await _settle(tester);
    expect(find.text('Bill INV-0009 created'), findsOneWidget);
    await _go(tester, 'Expenses'); // swaps the page: nothing ever closes it
    expect(find.text('Bill INV-0009 created'), findsNothing);
    await _go(tester, 'Billing');
    expect(find.text('Choose a client'), findsWidgets);
    expect(find.byTooltip('Remove Mens Cut'), findsNothing);
    expect(find.text('Create bill'), findsOneWidget); // not a spinner
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(360, 740), Size(1366, 900)]) {
    testWidgets('old bills: many in a row on the day picked, at ${size.width}', (tester) async {
      final stub = _Stub(_data())..saves = _savedBill();
      await _pumpOwner(tester, size, stub: stub);
      await _go(tester, 'Billing');
      expect(find.text('Old bills'), findsNothing); // only over History
      await _go(tester, 'History');
      await tester.tap(find.text('Old bills'));
      await _settle(tester);
      await tester.tap(find.text('OK')); // yesterday is the first one offered
      await _settle(tester);
      final now = DateTime.now();
      final yesterday = DateTime(now.year, now.month, now.day - 1);
      expect(find.textContaining('Bills for ${packageDate(yesterday)}'), findsOneWidget);

      final page = find.byWidgetPredicate((w) => w is OwnerBillingTab && w.oldDay != null);
      Future<void> addOne() async {
        await tester.tap(find.descendant(of: page, matching: find.textContaining('hoose a client')).first);
        await _settle(tester);
        await tester.tap(find.text('Priya').last);
        await _settle(tester);
        if (size.width > 900) {
          await tester.tap(find.descendant(of: page, matching: find.byKey(const Key('tile_1'))));
        } else {
          await tester.tap(find.text('Add services'));
          await _settle(tester);
          await tester.tap(find.text('Mens Cut').last);
          await _settle(tester);
          await tester.tap(find.byKey(const Key('pickerDone')));
        }
        await _settle(tester);
        final create = find.descendant(of: page, matching: find.text('Create bill'));
        await tester.ensureVisible(create);
        await tester.pump();
        await tester.tap(create);
        await _settle(tester);
      }

      await addOne();
      expect(stub.oldDay, yesterday);
      expect(find.textContaining('1 added so far'), findsOneWidget);
      expect(find.text('Bill INV-0009 created'), findsNothing); // stays here
      await tester.tap(find.text('Change date'));
      await _settle(tester);
      await tester.tap(find.byIcon(Icons.chevron_left));
      await _settle(tester);
      await tester.tap(find.text('1'));
      await tester.tap(find.text('OK'));
      await _settle(tester);
      await addOne();
      expect(stub.oldDay, DateTime(yesterday.year, yesterday.month - 1, 1));
      expect(stub.reloads, 0); // once, on leaving, not per bill
      Navigator.of(tester.element(page)).pop();
      await _settle(tester);
      expect(stub.reloads, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a corrected bill closes its form, then says it was created', (tester) async {
    final bill = Bill(
      id: 'old', invoiceNumber: 'INV-0008', customerId: 'c1', branchId: 'b1', subTotal: 300, discountAmount: 0,
      taxAmount: 0, finalAmount: 300, paymentMethod: 'CASH', amountPaid: 300, status: 'COMPLETED',
      createdAt: DateTime(2026, 12, 10, 15),
      items: [BillItem(id: 'l', type: 'SERVICE', serviceId: '1', serviceName: 'Mens Cut', quantity: 1, unitPrice: 300,
          discountAmount: 0, employeeId: 'e1', calculatedCommission: 0)],
    );
    final stub = _Stub(_data())..saves = _savedBill();
    await _pumpOwner(tester, const Size(1366, 900), stub: stub);
    pushAppRoute(tester.element(find.byType(OwnerDashboard)), Scaffold(body: OwnerBillingTab(editing: bill, editReason: 'x')));
    await _settle(tester);
    await tester.tap(find.text('Save corrected bill'));
    await _settle(tester);
    expect(find.text('Bill INV-0009 created'), findsOneWidget);
    expect(find.textContaining('Saving cancels', skipOffstage: false), findsNothing);
    await tester.tap(find.byKey(const Key('billDoneNew')));
    await _settle(tester);
    expect(find.text('Bill INV-0009 created'), findsNothing);
    expect(find.byType(OwnerDashboard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('a reload read too early for a new bill or payment is noticed', () {
    Bill bill(String id, {double paid = 300, String status = 'COMPLETED'}) => Bill(
        id: id, invoiceNumber: id, customerId: 'c1', branchId: 'b1', subTotal: 300, discountAmount: 0, taxAmount: 0,
        finalAmount: 300, paymentMethod: 'UPI', amountPaid: paid, status: status, createdAt: DateTime(2026, 12, 28), items: const []);
    final loaded = _data(bills: [bill('a')]);
    expect(missedMeanwhile([bill('a')], loaded, {'a'}), isFalse);
    expect(missedMeanwhile([bill('new'), bill('a')], loaded, {'a'}), isTrue);
    // Past the 300 the app loads: old news, not a miss.
    expect(missedMeanwhile([bill('a'), bill('old')], loaded, {'a', 'old'}), isFalse);
    expect(missedMeanwhile([bill('a')], _data(bills: [bill('a', paid: 100)]), {'a'}), isTrue);
    expect(missedMeanwhile([bill('x')], loaded.copyWith(cancelledBills: [bill('x', status: 'CANCELLED')]), {'a'}), isFalse);
  });

  testWidgets('the next bill starts clean: UPI, rupees off, and asks who did it', (tester) async {
    final stub = _Stub(_data(moreStaff: [_stylist('e2', 'Meena')]))
      ..saves = Bill(
        id: 'n', invoiceNumber: 'INV-0009', customerId: 'c1', branchId: 'b1', subTotal: 300, discountAmount: 0,
        taxAmount: 0, finalAmount: 300, paymentMethod: 'PENDING', amountPaid: 0, status: 'COMPLETED',
        createdAt: DateTime.now(), items: const [],
      );
    await _pump(tester, stub._data, stub: stub, size: const Size(1366, 900), client: 'c1');
    await tester.tap(find.byKey(const Key('tile_1')));
    await tester.pumpAndSettle();
    expect(find.text('Choose who did the service'), findsOneWidget);
    await _pickStaff(tester, 'Meena');
    await tester.tap(find.text('%'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('discountValue')), '50');
    await tester.pumpAndSettle();
    expect(find.textContaining('25% is the most'), findsOneWidget);
    await tester.tap(find.text('Split or later'));
    await tester.enterText(find.byType(TextField).first, 'mens');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tile_3')), findsNothing);
    await tester.tap(find.text('Create bill'));
    await tester.pumpAndSettle();
    expect(stub.method, 'PENDING');
    Navigator.of(tester.element(find.textContaining('INV-0009').first)).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, ''); // the last search too
    await tester.tap(find.byKey(const Key('tile_1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('splitCash')), findsNothing);
    expect(find.text('Choose who did it'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('discountValue')), '50');
    await tester.pumpAndSettle();
    expect(find.text('₹50 off'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('attendance saves on each tap, and Rest present leaves a Late alone', (tester) async {
    final data = _data(moreStaff: [_stylist('e2', 'Meena'), _stylist('e3', 'Zoya')]);
    final stub = _Stub(data);
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDataProvider.overrideWith(() => stub), authControllerProvider.overrideWith(_Owner.new)],
      child: const MaterialApp(home: Scaffold(body: OwnerAttendanceTab())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mark Meena'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Late').last);
    await tester.pumpAndSettle();
    expect(stub.marked, {'e2': 'LATE'});
    await tester.tap(find.text('Rest present'));
    await tester.pumpAndSettle();
    expect(stub.marked, {'e2': 'LATE', 'e1': 'PRESENT', 'e3': 'PRESENT'});
    expect(find.textContaining('3 of 3 in'), findsOneWidget);
    expect(find.byKey(const Key('restPresent')), findsNothing);
  });

  testWidgets('the front desk keeps an unfinished bill too, and when the tablet turns', (tester) async {
    await _pumpOwner(tester, const Size(1024, 768), desk: true);
    await _go(tester, 'Billing');
    await tester.tap(find.byKey(const Key('tile_1')));
    await _settle(tester);
    await _go(tester, 'Clients');
    tester.view.physicalSize = const Size(768, 1024);
    await _settle(tester);
    await _go(tester, 'Billing');
    expect(find.byTooltip('Remove Mens Cut'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('on a tablet', () {
    const sideways = Size(1024, 768);
    final gel = InventoryItem(id: 'p', sku: 's', name: 'Hair Gel', category: 'Styling',
        price: 250, costPrice: 100, stockCount: 2, minAlertThreshold: 1);

    testWidgets('held sideways, the menu is beside the bill', (tester) async {
      await _pump(tester, _data(inventory: [gel]), size: sideways, sideMenu: 272);
      expect(find.text('Add services'), findsNothing);
      await tester.tap(find.byKey(const Key('tile_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('addProducts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tile_p')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove Mens Cut').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Remove Hair Gel').hitTestable(), findsOneWidget); // both lines in view
      expect(find.text('Create bill').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('typing a discount keeps the box and the layout', (tester) async {
      await _pump(tester, _data(), size: sideways, sideMenu: 272, client: 'c1');
      await tester.tap(find.byKey(const Key('tile_1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('discountValue')));
      await tester.tap(find.byKey(const Key('discountValue')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 380); // the keyboard
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('discountValue')), '50');
      await tester.pumpAndSettle();
      final box = tester.state<EditableTextState>(
          find.descendant(of: find.byKey(const Key('discountValue')), matching: find.byType(EditableText)));
      expect(box.widget.focusNode.hasFocus, isTrue);
      expect(find.byKey(const Key('discountValue')).hitTestable(), findsOneWidget);
      expect(find.text('Add services'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('turning it keeps the bill being made', (tester) async {
      await _pumpOwner(tester, sideways);
      await _go(tester, 'Billing');
      await tester.tap(find.byKey(const Key('tile_1')));
      await tester.pump(const Duration(seconds: 1));
      for (final size in const [Size(768, 1024), sideways]) {
        tester.view.physicalSize = size;
        await tester.pump(const Duration(seconds: 1));
        expect(find.byTooltip('Remove Mens Cut'), findsOneWidget);
      }
    });

    testWidgets('held upright, or a phone on its side, it stays one column', (tester) async {
      for (final size in const [Size(820, 1050), Size(844, 390)]) {
        await _pump(tester, _data(), size: size);
        expect(find.text('Add services'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('on a laptop', () {
    const laptop = Size(1100, 640);

    testWidgets('the menu is on the page: one tap adds a service, another removes it', (tester) async {
      await _pump(tester, _data(), size: laptop);
      expect(find.text('Add services'), findsNothing);
      await tester.tap(find.byKey(const Key('tile_1')));
      await tester.pumpAndSettle();
      expect(find.text('Mens Cut'), findsNWidgets(2)); // the card and the bill
      expect(find.text('Cash').hitTestable(), findsOneWidget); // payment stays in view
      expect(find.byTooltip('Remove Mens Cut'), findsOneWidget);
      await tester.tap(find.byKey(const Key('tile_1')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove Mens Cut'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an offer takes its money off, and its name goes on the bill', (tester) async {
      final data = _data(offers: const [Offer(id: 'o', name: 'Diwali', kind: OfferKind.amount, value: 50)]);
      final stub = _Stub(data);
      await _pump(tester, data, size: laptop, client: 'c1', stub: stub);
      expect(find.text('Diwali'), findsNothing); // nothing on the bill yet
      await tester.tap(find.byKey(const Key('tile_1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('offer_o')));
      await tester.tap(find.byKey(const Key('offer_o')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Create bill'));
      await tester.tap(find.text('Create bill'));
      await tester.pumpAndSettle();
      expect(stub.discount, 50);
      expect(stub.reason, 'Diwali');
    });

    testWidgets('an offer counts a service done twice', (tester) async {
      await _pump(tester, _data(offers: const [Offer(id: 'o', name: 'Ten', kind: OfferKind.percent, value: 10)]),
          size: laptop, client: 'c1');
      await tester.tap(find.byKey(const Key('tile_1')));
      await tester.pumpAndSettle();
      expect(find.text('Saves ₹30'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('addAgain_1')));
      await tester.tap(find.byKey(const Key('addAgain_1')));
      await tester.pumpAndSettle();
      expect(find.text('Saves ₹60'), findsOneWidget);
    });

    testWidgets('a client with package credit is marked in Choose client', (tester) async {
      await _pump(tester, _data(packages: [
        ClientPackage(id: 'p', customerId: 'c1', paidAmount: 5000, creditValue: 6000, balance: 2600,
            paymentMethod: 'UPI', expiresAt: DateTime.now().add(const Duration(days: 90))),
      ]), size: laptop);
      await tester.tap(find.text('Choose a client').first);
      await tester.pumpAndSettle();
      expect(find.text('Package ₹2,600'), findsWidgets);
      expect(tester.takeException(), isNull);
      // It drops down in place: under the card, over the bill column.
      expect(find.byType(AppDialog), findsNothing);
      expect(tester.getTopLeft(find.byType(TextField).last).dx, greaterThan(1100 - 400));
      await tester.tap(find.text('Package ₹2,600').first);
      await tester.pumpAndSettle();
      expect(find.text('9876500001'), findsOneWidget); // picked, list closed
    });

    testWidgets('one click goes from the client list to Done by, and back', (tester) async {
      await _pump(tester, _data(), size: const Size(1746, 900));
      final search = find.widgetWithText(TextField, 'Name or last 4 digits');
      await tester.tap(find.text('Client'));
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      await tester.tapAt(tester.getCenter(find.text('Done by')));
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      expect(find.text('Who did the service?'), findsOneWidget);
      await tester.tapAt(tester.getCenter(find.text('Client')));
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      expect(find.text('Who did the service?'), findsNothing);
      // Its own card just closes it.
      await tester.tapAt(tester.getCenter(find.text('Client')));
      await tester.pumpAndSettle();
      expect(search, findsNothing);
    });

    testWidgets('each list opens under its own card, not at the left', (tester) async {
      await _pump(tester, _data(), size: const Size(760, 900));
      await tester.tap(find.text('Done by'));
      await tester.pumpAndSettle();
      final title = tester.getTopLeft(find.text('Who did the service?'));
      expect(title.dx, greaterThan(380)); // the right half
      expect(title.dy, greaterThan(tester.getBottomLeft(find.text('Done by')).dy));
      await tester.tapAt(tester.getCenter(find.text('Client')));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsNothing);
      expect(tester.getTopRight(find.byType(TextField).last).dx, lessThan(380));
    });

    testWidgets('on a laptop products open beside the bill, up to the stock', (tester) async {
      final gel = InventoryItem(id: 'p', sku: 's', name: 'Hair Gel', category: 'Styling',
          price: 250, costPrice: 100, stockCount: 2, minAlertThreshold: 1);
      await _pump(tester, _data(inventory: [gel]), size: laptop);
      await tester.tap(find.byKey(const Key('addProducts')));
      await tester.pumpAndSettle();
      expect(find.text('Create bill'), findsOneWidget); // still on New Bill
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('tile_p')));
        await tester.pumpAndSettle();
      }
      expect(tester.widget<Text>(find.byKey(const Key('qty_p'))).data, '2');
      // The same search box finds products too.
      await tester.enterText(find.byType(TextField).first, 'gel');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tile_p')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the discount stays in view however long the bill is', (tester) async {
      final many = [for (var i = 0; i < 12; i++) _svc('$i', 'Cut $i', 'Cut')];
      await _pump(tester, _data(services: many), size: const Size(1746, 900),
          appointment: Appointment(id: 'a', customerId: 'c1', employeeId: 'e1', branchId: 'b1',
              startAt: DateTime(2026, 12, 18, 10), serviceIds: [for (final s in many) s.id],
              serviceNames: [for (final s in many) s.name]));
      expect(find.byKey(const Key('discountValue')).hitTestable(), findsOneWidget);
      expect(find.text('Create bill').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('split or later fits a short screen', (tester) async {
      await _pump(tester, _data(), size: laptop);
      await tester.tap(find.byKey(const Key('tile_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Split or later'));
      await tester.pumpAndSettle();
      expect(find.text('Due').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('taking a line off the bill clears its card', (tester) async {
      await _pump(tester, _data(), size: laptop);
      await tester.tap(find.byKey(const Key('tile_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove Mens Cut'));
      await tester.pumpAndSettle();
      expect(find.byIcon(PhosphorIconsFill.checkCircle), findsNothing);
    });

    testWidgets('a price on consultation must be typed, and says so', (tester) async {
      final botox = SalonService(
          id: '9', name: 'Botox', price: 0, categoryId: 'c', categoryName: 'Hair', priceVaries: true);
      await _pump(tester, _data(services: [botox]), size: laptop);
      await tester.tap(find.byKey(const Key('tile_9')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add').last);
      await tester.pumpAndSettle();
      expect(find.text('Type a price'), findsOneWidget);
    });

    testWidgets('search finds a service in any category', (tester) async {
      await _pump(tester, _data(), size: laptop);
      await tester.enterText(find.byType(TextField).first, 'facial');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tile_3')), findsOneWidget);
      expect(find.byKey(const Key('tile_1')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the new bill', () {
    testWidgets('starts as a client and an Add services button, with no menu', (tester) async {
      await _pump(tester, _data());
      expect(find.text('Add services'), findsOneWidget);
      expect(find.text('Mens Cut'), findsNothing);
      expect(find.text('Cut with Wash'), findsNothing);
      expect(find.text('Payment'), findsNothing);
    });

    testWidgets("an appointment's Start bill fills in client, stylist and services", (tester) async {
      await _pump(
        tester,
        _data(),
        appointment: Appointment(
          id: 'a1',
          customerId: 'c1',
          employeeId: 'e1',
          branchId: 'b1',
          startAt: DateTime(2026, 12, 10, 15),
          serviceIds: const ['1', '3'],
          serviceNames: const ['Mens Cut', 'Fruit Facial'],
        ),
      );
      expect(find.text('Priya'), findsOneWidget);
      expect(find.text('Ravi'), findsOneWidget);
      expect(find.text('Mens Cut'), findsOneWidget);
      expect(find.text('Fruit Facial'), findsOneWidget);
      expect(find.text('Payment'), findsOneWidget);
    });

    testWidgets('a booking split between stylists bills each line to its own', (tester) async {
      final gel = InventoryItem(
        id: 'p',
        sku: 's',
        name: 'Hair Gel',
        category: 'Styling',
        price: 250,
        costPrice: 100,
        stockCount: 2,
        minAlertThreshold: 1,
      );
      final data = _data(moreStaff: [_stylist('e2', 'Meena')], inventory: [gel]);
      final stub = _Stub(data);
      await _pump(
        tester,
        data,
        stub: stub,
        appointment: Appointment(
          id: 'a1',
          customerId: 'c1',
          employeeId: 'e1',
          branchId: 'b1',
          startAt: DateTime(2026, 12, 10, 15),
          serviceIds: const ['1', '3'],
          serviceNames: const ['Mens Cut', 'Fruit Facial'],
          serviceStaff: const {'3': 'e2'},
        ),
      );
      expect(find.text('by Ravi'), findsOneWidget);
      expect(find.text('by Meena'), findsOneWidget);
      // Share Mens Cut with Meena, then take her off - the list stays open
      // for both taps.
      await tester.tap(find.byKey(const Key('lineStaff_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Meena').last);
      await tester.pumpAndSettle();
      expect(find.text('by Ravi & Meena'), findsOneWidget);
      expect(find.text('On this service'), findsNWidgets(2));
      await tester.tap(find.text('Meena').last);
      await tester.pumpAndSettle();
      expect(find.text('On this service'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('On this service'), findsNothing);
      // A product sold by Meena.
      await tester.ensureVisible(find.byKey(const Key('addProducts')));
      await tester.tap(find.byKey(const Key('addProducts')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add').first);
      await tester.pumpAndSettle();
      await _done(tester);
      await tester.ensureVisible(find.byKey(const Key('lineStaff_p')));
      await tester.tap(find.byKey(const Key('lineStaff_p')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Meena').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Create bill').last);
      await tester.tap(find.text('Create bill').last);
      await tester.pumpAndSettle();
      expect({for (final i in stub.billed!) i.serviceId ?? i.inventoryItemId: i.employeeId}, {'1': 'e1', '3': 'e2', 'p': 'e2'});
    });

    testWidgets('editing a bill opens it as it was charged and saves a corrected one', (tester) async {
      final data = _data(moreStaff: [_stylist('e2', 'Meena')]);
      final stub = _Stub(data);
      BillItem line(String id, String staff, double price) => BillItem(
            id: 'l$id', type: 'SERVICE', serviceId: id, serviceName: 'S$id', quantity: 1, unitPrice: price,
            discountAmount: 0, employeeId: staff, calculatedCommission: 0);
      final bill = Bill(
        id: 'old', invoiceNumber: 'INV-0007', customerId: 'c1', branchId: 'b1', subTotal: 550, discountAmount: 50,
        taxAmount: 0, finalAmount: 500, paymentMethod: 'CASH', amountPaid: 500, packageAmount: 200,
        status: 'COMPLETED', createdAt: DateTime(2026, 12, 10, 15),
        // Service 9 is no longer on the menu.
        items: [line('1', 'e1', 250), line('3', 'e2', 300), line('9', 'e1', 10)],
      );
      await _pump(tester, data, stub: stub, editing: bill);
      expect(find.textContaining('Saving cancels INV-0007'), findsOneWidget);
      expect(find.textContaining('left out: S9'), findsOneWidget);
      // The package it had emptied isn't in the list, but its credit returns.
      expect(find.text('From the bill you are changing'), findsOneWidget);

      await tester.ensureVisible(find.text('Save corrected bill'));
      await tester.tap(find.text('Save corrected bill'));
      await tester.pumpAndSettle();
      expect(stub.replaced?.id, 'old');
      expect({for (final i in stub.billed!) i.serviceId: (i.employeeId, i.unitPrice)}, {'1': ('e1', 250.0), '3': ('e2', null)});
      expect((stub.method, stub.discount, stub.credit), ('CASH', 50.0, 200.0));
    });

    testWidgets('a service twice, shared by two stylists, bills each their half', (tester) async {
      final data = _data(moreStaff: [_stylist('e2', 'Meena')]);
      final stub = _Stub(data);
      await _pump(tester, data, stub: stub, client: 'c1');
      await _openPicker(tester);
      await tester.tap(find.text('Mens Cut'));
      await tester.pumpAndSettle();
      await _done(tester);
      await _pickStaff(tester, 'Ravi');
      // Rare, so tucked away: "Add again" turns into a counter.
      expect(find.byKey(const Key('qty_1')), findsNothing);
      await tester.tap(find.byKey(const Key('addAgain_1')));
      await tester.pumpAndSettle();
      expect(find.text('₹600'), findsWidgets);
      await tester.tap(find.byKey(const Key('lineStaff_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Meena').last);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('by Ravi & Meena'), findsOneWidget);

      await tester.ensureVisible(find.text('Create bill').last);
      await tester.tap(find.text('Create bill').last);
      await tester.pumpAndSettle();
      expect([for (final i in stub.billed!) (i.serviceId, i.employeeId, i.quantity, i.unitPrice)],
          [('1', 'e1', 2, 150.0), ('1', 'e2', 2, 150.0)]);
      expect(stub.billed!.first.priceOverrideReason, 'Shared by Ravi & Meena');
    });

    testWidgets('editing a shared service opens it as one line with both stylists', (tester) async {
      final data = _data(moreStaff: [_stylist('e2', 'Meena')]);
      final stub = _Stub(data);
      BillItem half(String staff) => BillItem(
            id: 'l$staff', type: 'SERVICE', serviceId: '1', serviceName: 'Mens Cut', quantity: 1, unitPrice: 150,
            discountAmount: 0, employeeId: staff, calculatedCommission: 0);
      final bill = Bill(
        id: 'old', invoiceNumber: 'INV-0008', customerId: 'c1', branchId: 'b1', subTotal: 300, discountAmount: 0,
        taxAmount: 0, finalAmount: 300, paymentMethod: 'CASH', amountPaid: 300,
        status: 'COMPLETED', createdAt: DateTime(2026, 12, 10, 15),
        items: [half('e1'), half('e2')],
      );
      await _pump(tester, data, stub: stub, editing: bill);
      expect(find.text('Mens Cut'), findsOneWidget);
      expect(find.text('by Ravi & Meena'), findsOneWidget);
      await tester.ensureVisible(find.text('Save corrected bill'));
      await tester.tap(find.text('Save corrected bill'));
      await tester.pumpAndSettle();
      expect([for (final i in stub.billed!) (i.employeeId, i.unitPrice)], [('e1', 150.0), ('e2', 150.0)]);
    });

    testWidgets('one service shows who did it', (tester) async {
      await _pump(tester, _data(moreStaff: [_stylist('e2', 'Meena')]));
      await _openPicker(tester);
      await tester.tap(find.text('Mens Cut'));
      await tester.pumpAndSettle();
      await _done(tester);
      // Not guessed when there are two to choose from.
      expect(find.text('Choose who did it'), findsOneWidget);
      await _pickStaff(tester, 'Ravi');
      expect(find.text('by Ravi'), findsOneWidget);
    });

    testWidgets('picked services show on the bill with the payment choices', (tester) async {
      await _pump(tester, _data());
      await _openPicker(tester);
      await tester.tap(find.text('Mens Cut'));
      await tester.pumpAndSettle();
      await _done(tester);
      expect(find.text('Mens Cut'), findsOneWidget);
      expect(find.text('Payment'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
    });

    testWidgets('a line can be taken off the bill', (tester) async {
      await _pump(tester, _data());
      await _openPicker(tester);
      await tester.tap(find.text('Mens Cut'));
      await tester.pumpAndSettle();
      await _done(tester);
      await tester.tap(find.byTooltip('Remove Mens Cut'));
      await tester.pumpAndSettle();
      expect(find.text('Mens Cut'), findsNothing);
      expect(find.text('Payment'), findsNothing);
    });

    testWidgets('leaving by the back arrow keeps what was picked', (tester) async {
      await _pump(tester, _data());
      await _openPicker(tester);
      await tester.tap(find.text('Mens Cut'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Mens Cut'), findsOneWidget);
    });

    testWidgets('a discount can be set to an exact percent', (tester) async {
      await _pump(tester, _data());
      await _openPicker(tester);
      await tester.tap(find.text('Mens Cut'));
      await tester.pumpAndSettle();
      await _done(tester);
      await tester.ensureVisible(find.text('%'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('%'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('discountValue')), '10');
      await tester.pumpAndSettle();
      expect(find.textContaining('10% (₹30 off)'), findsOneWidget);
      // Over 25% is capped at 25, as before.
      await tester.enterText(find.byKey(const Key('discountValue')), '40');
      await tester.pumpAndSettle();
      expect(find.textContaining('25% is the most ('), findsOneWidget);
    });
  });

  group('the totals', () {
    Future<void> billWithCut(WidgetTester tester) async {
      await _pump(tester, _data(), size: const Size(390, 1400), client: 'c1');
      await _openPicker(tester);
      await tester.tap(find.text('Mens Cut'));
      await tester.pumpAndSettle();
      await _done(tester);
    }

    testWidgets('come last, after payment and discount', (tester) async {
      await billWithCut(tester);
      expect(
        tester.getTopLeft(find.text('Total')).dy,
        greaterThan(tester.getTopLeft(find.text('Discount')).dy),
      );
    });

    testWidgets('with GST on, the tax shows as CGST and SGST', (tester) async {
      await _pump(tester, _data(gst: true), size: const Size(390, 1400), client: 'c1');
      await _openPicker(tester);
      await tester.tap(find.text('Mens Cut'));
      await tester.pumpAndSettle();
      await _done(tester);
      // ₹300 at 18%: ₹54 tax, as ₹27 + ₹27.
      expect(find.text('GST 18% (CGST 9% + SGST 9%)'), findsOneWidget);
      expect(find.text('₹54'), findsOneWidget);
    });

    testWidgets('an ordinary bill has nothing to split', (tester) async {
      await billWithCut(tester);
      expect(find.text('Paying now'), findsNothing);
      expect(find.text('Due'), findsNothing);
    });

    testWidgets('pay later with nothing typed owes the whole bill', (tester) async {
      await billWithCut(tester);
      await tester.tap(find.text('Split or later'));
      await tester.pumpAndSettle();
      expect(find.text('Paying now'), findsOneWidget);
      expect(find.text('Due'), findsOneWidget);
      expect(find.text('₹300'), findsWidgets);
    });

    testWidgets('part payment splits the total, and the bottom bar follows', (tester) async {
      await billWithCut(tester);
      await tester.tap(find.text('Split or later'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('splitCash')), '100');
      await tester.pumpAndSettle();
      expect(find.text('Due'), findsOneWidget);
      expect(find.text('₹100'), findsWidgets);
      expect(find.text('₹200'), findsOneWidget);
    });

    testWidgets('cash and UPI together can pay the whole bill', (tester) async {
      await billWithCut(tester);
      await tester.tap(find.text('Split or later'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('splitCash')), '200');
      await tester.enterText(find.byKey(const Key('splitUpi')), '100');
      await tester.pumpAndSettle();
      expect(find.text('Paid in full'), findsOneWidget);
      expect(find.text('Due'), findsNothing);
    });

    testWidgets('cash and UPI can leave some owed', (tester) async {
      await billWithCut(tester);
      await tester.tap(find.text('Split or later'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('splitCash')), '100');
      await tester.enterText(find.byKey(const Key('splitUpi')), '50');
      await tester.pumpAndSettle();
      expect(find.text('₹150 due - collect it later from Dues'), findsOneWidget);
    });

    testWidgets('typing more than the bill pays it all, owing nothing', (tester) async {
      await billWithCut(tester);
      await tester.tap(find.text('Split or later'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('splitCash')), '999');
      await tester.pumpAndSettle();
      expect(find.text('Due'), findsNothing);
    });
  });

  group('the pick screen', () {
    testWidgets('categories run down the side in menu order', (tester) async {
      await _pump(tester, _data());
      await _openPicker(tester);
      expect(find.text('Facial'), findsOneWidget);
      expect(find.text('Threading'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Facial')).dy,
        lessThan(tester.getTopLeft(find.text('Threading')).dy),
      );
    });

    testWidgets('it opens on the first category, and a tap changes it', (tester) async {
      await _pump(tester, _data());
      await _openPicker(tester);
      expect(find.text('Mens Cut'), findsOneWidget);
      await tester.tap(find.text('Facial'));
      await tester.pumpAndSettle();
      expect(find.text('Fruit Facial'), findsOneWidget);
      expect(find.text('Mens Cut'), findsNothing);
    });

    testWidgets('Popular leads once the salon has bills', (tester) async {
      final bill = Bill(
        id: 'b',
        invoiceNumber: 'INV',
        customerId: 'c1',
        branchId: 'b1',
        subTotal: 0,
        discountAmount: 0,
        taxAmount: 0,
        finalAmount: 0,
        paymentMethod: 'UPI',
        status: 'COMPLETED',
        items: [
          BillItem(
            id: 'i',
            type: 'SERVICE',
            serviceId: '3',
            quantity: 1,
            unitPrice: 0,
            discountAmount: 0,
            employeeId: 'e',
            calculatedCommission: 0,
          ),
        ],
      );
      await _pump(tester, _data(bills: [bill]));
      await _openPicker(tester);
      expect(find.text('Popular'), findsOneWidget);
      expect(find.text('Fruit Facial'), findsOneWidget);
    });

    testWidgets('a popular service goes on the bill in one tap and leaves the row', (tester) async {
      final bill = Bill(
        id: 'b',
        invoiceNumber: 'INV',
        customerId: 'c1',
        branchId: 'b1',
        subTotal: 0,
        discountAmount: 0,
        taxAmount: 0,
        finalAmount: 0,
        paymentMethod: 'UPI',
        status: 'COMPLETED',
        items: [
          BillItem(id: 'i', type: 'SERVICE', serviceId: '3', quantity: 1, unitPrice: 0, discountAmount: 0, employeeId: 'e', calculatedCommission: 0),
        ],
      );
      await _pump(tester, _data(bills: [bill]));
      // On New Bill itself - no picker opened.
      expect(find.byKey(const Key('popularServices')), findsOneWidget);
      await tester.tap(find.byKey(const Key('popular_3')));
      await tester.pumpAndSettle();
      // The bill line only: a picked service leaves the Popular row.
      expect(find.text('Fruit Facial'), findsOneWidget);
      expect(find.byKey(const Key('popular_3')), findsNothing);
    });

    testWidgets('no popular bar before the salon has bills', (tester) async {
      await _pump(tester, _data());
      expect(find.byKey(const Key('popularServices')), findsNothing);
    });

    testWidgets('a picked service counts on its category', (tester) async {
      await _pump(tester, _data());
      await _openPicker(tester);
      await tester.tap(find.text('Mens Cut'));
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Done · 1 selected'), findsOneWidget);
    });

    testWidgets('Gents hides Ladies services and keeps ones for both', (tester) async {
      await _pump(tester, _data());
      await _openPicker(tester);
      await tester.tap(find.text('Gents').first);
      await tester.pumpAndSettle();
      expect(find.text('Facial'), findsOneWidget);
      expect(find.text('Threading'), findsNothing);
    });

    testWidgets('searching lists matches across categories', (tester) async {
      await _pump(tester, _data());
      await _openPicker(tester);
      await tester.enterText(find.byType(TextField).first, 'eyebrow');
      await tester.pumpAndSettle();
      expect(find.text('Eyebrow'), findsOneWidget);
      expect(find.text('Facial'), findsNothing);
    });

    testWidgets('services saved before categories still show', (tester) async {
      final old = SalonService(id: '9', name: 'Old Service', price: 100, categoryId: '');
      await _pump(tester, _data(services: [old]));
      await _openPicker(tester);
      expect(find.text('Old Service'), findsOneWidget);
    });

    testWidgets('products have their own place', (tester) async {
      final gel = InventoryItem(
        id: 'p',
        sku: 's',
        name: 'Hair Gel',
        category: 'Styling',
        price: 250,
        costPrice: 100,
        stockCount: 10,
        minAlertThreshold: 2,
      );
      await _pump(tester, _data(inventory: [gel]));
      // The services picker never mixes products in.
      await _openPicker(tester);
      expect(find.text('Hair Gel'), findsNothing);
      await _done(tester);
      // Products have their own button and their own list.
      await tester.tap(find.byKey(const Key('addProducts')));
      await tester.pumpAndSettle();
      expect(find.text('Add products'), findsWidgets);
      expect(find.text('Hair Gel'), findsOneWidget);
      expect(find.text('Mens Cut'), findsNothing);
    });

    testWidgets('a product on the bill has - and + for its quantity, up to the stock', (tester) async {
      final gel = InventoryItem(
        id: 'p',
        sku: 's',
        name: 'Hair Gel',
        category: 'Styling',
        price: 250,
        costPrice: 100,
        stockCount: 2,
        minAlertThreshold: 1,
      );
      await _pump(tester, _data(inventory: [gel]), size: const Size(320, 640));
      await tester.tap(find.byKey(const Key('addProducts')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add').first);
      await tester.pumpAndSettle();
      await _done(tester);
      Text qty() => tester.widget<Text>(find.byKey(const Key('qty_p')));
      IconButton btn(String k) => tester.widget<IconButton>(find.byKey(Key(k)));
      expect(qty().data, '1');
      expect(btn('qtyLess_p').onPressed, isNull); // the x removes the line
      await tester.tap(find.byKey(const Key('qtyMore_p')));
      await tester.pumpAndSettle();
      expect(qty().data, '2');
      expect(find.text('₹500'), findsWidgets);
      expect(btn('qtyMore_p').onPressed, isNull); // only 2 in stock
      await tester.tap(find.byKey(const Key('qtyLess_p')));
      await tester.pumpAndSettle();
      expect(qty().data, '1');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the pencil sets a price for this bill only', (tester) async {
      final gel = InventoryItem(
        id: 'p',
        sku: 's',
        name: 'Hair Gel',
        category: 'Styling',
        price: 250,
        costPrice: 100,
        stockCount: 2,
        minAlertThreshold: 1,
      );
      await _pump(tester, _data(inventory: [gel]), size: const Size(320, 640));
      await tester.tap(find.byKey(const Key('addProducts')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add').first);
      await tester.pumpAndSettle();
      await _done(tester);
      await tester.tap(find.byTooltip('Change price of Hair Gel for this bill'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Price (₹)'), '200');
      await tester.tap(find.text('Save price'));
      await tester.pumpAndSettle();
      expect(find.text("Usually ₹250 - Client's rate"), findsOneWidget);
      expect(find.text('× ₹200'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('long category names fit a small phone', (tester) async {
      await _pump(
        tester,
        _data(services: [_svc('1', 'Full Arms', 'Flavoured Waxing / Tan Remover')]),
        size: const Size(320, 640),
      );
      await _openPicker(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('prices settled on the bill', () {
    final tiers = SalonService(
      id: 'h',
      name: 'O3+',
      price: 2900,
      categoryId: 'c',
      categoryName: 'Hydra Facial',
      priceVaries: true,
      priceOptions: const [2900, 3400, 3900],
    );

    testWidgets('the list shows the range until a price is picked', (tester) async {
      await _pump(tester, _data(services: [tiers]));
      await _openPicker(tester);
      expect(find.text('₹2,900 - ₹3,900'), findsOneWidget);
      await tester.tap(find.text('O3+'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('₹3,400'));
      await tester.pumpAndSettle();
      expect(find.text('₹2,900 - ₹3,900'), findsNothing);
      expect(find.text('₹3,400'), findsWidgets);
    });

    testWidgets('a named price is tapped by its name and shows on the line', (tester) async {
      final colour = SalonService(
        id: 'h',
        name: 'Hair Colour',
        price: 2000,
        categoryId: 'c',
        categoryName: 'Colour',
        priceVaries: true,
        priceOptions: const [2000, 3000],
        priceNames: const ['Shoulder length', 'Waist length'],
      );
      await _pump(tester, _data(services: [colour]));
      await _openPicker(tester);
      await tester.tap(find.text('Hair Colour'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Waist length'));
      await tester.pumpAndSettle();
      await _done(tester);
      expect(find.text('Waist length'), findsOneWidget);
      expect(find.text('₹3,000'), findsWidgets);
    });

    testWidgets('backing out leaves the service off the bill', (tester) async {
      await _pump(tester, _data(services: [tiers]));
      await _openPicker(tester);
      await tester.tap(find.text('O3+'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('any amount can be typed', (tester) async {
      await _pump(tester, _data(services: [tiers]));
      await _openPicker(tester);
      await tester.tap(find.text('O3+'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Other price (₹)'), '3650');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add'));
      await tester.pumpAndSettle();
      expect(find.text('₹3,650'), findsWidgets);
    });
  });

  group('package credit on a bill', () {
    final cut = _svc('k', 'Haircut', 'Facial', price: 1000);
    ClientPackage credit(double balance, {DateTime? expires}) => ClientPackage(
          id: 'p',
          customerId: 'c1',
          paidAmount: 5000,
          creditValue: 6000,
          balance: balance,
          paymentMethod: 'UPI',
          expiresAt: expires ?? DateTime.now().add(const Duration(days: 30)),
        );

    Future<void> addCut(WidgetTester tester) async {
      await _openPicker(tester);
      await tester.tap(find.text('Haircut'));
      await tester.pumpAndSettle();
      await _done(tester);
    }

    testWidgets('a client with no package sees no credit', (tester) async {
      await _pump(tester, _data(services: [cut]), client: 'c1');
      expect(find.textContaining('package credit'), findsNothing);
    });

    testWidgets('credit covering the bill leaves nothing to choose', (tester) async {
      await _pump(tester, _data(services: [cut], packages: [credit(6000)]), client: 'c1');
      await addCut(tester);
      expect(find.text('₹6,000 package credit'), findsOneWidget);
      expect(find.text('Paid from package'), findsOneWidget);
      expect(find.text('-₹1,000'), findsOneWidget);
      expect(find.text('₹0'), findsWidgets);
      expect(find.text('Payment'), findsNothing);
    });

    testWidgets('credit short of the bill leaves the rest to pay', (tester) async {
      await _pump(tester, _data(services: [cut], packages: [credit(400)]), client: 'c1');
      await addCut(tester);
      expect(find.text('-₹400'), findsOneWidget);
      expect(find.text('₹600'), findsWidgets);
      expect(find.text('Payment'), findsOneWidget);
    });

    testWidgets('credit can be switched off for a bill', (tester) async {
      await _pump(tester, _data(services: [cut], packages: [credit(6000)]), client: 'c1');
      await addCut(tester);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Paid from package'), findsNothing);
      expect(find.text('Payment'), findsOneWidget);
    });

    testWidgets('expired credit is not offered', (tester) async {
      final old = credit(6000, expires: DateTime.now().subtract(const Duration(days: 1)));
      await _pump(tester, _data(services: [cut], packages: [old]), client: 'c1');
      expect(find.textContaining('package credit'), findsNothing);
    });
  });

  group('the branch on History', () {
    Bill bill(String id, String client, String branch, double amount) => Bill(
          id: id,
          invoiceNumber: 'INV-$id',
          customerId: 'c1',
          customerName: client,
          branchId: branch,
          subTotal: amount,
          discountAmount: 0,
          taxAmount: 0,
          finalAmount: amount,
          paymentMethod: 'UPI',
          amountPaid: amount,
          status: 'COMPLETED',
          createdAt: DateTime.now(),
          items: const [],
        );
    final bills = [bill('1', 'Main Client', 'b1', 500), bill('2', 'Camp Client', 'b2', 200)];

    Future<void> openHistory(WidgetTester tester, AppData data) async {
      await _pump(tester, data);
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
    }

    Future<void> pick(WidgetTester tester, String from, String to) async {
      await tester.tap(find.text(from));
      await tester.pumpAndSettle();
      await tester.tap(find.text(to).last);
      await tester.pumpAndSettle();
    }

    testWidgets('starts on all branches', (tester) async {
      await openHistory(tester, _data(bills: bills));
      expect(find.text('All branches'), findsOneWidget);
      expect(find.text('Main Client'), findsOneWidget);
      expect(find.text('Camp Client'), findsOneWidget);
      expect(find.text('₹700'), findsOneWidget);
    });

    testWidgets('choosing a branch narrows the bills and the money', (tester) async {
      await openHistory(tester, _data(bills: bills));
      await pick(tester, 'All branches', 'Camp');
      expect(find.text('Camp Client'), findsOneWidget);
      expect(find.text('Main Client'), findsNothing);
      expect(find.text('₹700'), findsNothing);
    });

    testWidgets('All branches brings everything back', (tester) async {
      await openHistory(tester, _data(bills: bills));
      await pick(tester, 'All branches', 'Camp');
      await pick(tester, 'Camp', 'All branches');
      expect(find.text('Main Client'), findsOneWidget);
    });

    testWidgets('browsing History leaves the new bill on its own branch', (tester) async {
      await openHistory(tester, _data(bills: bills));
      await pick(tester, 'All branches', 'Camp');
      await tester.tap(find.text('New Bill'));
      await tester.pumpAndSettle();
      expect(find.text('Main Branch'), findsOneWidget);
    });

    testWidgets('one branch needs no filter', (tester) async {
      await openHistory(tester, _data(branches: [_branch('b1', 'Main Branch')], bills: bills));
      expect(find.text('All branches'), findsNothing);
    });
  });

  group('the branch switch', () {
    testWidgets('is in the header and picks the bill\'s branch', (tester) async {
      await _pump(tester, _data());
      expect(find.text('Branch:'), findsNothing);
      expect(find.text('Main Branch'), findsOneWidget);
      await tester.tap(find.text('Main Branch'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Camp'));
      await tester.pumpAndSettle();
      expect(find.text('Camp'), findsOneWidget);
      expect(find.text('Main Branch'), findsNothing);
    });

    testWidgets('offers only that branch\'s people, and asks again on a change', (tester) async {
      Future<void> look(List<String> there, List<String> gone) async {
        await tester.tap(find.text('Done by'));
        await tester.pumpAndSettle();
        for (final n in there) {
          expect(find.text(n), findsWidgets);
        }
        for (final n in gone) {
          expect(find.text(n), findsNothing);
        }
      }

      await _pump(
          tester,
          _data(moreStaff: [
            _stylist('e2', 'Meena'),
            _stylist('e3', 'Kiran', branch: 'b2'),
            _stylist('e4', 'Tara', branch: 'b2'),
            _stylist('e5', 'Nobranch', branch: ''),
          ]));
      await look(['Ravi', 'Meena', 'Nobranch'], ['Kiran', 'Tara']);
      await tester.tap(find.text('Ravi').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Main Branch'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Camp'));
      await tester.pumpAndSettle();
      expect(find.text('Choose who did it'), findsOneWidget);
      await look(['Kiran', 'Tara', 'Nobranch'], ['Ravi', 'Meena']);
    });

    testWidgets('a branch with no team of its own offers everyone', (tester) async {
      await _pump(tester, _data(moreStaff: [_stylist('e2', 'Meena')]));
      await tester.tap(find.text('Main Branch'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Camp'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done by'));
      await tester.pumpAndSettle();
      expect(find.text('Meena'), findsWidgets);
      expect(find.text('Ravi'), findsWidgets);
    });

    testWidgets('one branch needs no switch', (tester) async {
      await _pump(tester, _data(branches: [_branch('b1', 'Main Branch')]));
      expect(find.text('Main Branch'), findsNothing);
    });

    testWidgets('a long branch name fits a small phone', (tester) async {
      await _pump(
        tester,
        _data(branches: [_branch('b1', 'Vishram Bagh Main Road Branch'), _branch('b2', 'Camp')]),
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the Basic plan', () {
    final basic = SalonPlan.basic();
    BillItem cut(String staff) => BillItem(
        id: 'l', type: 'SERVICE', serviceId: '1', serviceName: 'Mens Cut', quantity: 1, unitPrice: 300,
        discountAmount: 0, employeeId: staff, employeeName: 'Ravi', calculatedCommission: 0);
    Bill walkIn({String method = 'CASH'}) => Bill(
        id: method == 'CASH' ? 'w' : 'w2', invoiceNumber: 'INV-0009', customerId: '', customerName: kWalkInName, branchId: 'b1', subTotal: 300,
        discountAmount: 0, taxAmount: 0, finalAmount: 300, paymentMethod: method, amountPaid: 300,
        status: 'COMPLETED', createdAt: DateTime.now(), items: [cut('e1')]);

    Future<void> save(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Save bill'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save bill'), warnIfMissed: false);
      await _settle(tester);
    }

    Future<void> tap(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(Key(key)));
      await _settle(tester);
    }

    Bill saved() => Bill(
        id: 'n', invoiceNumber: 'INV-0010', customerId: '', customerName: kWalkInName, branchId: 'b1', subTotal: 200,
        discountAmount: 0, taxAmount: 0, finalAmount: 200, paymentMethod: 'CASH', amountPaid: 200,
        status: 'COMPLETED', createdAt: DateTime.now(), items: [cut('e2')]);

    for (final size in const [Size(320, 640), Size(390, 844), Size(844, 390), Size(768, 1024), Size(1024, 700), Size(1366, 768)]) {
      testWidgets('the simple till bills in four taps at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        final data = _data(plan: basic, moreStaff: [_stylist('e2', 'Meena')]);
        final stub = _Stub(data)..saves = saved();
        await _pump(tester, data, stub: stub, size: size);
        expect(find.text('Discount'), findsNothing);
        await tester.ensureVisible(find.byKey(const Key('tillStaff_e2')));
        await tap(tester, 'tillStaff_e2');
        await tester.scrollUntilVisible(find.byKey(const Key('till_1')), 80,
            scrollable: find.ancestor(of: find.byKey(const Key('tillSearch')), matching: find.byType(Scrollable)).last);
        await tester.ensureVisible(find.byKey(const Key('till_1')));
        await tester.pumpAndSettle();
        await tap(tester, 'till_1');
        expect(find.textContaining('On the bill (1)', skipOffstage: false), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('tillPay_CASH'), skipOffstage: false));
        await tester.pumpAndSettle();
        await tap(tester, 'tillPay_CASH');
        await tester.ensureVisible(find.text('Save bill'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save bill'));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        final line = stub.billed!.single;
        expect((line.serviceId, line.employeeId, stub.method, stub.client, stub.discount), ('1', 'e2', 'CASH', '', 0));
      });
    }

    for (final size in const [Size(320, 640), Size(390, 844)]) {
      testWidgets('on a phone the services stay in view with a bill open at ${size.width.toInt()}', (tester) async {
        final data = _data(
          plan: basic,
          moreStaff: [_stylist('e2', 'Meena Rao'), _stylist('e3', 'Meena Shah'), _stylist('e4', 'Asha Patil'), _stylist('e5', 'Neha')],
          services: [for (var i = 1; i <= 9; i++) _svc('$i', 'Service $i', 'Cut')],
        );
        await _pump(tester, data, stub: _Stub(data), size: size);
        // A first name is enough unless two people share it.
        expect(find.text('Asha'), findsOneWidget);
        expect(find.text('Meena Rao'), findsOneWidget);
        expect(find.text('Meena Shah'), findsOneWidget);
        // Four people fit one row, even on the smallest phone.
        expect(tester.getTopLeft(find.byKey(const Key('tillStaff_e4'))).dy, tester.getTopLeft(find.byKey(const Key('tillStaff_e2'))).dy);
        await tap(tester, 'tillStaff_e4');
        await tester.ensureVisible(find.byKey(const Key('till_1')));
        await tester.pumpAndSettle();
        await tap(tester, 'till_1');
        final bar = tester.getRect(find.byKey(const Key('tillLines')));
        expect(size.height - bar.top, lessThan(140));
        expect(find.byKey(const Key('tillBarTotal')), findsOneWidget);
        expect(find.byKey(const Key('tillPay_CASH')), findsOneWidget);
        expect(find.byKey(const Key('lineStaff_1'), skipOffstage: false), findsNothing);
        // So a second one needs no closing or scrolling back.
        await tap(tester, 'till_2');
        expect(find.text('On the bill (2)'), findsOneWidget);
        await tap(tester, 'till_3');
        await tap(tester, 'tillLines');
        // The first line leads, not the last.
        final first = tester.getRect(find.byTooltip('Remove Service 1'));
        expect(first.top, greaterThanOrEqualTo(tester.getRect(find.byKey(const Key('tillBill'))).top));
        expect(first.bottom, lessThanOrEqualTo(tester.getRect(find.byKey(const Key('tillBill'))).bottom));
        expect(tester.getRect(find.text('Save bill')).bottom, lessThan(size.height));
        if (size.height > 800) expect(find.byTooltip('Remove Service 3').hitTestable(), findsOneWidget);
        expect(find.byKey(const Key('lineStaff_1'), skipOffstage: false), findsOneWidget);
        expect(find.byKey(const Key('tillDiscount'), skipOffstage: false), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('who did it can be picked inside the open bill', (tester) async {
      final data = _data(plan: basic, moreStaff: [_stylist('e2', 'Meena')]);
      await _pump(tester, data, stub: _Stub(data), size: const Size(375, 812));
      await tap(tester, 'till_1');
      await tap(tester, 'tillLines');
      await tap(tester, 'billStaff_e2');
      expect(find.byKey(const Key('billStaff_e2')), findsNothing);
      expect(find.text('by Meena'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('after a bill, who did it and how it was paid are asked again', (tester) async {
      final data = _data(plan: basic, moreStaff: [_stylist('e2', 'Meena')]);
      final stub = _Stub(data)..saves = saved();
      await _pump(tester, data, stub: stub);
      await tap(tester, 'tillStaff_e2');
      await tap(tester, 'till_1');
      // Nor is how it was paid guessed: cash would go in as UPI.
      expect(find.text('Choose Cash or UPI'), findsOneWidget);
      await tester.tap(find.text('Save bill'), warnIfMissed: false);
      await _settle(tester);
      expect(stub.billed, isNull);
      await tap(tester, 'tillPay_CASH');
      await tester.tap(find.text('Save bill'));
      await _settle(tester);
      expect(stub.method, 'CASH');
      Navigator.of(tester.element(find.textContaining('INV-0010').first)).pop();
      await _settle(tester);
      stub.billed = null;
      await tap(tester, 'till_1');
      expect(find.text('Choose who did the service'), findsOneWidget);
      await tap(tester, 'tillStaff_e2');
      expect(find.text('Choose Cash or UPI'), findsOneWidget);
      await tester.tap(find.text('Save bill'), warnIfMissed: false);
      await _settle(tester);
      expect(stub.billed, isNull);
    });

    testWidgets('the simple till searches, sorts and takes a service off again', (tester) async {
      SalonService at(String id, String name, double price) => SalonService(
          id: id, categoryId: 'c', categoryName: 'Hair', name: name, price: price);
      await _pump(tester, _data(plan: basic, services: [at('1', 'Colour', 900), at('2', 'Trim', 100), at('3', 'Spa', 500)]));
      List<String> order() {
        final ids = ['1', '2', '3'];
        Offset where(String id) => tester.getTopLeft(find.byKey(Key('till_$id')));
        ids.sort((a, b) => where(a).dy != where(b).dy
            ? where(a).dy.compareTo(where(b).dy)
            : where(a).dx.compareTo(where(b).dx));
        return ids;
      }

      Future<void> sort(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      expect(order(), ['1', '3', '2']);
      await sort('A–Z');
      expect(order(), ['2', '3', '1']);
      await sort('Z–A');
      expect(order(), ['2', '3', '1']);
      expect(find.text('Lowest price'), findsOneWidget);
      await sort('Lowest price');
      expect(order(), ['1', '3', '2']);
      await tester.enterText(find.byKey(const Key('tillSearch')), 'tirm');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('till_2')), findsOneWidget);
      expect(find.byKey(const Key('till_1')), findsNothing);
      await tap(tester, 'till_2');
      await tap(tester, 'tillLines'); // a phone keeps the bill small until asked
      await tester.tap(find.byTooltip('Remove Trim'));
      await tester.pumpAndSettle();
      expect(find.text('Save bill'), findsNothing);
    });

    for (final size in const [Size(320, 640), Size(390, 844), Size(768, 1024), Size(1366, 768)]) {
      testWidgets('Gents and Ladies narrow the menu at ${size.width.toInt()}', (tester) async {
        final menu = [
          _svc('1', 'Mens Cut', 'Cut', audience: 'GENTS'),
          _svc('2', 'Ladies Cut', 'Cut', audience: 'LADIES'),
          _svc('3', 'Head Massage', 'Spa'),
        ];
        await _pump(tester, _data(plan: basic, services: menu), size: size);
        Future<List<String>> seen(String side) async {
          await tester.tap(find.descendant(of: find.byKey(const Key('tillSide')), matching: find.text(side)));
          await tester.pumpAndSettle();
          return [
            for (final id in ['1', '2', '3'])
              if (find.byKey(Key('till_$id'), skipOffstage: false).evaluate().isNotEmpty) id,
          ];
        }

        expect(await seen('Gents'), ['1', '3']); // untagged is for both
        expect(await seen('Ladies'), ['2', '3']);
        expect(await seen('All'), ['1', '2', '3']);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Popular on one side keeps the services meant for both', (tester) async {
      final menu = [
        _svc('1', 'Mens Cut', 'Cut'), // billed, for both
        for (var i = 2; i < 40; i++) _svc('$i', 'Service $i', 'Facial', audience: i.isEven ? 'GENTS' : 'LADIES'),
      ];
      await _pump(tester, _data(plan: basic, services: menu, bills: [walkIn()]));
      await tester.tap(find.descendant(of: find.byKey(const Key('tillSide')), matching: find.text('Ladies')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('till_1')), findsOneWidget);
      await tap(tester, 'tillCategory');
      await tester.tap(find.text('Facial').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('till_11')), findsOneWidget); // first two, A to Z
      expect(find.byKey(const Key('till_10')), findsNothing);
    });

    testWidgets('a menu with no sides has no Gents / Ladies choice', (tester) async {
      await _pump(tester, _data(plan: basic, services: [_svc('1', 'Mens Cut', 'Cut')]));
      expect(find.byKey(const Key('till_1')), findsOneWidget);
      expect(find.byKey(const Key('tillSide')), findsNothing);
    });

    for (final size in const [Size(320, 640), Size(768, 1024), Size(1366, 768)]) {
      testWidgets('a long menu shows the popular ones, then one category at ${size.width.toInt()}', (tester) async {
        final long = [
          _svc('1', 'Mens Cut', 'Cut'),
          for (var i = 2; i < 40; i++) _svc('$i', 'Service $i', i.isEven ? 'Facial' : 'Waxing'),
        ];
        await _pump(tester, _data(plan: basic, services: long, bills: [walkIn()]), size: size);
        expect(find.byKey(const Key('till_1')), findsOneWidget);
        expect(find.byKey(const Key('till_10')), findsNothing);
        await tap(tester, 'tillCategory');
        await tester.tap(find.text('Facial').last);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('till_1')), findsNothing);
        expect(find.byKey(const Key('till_10')), findsOneWidget);
        expect(find.byKey(const Key('till_11')), findsNothing);
        await tester.tap(find.text('Popular'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('till_1')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final size in const [Size(320, 640), Size(390, 844), Size(844, 390), Size(768, 1024), Size(1366, 768)]) {
      testWidgets('a service is shared, repeated and repriced on its own line at ${size.width.toInt()}', (tester) async {
        final data = _data(plan: basic, moreStaff: [_stylist('e2', 'Meena')]);
        final stub = _Stub(data)..saves = saved();
        await _pump(tester, data, stub: stub, size: size);
        Future<void> reach(String key) async {
          await tester.ensureVisible(find.byKey(Key(key), skipOffstage: false));
          await tester.pumpAndSettle();
          await tap(tester, key);
          await tester.pumpAndSettle();
        }

        await reach('tillStaff_e2');
        await tester.scrollUntilVisible(find.byKey(const Key('till_1')), 80,
            scrollable: find.ancestor(of: find.byKey(const Key('tillSearch')), matching: find.byType(Scrollable)).last);
        await reach('till_1');
        // A short phone keeps the lines shut until asked.
        if (find.byKey(const Key('lineStaff_1'), skipOffstage: false).evaluate().isEmpty) await reach('tillLines');
        expect(find.text('by Meena', skipOffstage: false), findsOneWidget);
        expect(find.text('More options'), findsNothing);
        await reach('addAgain_1');
        await reach('lineStaff_1');
        await tester.tap(find.text('Ravi').last);
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
        expect(find.text('by Meena & Ravi', skipOffstage: false), findsOneWidget);
        await reach('tillPay_UPI');
        expect(tester.takeException(), isNull);
        await save(tester);
        expect([for (final i in stub.billed!) (i.employeeId, i.quantity)], [('e2', 2), ('e1', 2)]);
      });

      testWidgets('a discount, a part payment and its client fit the till at ${size.width.toInt()}', (tester) async {
        final data = _data(plan: basic);
        final stub = _Stub(data)..saves = saved();
        await _pump(tester, data, stub: stub, size: size);
        Future<void> reach(String key) async {
          await tester.ensureVisible(find.byKey(Key(key), skipOffstage: false));
          await tester.pumpAndSettle();
          await tap(tester, key);
          await tester.pumpAndSettle();
        }

        await tester.scrollUntilVisible(find.byKey(const Key('till_1')), 80,
            scrollable: find.ancestor(of: find.byKey(const Key('tillSearch')), matching: find.byType(Scrollable)).last);
        await reach('till_1');
        if (find.byKey(const Key('tillDiscount'), skipOffstage: false).evaluate().isEmpty) await reach('tillLines');
        expect(find.text('Add a client', skipOffstage: false), findsNothing);
        await reach('tillDiscount');
        await tester.ensureVisible(find.byKey(const Key('discountValue')));
        await tester.pumpAndSettle();
        // The box keeps its keyboard: opening one must not rebuild it.
        await tester.tap(find.byKey(const Key('discountValue')));
        tester.view.viewInsets = FakeViewPadding(bottom: 150 * tester.view.devicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(tester.widget<EditableText>(find.descendant(of: find.byKey(const Key('discountValue')), matching: find.byType(EditableText))).focusNode.hasFocus, isTrue);
        tester.testTextInput.enterText('50');
        await tester.pumpAndSettle();
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await reach('tillLater');
        // Money left due is due from someone, so the client is asked for.
        expect(find.textContaining('who the money is due from', skipOffstage: false), findsOneWidget);
        expect(find.text('Choose a client', skipOffstage: false), findsOneWidget);
        await save(tester);
        expect(stub.billed, isNull);
        await reach('tillPay_CASH');
        await save(tester);
        expect((stub.method, stub.discount, stub.client), ('CASH', 50, ''));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Staff work adds up today and this week, cash and UPI apart', (tester) async {
      await _pumpOwner(tester, const Size(320, 640), stub: _Stub(_data(plan: basic, bills: [walkIn(), walkIn(method: 'UPI')])));
      await _openStaffWork(tester);
      expect(find.textContaining('Cash ₹300 · UPI ₹300'), findsOneWidget);
      await tester.tap(find.byKey(const Key('work1')));
      await tester.pumpAndSettle();
      expect(find.text("This week's takings"), findsOneWidget);
      expect(find.text('₹600'), findsWidgets);
      expect(find.textContaining('2 bills · Cash ₹300 · UPI ₹300'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('End of day is in the menu, less the expenses', (tester) async {
      final now = DateTime.now();
      Expense spent(String title, double amount) =>
          Expense(id: title, title: title, amount: amount, category: 'MISC', date: DateTime(now.year, now.month, now.day));
      await _pumpOwner(tester, const Size(1366, 900), stub: _Stub(_data(plan: basic, bills: [walkIn(), walkIn(method: 'UPI')])), overrides: [
        closingExpensesProvider.overrideWith((ref, day) => Stream.value([spent('Tea', 40), spent('Towels', 60)])),
        staffAdvancesProvider.overrideWith((ref) => Stream.value(const [])),
      ]);
      await _go(tester, 'Billing');
      expect(find.text('End of day'), findsOneWidget); // the menu's, no tab of its own
      await _go(tester, 'End of day');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('closingLeft'))).data, '₹500');
      expect(find.text('₹600 came in, ₹100 spent'), findsOneWidget);
      expect(find.byTooltip('Remove Tea'), findsOneWidget);
      expect(find.byTooltip('Add an expense'), findsNothing); // one total instead
      expect(tester.takeException(), isNull);
    });

    for (final size in const [Size(320, 640), Size(1366, 900)]) {
      testWidgets("the day's expenses are one total, taken off, and corrected not added at ${size.width.toInt()}", (tester) async {
        final now = DateTime.now(), today = DateTime(now.year, now.month, now.day);
        final list = StreamController<List<Expense>>.broadcast();
        addTearDown(list.close);
        final sent = <double>[];
        await _pumpOwner(tester, size, stub: _Stub(_data(plan: basic, bills: [walkIn(), walkIn(method: 'UPI')])), overrides: [
          closingExpensesProvider.overrideWith((ref, day) async* {
            yield const <Expense>[];
            yield* list.stream;
          }),
          staffAdvancesProvider.overrideWith((ref) => Stream.value(const [])),
          saveDayExpensesProvider.overrideWithValue((day, amount) async {
            expect(day, today);
            sent.add(amount);
            list.add([
              if (amount > 0) Expense(id: dayExpenseId(day), title: 'Daily expenses', amount: amount, category: 'MISC', date: day),
            ]);
          }),
        ]);
        if (size.width < 900) await _go(tester, 'Menu');
        await tester.pumpAndSettle();
        await _go(tester, 'End of day');
        await tester.pumpAndSettle();
        String left() => tester.widget<Text>(find.byKey(const Key('closingLeft'), skipOffstage: false)).data!;
        Future<void> spend(String amount) async {
          await tester.ensureVisible(find.byKey(const Key('dayExpenses'), skipOffstage: false));
          await tester.enterText(find.byKey(const Key('dayExpenses')), amount);
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byKey(const Key('saveDayExpenses'), skipOffstage: false));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('saveDayExpenses')));
          await tester.pumpAndSettle();
        }

        expect(left(), '₹600');
        await spend('');
        expect(find.text('Enter the total amount'), findsOneWidget);
        await spend('150');
        expect(left(), '₹450');
        expect(find.byTooltip('Remove Daily expenses'), findsNothing); // the box does that
        await spend('200');
        expect(left(), '₹400');
        await spend('');
        expect(left(), '₹600');
        expect(sent, [150, 200, 0]);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a salon with the Expenses add-on lists each one instead', (tester) async {
      await _pumpOwner(tester, const Size(1366, 900), stub: _Stub(_data(plan: SalonPlan.basic([SalonFeature.expenses]))), overrides: [
        closingExpensesProvider.overrideWith((ref, day) => Stream.value(const [])),
        staffAdvancesProvider.overrideWith((ref) => Stream.value(const [])),
      ]);
      await _go(tester, 'End of day');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dayExpenses')), findsNothing);
      expect(find.byTooltip('Add an expense'), findsOneWidget);
    });

    group('the PIN for totals', () {
      const on = {'stylux.totalsPin.': '4821'};
      _Stub salon({SalonPlan? plan}) => _Stub(_data(plan: plan ?? basic, bills: [walkIn(), walkIn(method: 'UPI')]));

      final owner = checkPasswordProvider.overrideWithValue((p) async => p == 'right' ? null : throw 'That is not your password');

      Future<void> password(WidgetTester tester, String typed, String button) async {
        await tester.enterText(find.byKey(const Key('pinPassword')), typed);
        await tester.tap(find.text(button));
        await tester.pumpAndSettle();
      }

      Future<String?> kept() async => (await SharedPreferences.getInstance()).getString('stylux.totalsPin.');

      Future<void> enter(WidgetTester tester, String pin) async {
        await tester.enterText(find.byKey(const Key('pinBox')), pin);
        await tester.tap(find.text('Unlock'));
        await tester.pumpAndSettle();
      }

      for (final size in const [Size(320, 640), Size(1366, 900)]) {
        testWidgets('hides takings everywhere until it is given at ${size.width.toInt()}', (tester) async {
          await _pumpOwner(tester, size, stub: salon(), saved: on);
          await tester.pumpAndSettle();
          expect(find.text('Totals are locked'), findsOneWidget);
          expect(find.text("Today's takings"), findsNothing);
          expect(find.text('Work today'), findsNothing);
          await _go(tester, 'Billing');
          await _go(tester, 'History');
          expect(find.text('Collected on bills today'), findsNothing);
          await _openStaffWork(tester);
          expect(find.textContaining('₹600'), findsNothing);
          await tester.tap(find.byKey(const Key('enterPin')));
          await tester.pumpAndSettle();
          await enter(tester, '1111');
          expect(find.text('That is not the PIN'), findsOneWidget);
          await enter(tester, '4821');
          expect(find.textContaining('Cash ₹300 · UPI ₹300'), findsOneWidget);
          // Left open, it shuts itself.
          await tester.pump(const Duration(minutes: 2));
          await tester.pumpAndSettle();
          expect(find.textContaining('Cash ₹300'), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('is set from Staff work, with the owner\'s password, and then locks it', (tester) async {
        await _pumpOwner(tester, const Size(390, 844), stub: salon(), overrides: [owner]);
        await _openStaffWork(tester);
        await tester.tap(find.text('Lock with a PIN'));
        await tester.pumpAndSettle();
        await password(tester, 'wrong', 'Continue');
        expect(find.text('That is not your password'), findsOneWidget);
        expect(find.byKey(const Key('pinBox')), findsNothing);
        await password(tester, 'right', 'Continue');
        await tester.enterText(find.byKey(const Key('pinBox')), '12');
        await tester.tap(find.text('Set PIN'));
        await tester.pumpAndSettle();
        expect(find.text('Enter 4 numbers'), findsOneWidget);
        await tester.enterText(find.byKey(const Key('pinBox')), '4821');
        await tester.tap(find.text('Set PIN'));
        await tester.pumpAndSettle();
        expect(find.text('This page is locked'), findsOneWidget);
        expect(await kept(), '4821');
        await tester.tap(find.byKey(const Key('enterPin')));
        await tester.pumpAndSettle();
        await enter(tester, '4821');
        await tester.tap(find.text('Lock now'));
        await tester.pumpAndSettle();
        expect(find.text('This page is locked'), findsOneWidget);
      });

      testWidgets('forgotten, only the account password sets a new one', (tester) async {
        await _pumpOwner(tester, const Size(390, 844), stub: salon(), saved: on, overrides: [owner]);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('enterPin')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('forgotPin')));
        await tester.pumpAndSettle();
        await password(tester, 'wrong', 'Continue');
        expect(find.text('That is not your password'), findsOneWidget);
        expect(await kept(), '4821');
        await password(tester, 'right', 'Continue');
        await tester.enterText(find.byKey(const Key('pinBox')), '1357');
        await tester.tap(find.text('Set PIN'));
        await tester.pumpAndSettle();
        expect(find.text("Today's takings"), findsOneWidget);
        expect(await kept(), '1357');
      });

      testWidgets('is a switch in Profile: on is one tap, off and a new PIN need the password', (tester) async {
        await _pumpOwner(tester, const Size(1366, 900), stub: salon(), saved: on, overrides: [owner]);
        await tester.tap(find.text('Owner').last);
        await tester.pumpAndSettle();
        final lock = find.byKey(const Key('totalsLockSwitch'));
        bool isOn() => tester.widget<Switch>(lock).value;
        Future<void> flip() async {
          await tester.ensureVisible(lock);
          await tester.tap(lock);
          await tester.pumpAndSettle();
        }

        expect(isOn(), isTrue);
        await flip();
        await password(tester, 'wrong', 'Turn lock off');
        expect(isOn(), isTrue);
        await password(tester, 'right', 'Turn lock off');
        expect(isOn(), isFalse);
        expect(await kept(), '4821'); // kept for next time
        await flip();
        expect(find.byKey(const Key('pinPassword')), findsNothing);
        expect(isOn(), isTrue);

        await tester.tap(find.text('PIN lock'));
        await tester.pumpAndSettle();
        await password(tester, 'right', 'Continue');
        await tester.enterText(find.byKey(const Key('pinBox')), '1357');
        await tester.tap(find.text('Set PIN'));
        await tester.pumpAndSettle();
        expect(await kept(), '1357');
        expect(tester.takeException(), isNull);
      });

      testWidgets('switched off, it stays off after a reload', (tester) async {
        await _pumpOwner(tester, const Size(390, 844), stub: salon(), saved: {...on, 'stylux.totalsPin..off': true});
        await tester.pumpAndSettle();
        expect(find.text("Today's takings"), findsOneWidget);
      });

      testWidgets('leaves no empty column on a big Home', (tester) async {
        await _pumpOwner(tester, const Size(1920, 1000), stub: salon(), saved: on);
        await tester.pumpAndSettle();
        final card = tester.getRect(find.byType(TotalsLockedCard)), bills = tester.getRect(find.text('Recent bills'));
        expect(bills.left - card.right, lessThan(40));
        expect(tester.takeException(), isNull);
      });

      testWidgets('leaves only billing open: Team and End of day are shut', (tester) async {
        await _pumpOwner(tester, const Size(1366, 900), stub: salon(plan: SalonPlan.basic([SalonFeature.pay])), saved: on);
        for (final page in ['Team', 'End of day', 'Staff work']) {
          await _go(tester, page);
          await tester.pumpAndSettle();
          expect(find.text('This page is locked'), findsOneWidget, reason: page);
          expect(find.textContaining('₹'), findsNothing, reason: page);
        }
        await _go(tester, 'Billing');
        expect(find.text('Who did it?'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('means nothing on Full', (tester) async {
        await _pumpOwner(tester, const Size(390, 844), stub: salon(plan: SalonPlan.full), saved: on);
        await tester.pumpAndSettle();
        expect(find.text("Today's takings"), findsOneWidget);
      });
    });

    testWidgets('Full keeps the full form', (tester) async {
      await _pump(tester, _data());
      expect(find.byKey(const Key('tillSearch')), findsNothing);
      expect(find.text('End of day'), findsNothing);
    });

    testWidgets('who did it is asked, not guessed, when there are several', (tester) async {
      final data = _data(plan: basic, moreStaff: [_stylist('e2', 'Meena')]);
      final stub = _Stub(data);
      await _pump(tester, data, stub: stub);
      await tap(tester, 'till_1');
      await tap(tester, 'tillPay_CASH');
      expect(find.text('Choose who did the service'), findsOneWidget);
      expect(find.byKey(const Key('lineStaff_1')), findsNothing);
      await save(tester);
      expect(stub.billed, isNull);
      await tap(tester, 'tillStaff_e2');
      await save(tester);
      expect((stub.billed?.single.employeeId, stub.client), ('e2', ''));
    });

    testWidgets('a client can still be added, and taken off again', (tester) async {
      await _pump(tester, _data(plan: basic), client: 'c1');
      expect(find.text('Priya'), findsOneWidget);
      await tap(tester, 'removeClient');
      expect(find.text('Priya'), findsNothing);
      await tap(tester, 'till_1');
      await tap(tester, 'tillLines');
      await tap(tester, 'tillClient');
      expect(find.text('Add a client'), findsOneWidget);
    });

    testWidgets('with the client list added, a client is offered but not required', (tester) async {
      final data = _data(plan: SalonPlan.basic([SalonFeature.clients]));
      final stub = _Stub(data);
      await _pump(tester, data, stub: stub);
      expect(find.text('Add a client'), findsOneWidget);
      expect(find.text('Optional'), findsOneWidget);
      await tap(tester, 'till_1');
      await tap(tester, 'tillPay_UPI');
      await tester.tap(find.text('Save bill'));
      await _settle(tester);
      expect((stub.client, stub.method), ('', 'UPI'));
    });

    testWidgets('a client picked on the simple till can be taken off there', (tester) async {
      await _pump(tester, _data(plan: SalonPlan.basic([SalonFeature.clients])), client: 'c1');
      expect(find.text('Priya'), findsOneWidget);
      await tap(tester, 'removeClient');
      expect(find.text('Add a client'), findsOneWidget);
    });

    testWidgets('correcting a walk-in bill keeps it one, on any plan', (tester) async {
      final data = _data();
      final stub = _Stub(data);
      await _pump(tester, data, stub: stub, editing: walkIn());
      await tester.ensureVisible(find.text('Save corrected bill'));
      await tester.tap(find.text('Save corrected bill'));
      await tester.pumpAndSettle();
      expect((stub.client, stub.replaced?.id), ('', 'w'));
    });

    for (final size in const [Size(320, 640), Size(390, 844), Size(1366, 900)]) {
      testWidgets('the owner sees only what Basic has at ${size.width.toInt()}', (tester) async {
        final data = _data(plan: basic, bills: [walkIn()], branches: [_branch('b1', 'Main Branch')]);
        await _pumpOwner(tester, size, stub: _Stub(data));
        final phone = size.width < 900;
        expect(find.text(phone ? 'Staff' : 'Staff work'), findsWidgets);
        expect(find.text('Clients'), findsNothing);
        expect(find.text('Attendance'), findsNothing);
        expect(find.text('Expense'), findsNothing);
        await _go(tester, phone ? 'Staff' : 'Staff work');
        expect(find.text("Today's takings"), findsOneWidget);
        expect(find.byKey(const ValueKey('work-e1')), findsOneWidget);
        expect(find.text('1 bill'), findsWidgets);
        await tester.tap(find.byKey(const ValueKey('work-e1')));
        await _settle(tester);
        expect(find.text('Mens Cut'), findsOneWidget);
        // On a phone the page covers the bar.
        if (phone) await tester.pageBack();
        await _settle(tester);
        await _go(tester, 'Billing');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('its bill can be corrected or cancelled, and History has no Reports link', (tester) async {
      await _pumpOwner(tester, const Size(390, 844), stub: _Stub(_data(plan: basic, bills: [walkIn()])));
      await _go(tester, 'Billing');
      await _go(tester, 'History');
      expect(find.text('Reports'), findsNothing);
      await tester.tap(find.text('Mens Cut'));
      await _settle(tester);
      expect(find.text('Edit bill'), findsOneWidget);
      expect(find.text('Cancel bill'), findsOneWidget);
    });

    testWidgets('its menu leaves the rest out; an add-on puts one back', (tester) async {
      await _pumpOwner(tester, const Size(1366, 1400), stub: _Stub(_data(plan: basic)));
      for (final label in ['Services', 'Team', 'Dues', 'Help & support']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      const extras = ['Appointments', 'Products', 'Packages & offers', 'Reports', 'Expenses', 'Daily closing', 'WhatsApp'];
      for (final label in extras) {
        expect(find.text(label), findsNothing, reason: label);
      }
      await tester.pumpWidget(const SizedBox());
      await _pumpOwner(tester, const Size(1366, 1400),
          stub: _Stub(_data(plan: SalonPlan.basic([SalonFeature.reports, SalonFeature.appointments]))));
      for (final label in ['Reports', 'Appointments', 'Clients', 'Staff work']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      for (final label in ['Dues', 'Products', 'Expenses']) {
        expect(find.text(label), findsNothing, reason: label);
      }
    });

    testWidgets('Team asks for no pay', (tester) async {
      await _pumpOwner(tester, const Size(390, 844), stub: _Stub(_data(plan: basic, branches: [_branch('b1', 'Main Branch')])));
      await _go(tester, 'Menu');
      await _go(tester, 'Team');
      expect(find.text('Payroll'), findsNothing);
      expect(find.text('Attendance'), findsNothing);
      await tester.tap(find.byTooltip('Add staff'));
      await _settle(tester);
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Base salary'), findsNothing);
      expect(find.text('Receptionist'), findsNothing);
      await tester.pageBack();
      await _settle(tester);
      await tester.tap(find.text('Ravi'));
      await _settle(tester);
      for (final label in ['Commission', 'Sales target', 'Salary slips']) {
        expect(find.text(label), findsNothing, reason: label);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the front desk follows the plan', (tester) async {
      await _pumpOwner(tester, const Size(320, 640), desk: true, stub: _Stub(_data(plan: basic, moreStaff: [_stylist('d', 'Desk')])));
      expect(find.text('New bill'), findsOneWidget);
      expect(find.text('Bills today'), findsOneWidget);
      for (final label in ['Clients', 'Book', 'Expense', 'Clock in']) {
        expect(find.text(label), findsNothing, reason: label);
      }
      await _go(tester, 'Billing');
      expect(find.text('Who did it?'), findsOneWidget);
      expect(find.text('End of day'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('no attendance QR: the owner marks, staff only look', (tester) async {
    await _pumpOwner(tester, const Size(390, 844), desk: true);
    expect(find.text('Clock in'), findsNothing);
    await _go(tester, 'Menu');
    await _go(tester, 'Attendance');
    expect(find.text('This month'), findsOneWidget);
    expect(find.text('Clock in'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _pumpOwner(tester, const Size(390, 1600));
    await _go(tester, 'Menu');
    await _go(tester, 'Team');
    await _go(tester, 'Attendance');
    expect(find.byKey(const Key('openStaffLeave')), findsOneWidget);
    expect(find.text('Clock in'), findsOneWidget); // the owner's own
    expect(find.textContaining('QR'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('New on the pick screen opens the service form', (tester) async {
    await _pump(tester, _data());
    await _openPicker(tester);
    await tester.tap(find.byTooltip('Add a new service to the menu'));
    await tester.pumpAndSettle();
    expect(find.text('Add service'), findsWidgets);
    // Saving an empty form says what's missing, at each field.
    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Add service'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add service'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the service name'), findsOneWidget);
    expect(find.text('Enter the price'), findsOneWidget);
    expect(find.text('Type a category'), findsOneWidget);
    // Only this salon's own categories are offered, and a tap fills the box.
    expect(find.widgetWithText(ActionChip, 'Threading'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Pedicure'), findsNothing);
    final category = find.byKey(const Key('serviceCategory'));
    await tester.ensureVisible(category);
    await tester.enterText(category, 'thr');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'Facial'), findsNothing);
    await tester.tap(find.widgetWithText(ActionChip, 'Threading'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(category).controller!.text, 'Threading');
    expect(find.text('Both'), findsOneWidget);
    // One price can become several, each with a name - and back again.
    await tester.ensureVisible(find.text('Different prices, e.g. by hair length'));
    await tester.tap(find.text('Different prices, e.g. by hair length'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a price on every line'), findsOneWidget);
    expect(find.byTooltip('Remove this price'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Remove this price').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove this price'));
    await tester.pumpAndSettle();
    expect(find.text('Price (₹) *'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('saving a split', () {
    test('the bigger part goes on the bill, the other is a payment', () {
      expect(splitCounterPlan(200, 100), (method: 'CASH', amount: 200.0, otherMethod: 'UPI', otherAmount: 100.0));
      expect(splitCounterPlan(50, 250), (method: 'UPI', amount: 250.0, otherMethod: 'CASH', otherAmount: 50.0));
      // One method plus pending, and nothing paid at all.
      expect(splitCounterPlan(0, 120), (method: 'UPI', amount: 120.0, otherMethod: null, otherAmount: 0.0));
      expect(splitCounterPlan(0, 0).method, 'PENDING');
    });

    test('never takes more than is left to pay', () {
      expect(splitPaidNow(250, 100, 300), (cash: 250.0, upi: 50.0));
      expect(splitPaidNow(999, 10, 300), (cash: 300.0, upi: 0.0));
    });
  });
}
