import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateUtils;

import '../data/app_data.dart';
import '../data/client_package.dart';
import '../data/branch_menu.dart';
import '../data/models.dart';
import '../data/salon_plan.dart';
import '../features/auth/auth_state.dart';
import 'firestore_models.dart';
import 'salon_firestore.dart';
import 'salon_plan_store.dart';

double _round2(num n) => (n * 100).round() / 100;

/// "How many staff are in today", counted the way dashboard.service.ts did:
/// LATE still means they turned up.
///
/// Two entry points because the figure is needed once per shape - from the
/// raw FS rows during a load, and from the loaded snapshot when patching
/// after a bill - and both feed [SalonFirestore.getDashboardSummary], so a
/// single rule here is what stops the two paths reporting different numbers
/// for the same day.
bool _countsAsInToday(DateTime? date, String status) {
  if (date == null) return false;
  if (status != 'PRESENT' && status != 'LATE') return false;
  final now = DateTime.now();
  return date.year == now.year && date.month == now.month && date.day == now.day;
}

/// What each client owes beyond the bills already loaded: their balance less
/// what those bills still owe. Only clients with something left over.
Map<String, double> owedOnOlderBills(Map<String, double> balances, List<Bill> loaded) {
  final left = {...balances};
  for (final b in loaded) {
    if (left.containsKey(b.customerId)) left[b.customerId] = left[b.customerId]! - b.amountDue;
  }
  return {
    for (final e in left.entries)
      if (e.value > 0.009) e.key: _round2(e.value),
  };
}

int todayAttendanceCountFS(List<FSAttendanceRecord> attendance) =>
    attendance.where((a) => _countsAsInToday(a.date, a.status)).length;

int todayAttendanceCountOf(List<AttendanceRecord> attendance) =>
    attendance.where((a) => _countsAsInToday(a.date, a.status)).length;

// Pure FS* (Firestore-native) -> app-facing model mappers. Kept separate
// from firestore_models.dart because these depend on data/models.dart,
// which the FS models themselves deliberately don't - firestore_models.dart
// mirrors Firestore documents 1:1, these mirror what the REST backend's
// JSON responses look like, including fields computed server-side there
// (branch stats, pay redaction) that have no Firestore-document equivalent.

Branch branchFromFS(FSBranch b, {required int employeeCount, required int customerCount, required double monthlyRevenue}) => Branch(
      id: b.id,
      name: b.name,
      address: b.address,
      phone: b.phone,
      active: b.active,
      managerId: b.managerId,
      managerName: b.managerName,
      employeeCount: employeeCount,
      customerCount: customerCount,
      monthlyRevenue: monthlyRevenue,
      lat: b.lat,
      lng: b.lng,
    );

// canSeePay mirrors employee.service.ts's exact rule (owner, or your own
// profile). The rules already enforce it - pay is in employeePay/{uid}, which
// staff can only read for themselves - but a roster doc whose pay the owner
// hasn't moved yet still carries it, so this stays as a backstop. Coercing to 0 matches
// EmployeeProfile.fromJson's own handling of the REST backend sending null
// for a hidden pay field.
//
// The saved branchName goes stale when a branch is renamed, so [branchNames]
// (id -> today's name) wins.
EmployeeProfile employeeFromFS(FSEmployee e,
        {required bool canSeePay, bool forOwner = false, Map<String, String> branchNames = const {}}) =>
    EmployeeProfile(
      id: e.id,
      userId: e.userId,
      email: e.email,
      name: e.name,
      phone: e.phone,
      roleTitle: e.roleTitle,
      active: e.active,
      baseSalary: canSeePay ? e.baseSalary : 0,
      serviceCommissionPct: canSeePay ? e.serviceCommissionPct : 0,
      productCommissionPct: canSeePay ? e.productCommissionPct : 0,
      branchId: e.branchId,
      branchName: branchNames[e.branchId] ?? e.branchName,
      role: e.role,
      payMissing: forOwner && e.role != 'OWNER' && !e.paySet,
    );

Customer customerFromFS(FSCustomer c) => Customer(
      id: c.id,
      name: c.name,
      phone: c.phone,
      email: c.email,
      gender: c.gender,
      notes: c.notes,
      isVip: c.isVip,
      branchId: c.branchId,
      createdAt: c.createdAt,
      visitCount: c.visitCount,
      totalSpent: c.totalSpent,
      outstandingBalance: c.outstandingBalance,
      lastVisitAt: c.lastVisitAt,
      lastReminderAt: c.lastReminderAt,
      serviceReminders: c.serviceReminders,
      archived: c.archived,
      createdById: c.createdById,
      createdByName: c.createdByName,
      birthday: c.birthday,
      whatsappOptIn: c.whatsappOptIn,
      whatsappConsentAt: c.whatsappConsentAt,
      whatsappConsentByName: c.whatsappConsentByName,
      erasedAt: c.erasedAt,
      erasureDone: c.erasureDone,
    );

ServiceCategory categoryFromFS(FSServiceCategory c) => ServiceCategory(id: c.id, name: c.name);

SalonService serviceFromFS(FSService s) => SalonService(
      id: s.id,
      name: s.name,
      price: s.price,
      categoryId: s.categoryId,
      categoryName: s.categoryName,
      reminderDays: s.reminderDays,
      audience: s.audience,
      priceVaries: s.priceVaries,
      priceOptions: s.priceOptions,
      priceNames: s.priceNames,
      branchIds: s.branchIds,
      branchPrices: s.branchPrices,
    );

/// [mainBranchId]: where a product's stock sits until the owner's app has
/// split it per branch (SalonFirestore.splitLegacyStock) - the same branch
/// that split will use, so every reader agrees in the meantime.
InventoryItem inventoryFromFS(FSInventoryItem i, {String? mainBranchId}) => InventoryItem(
      id: i.id,
      sku: i.sku,
      name: i.name,
      category: i.category,
      price: i.price,
      costPrice: i.costPrice,
      stockCount: i.stockCount,
      minAlertThreshold: i.minAlertThreshold,
      branchIds: i.branchIds,
      branchPrices: i.branchPrices,
      branchStock: i.branchStock.isEmpty && mainBranchId != null
          ? {legacyStockBranch(i.branchIds, mainBranchId)!: i.stockCount}
          : i.branchStock,
    );

BillItem billItemFromFS(FSBillItem i) => BillItem(
      id: i.id,
      type: i.type,
      serviceId: i.serviceId,
      // Bills before 2026-12-24 saved "Haircut (Haircut)" (see billLineName).
      serviceName: i.serviceName?.replaceFirstMapped(RegExp(r'^(.+) \(\1\)', caseSensitive: false), (m) => m[1]!),
      inventoryItemId: i.inventoryItemId,
      productName: i.productName,
      quantity: i.quantity,
      unitPrice: i.unitPrice,
      discountAmount: i.discountAmount,
      employeeId: i.employeeId,
      employeeName: i.employeeName,
      calculatedCommission: i.calculatedCommission,
    );

Map<String, double> paymentsByMethod(List<FSPayment> payments) => {
      for (final method in payments.map((p) => p.method).toSet())
        method: _round2(payments.where((p) => p.method == method).fold(0.0, (sum, p) => sum + p.amount)),
    };

// status defaults to COMPLETED - FS bills have no status field since no
// refund flow exists in either UI yet, matching Bill.fromJson's own
// fallback for a missing status.
//
// [erased]: the bill's client has been erased. Their bills on the server
// already say kErasedClientName, but listBills() trusts this device's cache
// for bills it has seen before (bills never change otherwise), so a copy
// cached before the erase would still show the old name.
Bill billFromFS(FSBill b, {required List<FSBillItem> items, List<FSPayment> payments = const [], bool erased = false}) => Bill(
      id: b.id,
      invoiceNumber: b.invoiceNumber,
      customerId: b.customerId,
      customerName: erased ? kErasedClientName : b.customerName,
      branchId: b.branchId,
      subTotal: b.subTotal,
      discountAmount: b.discountAmount,
      taxAmount: b.taxAmount,
      finalAmount: b.finalAmount,
      paymentMethod: b.paymentMethod,
      // What was taken at the counter plus every later settlement, folded
      // into one number so the UI never has to know the ledger exists.
      amountPaid: _round2(b.amountPaid + payments.fold(0.0, (sum, p) => sum + p.amount)),
      laterPaymentsByMethod: paymentsByMethod(payments),
      status: b.cancelled ? kBillCancelled : 'COMPLETED',
      createdAt: b.createdAt,
      items: items.map(billItemFromFS).toList(),
      discountRequestId: b.discountRequestId,
      packageAmount: b.packageAmount,
      packageDraws: b.packageDraws,
      cancelReason: b.cancelReason,
      cancelledByName: b.cancelledByName,
      cancelledAt: b.cancelledAt,
      replacesInvoice: b.replacesInvoice,
      editReason: b.editReason,
      discountReason: b.discountReason,
    );

Expense expenseFromFS(FSExpense e) => Expense(
      id: e.id,
      title: e.title,
      amount: e.amount,
      category: e.category,
      date: e.date,
      notes: e.notes,
      method: e.method,
      branchId: e.branchId,
    );

SalesTarget salesTargetFromFS(FSSalesTarget t) => SalesTarget(
      id: t.id,
      employeeId: t.employeeId,
      type: t.type,
      targetValue: t.targetValue,
      progressValue: t.progressValue,
      startDate: t.startDate,
      endDate: t.endDate,
      // Nothing closes a target in Firestore when its last day passes.
      status: t.status == 'ACTIVE' && (t.endDate?.isBefore(DateUtils.dateOnly(DateTime.now())) ?? false)
          ? 'FAILED'
          : t.status,
    );

SalaryRecord salaryRecordFromFS(FSSalaryRecord r) => SalaryRecord(
      id: r.id,
      employeeId: r.employeeId,
      month: r.month,
      year: r.year,
      baseSalary: r.baseSalary,
      commissionEarned: r.commissionEarned,
      deductions: r.deductions,
      totalPaid: r.totalPaid,
      status: r.status,
    );

CommissionRecord commissionRecordFromFS(FSCommissionRecord c) => CommissionRecord(
      id: c.id,
      employeeId: c.employeeId,
      billItemId: c.billItemId,
      amount: c.amount,
      status: c.status,
      calculatedAt: c.createdAt,
    );

AttendanceRecord attendanceFromFS(FSAttendanceRecord a) => AttendanceRecord(
      id: a.id,
      employeeId: a.employeeId,
      date: a.date,
      clockIn: a.clockIn,
      clockOut: a.clockOut,
      status: a.status,
      confirmed: a.confirmed,
      confirmedBy: a.confirmedBy,
    );

SalonSettings settingsFromFS(FSSettings s, {bool whatsappReady = false, SalonPlan plan = SalonPlan.full}) => SalonSettings(
      salonName: s.salonName,
      phone: s.phone,
      address: s.address,
      gstEnabled: s.gstEnabled,
      gstRate: s.gstRate,
      gstin: s.gstin,
      lateAttendancePenalty: s.lateAttendancePenalty,
      dailyRevenueTarget: s.dailyRevenueTarget,
      whatsappEnabled: s.whatsappEnabled,
      whatsappReady: whatsappReady && plan.has(SalonFeature.whatsapp),
      whatsappBillOn: s.whatsappBillOn,
      whatsappBirthdayOn: s.whatsappBirthdayOn,
      whatsappBirthdayDaysBefore: s.whatsappBirthdayDaysBefore,
      whatsappReminderOn: s.whatsappReminderOn,
      whatsappReminderDays: s.whatsappReminderDays,
      paymentQrUrl: s.paymentQrUrl,
      reviewQrUrl: s.reviewQrUrl,
      packagePlans: plan.has(SalonFeature.packages) ? s.packagePlans : const [],
      offers: plan.has(SalonFeature.packages) ? s.offers : const [],
      vipSpendFrom: s.vipSpendFrom,
      holidays: s.holidays,
    );

// Assembles one AppData from Firestore, replicating every requester-based
// scoping rule the REST backend applies server-side (there's no server here
// to enforce it, so it has to happen client-side, same as the pay
// redaction above): attendance.service.ts, salary.service.ts,
// commission.service.ts and salesTarget.service.ts all resolve a non-owner's
// own EmployeeProfile.id and silently ignore any other employeeId filter. In the
// Firestore model there's no separate User/EmployeeProfile split - the
// employees/{uid} doc IS both, so the Firebase Auth uid (auth.userId) is
// the one key that plays all of those roles.
/// [preloadedSettings] is the settings doc sign-in already fetched, when this
/// is the first load of a session - see AuthController.consumeInitialSettings.
/// A refresh passes null and reads it fresh like everything else.
Future<AppData> loadAppData(SalonFirestore fs, AuthState auth, {FSSettings? preloadedSettings}) async {
  final selfId = auth.isOwner ? null : auth.userId;
  final planLoading = loadSalonPlan(auth.salonId ?? '');

  // Finish the front desk's bills first (commission, targets, day/month
  // figures), so everything loaded below already counts them. A failure
  // only means they wait for the next load - never a blocked sign-in.
  if (auth.isOwner) {
    try {
      final settled = await fs.settleReceptionBills(needsPay: planLoading.then((p) => p.has(SalonFeature.pay)));
      if (settled > 0) debugPrint('[Stylux] settled $settled front-desk bill(s)');
    } catch (e) {
      debugPrint('[Stylux] could not settle front-desk bills yet: $e');
    }
  }

  final results = await Future.wait([
    preloadedSettings == null ? fs.getSettings() : Future.value(preloadedSettings),
    fs.listBranches(),
    // Owner: everyone's pay. Staff: only their own - the rules refuse them
    // anyone else's employeePay doc.
    fs.listEmployeesWithPay(payFor: selfId),
    fs.listCustomers(),
    fs.loadMenu(changedAt: preloadedSettings?.menuChangedAt, useCache: preloadedSettings != null),
    fs.listInventory(),
    fs.listBills(branchId: auth.isReceptionist ? (auth.branchId ?? '') : null),
    // Expenses are deliberately absent: they belong to one screen and load
    // when it opens (see data/expenses_provider.dart), not on every sign-in.
    // One aggregate query, owner only - staff neither approve these nor
    // carry a badge for them, so they skip it entirely.
    auth.isOwner ? fs.countPendingPaymentRequests() : Future.value(0),
    fs.listSalesTargets(employeeId: selfId),
    // Salary records are absent for the same reason as expenses, and more
    // urgently: the query is uncapped, so it grows every month forever.
    // See data/salary_provider.dart.
    fs.listPendingCommissions(employeeId: selfId),
    fs.listAttendance(employeeId: selfId, since: SalonFirestore.attendanceWindowStart(DateTime.now())),
    fs.isWhatsAppReady(),
    // Whoever bills: the owner and the front desk (spending credit).
    auth.canBill ? fs.listClientPackages() : Future.value(const <ClientPackage>[]),
  ]);
  final plan = await planLoading;

  final settingsFS = results[0] as FSSettings;
  final branchesFS = results[1] as List<FSBranch>;
  final employeesFS = results[2] as List<FSEmployee>;
  final customersFS = results[3] as List<FSCustomer>;
  final (categoriesFS, servicesFS) = results[4] as (List<FSServiceCategory>, List<FSService>);
  final inventoryFS = plan.has(SalonFeature.products) ? results[5] as List<FSInventoryItem> : const <FSInventoryItem>[];
  final billsFS = results[6] as List<FSBill>;
  final pendingPaymentRequestsCounted = results[7] as int;
  final salesTargetsFS = results[8] as List<FSSalesTarget>;
  final commissionsFS = results[9] as List<FSCommissionRecord>;
  final attendanceFS = results[10] as List<FSAttendanceRecord>;
  final whatsappReady = results[11] as bool;
  final clientPackages = results[12] as List<ClientPackage>;

  // Pay still on roster docs (from before employeePay existed, or written
  // by an old cached copy of the app) is readable by every coworker, so the
  // owner's app moves it the moment it sees any. Not awaited: a batch
  // commit only completes once the server confirms it, so offline it would
  // hold the whole load up. A failure (rules for employeePay not deployed
  // yet, offline) only means it is tried again on the next load - the
  // numbers shown are the same either way.
  // Stock from before it was split per branch goes to the main branch,
  // once, by the owner's app (staff can't write products). Until then every
  // reader shows it there anyway - see inventoryFromFS.
  final mainId = mainBranchId([for (final b in branchesFS) (id: b.id, name: b.name)]);
  if (auth.isOwner && mainId != null) {
    unawaited(fs.splitLegacyStock(inventoryFS, mainId).catchError((Object e) {
      debugPrint('[Stylux] could not split stock per branch yet: $e');
    }));
    unawaited(fs.placeBranchlessAppointments(mainId).catchError((Object e) {
      debugPrint('[Stylux] could not give old bookings a branch yet: $e');
    }));
  }
  if (auth.isOwner) {
    unawaited(fs.moveLegacyPay(employeesFS).then((moved) {
      if (moved > 0) debugPrint('[Stylux] moved pay for $moved employee(s) to employeePay');
    }, onError: (Object e) {
      debugPrint('[Stylux] could not move pay to employeePay yet: $e');
    }));
  }

  // listBills() doesn't fetch the items subcollection (would be N+1 for
  // every list load otherwise); fetch each bill's items in parallel here,
  // reproducing the REST backend's `include: { items: true }` shape.
  //
  // Items, payments and the dashboard are independent of each other and only
  // items/payments even need billsFS, so they go out together - awaiting them
  // one after another made the load four serial round-trip phases where two
  // do. Settlements recorded after a bill was raised (see recordPayment) get
  // folded into each Bill's amountPaid below, so amountDue/paymentStatus are
  // correct everywhere without any caller re-deriving them.
  // Started together, awaited one by one: they're all in flight from the
  // moment the futures are created, so this is concurrent without the
  // heterogeneous Future.wait that would erase their types to Object.
  final itemsFuture = fs.listBillItemsForBills(billsFS);
  final paymentsFuture = fs.listPaymentsForBills(billsFS);
  final dashboardFuture = auth.isOwner
      ? fs.getDashboardSummary(
          // Derived from the lists already fetched above instead of
          // re-querying the same three collections - see the note on
          // getDashboardSummary itself.
          todayAttendanceCount: todayAttendanceCountFS(attendanceFS),
          lowStockItemCount: inventoryFS
              .where((i) => !i.archived)
              .map((i) => inventoryFromFS(i, mainBranchId: mainId))
              .where((i) => i.isLowStock)
              .length,
        )
      : null;

  final billItemsByBill = await itemsFuture;
  final paymentsByBill = await paymentsFuture;
  final dashboardJson = await dashboardFuture;
  final dashboard = dashboardJson == null ? null : DashboardSummary.fromJson(dashboardJson);

  final erasedClientIds = {for (final c in customersFS) if (c.erasedAt != null) c.id};
  final allBills = <Bill>[
    for (var i = 0; i < billsFS.length; i++)
      billFromFS(
        billsFS[i],
        items: billItemsByBill[billsFS[i].id] ?? const [],
        payments: paymentsByBill[billsFS[i].id] ?? const [],
        erased: erasedClientIds.contains(billsFS[i].customerId),
      ),
  ];

  final bills = allBills.where((b) => !b.isCancelled).toList();

  // A short page is every bill there is; a full one may have left older
  // unpaid bills behind. A failure here must not block sign-in.
  final oldest = billsFS.length < SalonFirestore.billsPageSize ? null : billsFS.last.createdAt;
  var olderUnpaid = const <Bill>[];
  if (oldest != null) {
    try {
      final owed = owedOnOlderBills({for (final c in customersFS) c.id: c.outstandingBalance}, bills);
      final found = await Future.wait([
        for (final e in owed.entries)
          fs.olderUnpaidBills(
            e.key,
            before: oldest,
            owed: e.value,
            branchId: auth.isReceptionist ? (auth.branchId ?? '') : null,
          ),
      ]);
      olderUnpaid = [
        for (final o in found.expand((f) => f))
          billFromFS(o.bill, items: o.items, payments: o.payments, erased: erasedClientIds.contains(o.bill.customerId)),
      ];
    } catch (e) {
      debugPrint('[Stylux] could not load older unpaid bills: $e');
    }
  }

  final employees = employeesFS.map((e) => employeeFromFS(e, branchNames: {for (final b in branchesFS) b.id: b.name}, canSeePay: auth.isOwner || e.userId == auth.userId, forOwner: auth.isOwner && plan.has(SalonFeature.pay))).toList();

  final startOfMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  final branches = branchesFS.map((b) {
    final branchBills = billsFS.where((bill) => bill.branchId == b.id && !bill.cancelled);
    final monthlyRevenue = _round2(branchBills
        .where((bill) => bill.createdAt != null && !bill.createdAt!.isBefore(startOfMonth))
        .fold(0.0, (sum, bill) => sum + bill.finalAmount));
    return branchFromFS(
      b,
      employeeCount: employeesFS.where((e) => e.branchId == b.id).length,
      // The client directory is salon-wide - one customer can be served at
      // any branch - so a branch's client number is "distinct clients billed
      // here", not "clients that belong to this branch". (It used to count
      // customers/{id}.branchId, which split one shared directory across
      // branches and made the numbers never add up to the real client
      // count.) Scoped to the loaded bills window - see listBills()'s
      // billsPageSize cap.
      customerCount: branchBills.map((bill) => bill.customerId).where((id) => id.isNotEmpty).toSet().length,
      monthlyRevenue: monthlyRevenue,
    );
  }).toList();

  final allCustomers = customersFS.map(customerFromFS).toList();

  return AppData(
    branches: branches,
    employees: employees,
    // Split here rather than per-screen so an archived client can't leak back
    // into a picker somewhere - only the Customers tab's Archived filter
    // reads archivedCustomers.
    customers: allCustomers.where((c) => !c.archived).toList(),
    archivedCustomers: allCustomers.where((c) => c.archived).toList(),
    categories: categoriesFS.map(categoryFromFS).toList(),
    // Removed (archived) catalog entries are left out entirely, so billing,
    // the menu and stock alerts never offer them. Past bills don't need
    // them: every bill line carries its own name and price.
    services: servicesFS.where((s) => !s.archived).map(serviceFromFS).toList(),
    inventory: inventoryFS.where((i) => !i.archived).map((i) => inventoryFromFS(i, mainBranchId: mainId)).toList(),
    bills: bills,
    cancelledBills: allBills.where((b) => b.isCancelled).toList(),
    olderUnpaidBills: olderUnpaid,
    pendingPaymentRequestCount: pendingPaymentRequestsCounted,
    salesTargets: salesTargetsFS.map(salesTargetFromFS).toList(),
    commissions: commissionsFS.map(commissionRecordFromFS).toList(),
    // '' = leave the owner took off again: the same as no record.
    attendance: attendanceFS.where((a) => a.status.isNotEmpty).map(attendanceFromFS).toList(),
    dashboard: dashboard,
    settings: settingsFromFS(settingsFS, whatsappReady: whatsappReady, plan: plan),
    clientPackages: plan.has(SalonFeature.packages) ? clientPackages : const [],
    plan: auth.isOwner ? plan : plan.withoutEnd,
  );
}
