import 'dart:async';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/foundation.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/auth/auth_provider.dart';
import '../features/auth/auth_state.dart';
import '../firebase/firestore_app_data.dart';
import '../firebase/firestore_models.dart';
import '../firebase/salon_auth.dart';
import '../firebase/salon_firestore.dart';
import '../firebase/salon_plan_store.dart';
import 'app_data.dart';
import 'attendance_qr.dart';
import 'staff_leave.dart';
import 'birthday.dart';
import 'branch_menu.dart';
import 'salary_provider.dart';
import 'models.dart';
import 'client_package.dart';
import 'client_reminders.dart';
import 'offer.dart';
import 'client_retention.dart';
import 'service_menu.dart';
import 'phone.dart';
import 'whatsapp_tasks.dart';
import 'salon_plan.dart';
import 'text_case.dart';

export 'app_data.dart';

double _round2(num n) => (n * 100).round() / 100;

const _kPhoneHint = 'Enter a 10-digit mobile number, like 98765 43210';

/// Something wrong with the phone typed, so a form can say it under that box.
class PhoneProblem implements Exception {
  final String message;
  const PhoneProblem(this.message);
  @override
  String toString() => message;
}

class AppDataNotifier extends AsyncNotifier<AppData> {
  /// Live subscriptions, torn down whenever build() reruns.
  ///
  /// build() reruns on every auth change, so without the onDispose below a
  /// logout/login cycle would leave the previous salon's listeners running
  /// and writing into the new salon's state.
  final List<StreamSubscription<dynamic>> _live = [];
  // Not `late final`: build() reruns on every auth state change (e.g. a
  // logout/login cycle without a full page reload), and re-assigning a
  // `late final` field on a rebuild throws LateInitializationError.
  late SalonFirestore _fs;

  /// The front desk's branch: every bill query she makes is filtered to it
  /// (the rules refuse the rest). Null for the owner and stylists.
  String? get _deskBranch {
    final auth = ref.read(authControllerProvider);
    return auth.isReceptionist ? (auth.branchId ?? '') : null;
  }

  @override
  Future<AppData> build() async {
    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthenticated) {
      // Nothing to load until logged in; router keeps unauthenticated
      // users on the login screen so this state is never rendered.
      return AppData(
        branches: [],
        employees: [],
        customers: [],
        categories: [],
        services: [],
        inventory: [],
        bills: [],
        salesTargets: [],
        commissions: [],
        attendance: [],
        dashboard: null,
        settings: null,
      );
    }

    final app = SalonAuth.currentApp(auth.salonId!);
    if (app == null) throw Exception('No initialized Firebase app for salon "${auth.salonId}"');
    _fs = SalonFirestore(app);

    for (final sub in _live) {
      sub.cancel();
    }
    _live.clear();
    ref.onDispose(() {
      for (final sub in _live) {
        sub.cancel();
      }
      _live.clear();
    });

    // Only build() consumes the sign-in settings - refresh() below goes
    // through _loadAll and always re-reads them.
    var loaded = await loadAppData(
      _fs,
      auth,
      preloadedSettings: ref.read(authControllerProvider.notifier).consumeInitialSettings(),
    );
    // A salon fresh from the operator dashboard's Add Salon has no branch
    // at all, and billing and hiring both need one - the first bill used to
    // fail with "Unexpected null value" and nothing said why. Most salons
    // are one location, so give the owner a default they can rename in
    // Settings > Branches rather than making them discover that page first.
    // Owner-only: firestore.rules lets nobody else create branches.
    if (auth.isOwner && loaded.branches.isEmpty) {
      try {
        final createdFS = await _fs.createBranch(name: 'Main Branch');
        loaded = loaded.copyWith(branches: [
          branchFromFS(createdFS, employeeCount: 0, customerCount: 0, monthlyRevenue: 0),
        ]);
      } catch (e) {
        debugPrint('Could not create the default branch: $e');
      }
    }
    // Owner only: staff have no dashboard, and dailyStats is owner-only in
    // firestore.rules.
    if (auth.isOwner) _watchTodayStats();
    _watchNewBills();
    // Sign-in loads a date window now, not a count, so a short list doesn't
    // mean there is nothing older - "Load older days" finds out by asking.
    _olderAttendanceExhausted = false;
    return loaded;
  }

  /// Surfaces bills raised on other devices without a reload.
  ///
  /// This is the one people actually notice: two staff billing at the same
  /// time could not see each other's work until somebody pulled to refresh.
  ///
  /// Bounded to bills created after this load (see watchBillsSince) so the
  /// opening snapshot is empty and attaching costs nothing. Bills this
  /// device raised are skipped - createBill has already patched them in,
  /// complete with items, and re-adding them here would cost a needless
  /// subcollection read per bill.
  void _watchNewBills() {
    final from = DateTime.now();
    Future<void> onBills(List<FSBill> incoming) async {
      final current = state.value;
      if (current == null || incoming.isEmpty) return;

      // A bill already here as live is news again once it's cancelled.
      final cancelled = {for (final b in current.cancelledBills) b.id};
      final known = {for (final b in current.bills) b.id, ...cancelled};
      final unseen = incoming.where((b) => !(b.cancelled ? cancelled : known).contains(b.id)).toList();
      if (unseen.isEmpty) return;

      // A front desk bill counts in Home and Reports only once the owner's app
      // has finished it. Otherwise that waited for the app to be reopened.
      var settled = 0;
      if (ref.read(authControllerProvider).isOwner) {
        try {
          settled = await _fs.settleReceptionBills(
              needsPay: Future.value(state.value?.plan.has(SalonFeature.pay) ?? true));
        } catch (e) {
          debugPrint('[Stylux] could not settle front-desk bills yet: $e');
        }
      }

      // Items and payments live in subcollections, so a bill arriving this
      // way is incomplete until they are fetched.
      final hydrated = <Bill>[];
      final earned = <CommissionRecord>[];
      for (final b in unseen) {
        final items = await _fs.listBillItems(b.id);
        final payments = await _fs.listPaymentsForBill(b.id);
        hydrated.add(billFromFS(b, items: items, payments: payments));
        if (settled > 0) earned.addAll((await _fs.listCommissionsForBill(b.id)).map(commissionRecordFromFS));
      }

      // Re-read state rather than closing over `current`: the awaits above
      // mean a local bill may have landed in the meantime.
      final latest = state.value;
      if (latest == null) return;
      final gone = {for (final b in latest.cancelledBills) b.id};
      final nowCancelled = hydrated.where((b) => b.isCancelled && !gone.contains(b.id)).toList();
      gone.addAll(nowCancelled.map((b) => b.id));
      final stillKnown = {for (final b in latest.bills) b.id, ...gone};
      final toAdd = hydrated.where((b) => !b.isCancelled && !stillKnown.contains(b.id)).toList();
      if (toAdd.isEmpty && nowCancelled.isEmpty) return;

      state = AsyncData(latest.copyWith(
        bills: [...toAdd, ...latest.bills.where((b) => !gone.contains(b.id))]
          ..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0))),
        olderUnpaidBills: latest.olderUnpaidBills.where((b) => !gone.contains(b.id)).toList(),
        cancelledBills: [...nowCancelled, ...latest.cancelledBills],
        commissions: [
          ...earned.where((c) => c.status == 'PENDING' && !latest.commissions.any((x) => x.id == c.id)),
          ...latest.commissions,
        ],
      ));
      // Their clients' visits, spent and due moved too.
      await _reloadClients({for (final b in [...toAdd, ...nowCancelled]) b.customerId});
    }

    void onError(Object e) => debugPrint('[Stylux] new-bills listener failed, list stays static: $e');
    _live.add(_fs.watchBillsSince(from, branchId: _deskBranch).listen(onBills, onError: onError));
    _live.add(_fs.watchBillsChangedSince(from, branchId: _deskBranch).listen(onBills, onError: onError));
    _live.add(_fs.watchPaidBillsSince(from).listen((ids) async {
      for (final id in ids) {
        try {
          await _reloadPayments(id);
        } catch (e) {
          onError(e);
        }
      }
    }, onError: onError));
  }

  /// Puts what has really been paid on a bill, and its client's totals, into
  /// the loaded data. Read back rather than added on, so the device that took
  /// the money and every other one can both run it without counting twice.
  Future<void> _reloadPayments(String billId) async {
    Bill? find() => [...?state.value?.bills, ...?state.value?.olderUnpaidBills].where((b) => b.id == billId).firstOrNull;
    if (find() == null) return; // not loaded here, or another branch's
    final later = paymentsByMethod(await _fs.listPaymentsForBill(billId));
    final bill = find();
    final latest = state.value;
    if (bill == null || latest == null) return;
    Bill settle(Bill b) => b.id == billId ? b.withLaterPayments(later) : b;
    state = AsyncData(latest.copyWith(
      bills: latest.bills.map(settle).toList(),
      olderUnpaidBills: latest.olderUnpaidBills.map(settle).toList(),
    ));
    await _reloadClients({bill.customerId});
  }

  Future<void> _reloadClients(Set<String> ids) async {
    final fresh = {
      // '' is a walk-in's bill: no client to read.
      for (final c in await Future.wait(ids.where((id) => id.isNotEmpty).map(_fs.getCustomer)))
        if (c != null) c.id: customerFromFS(c),
    };
    final latest = state.value;
    if (latest == null) return;
    state = AsyncData(latest.copyWith(customers: [for (final c in latest.customers) fresh[c.id] ?? c]));
  }

  /// Keeps the dashboard's today figures live off the rollup document.
  ///
  /// Everything on the dashboard that can move during a working day moves
  /// because this one document changed, so watching it is enough - and it
  /// means a bill raised on another device shows up here without a reload.
  ///
  /// Week and month are carried forward rather than re-read: the earlier
  /// days in those windows are settled history that cannot change while the
  /// app is open, so subtracting the old today and adding the new one keeps
  /// them exact without touching the other ~36 rollup documents.
  void _watchTodayStats() {
    _live.add(_fs.watchTodayStats().listen((today) {
      final current = state.value;
      final previous = current?.dashboard;
      if (current == null || previous == null) return;

      final newToday = (today['todaySales'] as num).toDouble();
      final shift = newToday - previous.todaySales;
      final sold = (today['todayPackageSold'] as num).toDouble();
      final breakdown = today['todayPaymentBreakdown'] as Map<String, dynamic>;
      // A package sale moves the money with no bill, so sales alone won't do.
      if (shift == 0 &&
          (today['todayBillCount'] as int) == previous.todayBillCount &&
          sold == previous.todayPackageSold &&
          // A due collected moves only these two.
          (today['todayOutstanding'] as num) == previous.todayOutstanding &&
          (breakdown['CASH'] as num) + (breakdown['UPI'] as num) + (breakdown['CARD'] as num) ==
              previous.todayCash + previous.todayUpi + previous.todayCard) {
        return;
      }

      state = AsyncData(current.copyWith(
        dashboard: DashboardSummary(
          todaySales: newToday,
          weekSales: previous.weekSales + shift,
          monthSales: previous.monthSales + shift,
          todayCash: (breakdown['CASH'] as num).toDouble(),
          todayCard: (breakdown['CARD'] as num).toDouble(),
          todayUpi: (breakdown['UPI'] as num).toDouble(),
          todayOutstanding: (today['todayOutstanding'] as num).toDouble(),
          todayCustomersCount: today['todayCustomersCount'] as int,
          todayBillCount: today['todayBillCount'] as int,
          // Not carried by the rollup - these keep whatever the last full
          // load or local mutation established.
          todayAttendanceCount: previous.todayAttendanceCount,
          lowStockItemCount: previous.lowStockItemCount,
          todayPackageUsed: (today['todayPackageUsed'] as num).toDouble(),
          todayPackageSold: sold,
        ),
      ));
    }, onError: (Object e) {
      debugPrint('[Stylux] today-stats listener failed, dashboard stays static: $e');
    }));
  }

  Future<AppData> _loadAll(AuthState auth) => loadAppData(_fs, auth);

  // Every mutation marked with this is owner-only in firestore.rules too -
  // the rules are what actually stop anyone else. This only turns the
  // rules' bare "permission-denied" into a clear message, and fails before
  // any partial work (e.g. addEmployee creating a login with no profile).
  void _requireOwner() {
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthenticated) throw Exception('Not signed in');
    if (!auth.isOwner) throw Exception('Only the salon owner can do this');
  }

  /// The owner, or a receptionist (bills, dues, clients, packages - her own
  /// branch only; the rules check that too).
  void _requireBiller() {
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthenticated) throw Exception('Not signed in');
    if (!auth.canBill) throw Exception('Only the owner or the front desk can do this');
  }

  /// A receptionist works for one branch only.
  void _requireMyBranch(String branchId) {
    final auth = ref.read(authControllerProvider);
    if (auth.isReceptionist && branchId != auth.branchId) {
      throw Exception('You can only do this for your own branch');
    }
  }

  Future<void> refresh() async {
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthenticated) return;
    _reloads++; // this one is newer than any still running behind
    state = const AsyncLoading<AppData>().copyWithPrevious(state);
    state = await AsyncValue.guard(() => _loadAll(auth));
    final reloaded = state.value;
    if (reloaded != null) {
      _olderAttendanceExhausted = false;
    }
  }

  /// [refresh] after something already saved, without making anyone wait: an
  /// edited bill was safe in 2 seconds while the screen spun for 15 more.
  int _reloads = 0;
  Future<void> refreshBehind() async {
    try {
      final fs = _fs;
      final auth = ref.read(authControllerProvider);
      final before = {for (final b in state.value?.bills ?? const <Bill>[]) b.id};
      final mine = ++_reloads;
      var loaded = await _loadAll(auth);
      final live = state.value;
      if (live != null && missedMeanwhile(live.bills, loaded, before)) loaded = await _loadAll(auth);
      // A newer reload is on its way, or they signed out or into another salon.
      if (mine != _reloads || fs != _fs || ref.read(authControllerProvider).userId != auth.userId) return;
      state = AsyncData(loaded);
      _olderAttendanceExhausted = false;
    } catch (e) {
      // The bills themselves are right: the live listeners bring them.
      debugPrint('[Stylux] could not reload yet: $e');
    }
  }

  /// A bill just saved, with the server's own time on it. It is saved either
  /// way, so a dropped connection here must not look like a failure (it would
  /// be billed twice): then the bill as sent, at [at], will do.
  Future<FSBill> _readBack(FSBill sent, DateTime at) async {
    try {
      return await _fs.getBill(sent.id).timeout(const Duration(seconds: 5)) ?? sent.at(at);
    } catch (_) {
      return sent.at(at);
    }
  }

  // --- Branches ---

  Future<void> addBranch({required String name, String? address, String? phone}) async {
    _requireOwner();
    if (await _fs.isBranchNameTaken(name)) {
      throw Exception('A branch with this name already exists');
    }
    final createdFS = await _fs.createBranch(name: name, address: address, phone: phone);
    final created = branchFromFS(createdFS, employeeCount: 0, customerCount: 0, monthlyRevenue: 0);
    final current = state.value;
    if (current != null) state = AsyncData(current.copyWith(branches: [...current.branches, created]));
  }

  Future<void> updateBranch(String id, {String? name, String? address, String? phone, String? managerId, bool? active, double? lat, double? lng}) async {
    _requireOwner();
    String? managerName;
    if (managerId != null) {
      final manager = await _fs.getEmployee(managerId);
      if (manager == null) throw Exception('Manager must be an employee in this salon');
      if (manager.branchId != id) throw Exception('Manager must be an employee assigned to this branch');
      managerName = manager.name;
    }
    await _fs.updateBranch(id, {
      if (name != null) 'name': name,
      if (address != null) 'address': address,
      if (phone != null) 'phone': phone,
      if (managerId != null) 'managerId': managerId,
      if (active != null) 'active': active,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
    });
    // managerName is already resolved above (needed for validation anyway),
    // so the change can be patched into the loaded list without a refetch.
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(branches: [
      for (final b in current.branches)
        if (b.id != id)
          b
        else
          Branch(
            id: b.id,
            name: name ?? b.name,
            address: address ?? b.address,
            phone: phone ?? b.phone,
            active: active ?? b.active,
            lat: lat ?? b.lat,
            lng: lng ?? b.lng,
            managerId: managerId ?? b.managerId,
            managerName: managerId != null ? managerName : b.managerName,
            employeeCount: b.employeeCount,
            customerCount: b.customerCount,
            monthlyRevenue: b.monthlyRevenue,
          ),
    ]));
  }

  Branch _withEmployeeCountDelta(Branch b, int delta) => Branch(
        id: b.id,
        name: b.name,
        address: b.address,
        phone: b.phone,
        active: b.active,
        managerId: b.managerId,
        managerName: b.managerName,
        employeeCount: b.employeeCount + delta,
        customerCount: b.customerCount,
        monthlyRevenue: b.monthlyRevenue,
      );

  // --- Employees ---

  /// The owner, or the front desk adding a stylist to her own branch - then
  /// without pay ([baseSalary] null), which the owner sets afterwards.
  Future<void> addEmployee({
    required String name,
    required String phone,
    required String roleTitle,
    double? baseSalary,
    double serviceCommissionPct = 0,
    double productCommissionPct = 0,
    /// The receptionist's login. A stylist has none: the front desk and the
    /// owner bill, book and mark attendance for them.
    String email = '',
    String password = '',
    required String branchId,
    /// EMPLOYEE (a stylist) or RECEPTIONIST (the front desk).
    String role = 'EMPLOYEE',
  }) async {
    _requireBiller();
    _requireMyBranch(branchId);
    name = titleName(name);
    if (role != 'EMPLOYEE' && role != 'RECEPTIONIST') throw Exception('Unknown job: $role');
    final auth = ref.read(authControllerProvider);
    // Checked here too: the login is created before the rules see the profile.
    if (auth.isReceptionist && (role != 'EMPLOYEE' || baseSalary != null)) {
      throw Exception('Only the salon owner can add a receptionist or set pay');
    }
    if (role == 'RECEPTIONIST' && (email.isEmpty || password.isEmpty)) {
      throw Exception('A receptionist needs an email and password to sign in');
    }
    if (await _fs.isPhoneTaken(phone)) {
      throw Exception('An employee with this phone number already exists');
    }
    // Staff are branch-scoped (unlike customers, who are salon-wide), so the
    // branch has to resolve *and* still be open - hiring into a deactivated
    // branch used to be accepted silently and left the new employee on a
    // branch that no longer appears anywhere in the app.
    final branch = await _fs.getBranch(branchId);
    if (branch == null) throw Exception('Branch not found');
    if (!branch.active) throw Exception('"${branch.name}" is deactivated - reactivate it before assigning staff');
    final ownerApp = SalonAuth.currentApp(auth.salonId!);
    if (ownerApp == null) throw Exception('No initialized Firebase app for salon "${auth.salonId}"');
    // Creating the Auth account happens on a throwaway secondary app (see
    // SalonAuth.createEmployeeAccount) so the caller's own session here is
    // untouched; this client then writes the profile while still
    // authenticated as them, which is what firestore.rules requires.
    final uid = email.isEmpty ? _fs.newEmployeeId() : await SalonAuth.createEmployeeAccount(ownerApp, email, password);
    // `branch` above, not the loaded snapshot: it's the same name, fetched
    // fresh for the active-branch check, and reading it here means nothing
    // needs the pre-await snapshot (see the re-read note below).
    final branchName = branch.name;
    final fsEmployee = FSEmployee(
      id: uid,
      userId: uid,
      email: email,
      name: name,
      phone: phone,
      roleTitle: roleTitle,
      role: role,
      active: true,
      baseSalary: baseSalary ?? 0,
      serviceCommissionPct: serviceCommissionPct,
      productCommissionPct: productCommissionPct,
      branchId: branchId,
      branchName: branchName,
      paySet: baseSalary != null,
    );
    await _fs.writeEmployeeProfile(uid, fsEmployee);
    // Read only now that every await is done - see the note in addService.
    final latest = state.value;
    if (latest == null) return;
    final created = employeeFromFS(fsEmployee, canSeePay: auth.isOwner, forOwner: auth.isOwner && latest.plan.has(SalonFeature.pay));
    state = AsyncData(latest.copyWith(
      employees: [...latest.employees, created],
      branches: [for (final b in latest.branches) b.id == branchId ? _withEmployeeCountDelta(b, 1) : b],
    ));
  }

  Future<void> updateEmployee(String id, Map<String, dynamic> changes) async {
    _requireOwner();
    if (changes['name'] case final String name) changes = {...changes, 'name': titleName(name)};
    // The salon has one owner; deactivating or demoting yourself would lock
    // everyone out with no way back in the app. firestore.rules refuses it
    // as well.
    if (id == ref.read(authControllerProvider).userId &&
        (changes['active'] == false || (changes.containsKey('role') && changes['role'] != 'OWNER'))) {
      throw Exception('You cannot deactivate or change the role of your own owner account');
    }
    final newBranchId = changes['branchId'] as String?;
    if (newBranchId != null) {
      final branch = await _fs.getBranch(newBranchId);
      if (branch == null) throw Exception('Branch not found');
      // Same rule as addEmployee - you can move staff *out* of a deactivated
      // branch, never into one.
      final existingBranchId = state.value?.employeeById(id)?.branchId;
      if (!branch.active && newBranchId != existingBranchId) {
        throw Exception('"${branch.name}" is deactivated - reactivate it before assigning staff');
      }
    }
    await _fs.updateEmployee(id, changes);
    final current = state.value;
    if (current == null) return;
    final existing = current.employeeById(id);
    if (existing == null || (existing.payMissing && changes.containsKey('baseSalary'))) {
      // Not in the already-loaded roster (shouldn't happen) - fall back to
      // a full reload rather than silently dropping the change from state.
      // Or their pay was just set for the first time: the reload settles the
      // front-desk bills that were waiting for it.
      await refresh();
      return;
    }
    final branchChanged = newBranchId != null && newBranchId != existing.branchId;
    final updated = EmployeeProfile(
      id: existing.id,
      userId: existing.userId,
      email: existing.email,
      name: changes['name'] as String? ?? existing.name,
      phone: changes['phone'] as String? ?? existing.phone,
      roleTitle: changes['roleTitle'] as String? ?? existing.roleTitle,
      active: changes['active'] as bool? ?? existing.active,
      baseSalary: (changes['baseSalary'] as num?)?.toDouble() ?? existing.baseSalary,
      serviceCommissionPct: (changes['serviceCommissionPct'] as num?)?.toDouble() ?? existing.serviceCommissionPct,
      productCommissionPct: (changes['productCommissionPct'] as num?)?.toDouble() ?? existing.productCommissionPct,
      branchId: newBranchId ?? existing.branchId,
      branchName: branchChanged ? current.branchById(newBranchId)?.name : existing.branchName,
      role: existing.role,
      payMissing: existing.payMissing,
    );
    state = AsyncData(current.copyWith(
      employees: [for (final e in current.employees) e.id == id ? updated : e],
      branches: !branchChanged
          ? current.branches
          : [
              for (final b in current.branches)
                if (b.id == existing.branchId)
                  _withEmployeeCountDelta(b, -1)
                else if (b.id == newBranchId)
                  _withEmployeeCountDelta(b, 1)
                else
                  b,
            ],
    ));
  }

  // There's no Admin SDK to set another user's password client-side, so this
  // sends Firebase's own reset-link email instead. See salon_auth.dart's
  // sendPasswordResetEmail.
  Future<void> resetEmployeePassword(String id) async {
    _requireOwner();
    final auth = ref.read(authControllerProvider);
    final email = state.value?.employeeById(id)?.email;
    if (email == null || email.isEmpty) throw Exception('Employee not found');
    final app = SalonAuth.currentApp(auth.salonId!);
    if (app == null) throw Exception('No initialized Firebase app for salon "${auth.salonId}"');
    await SalonAuth.sendPasswordResetEmail(app, email);
  }

  // --- Customers ---

  // The client directory is deliberately salon-wide: one customer record is
  // visible and billable at every branch, so this takes no branchId and
  // never asks the caller for one. `branchId` stays on the document only as
  // "where they were first registered" (empty when unknown) - nothing reads
  // it to decide what a branch can see. A branch's client figure comes from
  // its bills instead (see firestore_app_data.dart).
  /// Returns the created client so a caller that opened the form mid-flow
  /// (the billing customer picker) can select them straight away instead of
  /// making the user find the name they just typed.
  /// Notes as stored: trimmed, null when empty, and capped so a pasted
  /// essay can't bloat the client document every device downloads.
  static String? _cleanNotes(String? notes) {
    final t = (notes ?? '').trim();
    if (t.isEmpty) return null;
    return t.length > 1000 ? t.substring(0, 1000) : t;
  }

  Future<Customer> addCustomer({
    required String name,
    required String phone,
    String? email,
    String? gender,
    bool? isVip,
    String? registeredAtBranchId,
    String? birthday,
    bool whatsappOptIn = false,
    String? notes,
  }) async {
    _requireBiller();
    _checkBirthday(birthday);
    final mobile = indianMobile(phone);
    if (mobile == null) throw PhoneProblem(_kPhoneHint);
    phone = mobile;
    if (await _fs.isCustomerPhoneTaken(phone)) {
      final whose = state.value?.customers.where((c) => indianMobile(c.phone) == mobile).firstOrNull;
      throw PhoneProblem('${whose?.name ?? 'Another client'} already has this phone number');
    }
    // Who added this client, resolved from the already-loaded snapshot -
    // no extra read. Falls back to the signed-in display name when the
    // employee list has not landed yet (staff open this straight off a cold
    // start), so the stamp is never silently dropped.
    final auth = ref.read(authControllerProvider);
    final creator = state.value?.employeeById(auth.userId ?? '');
    final createdFS = await _fs.createCustomer(FSCustomer(
      id: '',
      name: name,
      phone: phone,
      email: email,
      gender: gender,
      isVip: isVip ?? false,
      branchId: registeredAtBranchId ?? '',
      createdById: auth.userId,
      createdByName: creator?.name ?? auth.name,
      birthday: birthday,
      whatsappOptIn: whatsappOptIn,
      notes: _cleanNotes(notes),
    ));
    final created = customerFromFS(createdFS);
    final current = state.value;
    if (current != null) state = AsyncData(current.copyWith(customers: [created, ...current.customers]));
    return created;
  }

  /// Edit client: their details, not their history. Visits, spend, dues and
  /// who added them stay as they are; past bills keep the name they were
  /// billed under (each bill has its own copy). Owner only, like adding.
  Future<Customer> updateCustomer(
    String id, {
    required String name,
    required String phone,
    String? email,
    String? gender,
    String? birthday,
    required bool whatsappOptIn,
    String? notes,
  }) async {
    _requireBiller();
    final current = state.value;
    final match = current?.customers.where((c) => c.id == id) ?? const Iterable<Customer>.empty();
    if (match.isEmpty) throw Exception('Client not found');
    final existing = match.first;
    final trimmedName = name.trim();
    var trimmedPhone = phone.trim();
    if (trimmedName.isEmpty) throw Exception('Name is required');
    if (trimmedPhone.isEmpty) throw Exception('Phone number is required');
    // Checked only when the number changes, so a client saved before this
    // check with an odd number can still have their other details edited.
    if (trimmedPhone != existing.phone) {
      final mobile = indianMobile(trimmedPhone);
      if (mobile == null) throw PhoneProblem(_kPhoneHint);
      trimmedPhone = mobile;
    }
    _checkBirthday(birthday);
    if (trimmedPhone != existing.phone && await _fs.isCustomerPhoneTaken(trimmedPhone)) {
      throw PhoneProblem('Another client already has this phone number');
    }
    final cleanEmail = (email ?? '').trim().isEmpty ? null : email!.trim();
    final consent = _consentStamp(was: existing.whatsappOptIn, now: whatsappOptIn);
    await _fs.updateCustomer(id, {
      'name': trimmedName,
      'phone': trimmedPhone,
      'email': cleanEmail,
      'gender': gender,
      'birthday': birthday,
      'whatsappOptIn': whatsappOptIn,
      'notes': _cleanNotes(notes),
      ...consent.changes,
    });
    final updated = Customer(
      id: existing.id,
      name: trimmedName,
      phone: trimmedPhone,
      email: cleanEmail,
      gender: gender,
      notes: _cleanNotes(notes),
      isVip: existing.isVip,
      branchId: existing.branchId,
      createdAt: existing.createdAt,
      visitCount: existing.visitCount,
      totalSpent: existing.totalSpent,
      outstandingBalance: existing.outstandingBalance,
      lastVisitAt: existing.lastVisitAt,
      lastReminderAt: existing.lastReminderAt,
      serviceReminders: existing.serviceReminders,
      archived: existing.archived,
      createdById: existing.createdById,
      createdByName: existing.createdByName,
      birthday: birthday,
      whatsappOptIn: whatsappOptIn,
      whatsappConsentAt: consent.changes.isEmpty ? existing.whatsappConsentAt : consent.at,
      whatsappConsentByName: consent.changes.isEmpty ? existing.whatsappConsentByName : consent.byName,
    );
    // Re-read after the await - see the note in archiveCustomer.
    final latest = state.value;
    if (latest != null) {
      state = AsyncData(latest.copyWith(customers: [
        for (final c in latest.customers) c.id == id ? updated : c,
      ]));
    }
    return updated;
  }

  /// The owner's VIP mark on a client (the badge; see data/vip.dart for the
  /// automatic by-spend VIP, which needs no write).
  Future<void> setCustomerVip(String id, bool vip) async {
    _requireOwner();
    await _fs.updateCustomer(id, {'isVip': vip});
    // Re-read after the await - see the note in archiveCustomer.
    final latest = state.value;
    if (latest == null) return;
    state = AsyncData(latest.copyWith(customers: [
      for (final c in latest.customers) c.id == id ? c.copyWith(isVip: vip) : c,
    ]));
  }

  /// This client's own reminders ("beard every 5 days"), replacing the ones
  /// they had. Empty = back to the salon's usual 21 days.
  Future<void> setServiceReminders(String id, Map<String, ServiceReminder> reminders) async {
    _requireBiller();
    if (reminders.values.any((r) => r.days < 1 || r.days > 365)) {
      throw Exception('Reminder days must be between 1 and 365');
    }
    await _fs.setServiceReminders(id, reminders);
    // Re-read after the await - see the note in archiveCustomer.
    final latest = state.value;
    if (latest == null) return;
    state = AsyncData(latest.copyWith(customers: [
      for (final c in latest.customers) c.id == id ? c.copyWith(serviceReminders: reminders) : c,
    ]));
  }

  /// Birthday and WhatsApp consent on their own - the quick dialog on the
  /// Birthdays page. Edit client (updateCustomer) covers everything else.
  Future<void> updateCustomerWhatsApp(
    String id, {
    required String? birthday,
    required bool whatsappOptIn,
  }) async {
    _requireOwner();
    _checkBirthday(birthday);
    final before = state.value?.customers.where((c) => c.id == id) ?? const Iterable<Customer>.empty();
    final consent = _consentStamp(was: before.isEmpty ? false : before.first.whatsappOptIn, now: whatsappOptIn);
    await _fs.updateCustomer(id, {'birthday': birthday, 'whatsappOptIn': whatsappOptIn, ...consent.changes});
    // Re-read after the await - see the note in archiveCustomer.
    final latest = state.value;
    if (latest == null) return;
    state = AsyncData(latest.copyWith(customers: [
      for (final c in latest.customers)
        if (c.id != id)
          c
        else
          Customer(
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
            birthday: birthday,
            whatsappOptIn: whatsappOptIn,
            whatsappConsentAt: consent.changes.isEmpty ? c.whatsappConsentAt : consent.at,
            whatsappConsentByName: consent.changes.isEmpty ? c.whatsappConsentByName : consent.byName,
          ),
    ]));
  }

  /// The Firestore stamps for a change to a client's WhatsApp tick (see
  /// SalonFirestore.consentChanges), plus what to show locally until the
  /// next load brings the server time.
  ({Map<String, dynamic> changes, DateTime at, String? byName}) _consentStamp({required bool was, required bool now}) {
    final auth = ref.read(authControllerProvider);
    final byName = state.value?.employeeById(auth.userId ?? '')?.name ?? auth.name;
    return (
      changes: SalonFirestore.consentChanges(was: was, now: now, byId: auth.userId, byName: byName),
      at: DateTime.now(),
      byName: byName,
    );
  }

  /// "MM-DD" or nothing - the exact shape functions/index.js matches on, so a
  /// malformed value would mean a birthday that silently never gets wished.
  void _checkBirthday(String? birthday) {
    if (birthday == null) return;
    final match = RegExp(r'^(\d{2})-(\d{2})$').firstMatch(birthday);
    final month = int.tryParse(match?.group(1) ?? '') ?? 0;
    final day = int.tryParse(match?.group(2) ?? '') ?? 0;
    if (month < 1 || month > 12 || day < 1 || day > daysInBirthdayMonth(month)) {
      throw Exception('Invalid birthday');
    }
  }

  // firestore.rules blocks customer deletes on purpose ("customer history
  // should never disappear"), so removing a client is an archive flag, not a
  // delete: the doc and every bill that references it stay put, the client
  // just stops appearing anywhere in the app (see firestore_app_data.dart,
  // which filters archived rows out of the snapshot). Reversible from the
  // Firebase Console by setting archived back to false.
  Future<void> archiveCustomer(String id) async {
    _requireOwner();
    final current = state.value;
    if (current == null) throw Exception('Not ready yet - try again in a moment');
    final match = current.customers.where((c) => c.id == id);
    if (match.isEmpty) throw Exception('Client not found');

    await _fs.updateCustomer(id, {'archived': true});
    // Re-read after the await - see the note in addService. The record being
    // moved is re-resolved too, so a balance that recordPayment patched
    // while this write was in flight moves across with it.
    final latest = state.value ?? current;
    final moved = latest.customers.where((c) => c.id == id);
    state = AsyncData(latest.copyWith(
      customers: latest.customers.where((c) => c.id != id).toList(),
      archivedCustomers: [moved.isEmpty ? match.first : moved.first, ...latest.archivedCustomers],
    ));
  }

  // The inverse - puts a client back in the directory (and back in every
  // picker) without touching anything else on their record.
  Future<void> unarchiveCustomer(String id) async {
    _requireOwner();
    final current = state.value;
    if (current == null) throw Exception('Not ready yet - try again in a moment');
    final match = current.archivedCustomers.where((c) => c.id == id);
    if (match.isEmpty) throw Exception('Client not found');

    await _fs.updateCustomer(id, {'archived': false});
    // Re-read after the await - see the note in archiveCustomer.
    final latest = state.value ?? current;
    final moved = latest.archivedCustomers.where((c) => c.id == id);
    state = AsyncData(latest.copyWith(
      archivedCustomers: latest.archivedCustomers.where((c) => c.id != id).toList(),
      customers: [moved.isEmpty ? match.first : moved.first, ...latest.customers],
    ));
  }

  /// Erases an archived client's personal details for good (a client asked
  /// to be forgotten). Only from the archive, so it is always two deliberate
  /// steps. Also finishes an erase that stopped partway (erased but not
  /// erasureDone). See SalonFirestore.eraseCustomer for what goes and what
  /// stays; reloads afterwards so bills in memory show the new name.
  Future<void> eraseCustomer(String id) async {
    _requireOwner();
    final current = state.value;
    if (current == null) throw Exception('Not ready yet - try again in a moment');
    final match = current.archivedCustomers.where((c) => c.id == id);
    if (match.isEmpty) throw Exception('Archive the client first');
    if (match.first.erasureDone) return;
    final auth = ref.read(authControllerProvider);
    await _fs.eraseCustomer(id, byId: auth.userId ?? '');
    await refresh();
  }

  /// The retention clean-up: erases every client [clientsPastRetention]
  /// finds (archiving first, as the one-at-a-time erase needs), then reloads
  /// once. Worked out again here from the live snapshot rather than trusted
  /// from the screen. Returns how many were erased; a failure part-way
  /// leaves the rest for next time, and a half-done one shows "Finish
  /// erasing" like any other.
  Future<int> eraseClientsPastRetention() async {
    _requireOwner();
    final current = state.value;
    if (current == null) throw Exception('Not ready yet - try again in a moment');
    final due = clientsPastRetention(
      [...current.customers, ...current.archivedCustomers],
      current.clientPackages,
      DateTime.now(),
    );
    final byId = ref.read(authControllerProvider).userId ?? '';
    var done = 0;
    try {
      for (final c in due) {
        if (!c.archived) await _fs.updateCustomer(c.id, {'archived': true});
        await _fs.eraseCustomer(c.id, byId: byId);
        done++;
      }
    } finally {
      if (done > 0) await refresh();
    }
    return done;
  }

  // On-demand, not part of AppData - a customer's full visit history isn't
  // needed until their profile is actually opened, and pulling it from the
  // capped `bills` list in AppData would silently miss older visits once a
  // salon has more than listBills()'s page size in total.
  /// [withCancelled] only for the client's data export; every screen adds
  /// these up.
  Future<List<Bill>> loadBillsForCustomer(String customerId, {bool withCancelled = false}) async {
    final billsFS = (await _fs.listBillsForCustomer(customerId, branchId: _deskBranch))
        .where((b) => withCancelled || !b.cancelled)
        .toList();
    // Items and payments are independent of each other, so they go out
    // together rather than one after the other.
    final itemsFuture = Future.wait(billsFS.map((b) => _fs.listBillItems(b.id)));
    // Payments have to be folded in here, exactly as loadAppData does it.
    // Without them a bill's amountPaid is only what was taken at the counter,
    // so a later settlement was invisible on this path: the client detail
    // page showed a ₹500 bill part-paid ₹300 as ₹300 still owed while the
    // dues list - which does fold payments in - showed the correct ₹200. Two
    // screens one tap apart disagreeing about what a client owes is worse
    // than either number being wrong on its own.
    final paymentsFuture = _fs.listPaymentsForBills(billsFS);
    final itemsByBill = await itemsFuture;
    final paymentsByBill = await paymentsFuture;
    return [
      for (var i = 0; i < billsFS.length; i++)
        billFromFS(
          billsFS[i],
          items: itemsByBill[i],
          payments: paymentsByBill[billsFS[i].id] ?? const [],
        ),
    ];
  }

  // --- Catalog ---

  Future<ServiceCategory> addServiceCategory(String name) async {
    _requireOwner();
    if (await _fs.isServiceCategoryNameTaken(name)) {
      throw Exception('A category with this name already exists');
    }
    final createdFS = await _fs.createServiceCategory(name);
    final created = categoryFromFS(createdFS);
    final current = state.value;
    if (current != null) state = AsyncData(current.copyWith(categories: [...current.categories, created]));
    return created;
  }

  /// Sells [plan] to a client: money in today, credit for them until it
  /// expires. The sale is its own record, not a bill, because no work was
  /// done yet - see data/client_package.dart.
  Future<ClientPackage> sellPackage({
    required String customerId,
    required String branchId,
    required PackagePlan plan,
    required String paymentMethod,
  }) async {
    _requireBiller();
    _requireMyBranch(branchId);
    final problem = plan.problem;
    if (problem != null) throw Exception(problem);
    if (!plan.onSaleAt(DateTime.now())) throw Exception('This package is no longer on sale');
    final sold = await _fs.sellPackage(
      customerId: customerId,
      branchId: branchId,
      plan: plan,
      paymentMethod: paymentMethod,
      soldBy: ref.read(authControllerProvider).userId ?? '',
    );
    final latest = state.value;
    if (latest != null) state = AsyncData(latest.copyWith(clientPackages: [sold, ...latest.clientPackages]));
    return sold;
  }

  /// Replaces the salon's list of packages on offer. Packages already sold
  /// keep the terms they were sold on.
  Future<void> savePackagePlans(List<PackagePlan> plans) async {
    _requireOwner();
    for (final plan in plans) {
      final problem = plan.problem;
      if (problem != null) throw Exception(problem);
    }
    await updateSettings({'packagePlans': [for (final p in plans) p.toMap()]});
  }

  /// Replaces the salon's offers. Bills already made keep what they got.
  Future<void> saveOffers(List<Offer> offers) async {
    _requireOwner();
    for (final offer in offers) {
      final problem = offer.problem;
      if (problem != null) throw Exception(problem);
    }
    // A bill keeps only the offer's name, so two must not share one.
    if ({for (final o in offers) o.name.trim().toLowerCase()}.length != offers.length) {
      throw Exception('You already have an offer with this name');
    }
    await updateSettings({'offers': [for (final o in offers) o.toMap()]});
  }

  /// Adds whatever of [menu] the salon doesn't have yet, so it's safe to run
  /// twice. Returns how many services were added.
  Future<int> loadSalonMenu(SalonMenu menu) async {
    _requireOwner();
    final current = state.value;
    if (current == null) throw Exception('Not ready yet - try again in a moment');
    final toAdd = menuEntriesToAdd(menu.services, current.services);
    if (toAdd.isNotEmpty) await _fs.createMenuServices(toAdd, current.categories);
    if (menu.packagePlans.isNotEmpty && (current.settings?.packagePlans.isEmpty ?? true)) {
      await savePackagePlans(menu.packagePlans);
    }
    await refresh();
    return toAdd.length;
  }

  /// Renames, reprices or re-files a service. Only future bills see the
  /// change: every bill line keeps its own copy of the name and price it was
  /// rung at. [audience] is the new value (null = both); [categoryId] null
  /// leaves the category as it is.
  Future<void> updateService(
    String id, {
    required String name,
    required double price,
    int? reminderDays,
    String? categoryId,
    String? audience,
    bool priceVaries = false,
    List<double> priceOptions = const [],
    List<String> priceNames = const [],
    List<String> branchIds = const [],
    Map<String, double> branchPrices = const {},
  }) async {
    _requireOwner();
    _checkReminderDays(reminderDays);
    _checkBranchMenu(branchIds, branchPrices);
    final current = state.value;
    final match = current?.services.where((s) => s.id == id) ?? const Iterable<SalonService>.empty();
    if (match.isEmpty) throw Exception('Service not found');
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw Exception('Service name is required');
    if (price <= 0 && !priceVaries) throw Exception('Enter a price above zero');
    final existing = match.first;
    final newCategoryId = categoryId ?? existing.categoryId;
    final categoryMatch = current?.categories.where((c) => c.id == newCategoryId) ?? const Iterable<ServiceCategory>.empty();
    final newCategoryName = categoryMatch.isEmpty ? existing.categoryName : categoryMatch.first.name;
    final refiled = newCategoryId != existing.categoryId || audience != existing.audience;
    if ((trimmed != existing.name || refiled) &&
        await _fs.isServiceNameTaken(trimmed, categoryId: newCategoryId, audience: audience, exceptId: id)) {
      throw Exception('This category already has a service with this name');
    }
    await _fs.updateService(id, {
      'name': trimmed,
      'price': price,
      'reminderDays': reminderDays,
      'categoryId': newCategoryId,
      'categoryName': newCategoryName,
      'audience': audience,
      'priceVaries': priceVaries,
      'priceOptions': priceOptions,
      'priceNames': priceNames,
      'branchIds': branchIds,
      'branchPrices': branchPrices,
    });
    // Re-read after the await - see addService.
    final latest = state.value;
    if (latest == null) return;
    state = AsyncData(latest.copyWith(services: [
      for (final s in latest.services)
        s.id == id
            ? SalonService(
                id: s.id,
                name: trimmed,
                price: price,
                categoryId: newCategoryId,
                categoryName: newCategoryName,
                reminderDays: reminderDays,
                audience: audience,
                priceVaries: priceVaries,
                priceOptions: priceOptions,
                priceNames: priceNames,
                branchIds: branchIds,
                branchPrices: branchPrices,
              )
            : s,
    ]));
  }

  Future<void> addService({
    required String name,
    required double price,
    required String categoryId,
    int? reminderDays,
    String? audience,
    bool priceVaries = false,
    List<double> priceOptions = const [],
    List<String> priceNames = const [],
    List<String> branchIds = const [],
    Map<String, double> branchPrices = const {},
  }) async {
    _requireOwner();
    _checkReminderDays(reminderDays);
    _checkBranchMenu(branchIds, branchPrices);
    final current = state.value;
    final categoryMatch = current?.categories.where((c) => c.id == categoryId) ?? const Iterable.empty();
    if (categoryMatch.isEmpty) throw Exception('Service category not found');
    if (await _fs.isServiceNameTaken(name, categoryId: categoryId, audience: audience)) {
      throw Exception('This category already has a service with this name');
    }
    final categoryName = categoryMatch.first.name;
    final createdFS = await _fs.createService(FSService(
      id: '',
      name: name,
      price: price,
      categoryId: categoryId,
      categoryName: categoryName,
      reminderDays: reminderDays,
      audience: audience,
      priceVaries: priceVaries,
      priceOptions: priceOptions,
      priceNames: priceNames,
      branchIds: branchIds,
      branchPrices: branchPrices,
    ));
    final created = serviceFromFS(createdFS);
    // Re-read rather than patching the pre-await `current`: anything that
    // landed while the write was in flight (a bill, a clock-in, a refresh)
    // would otherwise be thrown away when the whole snapshot is replaced
    // with the stale one plus this service. Same reason as recordPayment.
    final latest = state.value;
    if (latest != null) state = AsyncData(latest.copyWith(services: [...latest.services, created]));
  }

  /// The Services page's branch view: which branches offer [id] and its
  /// price at each. Only these two fields change.
  Future<void> setServiceBranchMenu(
    String id, {
    required List<String> branchIds,
    required Map<String, double> branchPrices,
  }) async {
    _requireOwner();
    _checkBranchMenu(branchIds, branchPrices);
    await _fs.updateService(id, {'branchIds': branchIds, 'branchPrices': branchPrices});
    final latest = state.value;
    if (latest == null) return;
    state = AsyncData(latest.copyWith(services: [
      for (final s in latest.services) s.id == id ? s.copyWith(branchIds: branchIds, branchPrices: branchPrices) : s,
    ]));
  }

  /// Which branches sell a product and its price at each - the Products
  /// page's "Remove from <branch>" and "Add here".
  Future<void> setProductBranchMenu(
    String id, {
    required List<String> branchIds,
    required Map<String, double> branchPrices,
  }) async {
    _requireOwner();
    _checkBranchMenu(branchIds, branchPrices);
    await _fs.updateInventoryItem(id, {'branchIds': branchIds, 'branchPrices': branchPrices});
    final latest = state.value;
    if (latest == null) return;
    state = AsyncData(latest.copyWith(inventory: [
      for (final i in latest.inventory) i.id == id ? i.copyWith(branchIds: branchIds, branchPrices: branchPrices) : i,
    ]));
  }

  /// Branch tags must name real branches and branch prices be above zero -
  /// rules don't look inside a service, so this is the only check.
  void _checkBranchMenu(List<String> branchIds, Map<String, double> branchPrices) {
    final known = {for (final b in state.value?.branches ?? const <Branch>[]) b.id};
    if ([...branchIds, ...branchPrices.keys].any((id) => !known.contains(id))) throw Exception('Branch not found');
    if (branchPrices.values.any((p) => p <= 0)) throw Exception('Enter a branch price above zero');
  }

  /// A service's own come-back gap: blank, or the 7-120 days the WhatsApp
  /// functions accept (whatsapp_core.MIN/MAX_REMINDER_DAYS).
  void _checkReminderDays(int? days) {
    if (days != null && (days < 7 || days > 120)) {
      throw Exception('Reminder days must be between 7 and 120, or left blank');
    }
  }

  Future<void> addInventoryItem({
    required String sku,
    required String name,
    required String category,
    required double price,
    required double costPrice,
    int? stockCount,
    int? minAlertThreshold,
    List<String> branchIds = const [],
    /// Where the opening stock is; null = the main branch.
    String? stockBranchId,
  }) async {
    _requireOwner();
    _checkBranchMenu(branchIds, const {});
    final shelf = stockBranchId ??
        mainBranchId([for (final b in state.value?.branches ?? const <Branch>[]) (id: b.id, name: b.name)]);
    // Most small salons don't label stock with SKUs, so a blank one gets a
    // generated code (HAIR-482) instead of blocking the form.
    if (sku.trim().isEmpty) {
      final letters = name.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
      final prefix = letters.isEmpty ? 'ITEM' : letters.substring(0, letters.length < 4 ? letters.length : 4);
      final random = Random();
      do {
        sku = '$prefix-${100 + random.nextInt(900)}';
      } while (await _fs.isSkuTaken(sku));
    } else if (await _fs.isSkuTaken(sku)) {
      throw Exception('An inventory item with this SKU already exists');
    }
    final createdFS = await _fs.createInventoryItem(FSInventoryItem(
      id: '',
      sku: sku,
      name: name,
      category: category,
      price: price,
      costPrice: costPrice,
      stockCount: stockCount ?? 0,
      minAlertThreshold: minAlertThreshold ?? 5,
      branchIds: branchIds,
      branchStock: shelf == null ? const {} : {shelf: stockCount ?? 0},
    ));
    final created = inventoryFromFS(createdFS);
    final current = state.value;
    if (current != null) state = AsyncData(current.copyWith(inventory: [...current.inventory, created]));
  }

  /// Takes a service off the menu. Not a delete - see FSService.archived.
  Future<void> removeService(String id) async {
    _requireOwner();
    await _fs.updateService(id, {'archived': true});
    final latest = state.value;
    if (latest != null) {
      state = AsyncData(latest.copyWith(services: latest.services.where((s) => s.id != id).toList()));
    }
  }

  /// Puts a service just removed back on the menu (Undo).
  Future<void> restoreService(SalonService service) async {
    _requireOwner();
    await _fs.updateService(service.id, {'archived': false});
    final latest = state.value;
    if (latest != null && !latest.services.any((s) => s.id == service.id)) {
      state = AsyncData(latest.copyWith(services: [...latest.services, service]));
    }
  }

  /// Puts a product just removed back in the catalog (Undo).
  Future<void> restoreInventoryItem(InventoryItem item) async {
    _requireOwner();
    await _fs.updateInventoryItem(item.id, {'archived': false});
    final latest = state.value;
    if (latest != null && !latest.inventory.any((i) => i.id == item.id)) {
      state = AsyncData(latest.copyWith(inventory: [...latest.inventory, item]));
    }
  }

  /// Takes a product out of the catalog. Not a delete - see FSService.archived.
  Future<void> removeInventoryItem(String id) async {
    _requireOwner();
    await _fs.updateInventoryItem(id, {'archived': true});
    final latest = state.value;
    if (latest != null) {
      state = AsyncData(latest.copyWith(inventory: latest.inventory.where((i) => i.id != id).toList()));
    }
  }

  /// Everything about a product except its stock count (that's
  /// updateInventoryStock) and SKU. Like services, past bills keep the
  /// name and price they were sold at.
  Future<void> updateInventoryDetails(
    String id, {
    required String name,
    required String category,
    required double price,
    required double costPrice,
    required int minAlertThreshold,
    Map<String, double>? branchPrices,
  }) async {
    _requireOwner();
    if (branchPrices != null) _checkBranchMenu(const [], branchPrices);
    final trimmedName = name.trim();
    final trimmedCategory = category.trim();
    if (trimmedName.isEmpty || trimmedCategory.isEmpty) throw Exception('Name and category are required');
    if (price <= 0) throw Exception('Enter a selling price above zero');
    if (costPrice < 0 || minAlertThreshold < 0) throw Exception('Cost price and low-stock alert cannot be negative');
    await _fs.updateInventoryItem(id, {
      'name': trimmedName,
      'category': trimmedCategory,
      'price': price,
      'costPrice': costPrice,
      'minAlertThreshold': minAlertThreshold,
      if (branchPrices != null) 'branchPrices': branchPrices,
    });
    final latest = state.value;
    if (latest == null) return;
    state = AsyncData(latest.copyWith(
      inventory: [
        for (final i in latest.inventory)
          i.id != id
              ? i
              : i.copyWith(
                  name: trimmedName,
                  category: trimmedCategory,
                  price: price,
                  costPrice: costPrice,
                  minAlertThreshold: minAlertThreshold,
                  branchPrices: branchPrices,
                ),
      ],
    ));
  }

  /// Sets the units on the shelf at the branches in [counts]; the others
  /// keep theirs, and the salon total is their sum.
  Future<void> updateInventoryStock(String id, Map<String, int> counts) async {
    _requireOwner();
    if (counts.values.any((n) => n < 0)) throw Exception('Stock cannot be negative');
    _checkBranchMenu(counts.keys.toList(), const {});
    final current = state.value;
    final item = current?.inventory.where((i) => i.id == id).firstOrNull;
    if (current == null || item == null) throw Exception('Product not found');
    final branchStock = {...item.branchStock, ...counts};
    final total = branchStock.values.fold(0, (a, b) => a + b);
    await _fs.updateInventoryItem(id, {'branchStock': branchStock, 'stockCount': total});
    final latest = state.value ?? current;
    state = AsyncData(latest.copyWith(
      inventory: [
        for (final i in latest.inventory) i.id == id ? i.copyWith(stockCount: total, branchStock: branchStock) : i,
      ],
    ));
  }

  // --- Billing ---

  Future<Bill> createBill({
    /// '' = a walk-in with no client record, allowed only on Basic
    /// (data/salon_plan.dart).
    required String customerId,
    required String branchId,
    required String paymentMethod,
    double? discountAmount,
    required List<BillItemInput> items,
    /// What the client is handing over now. null = the whole bill (the
    /// ordinary case); 0 = paying entirely later. The balance becomes a due
    /// against the customer - see SalonFirestore.recordPayment for settling.
    /// With [packageCredit] this is what's paid on top of the credit.
    double? amountPaidNow,
    /// Prepaid credit to spend on this bill, up to its total.
    double packageCredit = 0,
    /// Why the discount was given. A receptionist must say.
    String? discountReason,
    /// Owner only: the bill this one corrects, and why. It is cancelled
    /// first, so its stock and package credit are free for this one.
    Bill? replaces,
    String? editReason,
    /// Owner only: the earlier day a missed bill belongs to.
    DateTime? oldDay,
  }) async {
    _requireBiller();
    // shortcut: no time is asked, so Reports' busy hours counts it at noon.
    final oldBillAt = oldDay == null ? null : DateTime(oldDay.year, oldDay.month, oldDay.day, 12);
    if (oldBillAt != null) {
      _requireOwner();
      final now = DateTime.now();
      if (!oldBillAt.isBefore(DateTime(now.year, now.month, now.day))) throw Exception('An old bill must be for a day before today');
    }
    if (replaces != null) {
      _requireOwner();
      if ((editReason ?? '').trim().isEmpty) throw Exception('Say why the bill is being changed');
      if (replaces.createdAt == null) throw Exception('This bill is still saving - try again in a moment');
    }
    _requireMyBranch(branchId);
    final auth = ref.read(authControllerProvider);
    final current = state.value;
    if (current == null) throw Exception('Not ready yet - try again in a moment');
    // A receptionist's bill gets its commission from the owner's app (she
    // can't see anyone's commission %) - see SalonFirestore.settleReceptionBills.
    final atDesk = auth.isReceptionist;
    final anyDiscount = (discountAmount ?? 0) > 0 || items.any((i) => (i.discountAmount ?? 0) > 0);
    if (atDesk && anyDiscount && (discountReason ?? '').trim().isEmpty) {
      throw Exception('Say why the discount was given');
    }

    final customer = current.customers.where((c) => c.id == customerId).firstOrNull;
    // Correcting a walk-in's bill may leave it a walk-in, whatever the plan.
    final walkInOk = customerId.isEmpty &&
        (!current.plan.isFull || (replaces != null && replaces.customerId.isEmpty));
    if (customer == null && !walkInOk) throw Exception('Choose a client first');
    if (current.branchById(branchId) == null) throw Exception('Branch not found');

    // Resolve catalog price, employee commission rate, and stock
    // availability for every item up front, exactly like bill.service.ts's
    // BillService.create used to do before its transaction - so a bad input
    // fails fast with a clear message instead of partway through the
    // Firestore transaction.
    final drafts = <BillItemDraft>[];
    for (final item in items) {
      final employee = current.employeeById(item.employeeId);
      if (employee == null || !employee.active) throw Exception('Employee not found or inactive');
      // Commission is fixed on the bill, so 0% now would be 0% for good.
      if (employee.payMissing) throw Exception("Set ${employee.name}'s pay in Team before billing them");

      double catalogPrice;
      String? serviceName;
      String? productName;
      double unitCost = 0;
      String? categoryId;
      final quantity = item.quantity ?? 1;

      if (item.type == 'SERVICE') {
        if (!current.services.any((s) => s.id == item.serviceId)) throw Exception('Service not found');
        // This branch's menu and price (data/branch_menu.dart).
        final match = servicesAt(current.services, branchId).where((s) => s.id == item.serviceId);
        if (match.isEmpty) {
          final name = current.services.firstWhere((s) => s.id == item.serviceId).name;
          throw Exception("$name isn't offered at ${current.branchById(branchId)?.name ?? 'this branch'}");
        }
        catalogPrice = match.first.price;
        // Each stylist's share isn't the price that was picked; their sum is.
        final shares = items.where((i) => i.serviceId == item.serviceId);
        serviceName = billLineName(match.first, current.services,
            price: item.unitPrice == null ? null : shares.fold<double>(0, (sum, i) => sum + (i.unitPrice ?? 0)));
        categoryId = match.first.categoryId.isEmpty ? null : match.first.categoryId;
      } else {
        if (!current.inventory.any((i) => i.id == item.inventoryItemId)) throw Exception('Inventory item not found');
        // This branch's products and price (data/branch_menu.dart).
        final match = productsAt(current.inventory, branchId).where((i) => i.id == item.inventoryItemId);
        if (match.isEmpty) {
          final name = current.inventory.firstWhere((i) => i.id == item.inventoryItemId).name;
          throw Exception("$name isn't sold at ${current.branchById(branchId)?.name ?? 'this branch'}");
        }
        // What the bill being corrected took comes back first.
        final returning = replaces == null || replaces.isCancelled || replaces.branchId != branchId
            ? 0
            : replaces.items
                .where((i) => i.inventoryItemId == item.inventoryItemId)
                .fold(0, (sum, i) => sum + i.quantity);
        final available = match.first.stockCount + returning;
        if (available < quantity) {
          throw Exception('Insufficient stock for ${match.first.name} (have $available, need $quantity)');
        }
        catalogPrice = match.first.price;
        productName = match.first.name;
        unitCost = match.first.costPrice;
      }

      final unitPrice = item.unitPrice ?? catalogPrice;
      final variesOnBill = item.type == 'SERVICE' &&
          current.services.any((s) => s.id == item.serviceId && s.priceVaries);
      if (variesOnBill && unitPrice <= 0) {
        throw Exception('Enter the price for $serviceName');
      }
      if (!variesOnBill && item.unitPrice != null && item.unitPrice != catalogPrice && (item.priceOverrideReason == null || item.priceOverrideReason!.isEmpty)) {
        throw Exception('priceOverrideReason is required to override the catalog price${productName != null ? ' for $productName' : ''}');
      }

      drafts.add(BillItemDraft(
        type: item.type,
        serviceId: item.serviceId,
        serviceName: serviceName,
        inventoryItemId: item.inventoryItemId,
        productName: productName,
        employeeId: item.employeeId,
        employeeName: employee.name,
        quantity: quantity,
        unitPrice: unitPrice,
        discountAmount: item.discountAmount ?? 0,
        commissionPct: atDesk ? 0 : (item.type == 'SERVICE' ? employee.serviceCommissionPct : employee.productCommissionPct),
        unitCost: unitCost,
        categoryId: categoryId,
        priceOverrideReason: item.priceOverrideReason,
      ));
    }

    // For Reports: a first ever visit, and a visit within 30 days of the
    // WhatsApp come-back reminder (the reminder gets the credit).
    final reminderAt = customer?.lastReminderAt;
    final ownReminders = customer?.serviceReminders ?? const <String, ServiceReminder>{};
    final visit = replaces?.createdAt ?? oldBillAt ?? DateTime.now();
    var reminderReturn =
        reminderAt != null && !reminderAt.isAfter(visit) && visit.difference(reminderAt).inDays <= 30;
    var firstVisit = customer?.visitCount == 0;
    // The come-back reminder's date when a service on this bill has its own
    // gap (the earliest wins); null leaves the client on the salon's general
    // gap. See functions/index.js runDailyMessages.
    final served = [for (final d in drafts) if (d.type == 'SERVICE') d.serviceId];
    final ownGap = earliestServiceReminderDays([
      // One this client has their own reminder for goes by that instead.
      for (final id in served)
        if (!ownReminders.containsKey(id)) ...current.services.where((s) => s.id == id),
    ]);
    // Correcting a bill: count from where they stood before it.
    final remindersBefore = {
      ...ownReminders,
      if (replaces?.customerId == customerId)
        ...putBackBy(ownReminders, [for (final i in replaces!.items) i.serviceId], visit),
    };
    final restarted = restartedBy(remindersBefore, served, visit);
    final reminders = {...remindersBefore, ...restarted};
    final nextOwn = nextReminderDay(reminders, DateTime.now());
    final reminderDueOn = ([
      if (ownGap != null) reminderDueDate(visit, ownGap),
      if (nextOwn != null) nextOwn,
    ]..sort()).firstOrNull;

    // Last, once everything above has passed. If saving the new bill then
    // fails, submitting again carries on from here.
    if (replaces != null) {
      final was = await _fs.cancelBill(
        billId: replaces.id,
        reason: editReason!.trim(),
        byId: auth.userId!,
        byName: current.employeeNameForUserId(auth.userId!),
        replacing: true,
      );
      if (replaces.customerId == customerId) {
        firstVisit = was.firstVisit;
        reminderReturn = was.reminderReturn;
      }
    }

    final creating = _fs.createBill(
      customerId: customerId,
      customerName: customer?.name ?? kWalkInName,
      branchId: branchId,
      paymentMethod: paymentMethod,
      createdBy: auth.userId!,
      // GST is opt-in: a salon charges no tax until the owner turns it on in
      // Settings, so the fallback here is 0, not 18. effectiveGstRate is
      // what folds the on/off switch into the configured rate.
      gstRate: current.settings?.effectiveGstRate ?? 0,
      billDiscountAmount: discountAmount ?? 0,
      items: drafts,
      amountPaidNow: amountPaidNow,
      packageCredit: packageCredit,
      packageIds: [
        // The corrected bill's own packages first: one it had emptied isn't
        // in the loaded list.
        if (packageCredit > 0 && replaces?.customerId == customerId) ...replaces!.packageDraws.keys,
        if (packageCredit > 0)
          for (final p in usablePackages(current.clientPackages, customerId, DateTime.now())) p.id,
      ],
      firstVisit: firstVisit,
      reminderReturn: reminderReturn,
      reminderDueOn: reminderDueOn,
      restartedReminders: restarted,
      settleLater: atDesk,
      discountReason: discountReason?.trim(),
      oldBillAt: oldBillAt,
      replaces: replaces == null
          ? null
          : (
              id: replaces.id,
              invoice: replaces.invoiceNumber,
              at: replaces.createdAt!,
              reason: editReason!.trim(),
            ),
    );
    final FSCreatedBill createdFS;
    try {
      createdFS = await creating;
    } catch (e) {
      if (replaces == null) rethrow;
      throw Exception('The old bill is cancelled, but the corrected one did not save. Tap Save corrected bill again. ($e)');
    }
    if (replaces != null) {
      // Two bills' worth of figures moved, maybe on a past day: reload
      // rather than patch (refreshBehind, once New Bill has saved the
      // second part of a split).
      // Dated like the old bill, so there is no server time to read back.
      final saved = billFromFS(createdFS.bill.at(replaces.createdAt!), items: createdFS.items);
      final latest = state.value ?? current;
      state = AsyncData(latest.copyWith(bills: [saved, ...latest.bills.where((b) => b.id != replaces.id && b.id != saved.id)]));
      return saved;
    }
    // A bill touches customer stats, stock, commissions and sales targets
    // (see createBill's transaction in salon_firestore.dart) - but the
    // transaction composes every one of those values itself, so all of them
    // fold into the loaded snapshot without a single re-read. This used to
    // refetch the whole inventory collection, every sales target and a full
    // 1000-doc page of commissionRecords after *every bill*, to learn
    // numbers createdFS already carries.
    //
    // The one exception is the bill's own createdAt: that's
    // FieldValue.serverTimestamp(), which only resolves once read back, so
    // this single doc get() stays.
    final created = billFromFS(await _readBack(createdFS.bill, visit), items: createdFS.items);

    final startOfMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
    final billCountsThisMonth = created.createdAt == null || !created.createdAt!.isBefore(startOfMonth);
    // Re-read state.value rather than reusing the `current` snapshot from
    // before the transaction - patching a stale base could silently clobber
    // some other mutation that completed in the meantime.
    final latest = state.value ?? current;

    // Stock the transaction decremented, applied to the loaded list by the
    // same deltas it used.
    final inventory = createdFS.stockDeltas.isEmpty
        ? latest.inventory
        : [
            for (final i in latest.inventory)
              if (!createdFS.stockDeltas.containsKey(i.id))
                i
              else
                i.copyWith(
                  stockCount: i.stockCount - createdFS.stockDeltas[i.id]!,
                  branchStock: {
                    ...i.branchStock,
                    branchId: (i.branchStock[branchId] ?? 0) - createdFS.stockDeltas[i.id]!,
                  },
                ),
          ];

    // Targets the transaction moved, with the progress it computed.
    final salesTargets = createdFS.updatedTargets.isEmpty
        ? latest.salesTargets
        : [
            for (final t in latest.salesTargets)
              createdFS.updatedTargets.containsKey(t.id)
                  ? salesTargetFromFS(createdFS.updatedTargets[t.id]!)
                  : t,
          ];

    // One pending commission per line. calculatedAt is approximated with the
    // local clock: the stored value is a serverTimestamp this client can't
    // see without reading the doc back, and the only thing reading it is the
    // owner's commission list, which sorts and formats it - a few hundred ms
    // of skew there is not worth a round trip per line. The exact value
    // arrives with the next full load.
    final now = DateTime.now();
    final commissions = [
      for (final c in createdFS.commissions)
        CommissionRecord(
          id: c.id,
          employeeId: c.employeeId,
          billItemId: c.billItemId,
          amount: c.amount,
          status: c.status,
          calculatedAt: c.createdAt ?? now,
        ),
      ...latest.commissions,
    ];

    // No dashboard read here any more. This used to re-read every rollup in
    // the month-to-date window after each bill (~37 documents); the rollup
    // this bill's own transaction just wrote is delivered by the today-stats
    // listener instead, which updates the sales figures for free and does it
    // on every device rather than only the one that rang the bill.
    //
    // The three figures the rollup does not carry are patched here, from
    // state we already hold: stock moved with this bill, and neither
    // attendance nor pending discounts can change because of one.
    final dashboard = latest.dashboard == null
        ? null
        : DashboardSummary(
            todaySales: latest.dashboard!.todaySales,
            weekSales: latest.dashboard!.weekSales,
            monthSales: latest.dashboard!.monthSales,
            todayCash: latest.dashboard!.todayCash,
            todayCard: latest.dashboard!.todayCard,
            todayUpi: latest.dashboard!.todayUpi,
            todayOutstanding: latest.dashboard!.todayOutstanding,
            todayCustomersCount: latest.dashboard!.todayCustomersCount,
            todayBillCount: latest.dashboard!.todayBillCount,
            todayAttendanceCount: todayAttendanceCountOf(latest.attendance),
            lowStockItemCount: inventory.where((i) => i.isLowStock).length,
            todayPackageUsed: latest.dashboard!.todayPackageUsed,
            todayPackageSold: latest.dashboard!.todayPackageSold,
          );
    state = AsyncData(latest.copyWith(
      clientPackages: [
        for (final p in latest.clientPackages)
          createdFS.packageDraws.containsKey(p.id) ? p.withBalance(p.balance - createdFS.packageDraws[p.id]!) : p,
      ],
      bills: [created, ...latest.bills.where((b) => b.id != created.id)]
        ..sort((a, b) => (b.createdAt ?? now).compareTo(a.createdAt ?? now)),
      customers: [
        for (final c in latest.customers)
          if (c.id != customerId)
            c
          else
            Customer(
              id: c.id,
              name: c.name,
              phone: c.phone,
              email: c.email,
              gender: c.gender,
              notes: c.notes,
              isVip: c.isVip,
              branchId: c.branchId,
              createdAt: c.createdAt,
              visitCount: c.visitCount + 1,
              totalSpent: _round2(c.totalSpent + created.finalAmount),
              outstandingBalance: _round2(c.outstandingBalance + created.amountDue),
              lastVisitAt: c.lastVisitAt?.isAfter(visit) ?? false ? c.lastVisitAt : created.createdAt ?? visit,
              lastReminderAt: reminderReturn ? null : c.lastReminderAt,
              serviceReminders: reminders,
              birthday: c.birthday,
              whatsappOptIn: c.whatsappOptIn,
              whatsappConsentAt: c.whatsappConsentAt,
              whatsappConsentByName: c.whatsappConsentByName,
            ),
      ],
      branches: [
        for (final b in latest.branches)
          if (b.id == branchId && billCountsThisMonth)
            Branch(
              id: b.id,
              name: b.name,
              address: b.address,
              phone: b.phone,
              active: b.active,
              managerId: b.managerId,
              managerName: b.managerName,
              employeeCount: b.employeeCount,
              customerCount: b.customerCount,
              monthlyRevenue: _round2(b.monthlyRevenue + created.finalAmount),
            )
          else
            b,
      ],
      inventory: inventory,
      salesTargets: salesTargets,
      commissions: commissions,
      dashboard: dashboard,
    ));
    return created;
  }

  /// Cancels a bill, with a reason. It stays in history with its number but
  /// counts towards nothing - see SalonFirestore.cancelBill.
  Future<void> cancelBill(String billId, String reason) async {
    _requireOwner();
    if (reason.trim().isEmpty) throw Exception('Say why the bill is being cancelled');
    final uid = ref.read(authControllerProvider).userId!;
    await _fs.cancelBill(
      billId: billId,
      reason: reason.trim(),
      byId: uid,
      byName: state.value?.employeeNameForUserId(uid) ?? '',
    );
    unawaited(refreshBehind());
  }

  /// Settles all or part of what's still owed on a bill. The bill is
  /// immutable, so this appends to its payments ledger and draws the
  /// client's outstanding balance down - see SalonFirestore.recordPayment.
  ///
  /// Validated against the already-loaded snapshot first so an obviously bad
  /// amount fails immediately with a clear message, exactly like createBill;
  /// the transaction re-checks against live data before writing, since this
  /// snapshot can be stale.
  Future<void> recordPayment({
    required String billId,
    required double amount,
    required String method,
    String? note,
    /// Owner only: when it was really paid, for an old bill.
    DateTime? receivedAt,
  }) async {
    receivedAt == null ? _requireBiller() : _requireOwner();
    final auth = ref.read(authControllerProvider);
    final current = state.value;
    if (current == null) throw Exception('Not ready yet - try again in a moment');

    final match = [...current.bills, ...current.olderUnpaidBills].where((b) => b.id == billId);
    if (match.isEmpty) throw Exception('Bill not found');
    final bill = match.first;
    _requireMyBranch(bill.branchId);
    if (bill.isFullyPaid) throw Exception('This bill is already fully paid');
    if (amount <= 0) throw Exception('Enter an amount greater than zero');
    if (amount - bill.amountDue > 0.009) {
      throw Exception('Only ₹${bill.amountDue.toStringAsFixed(0)} is due on this bill');
    }

    await _fs.recordPayment(
      billId: billId,
      amount: amount,
      method: method,
      receivedBy: auth.userId!,
      note: note,
      receivedAt: receivedAt,
    );

    // The money is saved by now, so a failed read back must not look like a
    // failed payment - someone would collect it again.
    try {
      await _reloadPayments(billId);
    } catch (_) {
      await refresh();
    }
  }

  // --- Expenses ---

  // addExpense lives on ExpensesNotifier now (data/expenses_provider.dart),
  // beside the list it has to patch - expenses are no longer part of AppData.

  // --- Sales targets ---

  Future<void> addSalesTarget({
    required String employeeId,
    required String type,
    required double targetValue,
    required String startDate,
    required String endDate,
  }) async {
    _requireOwner();
    if (state.value?.employeeById(employeeId) == null) {
      throw Exception('Employee not found');
    }
    final createdFS = await _fs.createSalesTarget(FSSalesTarget(
      id: '',
      employeeId: employeeId,
      type: type,
      targetValue: targetValue,
      progressValue: 0,
      startDate: DateTime.parse(startDate),
      endDate: DateTime.parse(endDate),
      status: 'ACTIVE',
    ));
    final current = state.value;
    if (current != null) state = AsyncData(current.copyWith(salesTargets: [...current.salesTargets, salesTargetFromFS(createdFS)]));
  }

  // --- Salary ---

  // Unlike the mutations above, generateSalary legitimately fans out across
  // every active employee at once (a payroll run) and flips a batch of
  // commissionRecords to PAID as a side effect - low-frequency (monthly) and
  // correctness-sensitive enough that re-deriving its exact effect on
  // `commissions` client-side isn't worth the risk of drifting from what
  // salon_firestore.dart's transaction actually did. Refetching stays the
  // simplest way to guarantee the two agree.
  Future<void> generateSalary({required int month, required int year, String? employeeId}) async {
    _requireOwner();
    await _fs.generateSalary(month: month, year: year, employeeId: employeeId);
    // Settling a month moves that employee's PENDING commissions to PAID, so
    // AppData is stale too - this stays a full refresh for that reason, not
    // for the salary rows themselves.
    await refresh();
    ref.invalidate(salaryRecordsProvider);
  }

  // markSalaryPaid lives on SalaryRecordsNotifier now
  // (data/salary_provider.dart), beside the list it patches.

  // --- Commissions ---

  Future<void> markCommissionPaid(String id) async {
    _requireOwner();
    await _fs.markCommissionPaid(id);
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(commissions: [
      for (final c in current.commissions)
        if (c.id != id)
          c
        else
          CommissionRecord(id: c.id, employeeId: c.employeeId, billItemId: c.billItemId, amount: c.amount, status: 'PAID', calculatedAt: c.calculatedAt),
    ]));
  }

  // --- Attendance ---

  /// Staff must pass the [qr] code they scanned off the owner's attendance
  /// QR screen; firestore.rules refuses a staff punch without a live one.
  /// The owner punches their own shift without one.
  Future<void> clockIn({AttendanceQrCode? qr}) async {
    final auth = ref.read(authControllerProvider);
    _checkPunchQr(auth, qr);
    final recordFS = await _punchWithQr(qr, () => _fs.clockIn(auth.userId!, punchFields: {
          ...?qr?.toPunchFields('clockIn'),
        }));
    _patchAttendance(recordFS);
  }

  Future<void> clockOut({AttendanceQrCode? qr}) async {
    final auth = ref.read(authControllerProvider);
    _checkPunchQr(auth, qr);
    final recordFS = await _punchWithQr(qr, () => _fs.clockOut(auth.userId!, punchFields: {
          ...?qr?.toPunchFields('clockOut'),
        }));
    _patchAttendance(recordFS);
  }

  void _checkPunchQr(AuthState auth, AttendanceQrCode? qr) {
    if (qr == null) {
      if (!auth.isOwner) throw Exception('Scan the attendance QR on the owner\'s screen to punch');
      return;
    }
    if (qr.salonId != auth.salonId) {
      throw Exception('This QR code is for a different salon');
    }
  }

  // The rules' answer to a stale or wrong code is a bare permission error;
  // for a scanned punch that almost always means the code had already
  // changed (slow network, or a photo of the screen), so say that instead.
  Future<FSAttendanceRecord> _punchWithQr(AttendanceQrCode? qr, Future<FSAttendanceRecord> Function() punch) async {
    try {
      return await punch();
    } on FirebaseException catch (e) {
      if (qr != null && e.code == 'permission-denied') {
        throw Exception('That QR code has expired. Scan the code on the owner\'s screen again.');
      }
      rethrow;
    }
  }

  /// Puts a new code on a branch's attendance QR (owner only) and returns
  /// the text to show as the QR - only after the server has the code.
  Future<String> rotateAttendanceQr(String branchId) async {
    _requireOwner();
    final auth = ref.read(authControllerProvider);
    final token = await _fs.rotateAttendanceQr(branchId, newAttendanceQrToken());
    return AttendanceQrCode(salonId: auth.salonId!, branchId: branchId, token: token).encode();
  }

  Future<void> markAttendance({required String employeeId, required String date, required String status, String? notes}) async {
    _requireOwner();
    final current = state.value;
    if (current?.employeeById(employeeId) == null) {
      throw Exception('Employee not found');
    }
    final day = DateTime.parse(date);
    // Setting a status must not wipe the clock times the day already has, and
    // this snapshot is where they are - handing them down means the write
    // doesn't need a read-back to find out. A day with no loaded record has
    // no clock times either: listAttendance returns newest-first, so today
    // is always in the loaded page.
    final existing = current!.attendance.where((a) =>
        a.employeeId == employeeId &&
        a.date != null &&
        a.date!.year == day.year &&
        a.date!.month == day.month &&
        a.date!.day == day.day);
    if (isOffStatus(status) && existing.any((a) => a.clockIn != null)) {
      throw Exception('They clocked in that day, so it can\'t be marked as leave');
    }
    // Whoever is marking is whoever is vouching. Only an owner reaches this
    // - the rules refuse it from anyone else - so the uid is the confirmer.
    final auth = ref.read(authControllerProvider);
    final recordFS = await _fs.markAttendance(
      employeeId: employeeId,
      date: day,
      status: status,
      confirmedBy: auth.userId!,
      existingClockIn: existing.isEmpty ? null : existing.first.clockIn,
      existingClockOut: existing.isEmpty ? null : existing.first.clockOut,
    );
    _patchAttendance(recordFS);
  }

  /// Leave for every day from [from] to [to], or '' to take it off again.
  Future<void> setLeave({required String employeeId, required DateTime from, required DateTime to, required String status}) async {
    _requireOwner();
    if (status.isNotEmpty && !isOffStatus(status)) throw Exception('Choose the kind of leave');
    final current = state.value;
    if (current?.employeeById(employeeId) == null) throw Exception('Employee not found');
    final days = daysBetween(from, to);
    if (days.isEmpty || days.length > 92) throw Exception('Choose up to 3 months at a time');
    final worked = current!.attendance
        .where((a) => a.employeeId == employeeId && a.clockIn != null && days.contains(a.date))
        .firstOrNull;
    if (worked != null) {
      throw Exception('They clocked in on ${worked.date!.day}/${worked.date!.month}, so that day can\'t be leave');
    }
    final saved = await _fs.markAttendanceDays(
      employeeId: employeeId,
      days: days,
      status: status,
      confirmedBy: ref.read(authControllerProvider).userId!,
    );
    saved.forEach(_patchAttendance);
  }

  Future<void> addHoliday(DateTime day, String name) async {
    final all = state.value?.settings?.holidays ?? const <SalonHoliday>[];
    final key = ymd(day);
    if (all.any((h) => h.date == key)) throw Exception('That day is already a holiday');
    await _saveHolidays([...all, SalonHoliday(key, name.trim())]);
  }

  Future<void> removeHoliday(SalonHoliday holiday) => _saveHolidays([
        for (final h in state.value?.settings?.holidays ?? const <SalonHoliday>[])
          if (h.date != holiday.date) h,
      ]);

  Future<void> _saveHolidays(List<SalonHoliday> all) {
    all.sort((a, b) => a.date.compareTo(b.date));
    return updateSettings({'holidays': [for (final h in all) h.toMap()]});
  }

  // --- Attendance history paging ---

  // Sign-in loads the newest SalonFirestore.attendanceFirstPage records;
  // this is set once a page comes back short, i.e. nothing older exists.
  bool _olderAttendanceExhausted = false;

  /// Whether [loadOlderAttendance] could still find anything.
  bool get hasOlderAttendance => !_olderAttendanceExhausted;

  /// Adds the next [pageSize] older attendance records to AppData - the
  /// "Load older" button under every attendance history list. Owners page
  /// through everyone's; staff through their own (the rules allow nothing
  /// else). Returns how many were added.
  Future<int> loadOlderAttendance({int pageSize = 100}) async {
    final current = state.value;
    if (current == null || _olderAttendanceExhausted) return 0;
    final auth = ref.read(authControllerProvider);
    final selfId = auth.isOwner ? null : auth.userId;

    // The last record in the query's own order (date desc, then id desc).
    AttendanceRecord? oldest;
    for (final a in current.attendance) {
      if (a.date == null || (selfId != null && a.employeeId != selfId)) continue;
      if (oldest == null ||
          a.date!.isBefore(oldest.date!) ||
          (a.date!.isAtSameMomentAs(oldest.date!) && a.id.compareTo(oldest.id) < 0)) {
        oldest = a;
      }
    }
    // Nothing loaded (no attendance since the sign-in window began): ask
    // for the days before the window instead of continuing from a record.
    final page = await _fs.listAttendance(
      employeeId: selfId,
      limit: pageSize,
      after: oldest == null ? null : (date: oldest.date!, id: oldest.id),
      before: oldest == null ? SalonFirestore.attendanceWindowStart(DateTime.now()) : null,
    );
    if (page.length < pageSize) _olderAttendanceExhausted = true;

    // Re-read after the await - a punch may have landed meanwhile.
    final latest = state.value;
    if (latest == null) return 0;
    final known = {for (final a in latest.attendance) a.id};
    final added = page.where((r) => r.status.isNotEmpty && !known.contains(r.id)).map(attendanceFromFS).toList();
    state = AsyncData(latest.copyWith(attendance: [...latest.attendance, ...added]));
    return added.length;
  }

  /// Pages older attendance in until everything from [from] is loaded -
  /// Reports calls it when a month before the sign-in window is shown, so
  /// that month's hours aren't counted from nothing. Costs reads only when
  /// someone looks at an old month, and only once per session.
  Future<void> loadAttendanceSince(DateTime from) async {
    for (var guard = 0; guard < 20; guard++) {
      final loaded = state.value?.attendance ?? const <AttendanceRecord>[];
      final dates = loaded.map((a) => a.date).whereType<DateTime>();
      final oldest = dates.isEmpty ? null : dates.reduce((a, b) => a.isBefore(b) ? a : b);
      if (oldest != null && !oldest.isAfter(from)) return;
      if (_olderAttendanceExhausted) return;
      if (await loadOlderAttendance(pageSize: 200) == 0 && _olderAttendanceExhausted) return;
    }
  }

  // clockIn/clockOut/markAttendance each touch exactly one doc id
  // ("{employeeId}_{yyyy-MM-dd}") - upsert it into the loaded list instead of
  // reloading everything else (bills, employees, inventory, ...) just
  // because someone clocked in. This is the single most frequent mutation
  // in the app (every employee, twice a day), so it matters the most here.
  void _patchAttendance(FSAttendanceRecord recordFS) {
    final current = state.value;
    if (current == null) return;
    final updated = attendanceFromFS(recordFS);
    final withoutOld = current.attendance.where((a) => a.id != updated.id);
    state = AsyncData(current.copyWith(attendance: [if (updated.status.isNotEmpty) updated, ...withoutOld]));
  }

  // --- WhatsApp ---

  /// The owner's test buttons in Settings: 'test' sends WhatsApp's
  /// hello_world to [phone]; 'daily' runs today's birthday and reminder
  /// messages now instead of waiting for 10:00. Returns what the function
  /// reported. Owner-only - firestore.rules refuses anyone else.
  Future<String> runWhatsAppRequest(String type, {String? phone}) {
    _requireOwner();
    final uid = ref.read(authControllerProvider).userId;
    if (uid == null) throw Exception('Not signed in');
    return _fs.runWhatsAppRequest(type: type, requestedBy: uid, phone: phone);
  }

  /// The WhatsApp page's per-message switches and timing. Only these keys,
  /// and only values the functions accept (whatsapp_core.taskSettings), so
  /// the page can't save something that silently behaves differently.
  Future<void> updateWhatsAppTasks(Map<String, dynamic> changes) async {
    const switches = {'whatsappBillOn', 'whatsappBirthdayOn', 'whatsappReminderOn'};
    for (final e in changes.entries) {
      final ok = switch (e.key) {
        final k when switches.contains(k) => e.value is bool,
        'whatsappBirthdayDaysBefore' => e.value == 0 || e.value == 1,
        'whatsappReminderDays' => e.value is int && (e.value as int) >= 7 && (e.value as int) <= 120,
        _ => false,
      };
      if (!ok) throw Exception('Not a valid WhatsApp setting: ${e.key} = ${e.value}');
    }
    await updateSettings(changes);
  }

  // --- Settings ---

  Future<void> updateSettings(Map<String, dynamic> changes) async {
    _requireOwner();
    await _fs.updateSettings(changes);
    final current = state.value;
    final updated = settingsFromFS(
      await _fs.getSettings(),
      whatsappReady: current?.settings?.whatsappReady ?? false,
      plan: current?.plan ?? SalonPlan.full,
    );
    if (current != null) state = AsyncData(current.copyWith(settings: updated));
  }
}

final appDataProvider = AsyncNotifierProvider<AppDataNotifier, AppData>(AppDataNotifier.new);

final _lastPlanProvider = FutureProvider<SalonPlan>(
    (ref) => lastSeenPlan(ref.watch(authControllerProvider.select((a) => a.salonId)) ?? ''));

/// The plan for menus and tabs. While the salon's data is still loading it is
/// the last one seen here, so a Basic salon's bar doesn't open with tabs that
/// then vanish.
SalonPlan watchPlan(WidgetRef ref) =>
    ref.watch(appDataProvider.select((d) => d.valueOrNull?.plan)) ??
    ref.watch(_lastPlanProvider).valueOrNull ??
    SalonPlan.full;

/// Whether [live] holds a bill (one not in [before]) or a payment that
/// [loaded] was read too early to have, so putting it in place would lose it.
bool missedMeanwhile(List<Bill> live, AppData loaded, Set<String> before) {
  final cancelled = {for (final b in loaded.cancelledBills) b.id};
  final got = {for (final b in loaded.bills) b.id: b};
  return live.any((b) {
    if (cancelled.contains(b.id)) return false;
    final there = got[b.id];
    if (there == null) return !before.contains(b.id);
    return there.amountDue - b.amountDue > 0.009;
  });
}
