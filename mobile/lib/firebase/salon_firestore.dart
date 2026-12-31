import 'dart:async';
import 'dart:math' as math;
import '../data/day_closing.dart' show dayExpenseId;
import '../data/staff_leave.dart';
import '../data/staff_advance.dart';
import '../data/appointment.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/branch_menu.dart';
import '../data/attendance_shift.dart';
import '../data/bill_math.dart';
import '../data/insights.dart' show RollupLine, billRollupFields, nestRollupFields, monthKey;
import '../data/models.dart' show ServiceCategory, kBillCancelled, kErasedClientName;
import '../data/client_package.dart';
import '../data/client_reminders.dart';
import '../data/service_menu.dart' show MenuEntry, audiencesOverlap;
import 'firestore_models.dart';

double _round2(num n) => (n * 100).round() / 100;

// One instance per logged-in session, built from that salon's own named
// FirebaseApp (see salon_auth.dart) - never a global/default Firestore
// instance, since which project is "the database" depends on which salon
// signed in.
//
// Note on the salary redaction the REST backend does (employee.service.ts
// hides a coworker's baseSalary/commission from non-owners): Firestore
// Security Rules grant or deny a whole document, they can't strip individual
// fields on read. So pay lives in its own document, employeePay/{uid},
// readable only by the owner and that employee, while employees/{uid} (the
// roster every active employee reads) carries no pay. Older docs still have
// pay fields on employees/{uid} until the owner's app moves them over - see
// moveLegacyPay and FSEmployee.legacyPay.
/// A bill that wasn't paid in full at the counter, with what came after.
typedef OwingBill = ({FSBill bill, List<FSBillItem> items, List<FSPayment> payments});

class SalonFirestore {
  final FirebaseFirestore db;

  SalonFirestore(FirebaseApp app) : db = FirebaseFirestore.instanceFor(app: app);

  /// How far back a delta read reaches behind the newest thing already
  /// cached.
  ///
  /// The naive watermark - "newest document I hold" - has a hole when two
  /// people bill at once. Say this device cached up to 2pm, a colleague rang
  /// up a bill at 2:05, and then this device rang up its own at 2:10. Its
  /// own write lands in its own cache, so the newest cached timestamp is now
  /// 2:10 and a delta of "after 2:10" skips straight past the colleague's
  /// 2:05 bill - which would then never appear here at all, because nothing
  /// re-reads that range.
  ///
  /// Overlapping by a day closes that: anything written in the last 24 hours
  /// is re-read, ids are deduped on merge, and the cost is one day of
  /// documents per load rather than the full page. The same buffer, for the
  /// same reason, is why the items and payments group queries below reach a
  /// day behind their oldest bill.
  static const Duration _deltaOverlap = Duration(days: 1);

  // Apps whose Firestore instance has already had persistence turned on.
  // Doing it twice throws, and SalonFirestore is constructed fresh on every
  // AppData rebuild (see AppDataNotifier.build), so the guard is per app
  // name rather than per instance.
  static final Set<String> _persistenceEnabledFor = {};

  /// Turns on the local document cache for [app], once.
  ///
  /// This is what makes the delta reads in [listBills], [listBillItemsForBills]
  /// and [listPaymentsForBills] possible: bills, their items and their
  /// payments are all append-only (firestore.rules denies update and delete
  /// on every one of them), so a document that has been read once can never
  /// change, and re-reading it on every load was pure waste.
  ///
  /// Each salon has its own FirebaseApp, and Firestore keys its IndexedDB
  /// store by project - so one salon's cache is physically a different store
  /// from another's, and a shared Vercel origin can't leak one tenant's
  /// documents into another's cache.
  ///
  /// Every failure here is survivable and deliberately swallowed: Safari in
  /// Private Browsing has no IndexedDB at all, ITP evicts script-writable
  /// storage after seven days of not visiting (see the notes in
  /// salon_auth.dart), and a second tab without synchronizeTabs would throw
  /// failed-precondition. In all of those the cache reads below simply come
  /// back empty and every query falls through to the server, which is
  /// exactly how the app behaved before any of this existed.
  static Future<void> enablePersistence(FirebaseApp app) async {
    if (!_persistenceEnabledFor.add(app.name)) return;
    final db = FirebaseFirestore.instanceFor(app: app);
    try {
      if (kIsWeb) {
        // synchronizeTabs matters here: two tabs on one origin already share
        // a Firebase Auth session (see
        // AuthController._watchForIdentityChange), so they should share one
        // cache too - in single-tab mode the second tab can't take the
        // IndexedDB lock and silently runs uncached.
        //
        // enablePersistence is deprecated in favour of
        // Settings.webPersistentTabManager, which this project's
        // cloud_firestore (5.6.12 / platform interface 6.6.12) doesn't have
        // yet - Settings there exposes only persistenceEnabled, which is
        // single-tab. Swap to the Settings form when the package is next
        // upgraded; until then this is the only multi-tab option.
        // ignore: deprecated_member_use
        await db.enablePersistence(const PersistenceSettings(synchronizeTabs: true));
      } else {
        // Mobile enables it by default; set explicitly so the intent is
        // visible and survives a default changing.
        db.settings = const Settings(persistenceEnabled: true);
      }
    } catch (e) {
      debugPrint('[Stylux] Firestore local cache unavailable, reads go to the server: $e');
    }
  }

  // --- Settings (single fixed-id document) ---

  Future<FSSettings> getSettings() async {
    try {
      final doc = await db.collection('settings').doc('main').get();
      if (!doc.exists) {
        return FSSettings(salonName: 'Stylux Salon', gstEnabled: false, gstRate: 0, lateAttendancePenalty: 0);
      }
      return FSSettings.fromFirestore(doc);
    } catch (_) {
      return FSSettings(salonName: 'Stylux Salon', gstEnabled: false, gstRate: 0, lateAttendancePenalty: 0);
    }
  }

  /// whatsappSetup/status.ready - set by hand in the Firebase Console once a
  /// salon's WhatsApp is configured (functions/whatsapp.md). The app can't
  /// see the Meta token itself (it's a Secret Manager secret), so this flag
  /// is how it knows. Any failure - missing doc, rules not deployed yet,
  /// offline - reads as "not set up", which only ever shows the contact card.
  Future<bool> isWhatsAppReady() async {
    try {
      final doc = await db.collection('whatsappSetup').doc('status').get();
      return doc.data()?['ready'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> updateSettings(Map<String, dynamic> changes) =>
      db.collection('settings').doc('main').set(changes, SetOptions(merge: true));

  // --- Branches ---

  // Branches, staff and products are always read from the server. A version
  // stamp once let all of them come from the cache for good, and shipped a
  // roster two employees short: a doc added by hand in the Console never
  // bumped the stamp. Only the menu is cached now, with the limits that one
  // lacked - see [loadMenu].

  Future<List<FSBranch>> listBranches() async {
    final snap = await db.collection('branches').get();
    return snap.docs.map(FSBranch.fromFirestore).toList();
  }

  // No read-back after the add(): nothing written here is server-generated
  // (FSBranch has no serverTimestamp field), so the doc that would come back
  // is exactly what went in plus the id we already hold. Same reasoning for
  // createServiceCategory/createService/createInventoryItem/createSalesTarget
  // /createExpense below; the creates that DO write a serverTimestamp
  // (customers, bills, payments, discount requests) still re-read, because
  // there the round trip is the only way to learn createdAt.
  Future<FSBranch> createBranch({required String name, String? address, String? phone}) async {
    final ref = await db.collection('branches').add(
          FSBranch(id: '', name: name, address: address, phone: phone, active: true).toFirestore(),
        );
    return FSBranch(id: ref.id, name: name, address: address, phone: phone, active: true);
  }

  Future<void> updateBranch(String id, Map<String, dynamic> changes) => db.collection('branches').doc(id).update(changes);

  Future<FSBranch?> getBranch(String id) async {
    final doc = await db.collection('branches').doc(id).get();
    return doc.exists ? FSBranch.fromFirestore(doc) : null;
  }

  // Mirrors branch.service.ts's per-salon name-uniqueness check.
  Future<bool> isBranchNameTaken(String name) async {
    final snap = await db.collection('branches').where('name', isEqualTo: name).limit(1).get();
    return snap.docs.isNotEmpty;
  }

  // --- Employees ---
  // Doc ID is always the Firebase Auth uid (see firestore.rules) - an
  // employee's *auth* account has to be created first (Admin SDK only, so
  // via the Firebase Console or a future Cloud Function), then their
  // profile document is written here against that same uid.

  Future<List<FSEmployee>> listEmployees() async {
    final snap = await db.collection('employees').get();
    return snap.docs.map(FSEmployee.fromFirestore).toList();
  }

  Future<FSEmployee?> getEmployee(String uid) async {
    final doc = await db.collection('employees').doc(uid).get();
    if (!doc.exists) return null;
    return FSEmployee.fromFirestore(doc);
  }

  // --- Pay (employeePay/{uid}, see the note atop this file) ---

  /// Every employee's pay - owner only (the rules refuse anyone else a list).
  Future<Map<String, FSEmployeePay>> listEmployeePay() async {
    final snap = await db.collection('employeePay').get();
    return {for (final d in snap.docs) d.id: FSEmployeePay.fromMap(d.data())};
  }

  /// One employee's pay - the owner, or that employee themselves.
  Future<FSEmployeePay?> getEmployeePay(String uid) async {
    final doc = await db.collection('employeePay').doc(uid).get();
    final data = doc.data();
    return data == null ? null : FSEmployeePay.fromMap(data);
  }

  /// The roster with pay filled in. [payFor] null = the owner, who reads
  /// everyone's pay; otherwise only that one employee's pay is fetched (staff
  /// can read no one else's) and the rest of the roster keeps whatever
  /// legacy fields it still has, which firestore_app_data.dart hides anyway.
  ///
  /// A pay read that fails (e.g. rules for employeePay not deployed yet, or
  /// offline with nothing cached) falls back to the legacy fields instead of
  /// failing the whole load: before the move those are the real numbers.
  Future<List<FSEmployee>> listEmployeesWithPay({String? payFor}) async {
    final rosterFuture = listEmployees();
    final Map<String, FSEmployeePay> pay;
    try {
      if (payFor == null) {
        pay = await listEmployeePay();
      } else {
        final mine = await getEmployeePay(payFor);
        pay = {if (mine != null) payFor: mine};
      }
    } catch (e) {
      debugPrint('[Stylux] employeePay read failed, using pay on the roster docs: $e');
      // Not withPay(null): that would mark everyone's pay as never set.
      return rosterFuture;
    }
    final roster = await rosterFuture;
    return [for (final e in roster) e.withPay(pay[e.id])];
  }

  /// Moves pay left on employees/{uid} docs into employeePay/{uid} and
  /// removes it from the roster doc, so coworkers can no longer read it.
  /// Owner only - run from loadAppData on the owner's loads; a no-op (no
  /// writes) once nothing is left to move. [roster] must come from
  /// [listEmployeesWithPay], so its pay is already the merged figure that
  /// gets written. One batch, so a doc is never left with its pay removed
  /// but not yet copied.
  Future<int> moveLegacyPay(List<FSEmployee> roster) async {
    final pending = roster.where((e) => e.legacyPay.isNotEmpty).toList();
    if (pending.isEmpty) return 0;
    final batch = db.batch();
    for (final e in pending) {
      batch.set(db.collection('employeePay').doc(e.id), e.toPay().toFirestore());
      batch.update(db.collection('employees').doc(e.id), {
        for (final key in FSEmployeePay.fields) key: FieldValue.delete(),
      });
    }
    await batch.commit();
    return pending.length;
  }

  /// A new hire: the roster doc and, when the owner adds them, their pay doc.
  Future<void> writeEmployeeProfile(String uid, FSEmployee profile) async {
    final batch = db.batch();
    batch.set(db.collection('employees').doc(uid), profile.toFirestore());
    if (profile.paySet) batch.set(db.collection('employeePay').doc(uid), profile.toPay().toFirestore());
    await batch.commit();
  }

  /// Pay keys in [changes] go to employeePay/{uid} (and any copy still on
  /// the roster doc is removed in the same batch); everything else goes to
  /// employees/{uid}.
  Future<void> updateEmployee(String uid, Map<String, dynamic> changes) async {
    final payChanges = {
      for (final e in changes.entries)
        if (FSEmployeePay.fields.contains(e.key)) e.key: e.value,
    };
    final rosterChanges = {
      for (final e in changes.entries)
        if (!FSEmployeePay.fields.contains(e.key)) e.key: e.value,
    };
    final batch = db.batch();
    if (payChanges.isNotEmpty) {
      // Merge onto the pay as it stands now - including pay not moved yet,
      // which would otherwise be lost for the fields this edit leaves alone.
      final current = (await getEmployee(uid))?.withPay(await getEmployeePay(uid));
      batch.set(db.collection('employeePay').doc(uid), {
        ...?current?.toPay().toFirestore(),
        ...payChanges,
      });
      for (final key in FSEmployeePay.fields) {
        rosterChanges[key] = FieldValue.delete();
      }
    }
    if (rosterChanges.isNotEmpty) {
      batch.update(db.collection('employees').doc(uid), rosterChanges);
    }
    await batch.commit();
  }

  // Mirrors employee.service.ts's per-salon phone-uniqueness check.
  Future<bool> isPhoneTaken(String phone) async {
    if (phone.isEmpty) return false; // optional, so two people may both have none
    final snap = await db.collection('employees').where('phone', isEqualTo: phone).limit(1).get();
    return snap.docs.isNotEmpty;
  }

  // --- Customers ---

  /// The whole client directory, read forward from the local cache.
  ///
  /// This was the single largest read in the app and the only one with no
  /// ceiling at all: every client the salon has ever taken, on every load,
  /// growing forever. At 10,000 clients it cost more than everything else on
  /// a load put together.
  ///
  /// Customers are not immutable the way bills are - billing bumps
  /// visitCount, totalSpent and outstandingBalance - so the delta keys on an
  /// `updatedAt` stamp that every write path sets (see [customerTouch])
  /// rather than on creation order. The cached copy of a client nobody has
  /// touched is still correct by definition, because the only thing that
  /// could have changed it would have stamped it.
  ///
  /// Deliberately not a name/phone index document: visitCount, totalSpent,
  /// lastVisitAt and outstandingBalance are read by the client lists on both
  /// dashboards, the archived list and the dues view, so a trimmed index
  /// would have to be re-joined against full documents in four places - and
  /// a *fat* index would be rewritten by every bill, since those same fields
  /// change on every bill, which is exactly the write-contention an index is
  /// supposed to avoid.
  ///
  /// With no usable cache the watermark is null, the query is unbounded, and
  /// this reads the full collection exactly as it always did.
  Future<List<FSCustomer>> listCustomers() async {
    final ordering = db.collection('customers').orderBy('createdAt', descending: true);
    final cached = await _cachedDocs(ordering);

    DateTime? newest;
    for (final doc in cached) {
      final at = _timestampOf(doc, 'updatedAt');
      if (at != null && (newest == null || at.isAfter(newest))) newest = at;
    }

    // Documents written before updatedAt existed carry none, so they never
    // raise the watermark - which is right: they also can't have changed
    // since, or the change would have stamped them.
    final fresh = newest == null
        ? await ordering.get(const GetOptions(source: Source.server))
        : await db
            .collection('customers')
            .where('updatedAt', isGreaterThan: Timestamp.fromDate(newest.subtract(_deltaOverlap)))
            .get(const GetOptions(source: Source.server));

    return _mergeNewestFirst(
      fresh.docs,
      cached,
      FSCustomer.fromFirestore,
      (c) => c.id,
      (c) => c.createdAt,
      null,
    );
  }

  Future<FSCustomer> createCustomer(FSCustomer customer) async {
    final ref = await db.collection('customers').add(customer.toFirestore(isCreate: true));
    return FSCustomer.fromFirestore(await ref.get());
  }

  /// Every field that can change on a customer document must go through a
  /// write that carries this stamp, or [listCustomers]'s delta will not see
  /// the change and the directory will serve a stale copy from cache
  /// indefinitely. That means here, [createCustomer], and the two stat bumps
  /// inside createBill's and recordPayment's transactions.
  static Map<String, dynamic> customerTouch(Map<String, dynamic> changes) => {
        ...changes,
        'updatedAt': FieldValue.serverTimestamp(),
      };

  Future<void> updateCustomer(String id, Map<String, dynamic> changes) =>
      db.collection('customers').doc(id).update(customerTouch(changes));

  /// Replaces a client's own reminders, and the day the automatic WhatsApp
  /// one goes (functions/index.js sends on reminderDueOn).
  Future<void> setServiceReminders(String id, Map<String, ServiceReminder> reminders) => updateCustomer(id, {
        'serviceReminders': {for (final e in reminders.entries) e.key: e.value.toMap()},
        'reminderDueOn': nextReminderDay(reminders, DateTime.now()) ?? FieldValue.delete(),
      });

  /// The consent stamps that go with a change to whatsappOptIn, to merge
  /// into that update: ticking records when and by whom (the salon's proof
  /// the client agreed), unticking records when they withdrew. Empty when
  /// the tick didn't change.
  static Map<String, dynamic> consentChanges({
    required bool was,
    required bool now,
    required String? byId,
    required String? byName,
  }) {
    if (was == now) return const {};
    if (now) {
      return {
        'whatsappConsentAt': FieldValue.serverTimestamp(),
        'whatsappConsentBy': byId,
        'whatsappConsentByName': byName,
        'whatsappOptOutAt': FieldValue.delete(),
      };
    }
    return {'whatsappOptOutAt': FieldValue.serverTimestamp()};
  }

  /// Erases a client's personal details for good - their right to erasure
  /// under the DPDP Act. Customers are never deleted (rules), so the record
  /// stays with its visit and spend totals, and every bill keeps its
  /// amounts for the salon's tax records; only what identifies the person
  /// goes, here and in the copies of their name on bills, payment requests
  /// and the WhatsApp log.
  ///
  /// The client record goes first: the rules only let a bill's name be
  /// scrubbed once its client carries erasedAt. erasureDone is set last, so
  /// if anything in between fails, running this again finishes the job.
  Future<void> eraseCustomer(String id, {required String byId}) async {
    await updateCustomer(id, {
      'name': kErasedClientName,
      'phone': '',
      'email': null,
      'gender': null,
      'notes': null,
      'birthday': null,
      'isVip': false,
      'archived': true,
      'whatsappOptIn': false,
      'whatsappConsentAt': FieldValue.delete(),
      'whatsappConsentBy': FieldValue.delete(),
      'whatsappConsentByName': FieldValue.delete(),
      'whatsappOptOutAt': FieldValue.delete(),
      'reminderDueOn': FieldValue.delete(),
      'serviceReminders': FieldValue.delete(),
      'lastReminderAt': FieldValue.delete(),
      'erasedAt': FieldValue.serverTimestamp(),
      'erasedBy': byId,
    });

    Future<void> scrub(String collection, Map<String, dynamic> changes) async {
      final snap = await db.collection(collection).where('customerId', isEqualTo: id).get();
      // One batch holds at most 500 writes.
      for (var i = 0; i < snap.docs.length; i += 400) {
        final batch = db.batch();
        for (final doc in snap.docs.skip(i).take(400)) {
          batch.update(doc.reference, changes);
        }
        await batch.commit();
      }
    }

    await scrub('bills', {'customerName': kErasedClientName});
    await scrub('paymentRequests', {'customerName': kErasedClientName});
    await scrub('whatsappLog', {'customerName': kErasedClientName, 'to': ''});
    // Booking notes may say things about the client; the booking itself stays.
    await scrub('appointments', {'notes': ''});

    await updateCustomer(id, {'erasureDone': true});
  }

  // --- WhatsApp ---

  /// Files an owner's WhatsApp request and waits for the Cloud Function in
  /// functions/index.js to write its outcome back onto the same doc. The app
  /// never talks to Meta itself - that would put the salon's access token in
  /// the app - see whatsappRequests in firestore.rules.
  Future<String> runWhatsAppRequest({
    required String type, // 'test' | 'daily'
    required String requestedBy,
    String? phone,
  }) async {
    final ref = await db.collection('whatsappRequests').add({
      'type': type,
      'status': 'pending',
      'requestedBy': requestedBy,
      if (phone != null) 'phone': phone,
      'createdAt': FieldValue.serverTimestamp(),
    });
    final Map<String, dynamic> answer;
    try {
      answer = (await ref
          .snapshots()
          .map((s) => s.data())
          .firstWhere((d) => d != null && d['status'] != 'pending')
          .timeout(const Duration(seconds: 60)))!;
    } on TimeoutException {
      throw Exception(
        'No answer from the WhatsApp service. Its functions may not be '
        'deployed for this salon yet.',
      );
    }
    if (answer['status'] == 'failed') {
      throw Exception(answer['error'] ?? 'WhatsApp request failed');
    }
    return answer['result'] as String? ?? 'Done';
  }

  /// The newest whatsappLog entries (owner-only), optionally one kind's -
  /// that query needs the (kind, createdAt) index in firestore.indexes.json.
  Future<List<(String, Map<String, dynamic>)>> listWhatsAppLog({String? kind, int limit = 30}) async {
    Query<Map<String, dynamic>> q = db.collection('whatsappLog');
    if (kind != null) q = q.where('kind', isEqualTo: kind);
    final snap = await q.orderBy('createdAt', descending: true).limit(limit).get();
    return [for (final d in snap.docs) (d.id, d.data())];
  }

  // Mirrors customer.service.ts's per-salon phone-uniqueness check.
  Future<bool> isCustomerPhoneTaken(String phone) async {
    final snap = await db.collection('customers').where('phone', isEqualTo: phone).limit(1).get();
    return snap.docs.isNotEmpty;
  }

  // --- Catalog ---

  /// Categories and services. With [useCache] (opening the app, never a
  /// refresh) this device's own copy is used when [menuCacheTrusted] says so
  /// and it holds as many docs as the server counts: 2 reads, not ~150.
  /// Prices come from here, so any doubt means a full read.
  ///
  /// [changedAt] must have been read before this is called, so a change made
  /// in between is only ever read again, never missed.
  Future<(List<FSServiceCategory>, List<FSService>)> loadMenu({DateTime? changedAt, bool useCache = false}) async {
    final cats = db.collection('serviceCategories');
    final servs = db.collection('services');
    final key = 'stylux.menuRead.${db.app.options.projectId}';
    SharedPreferences? prefs;
    if (useCache) {
      try {
        prefs = await SharedPreferences.getInstance();
      } catch (_) {}
    }
    if (menuCacheTrusted(prefs?.getStringList(key), changedAt, DateTime.now())) {
      try {
        final (c, s, cn, sn) =
            await (_cachedDocs(cats), _cachedDocs(servs), cats.count().get(), servs.count().get()).wait;
        if (c.length == cn.count && s.length == sn.count) {
          return (c.map(FSServiceCategory.fromFirestore).toList(), s.map(FSService.fromFirestore).toList());
        }
      } catch (_) {
        // Fall through to the full read.
      }
    }
    final (c, s) = await (cats.get(), servs.get()).wait;
    // Offline, get() quietly answers from the cache: not worth noting down.
    if (!c.metadata.isFromCache && !s.metadata.isFromCache) {
      prefs?.setStringList(key, menuReadNote(changedAt, DateTime.now())).ignore();
    }
    return (c.docs.map(FSServiceCategory.fromFirestore).toList(), s.docs.map(FSService.fromFirestore).toList());
  }

  /// Every menu write goes in one of these: it also stamps the settings doc,
  /// which is how other devices know their copy is old.
  WriteBatch _menuBatch() => db.batch()
    ..set(db.collection('settings').doc('main'), {'menuChangedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));

  Future<FSServiceCategory> createServiceCategory(String name) async {
    final ref = db.collection('serviceCategories').doc();
    await (_menuBatch()..set(ref, {'name': name})).commit();
    return FSServiceCategory(id: ref.id, name: name);
  }

  // Mirrors serviceCategory.service.ts's per-salon name-uniqueness check.
  Future<bool> isServiceCategoryNameTaken(String name) async {
    final snap = await db.collection('serviceCategories').where('name', isEqualTo: name).limit(1).get();
    return snap.docs.isNotEmpty;
  }

  Future<FSService> createService(FSService service) async {
    final ref = db.collection('services').doc();
    await (_menuBatch()..set(ref, service.toFirestore())).commit();
    return FSService(
      id: ref.id,
      name: service.name,
      price: service.price,
      categoryId: service.categoryId,
      categoryName: service.categoryName,
      reminderDays: service.reminderDays,
      audience: service.audience,
      priceVaries: service.priceVaries,
      priceOptions: service.priceOptions,
      priceNames: service.priceNames,
      branchIds: service.branchIds,
      branchPrices: service.branchPrices,
    );
  }

  /// A whole menu in a few batched writes, creating any category it needs
  /// first. Nothing is read back: the caller reloads once afterwards.
  Future<void> createMenuServices(List<MenuEntry> entries, List<ServiceCategory> existing) async {
    final ids = {for (final c in existing) c.name.toLowerCase(): c.id};
    final writes = <void Function(WriteBatch)>[];
    for (final e in entries) {
      final key = e.category.toLowerCase();
      if (!ids.containsKey(key)) {
        final ref = db.collection('serviceCategories').doc();
        ids[key] = ref.id;
        writes.add((b) => b.set(ref, {'name': e.category}));
      }
      final service = FSService(
        id: '',
        name: e.name,
        price: e.price,
        categoryId: ids[key]!,
        categoryName: e.category,
        audience: e.audience,
        priceVaries: e.priceVaries,
        priceOptions: e.priceOptions,
      );
      writes.add((b) => b.set(db.collection('services').doc(), service.toFirestore()));
    }
    // One batch holds at most 500 writes.
    for (var i = 0; i < writes.length; i += 400) {
      final batch = _menuBatch();
      for (final write in writes.skip(i).take(400)) {
        write(batch);
      }
      await batch.commit();
    }
  }

  Future<void> updateService(String id, Map<String, dynamic> changes) =>
      (_menuBatch()..update(db.collection('services').doc(id), changes)).commit();

  // Mirrors service.service.ts's per-salon name-uniqueness check.
  // A removed (archived) service doesn't hold on to its name - a salon that
  // takes "Haircut" off the menu must be able to add a new "Haircut" later.
  // A name is only taken inside one category and for the same clients: the
  // menu has a "Regular" clean up, manicure and pedicure, and a Gents and a
  // Ladies "Frizz hair" at different prices.
  Future<bool> isServiceNameTaken(String name, {required String categoryId, String? audience, String? exceptId}) async {
    final snap = await db.collection('services').where('name', isEqualTo: name).get();
    return snap.docs.any((d) {
      final data = d.data();
      return d.id != exceptId &&
          data['archived'] != true &&
          data['categoryId'] == categoryId &&
          audiencesOverlap(data['audience'] as String?, audience);
    });
  }

  Future<List<FSInventoryItem>> listInventory() async {
    final snap = await db.collection('inventoryItems').get();
    return snap.docs.map(FSInventoryItem.fromFirestore).toList();
  }

  Future<FSInventoryItem> createInventoryItem(FSInventoryItem item) async {
    final ref = await db.collection('inventoryItems').add(item.toFirestore());
    return FSInventoryItem(
      id: ref.id,
      sku: item.sku,
      name: item.name,
      category: item.category,
      price: item.price,
      costPrice: item.costPrice,
      stockCount: item.stockCount,
      minAlertThreshold: item.minAlertThreshold,
      branchIds: item.branchIds,
      branchPrices: item.branchPrices,
      branchStock: item.branchStock,
    );
  }

  /// Gives every product that still has one salon-wide count a per-branch
  /// one, all at [mainBranchId] (the stock was there before branches had
  /// their own). Only touches products with no branchStock yet, so it is safe
  /// to run on every load and never moves stock twice.
  Future<void> splitLegacyStock(List<FSInventoryItem> items, String mainBranchId) async {
    final todo = items.where((i) => i.branchStock.isEmpty).toList();
    if (todo.isEmpty) return;
    final batch = db.batch();
    for (final i in todo) {
      batch.update(db.collection('inventoryItems').doc(i.id), {
        'branchStock': {legacyStockBranch(i.branchIds, mainBranchId)!: i.stockCount},
      });
    }
    await batch.commit();
  }

  Future<void> updateInventoryItem(String id, Map<String, dynamic> changes) => db.collection('inventoryItems').doc(id).update(changes);

  // Mirrors inventory.service.ts's per-salon SKU-uniqueness check.
  // Same as isServiceNameTaken: a removed product frees its SKU.
  Future<bool> isSkuTaken(String sku) async {
    final snap = await db.collection('inventoryItems').where('sku', isEqualTo: sku).get();
    return snap.docs.any((d) => d.data()['archived'] != true);
  }

  // --- Bills ---
  // The one operation that genuinely needs a transaction: atomically write
  // the bill + its items, a commission record per item, bump any matching
  // active sales target, and decrement stock for product items - mirroring
  // backend/src/services/bill.service.ts's Prisma $transaction.
  //
  // Firestore client transactions only support get() on a known
  // DocumentReference, never a where() query, and every get() must happen
  // before any set()/update() in the callback. Sales targets are looked up
  // by query, so that lookup runs *before* runTransaction; each matching
  // target document is then re-read via tx.get() inside the transaction so
  // its update is still transactionally consistent at commit time.
  Future<FSCreatedBill> createBill({
    required String customerId,
    required String customerName,
    required String branchId,
    required String paymentMethod,
    required String createdBy,
    required double gstRate,
    required List<BillItemDraft> items,
    double billDiscountAmount = 0,
    /// What the client actually handed over now. null means "the whole
    /// bill", which is the ordinary paid-in-full case; 0 means they're
    /// paying entirely later. Clamped to the computed total below, since the
    /// caller can't know finalAmount until the tax maths runs in here.
    double? amountPaidNow,
    /// The client's first ever bill - counted as a new client in the rollups.
    bool firstVisit = false,
    /// The WhatsApp come-back reminder brought them in (see
    /// Customer.lastReminderAt). Counted, and the stamp cleared, so the next
    /// visit isn't credited to the same reminder.
    bool reminderReturn = false,
    /// "YYYY-MM-DD" the come-back reminder is due, from this bill's
    /// services' own gaps; null = the salon's general gap (and clears any
    /// date an earlier bill left).
    String? reminderDueOn,
    /// The client's own reminders this bill restarts (restartedBy).
    Map<String, ServiceReminder> restartedReminders = const {},
    /// Prepaid credit to spend, and the packages to spend it from, in order.
    /// Re-read inside the transaction, so two tills can't spend one balance.
    double packageCredit = 0,
    List<String> packageIds = const [],
    /// A receptionist's bill: saved with no commission, sales-target
    /// progress or day/month figures (all need pay she can't read), and
    /// marked settled: false for the owner's app to finish - see
    /// [settleReceptionBills].
    bool settleLater = false,
    /// Why the discount was given; asked of a receptionist.
    String? discountReason,
    /// The cancelled bill this one corrects. It keeps that bill's date, so
    /// the day's and month's figures stay where the work was done.
    ({String id, String invoice, DateTime at, String reason})? replaces,
    /// A bill missed on an earlier day, typed in now: everything it adds
    /// counts on this day.
    DateTime? oldBillAt,
  }) async {
    if (items.isEmpty) throw Exception('A bill must have at least one item');
    final billRef = db.collection('bills').doc();
    final now = DateTime.now();
    final at = replaces?.at ?? oldBillAt ?? now;
    final backdated = replaces != null || oldBillAt != null;
    final itemRefs = [for (final _ in items) billRef.collection('items').doc()];
    final targetDocsByEmployee = settleLater
        ? const <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{}
        : await _activeTargetsFor(items);

    return db.runTransaction<FSCreatedBill>((tx) async {
      // Built fresh per attempt, not outside the closure - runTransaction
      // re-runs this on contention, and anything hoisted out would
      // accumulate a duplicate set on every retry.
      final createdItems = <FSBillItem>[];
      final stockDeltas = <String, int>{};
      // ---- READS (must all happen before any write below) ----
      // Running invoice number. Read and bumped inside this transaction, so
      // two tills billing at once can't take the same number - one of them
      // retries. firestore.rules only lets it go up by exactly one.
      final counterRef = db.collection('counters').doc('invoices');
      final counterSnap = await tx.get(counterRef);
      // For _writeBillEffects' liveSince stamp. Not for a receptionist's
      // bill: she can't read it, and the owner's app reads it when settling.
      final monthSnap = settleLater ? null : await tx.get(db.collection('monthlyStats').doc(monthKey(at)));
      final invoiceSeq = ((counterSnap.data()?['last'] as num?)?.toInt() ?? 0) + 1;
      final freshTargets = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final docs in targetDocsByEmployee.values) {
        for (final d in docs) {
          freshTargets[d.reference.path] = await tx.get(d.reference);
        }
      }
      final packages = <ClientPackage>[];
      for (final id in packageIds.toSet()) {
        final snap = await tx.get(db.collection('clientPackages').doc(id));
        if (!snap.exists) continue;
        final package = clientPackageFromDoc(snap);
        if (package.isUsableAt(now)) packages.add(package);
      }
      // Commission joins its own month's salary, unless that is already paid:
      // no later slip would ever pick it up there.
      final slipPaid = <String>{};
      if (oldBillAt != null) {
        for (final id in {for (final i in items) i.employeeId}) {
          final slip = await tx.get(db.collection('salaryRecords').doc(_salaryRecordId(id, at.month, at.year)));
          if (slip.data()?['status'] == 'PAID') slipPaid.add(id);
        }
      }
      // An old bill must not move a later visit's date back.
      var latestVisit = true;
      if (backdated && customerId.isNotEmpty) {
        final last = (await tx.get(db.collection('customers').doc(customerId))).data()?['lastVisitAt'];
        latestVisit = last is! Timestamp || !last.toDate().isAfter(at);
      }

      // ---- COMPUTE ----
      double subTotal = 0;
      double itemDiscountTotal = 0;
      for (final item in items) {
        subTotal += item.unitPrice * item.quantity;
        itemDiscountTotal += item.discountAmount;
      }
      subTotal = _round2(subTotal);
      // billDiscountAmount is a separate, additional discount on top of the
      // sum of per-item discounts - matches bill.service.ts's
      // `billDiscount = itemDiscountTotal + (input.discountAmount ?? 0)`,
      // stored as the single combined Bill.discountAmount field.
      // Whole rupees, via the same function the billing screens quote from
      // - see computeBillTotals.
      final totals = computeBillTotals(
        subTotal: subTotal,
        discount: itemDiscountTotal + billDiscountAmount,
        gstRate: gstRate,
      );
      final discountAmount = totals.discount;
      final taxAmount = totals.tax;
      final finalAmount = totals.total;
      // INV-0001, INV-0002, ... - it used to be the first 8 characters of
      // the random document id (INV-L5ARGFGK), which no salon could quote
      // or file. Bills from before this keep their old numbers.
      final invoiceNumber = 'INV-${invoiceSeq.toString().padLeft(4, '0')}';
      final credit = _round2(packageCredit.clamp(0, finalAmount));
      final packageDraws = drawFromPackages(packages, credit);
      final drawn = _round2(packageDraws.values.fold(0.0, (s, v) => s + v));
      if (drawn < credit - 0.009) {
        throw Exception('This client\'s package balance has changed. Check it and try again.');
      }
      final packageBonus = packageBonusOf(packageDraws, packages);
      // Money handed over at the counter; the credit covers the rest.
      final owedAfterCredit = _round2(finalAmount - credit);
      final tillPaid = _round2(
        amountPaidNow == null ? owedAfterCredit : amountPaidNow.clamp(0, owedAfterCredit),
      );
      final amountPaid = _round2(credit + tillPaid);
      final amountDue = _round2(finalAmount - amountPaid);
      final billMethod = credit > 0 && owedAfterCredit <= 0.009 ? 'PACKAGE' : paymentMethod;

      // ---- WRITES ----
      if (counterSnap.exists) {
        tx.update(counterRef, {'last': invoiceSeq});
      } else {
        tx.set(counterRef, {'last': invoiceSeq});
      }
      final bill = FSBill(
        id: billRef.id,
        invoiceNumber: invoiceNumber,
        customerId: customerId,
        customerName: customerName,
        branchId: branchId,
        subTotal: subTotal,
        discountAmount: discountAmount,
        taxAmount: taxAmount,
        finalAmount: finalAmount,
        paymentMethod: billMethod,
        amountPaid: amountPaid,
        createdBy: createdBy,
        packageAmount: credit,
        packageDraws: packageDraws,
        replacesId: replaces?.id,
        replacesInvoice: replaces?.invoice,
        editReason: replaces?.reason,
      );
      if (backdated) _stampPastMonth(tx, at);
      final effects = monthSnap == null
          ? (commissions: const <FSCommissionRecord>[], updatedTargets: const <String, FSSalesTarget>{}, movedTargets: const <String, double>{})
          : _writeBillEffects(
              tx,
              at: at,
              monthSnap: monthSnap,
              billId: billRef.id,
              customerId: customerId,
              branchId: branchId,
              billMethod: billMethod,
              finalAmount: finalAmount,
              discountAmount: discountAmount,
              taxAmount: taxAmount,
              credit: credit,
              packageBonus: packageBonus,
              amountDue: amountDue,
              tillPaid: tillPaid,
              firstVisit: firstVisit,
              reminderReturn: reminderReturn,
              items: items,
              itemIds: [for (final r in itemRefs) r.id],
              targetDocsByEmployee: targetDocsByEmployee,
              freshTargets: freshTargets,
              commissionDay: (id) => slipPaid.contains(id) ? null : oldBillAt,
            );
      tx.set(billRef, {
        ...bill.toFirestore(isCreate: true),
        if (oldBillAt != null) 'addedLater': true,
        if (backdated) ...{
          'createdAt': Timestamp.fromDate(at),
          // Dated in the past, so other devices find it by this instead.
          'changedAt': FieldValue.serverTimestamp(),
        },
        if (discountReason != null && discountReason.isNotEmpty) 'discountReason': discountReason,
        // What settling and cancelling need that the bill doesn't otherwise say.
        if (settleLater) 'settled': false,
        'firstVisit': firstVisit,
        'reminderReturn': reminderReturn,
        if (effects.movedTargets.isNotEmpty) 'movedTargets': effects.movedTargets,
      });
      for (final p in packages) {
        final draw = packageDraws[p.id];
        if (draw == null) continue;
        tx.update(db.collection('clientPackages').doc(p.id), {'balance': _round2(p.balance - draw)});
      }

      // Denormalized onto the customer doc so list/profile views can show
      // visit count, total spent, and last visit without re-reading the
      // whole bill history - see listBills()'s comment for why that matters.
      // A walk-in's bill has no client to touch.
      if (customerId.isNotEmpty) tx.update(db.collection('customers').doc(customerId), customerTouch({
        'visitCount': FieldValue.increment(1),
        // totalSpent tracks what they were billed, not what they've handed
        // over - an unpaid bill still counts as business done, and the money
        // still owed is tracked separately below.
        'totalSpent': FieldValue.increment(finalAmount),
        if (amountDue > 0) 'outstandingBalance': FieldValue.increment(amountDue),
        if (latestVisit) ...{
          'lastVisitAt': backdated ? Timestamp.fromDate(at) : FieldValue.serverTimestamp(),
        },
        if (latestVisit || restartedReminders.isNotEmpty) 'reminderDueOn': reminderDueOn ?? FieldValue.delete(),
        for (final e in restartedReminders.entries) 'serviceReminders.${e.key}': e.value.toMap(),
        if (reminderReturn) 'lastReminderAt': FieldValue.delete(),
      }));

      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        final billItem = FSBillItem(
          id: itemRefs[i].id,
          type: item.type,
          serviceId: item.serviceId,
          serviceName: item.serviceName,
          inventoryItemId: item.inventoryItemId,
          productName: item.productName,
          quantity: item.quantity,
          unitPrice: item.unitPrice,
          discountAmount: item.discountAmount,
          employeeId: item.employeeId,
          employeeName: item.employeeName,
          calculatedCommission: settleLater ? 0 : _lineCommission(item),
        );
        tx.set(itemRefs[i], {
          ...billItem.toFirestore(),
          if (backdated) 'billCreatedAt': Timestamp.fromDate(at),
          if (item.priceOverrideReason != null && item.priceOverrideReason!.isNotEmpty)
            'priceOverrideReason': item.priceOverrideReason,
        });
        createdItems.add(billItem);

        if (item.type == 'PRODUCT' && item.inventoryItemId != null) {
          // Out of this branch's shelf and the salon total together.
          tx.update(db.collection('inventoryItems').doc(item.inventoryItemId), {
            'stockCount': FieldValue.increment(-item.quantity),
            'branchStock.$branchId': FieldValue.increment(-item.quantity),
          });
          // Accumulated: two lines of the same product decrement it twice,
          // and the caller patches by the total.
          stockDeltas[item.inventoryItemId!] =
              (stockDeltas[item.inventoryItemId!] ?? 0) + item.quantity;
        }
      }

      return FSCreatedBill(
        bill: bill,
        items: createdItems,
        commissions: effects.commissions,
        stockDeltas: stockDeltas,
        updatedTargets: effects.updatedTargets,
        packageDraws: packageDraws,
      );
    });
  }

  static double _lineNet(BillItemDraft item) => _round2(item.unitPrice * item.quantity - item.discountAmount);
  static double _lineCommission(BillItemDraft item) => _round2(_lineNet(item) * (item.commissionPct / 100));

  /// The ACTIVE sales targets each stylist on [items] can move, per
  /// employee. Looked up before a transaction, which can't run queries; one
  /// query per stylist, issued together rather than one after another.
  Future<Map<String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>> _activeTargetsFor(
    List<BillItemDraft> items,
  ) async {
    // Per stylist and kind: one person can do a service and sell a product
    // on the same bill, and each moves its own target.
    final lookups = {for (final item in items) (item.employeeId, _targetTypeFor(item.type))}.toList();
    final targetSnaps = await Future.wait(lookups.map((e) => db
        .collection('salesTargets')
        .where('employeeId', isEqualTo: e.$1)
        .where('type', isEqualTo: e.$2)
        .where('status', isEqualTo: 'ACTIVE')
        .get()));
    final out = <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
    for (var i = 0; i < lookups.length; i++) {
      (out[lookups[i].$1] ??= []).addAll(targetSnaps[i].docs);
    }
    return out;
  }

  static String _targetTypeFor(String itemType) =>
      itemType == 'SERVICE' ? 'SERVICE_VOLUME' : 'PRODUCT_SALES_COUNT';

  /// Everything a bill adds besides itself: the day's and month's figures,
  /// one commission record per line, and sales-target progress. Shared by an
  /// owner's bill ([createBill], at once) and a receptionist's
  /// ([settleReceptionBills], later, dated by the bill) so the two can never
  /// count a bill differently. [at] is when the bill was made.
  ///
  /// `movedTargets` (target id -> how far) is saved on the bill: a target
  /// already reached stops counting, so cancelling can't work it out later.
  ({List<FSCommissionRecord> commissions, Map<String, FSSalesTarget> updatedTargets, Map<String, double> movedTargets}) _writeBillEffects(
    Transaction tx, {
    required DateTime at,
    required DocumentSnapshot<Map<String, dynamic>> monthSnap,
    required String billId,
    required String customerId,
    required String branchId,
    required String billMethod,
    required double finalAmount,
    required double discountAmount,
    required double taxAmount,
    required double credit,
    required double packageBonus,
    required double amountDue,
    required double tillPaid,
    required bool firstVisit,
    required bool reminderReturn,
    required List<BillItemDraft> items,
    required List<String> itemIds,
    required Map<String, List<QueryDocumentSnapshot<Map<String, dynamic>>>> targetDocsByEmployee,
    required Map<String, DocumentSnapshot<Map<String, dynamic>>> freshTargets,
    /// The day a stylist's commission is put on; null = now.
    DateTime? Function(String employeeId)? commissionDay,
  }) {
    final dayStart = DateTime(at.year, at.month, at.day);
    final commissions = <FSCommissionRecord>[];
    final updatedTargets = <String, FSSalesTarget>{};
    // Target path -> progress so far within this bill, so multiple lines
    // hitting the same target add up instead of overwriting each other.
    final runningProgress = <String, double>{};
    final movedTargets = <String, double>{};

    // What this bill adds to the analytics rollups - same numbers for the
    // day doc and the month doc, so Reports can chart a year from ~13
    // documents. See billRollupFields in data/insights.dart.
    final rollupLines = [
      for (final item in items)
        RollupLine(
          type: item.type,
          employeeId: item.employeeId,
          net: _lineNet(item),
          quantity: item.quantity,
          unitCost: item.unitCost,
          categoryId: item.categoryId,
          serviceId: item.type == 'SERVICE' ? item.serviceId : null,
          commission: _lineCommission(item),
        ),
    ];
    Map<String, num> rollup({required bool monthly}) => billRollupFields(
          at: at,
          finalAmount: finalAmount,
          discount: discountAmount,
          tax: taxAmount,
          branchId: branchId,
          lines: rollupLines,
          firstVisit: firstVisit,
          reminderReturn: reminderReturn,
          walkIn: customerId.isEmpty,
          monthly: monthly,
          packageUsed: credit,
          packageBonus: packageBonus,
        );
    dynamic inc(num v) => FieldValue.increment(v);
    final dayExtras = rollup(monthly: false)
      // The day doc has always counted these two itself, below.
      ..remove('sales')
      ..remove('billCount');
    // The month's rollup is read only to learn whether it exists yet: the
    // first live write stamps liveSince, which is where Reports' one-time
    // backfill of older bills stops (see backfillMonthlyStats).
    tx.set(
      monthSnap.reference,
      {
        ...nestRollupFields(rollup(monthly: true), inc),
        if (!monthSnap.exists) 'month': Timestamp.fromDate(DateTime(at.year, at.month, 1)),
        if (!monthSnap.exists || monthSnap.data()?['liveSince'] == null) 'liveSince': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    // Roll this bill into its day's totals, so the dashboard can read ~37
    // small docs instead of every bill raised in the last five weeks. See
    // dailyStatsDocId and getDashboardSummary.
    //
    // Keyed on the client clock rather than the bill's serverTimestamp: a
    // transaction can't read back its own serverTimestamp to decide which
    // day doc to touch, and the two only disagree for a bill rung up
    // within seconds of midnight.
    tx.set(
      db.collection('dailyStats').doc(dailyStatsDocId(dayStart)),
      {
        'date': Timestamp.fromDate(dayStart),
        'sales': FieldValue.increment(finalAmount),
        'billCount': FieldValue.increment(1),
        'outstanding': FieldValue.increment(amountDue),
        // Bucketed by the bill's own method and incremented by what was
        // actually collected, which is what the pre-rollup query did.
        // A PENDING bill lands in no bucket, by design - see
        // getDashboardSummary's note on billed vs received.
        if (_isTillMethod(billMethod)) 'collected_$billMethod': FieldValue.increment(tillPaid),
        // arrayUnion, so a client billed twice in a day is still one
        // visitor - the figure is "distinct clients", not "bills".
        if (customerId.isNotEmpty) 'customerIds': FieldValue.arrayUnion([customerId]),
        ...nestRollupFields(dayExtras, inc),
      },
      SetOptions(merge: true),
    );

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final commissionRef = db.collection('commissionRecords').doc();
      final day = commissionDay?.call(item.employeeId);
      final commissionRecord = FSCommissionRecord(
        id: commissionRef.id,
        employeeId: item.employeeId,
        billId: billId,
        billItemId: itemIds[i],
        amount: _lineCommission(item),
        status: 'PENDING',
        createdAt: day,
      );
      tx.set(commissionRef, {
        ...commissionRecord.toFirestore(isCreate: true),
        if (day != null) 'createdAt': Timestamp.fromDate(day),
      });
      commissions.add(commissionRecord);

      final progressIncrement = item.type == 'SERVICE' ? _lineNet(item) : item.quantity.toDouble();
      for (final d in targetDocsByEmployee[item.employeeId] ?? []) {
        final snap = freshTargets[d.reference.path]!;
        if (!snap.exists) continue;
        final target = FSSalesTarget.fromFirestore(snap);
        if (target.type != _targetTypeFor(item.type)) continue;
        // Matches bill.service.ts's startDate/endDate window exactly: not
        // yet started, or already ended, don't get progress bumped.
        if (target.startDate != null && target.startDate!.isAfter(at)) continue;
        if (target.endDate != null && target.endDate!.isBefore(dayStart)) continue;
        // Accumulated across lines, not recomputed from the snapshot each
        // time. freshTargets holds the state at transaction start, so two
        // lines by the same stylist both read the same progressValue and
        // the second tx.update overwrote the first - a two-service bill
        // moved the target by one of its lines instead of both.
        final base = runningProgress[d.reference.path] ?? target.progressValue;
        final newProgress = _round2(base + progressIncrement);
        runningProgress[d.reference.path] = newProgress;
        movedTargets[target.id] = _round2((movedTargets[target.id] ?? 0) + progressIncrement);
        final achieved = newProgress >= target.targetValue;
        tx.update(d.reference, {
          'progressValue': newProgress,
          if (achieved) 'status': 'ACHIEVED',
        });
        updatedTargets[target.id] = FSSalesTarget(
          id: target.id,
          employeeId: target.employeeId,
          type: target.type,
          targetValue: target.targetValue,
          progressValue: newProgress,
          startDate: target.startDate,
          endDate: target.endDate,
          status: achieved ? 'ACHIEVED' : target.status,
        );
      }
    }
    return (commissions: commissions, updatedTargets: updatedTargets, movedTargets: movedTargets);
  }

  /// Finishes a receptionist's bills (settled: false), from the owner's
  /// app: commission at each stylist's current rate, sales targets and the
  /// day/month figures, through the same [_writeBillEffects] as an owner's
  /// bill but dated by the bill's own time. One transaction per bill
  /// re-checks `settled`, so two owner devices can't count a bill twice.
  /// Returns how many it finished.
  ///
  /// [needsPay]: false on a plan with no commission or salaries, where nobody
  /// has pay set and waiting for it would hold every bill back for good.
  Future<int> settleReceptionBills({Future<bool>? needsPay}) async {
    final pending = await db.collection('bills').where('settled', isEqualTo: false).limit(100).get();
    if (pending.docs.isEmpty) return 0;
    final waitForPay = await needsPay ?? true;
    // Pay merged with any still on the roster docs (mergePay), like loads.
    final staff = {for (final e in await listEmployeesWithPay()) e.id: e};
    final services = <String, Map<String, dynamic>?>{};
    final products = <String, Map<String, dynamic>?>{};
    double numOf(Object? v) => (v as num?)?.toDouble() ?? 0;
    var done = 0;
    for (final billDoc in pending.docs) {
      final b = billDoc.data();
      final at = (b['createdAt'] as Timestamp?)?.toDate();
      if (at == null) continue;
      final itemDocs = (await billDoc.reference.collection('items').get()).docs;
      // A stylist whose pay isn't set yet would earn 0% for good, so the bill
      // waits until the owner sets it.
      // shortcut: waiting bills use up the 100 above, page past them if a salon ever leaves pay unset that long
      if (waitForPay && itemDocs.any((it) {
        final e = staff[it.data()['employeeId']];
        return e != null && e.active && e.role != 'OWNER' && !e.paySet;
      })) {
        continue;
      }
      final drafts = <BillItemDraft>[];
      for (final it in itemDocs) {
        final d = it.data();
        final type = d['type'] as String? ?? 'SERVICE';
        final employee = staff[d['employeeId']];
        final serviceId = d['serviceId'] as String?;
        final productId = d['inventoryItemId'] as String?;
        if (type == 'SERVICE' && serviceId != null && !services.containsKey(serviceId)) {
          services[serviceId] = (await db.collection('services').doc(serviceId).get()).data();
        }
        if (type == 'PRODUCT' && productId != null && !products.containsKey(productId)) {
          products[productId] = (await db.collection('inventoryItems').doc(productId).get()).data();
        }
        final category = type == 'SERVICE' ? (services[serviceId]?['categoryId'] as String?) : null;
        drafts.add(BillItemDraft(
          type: type,
          serviceId: serviceId,
          inventoryItemId: productId,
          employeeId: d['employeeId'] as String? ?? '',
          quantity: (d['quantity'] as num?)?.toInt() ?? 1,
          unitPrice: numOf(d['unitPrice']),
          discountAmount: numOf(d['discountAmount']),
          commissionPct: employee == null
              ? 0
              : (type == 'SERVICE' ? employee.serviceCommissionPct : employee.productCommissionPct),
          unitCost: type == 'PRODUCT' ? numOf(products[productId]?['costPrice']) : 0,
          categoryId: category == null || category.isEmpty ? null : category,
        ));
      }
      final targetDocs = await _activeTargetsFor(drafts);
      final draws = {
        for (final e in ((b['packageDraws'] as Map?) ?? const {}).entries) e.key as String: numOf(e.value),
      };
      final settled = await db.runTransaction<bool>((tx) async {
        final fresh = await tx.get(billDoc.reference);
        if (fresh.data()?['settled'] != false) return false;
        final monthSnap = await tx.get(db.collection('monthlyStats').doc(monthKey(at)));
        final freshTargets = <String, DocumentSnapshot<Map<String, dynamic>>>{};
        for (final docs in targetDocs.values) {
          for (final d in docs) {
            freshTargets[d.reference.path] = await tx.get(d.reference);
          }
        }
        final packages = <ClientPackage>[];
        for (final id in draws.keys) {
          final snap = await tx.get(db.collection('clientPackages').doc(id));
          if (snap.exists) packages.add(clientPackageFromDoc(snap));
        }
        final finalAmount = numOf(b['finalAmount']);
        final amountPaid = numOf(b['amountPaid'] ?? b['finalAmount']);
        final credit = numOf(b['packageAmount']);
        final effects = _writeBillEffects(
          tx,
          at: at,
          monthSnap: monthSnap,
          billId: billDoc.id,
          customerId: b['customerId'] as String? ?? '',
          branchId: b['branchId'] as String? ?? '',
          billMethod: b['paymentMethod'] as String? ?? 'CASH',
          finalAmount: finalAmount,
          discountAmount: numOf(b['discountAmount']),
          taxAmount: numOf(b['taxAmount']),
          credit: credit,
          packageBonus: packageBonusOf(draws, packages),
          amountDue: _round2(finalAmount - amountPaid),
          tillPaid: _round2(amountPaid - credit),
          firstVisit: b['firstVisit'] == true,
          reminderReturn: b['reminderReturn'] == true,
          items: drafts,
          itemIds: [for (final it in itemDocs) it.id],
          targetDocsByEmployee: targetDocs,
          freshTargets: freshTargets,
        );
        for (var i = 0; i < itemDocs.length; i++) {
          tx.update(itemDocs[i].reference, {'calculatedCommission': effects.commissions[i].amount});
        }
        tx.update(billDoc.reference, {'settled': true, 'movedTargets': effects.movedTargets});
        return true;
      });
      if (settled) done++;
    }
    return done;
  }

  /// Cancels a bill: it stays, with its number, marked CANCELLED with the
  /// reason, and everything it added is taken back in one transaction -
  /// stock, the client's totals and dues, package credit, commission, sales
  /// targets and the day's and month's figures. Once only.
  ///
  /// Commission already paid out can't be unpaid, so it becomes a minus
  /// entry the next salary slip takes off.
  ///
  /// [replacing]: a corrected bill follows. Should saving that one fail, the
  /// retry finds this already cancelled and carries on.
  /// Returns what the corrected bill must carry over.
  // shortcut: product cost and service category are today's, not the bill's
  // day's; store them on the bill line if cost prices start changing often.
  Future<({bool firstVisit, bool reminderReturn})> cancelBill({
    required String billId,
    required String reason,
    required String byId,
    required String byName,
    bool replacing = false,
  }) async {
    final billRef = db.collection('bills').doc(billId);
    final opening = (await billRef.get()).data();
    if (opening == null) throw Exception('Bill not found');
    final at = (opening['createdAt'] as Timestamp?)?.toDate();
    if (at == null) throw Exception('This bill is still saving - try again in a moment');
    final customerId = opening['customerId'] as String? ?? '';
    final branchId = opening['branchId'] as String? ?? '';
    final draws = {
      for (final e in ((opening['packageDraws'] as Map?) ?? const {}).entries) e.key as String: _double(e.value),
    };
    if (opening['status'] == kBillCancelled) {
      // Said here too: on the web an error from inside a transaction loses its text.
      if (!replacing) throw Exception('This bill is already cancelled');
      final done = await db.collection('bills').where('replacesId', isEqualTo: billId).limit(1).get();
      if (done.docs.isNotEmpty) throw Exception('This bill has already been corrected');
    }

    // Queries can't run inside a transaction, so these go first.
    final items = (await billRef.collection('items').get()).docs.map(FSBillItem.fromFirestore).toList();
    final commissionDocs = (await db.collection('commissionRecords').where('billId', isEqualTo: billId).get()).docs;
    final otherVisits = customerId.isEmpty
        ? const <DateTime>[]
        : [
            for (final b in await listBillsForCustomer(customerId))
              if (b.id != billId && !b.cancelled && b.createdAt != null) b.createdAt!,
          ];
    final staffIds = {for (final i in items) i.employeeId}..remove('');
    final targetDocs = [
      for (final snap in await Future.wait([
        for (final id in staffIds) db.collection('salesTargets').where('employeeId', isEqualTo: id).get(),
      ]))
        ...snap.docs,
    ];
    final serviceIds = {for (final i in items) if (i.serviceId != null) i.serviceId!};
    final productIds = {for (final i in items) if (i.inventoryItemId != null) i.inventoryItemId!};
    final categoryOf = {
      for (final d in await Future.wait([for (final id in serviceIds) db.collection('services').doc(id).get()]))
        d.id: d.data()?['categoryId'] as String?,
    };
    final costOf = {
      for (final d in await Future.wait([for (final id in productIds) db.collection('inventoryItems').doc(id).get()]))
        d.id: _double(d.data()?['costPrice']),
    };
    // When live month figures began: an older bill is in its month's `pre`
    // part, if Reports' past months were ever added. A corrected bill, or
    // one added later, is always written live, whatever its date.
    final firstLive = await db.collection('monthlyStats').orderBy('liveSince').limit(1).get();
    final liveSince = firstLive.docs.isEmpty ? null : _timestampOf(firstLive.docs.first, 'liveSince');
    final inPre = opening['replacesId'] == null && opening['addedLater'] != true && (liveSince == null || at.isBefore(liveSince));

    final dayStart = DateTime(at.year, at.month, at.day);
    final customerRef = db.collection('customers').doc(customerId.isEmpty ? '-' : customerId);
    final dayRef = db.collection('dailyStats').doc(dailyStatsDocId(dayStart));
    final monthRef = db.collection('monthlyStats').doc(monthKey(at));

    return db.runTransaction((tx) async {
      // ---- READS ----
      final b = (await tx.get(billRef)).data()!;
      if (b['status'] == kBillCancelled) {
        if (!replacing) throw Exception('This bill is already cancelled');
        return (firstVisit: b['firstVisit'] == true, reminderReturn: b['reminderReturn'] == true);
      }
      final settled = b['settled'] != false;
      final customer = await tx.get(customerRef);
      // After the client: a due collected this very moment changes the client,
      // so this runs again and counts it (see recordPayment).
      final payments = (await billRef.collection('payments').get()).docs.map(FSPayment.fromFirestore).toList();
      final daySnap = await tx.get(dayRef);
      final monthSnap = await tx.get(monthRef);
      final packageSnaps = [for (final id in draws.keys) await tx.get(db.collection('clientPackages').doc(id))];
      final commissionSnaps = [for (final d in commissionDocs) await tx.get(d.reference)];
      final targetSnaps = [for (final d in targetDocs) await tx.get(d.reference)];

      // ---- COMPUTE ----
      final finalAmount = _double(b['finalAmount']);
      final credit = _double(b['packageAmount']);
      final amountPaid = _double(b['amountPaid'] ?? b['finalAmount']);
      final paidLater = _round2(payments.fold(0.0, (s, p) => s + p.amount));
      final owed = _round2(finalAmount - amountPaid - paidLater);
      // Bills from before this was stored: their client's only visit.
      final firstVisit = b['firstVisit'] as bool? ?? (customer.data()?['visitCount'] == 1);
      final reminderReturn = b['reminderReturn'] == true;
      final packages = [for (final p in packageSnaps) if (p.exists) clientPackageFromDoc(p)];
      Map<String, num> rollup({required bool monthly}) => billRollupFields(
            at: at,
            finalAmount: finalAmount,
            discount: _double(b['discountAmount']),
            tax: _double(b['taxAmount']),
            branchId: branchId,
            lines: [
              for (final i in items)
                RollupLine(
                  type: i.type,
                  employeeId: i.employeeId,
                  net: _round2(i.unitPrice * i.quantity - i.discountAmount),
                  quantity: i.quantity,
                  unitCost: costOf[i.inventoryItemId] ?? 0,
                  categoryId: categoryOf[i.serviceId],
                  serviceId: i.type == 'SERVICE' ? i.serviceId : null,
                  commission: i.calculatedCommission,
                ),
            ],
            firstVisit: firstVisit,
            reminderReturn: reminderReturn,
            walkIn: customerId.isEmpty,
            monthly: monthly,
            packageUsed: credit,
            packageBonus: packageBonusOf(draws, packages),
          );
      dynamic takeBack(num v) => FieldValue.increment(-v);

      // ---- WRITES ----
      tx.update(billRef, {
        'status': kBillCancelled,
        'cancelReason': reason,
        'cancelledAt': FieldValue.serverTimestamp(),
        'cancelledBy': byId,
        'cancelledByName': byName,
        'changedAt': FieldValue.serverTimestamp(),
        // Nothing left for settleReceptionBills to finish.
        if (!settled) 'settled': true,
      });
      for (final i in items) {
        if (i.type != 'PRODUCT' || i.inventoryItemId == null) continue;
        tx.update(db.collection('inventoryItems').doc(i.inventoryItemId), {
          'stockCount': FieldValue.increment(i.quantity),
          'branchStock.$branchId': FieldValue.increment(i.quantity),
        });
      }
      for (final p in packages) {
        tx.update(db.collection('clientPackages').doc(p.id), {
          'balance': _round2(math.min(p.creditValue, p.balance + draws[p.id]!)),
          'refundBillId': billId,
        });
      }
      if (customer.exists) {
        final wasLatest = !otherVisits.any((d) => d.isAfter(at));
        final reminders = parseServiceReminders(customer.data()?['serviceReminders']);
        final putBack = putBackBy(reminders, serviceIds, at);
        tx.update(customerRef, customerTouch({
          'visitCount': FieldValue.increment(-1),
          'totalSpent': FieldValue.increment(-finalAmount),
          if (owed > 0) 'outstandingBalance': FieldValue.increment(-owed),
          if (wasLatest) ...{
            'lastVisitAt': otherVisits.isEmpty ? FieldValue.delete() : Timestamp.fromDate(otherVisits.first),
          },
          if (wasLatest || putBack.isNotEmpty)
            'reminderDueOn': nextReminderDay({...reminders, ...putBack}, DateTime.now()) ?? FieldValue.delete(),
          for (final e in putBack.entries) 'serviceReminders.${e.key}': e.value.toMap(),
        }));
      }
      for (final c in commissionSnaps) {
        final record = FSCommissionRecord.fromFirestore(c);
        if (record.status == 'PENDING') {
          tx.update(c.reference, {'status': kBillCancelled});
        } else if (record.status == 'PAID' && record.amount != 0) {
          final ref = db.collection('commissionRecords').doc();
          tx.set(
            ref,
            FSCommissionRecord(
              id: ref.id,
              employeeId: record.employeeId,
              billId: billId,
              billItemId: record.billItemId,
              amount: -record.amount,
              status: 'PENDING',
            ).toFirestore(isCreate: true),
          );
        }
      }
      // Dues taken on a bill reach the day doc at once, settled or not.
      if (daySnap.exists && (settled || payments.isNotEmpty)) {
        final method = b['paymentMethod'] as String? ?? 'CASH';
        final collected = <String, double>{
          if (settled && _isTillMethod(method)) method: _round2(amountPaid - credit),
        };
        for (final p in payments) {
          if (_isTillMethod(p.method)) collected[p.method] = (collected[p.method] ?? 0) + p.amount;
        }
        tx.set(
          dayRef,
          {
            if (settled) ...nestRollupFields(rollup(monthly: false), takeBack),
            'outstanding': FieldValue.increment(settled ? -owed : paidLater),
            for (final e in collected.entries) 'collected_${e.key}': takeBack(e.value),
            if (settled && !otherVisits.any((d) => DateTime(d.year, d.month, d.day) == dayStart))
              'customerIds': FieldValue.arrayRemove([customerId]),
          },
          SetOptions(merge: true),
        );
      }
      if (settled && monthSnap.exists && (!inPre || monthSnap.data()?['pre'] != null)) {
        final fields = nestRollupFields(rollup(monthly: true), takeBack);
        tx.set(monthRef, inPre ? {'pre': fields} : fields, SetOptions(merge: true));
        _stampPastMonth(tx, at);
      }
      if (settled) {
        for (final snap in targetSnaps) {
          final t = FSSalesTarget.fromFirestore(snap);
          if (!snap.exists) continue;
          final saved = b['movedTargets'] as Map?;
          // Bills from before movedTargets: worked out, for targets still
          // running.
          if (saved == null && t.status != 'ACTIVE') continue;
          if (t.startDate != null && t.startDate!.isAfter(at)) continue;
          if (t.endDate != null && t.endDate!.isBefore(dayStart)) continue;
          var moved = _double(saved?[t.id]);
          for (final i in items) {
            if (saved != null) break;
            if (i.employeeId != t.employeeId || _targetTypeFor(i.type) != t.type) continue;
            moved += i.type == 'SERVICE' ? i.unitPrice * i.quantity - i.discountAmount : i.quantity;
          }
          if (moved == 0) continue;
          final progress = _round2(math.max(0, t.progressValue - moved));
          tx.update(snap.reference, {
            'progressValue': progress,
            if (t.status == 'ACHIEVED' && progress < t.targetValue) 'status': 'ACTIVE',
          });
        }
      }
      return (firstVisit: firstVisit, reminderReturn: reminderReturn);
    });
  }

  /// Reports keeps finished months on each device; this tells every device
  /// that one of them changed (see insights_provider.dart).
  void _stampPastMonth(Transaction tx, DateTime at) {
    if (monthKey(at) == monthKey(DateTime.now())) return;
    tx.set(
      db.collection('monthlyStats').doc('_meta'),
      {'changedAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
  }

  // --- Packages ---

  static ClientPackage clientPackageFromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    final expires = d['expiresAt'];
    final sold = d['soldAt'];
    return ClientPackage(
      id: doc.id,
      customerId: d['customerId'] as String? ?? '',
      branchId: d['branchId'] as String? ?? '',
      paidAmount: _double(d['paidAmount']),
      creditValue: _double(d['creditValue']),
      balance: _double(d['balance']),
      paymentMethod: d['paymentMethod'] as String? ?? 'CASH',
      soldAt: sold is Timestamp ? sold.toDate() : null,
      expiresAt: expires is Timestamp ? expires.toDate() : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  /// Packages with credit left. A spent package has nothing to show, so the
  /// list stays the size of what's live rather than growing for ever.
  ///
  /// A refusal comes back empty rather than failing: this runs inside the
  /// sign-in load, and a salon whose rules haven't reached it yet must still
  /// open. New Bill just won't offer any credit there.
  Future<List<ClientPackage>> listClientPackages() async {
    try {
      final snap = await db.collection('clientPackages').where('balance', isGreaterThan: 0).get();
      return snap.docs.map(clientPackageFromDoc).toList();
    } on FirebaseException catch (e) {
      debugPrint('[Stylux] could not read clientPackages: ${e.code}');
      return const [];
    }
  }

  /// One atomic write: the package, and the money under its method in the
  /// day's and month's rollups. Selling bills nothing, so `sales` stays put.
  Future<ClientPackage> sellPackage({
    required String customerId,
    required String branchId,
    required PackagePlan plan,
    required String paymentMethod,
    required String soldBy,
  }) async {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final expiresAt = addMonths(now, plan.months);
    final ref = db.collection('clientPackages').doc();
    final batch = db.batch();
    batch.set(ref, {
      'customerId': customerId,
      'branchId': branchId,
      'paidAmount': plan.pay,
      'creditValue': plan.worth,
      'balance': plan.worth,
      'paymentMethod': paymentMethod,
      'months': plan.months,
      'soldBy': soldBy,
      'soldAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(expiresAt),
    });
    batch.set(
      db.collection('dailyStats').doc(dailyStatsDocId(todayStart)),
      {
        'date': Timestamp.fromDate(todayStart),
        'packageSales': FieldValue.increment(plan.pay),
        if (_isTillMethod(paymentMethod)) 'collected_$paymentMethod': FieldValue.increment(plan.pay),
      },
      SetOptions(merge: true),
    );
    batch.set(
      db.collection('monthlyStats').doc(monthKey(now)),
      {
        'month': Timestamp.fromDate(DateTime(now.year, now.month, 1)),
        'packageSales': FieldValue.increment(plan.pay),
      },
      SetOptions(merge: true),
    );
    await batch.commit();
    return ClientPackage(
      id: ref.id,
      customerId: customerId,
      branchId: branchId,
      paidAmount: plan.pay,
      creditValue: plan.worth,
      balance: plan.worth,
      paymentMethod: paymentMethod,
      soldAt: now,
      expiresAt: expiresAt,
    );
  }

  // Capped, not the whole history - a salon running for a year+ can have
  // tens of thousands of bills, and this (plus listBillItems below) used to
  // get re-read in full on every single bill/clock-in/clock-out via
  // AppDataNotifier.refresh(), which is a cost that grows every month
  // forever rather than staying flat. Everywhere this list is actually used
  // (dashboard "recent bills", bill history cards) only ever displays the
  // most recent handful anyway; a specific customer's full history goes
  // through listBillsForCustomer() instead, and their running totals are
  // denormalized onto the customer doc (see createBill's transaction).
  static const int billsPageSize = 300;

  /// The newest [billsPageSize] bills, read forward from the local cache.
  ///
  /// A bill is immutable once written, so anything already cached is still
  /// correct and only bills raised since the last load need fetching. The
  /// cached page costs nothing; the server query is bounded to what's new,
  /// which on a return visit is usually a handful of documents and used to
  /// be the full 300 every single time.
  ///
  /// With no usable cache - first load on this browser, Safari having
  /// evicted it, persistence unavailable - the watermark is null, the server
  /// query is unbounded and this behaves exactly like the plain page read it
  /// replaced.
  ///
  /// [branchId]: the front desk passes her branch - the rules refuse her any
  /// other branch's bills, so an unfiltered query would be refused whole.
  /// All bills, or one branch's (the front desk's only view of them).
  Query<Map<String, dynamic>> _billsIn(String? branchId) => branchId == null
      ? db.collection('bills')
      : db.collection('bills').where('branchId', isEqualTo: branchId);

  Future<List<FSBill>> listBills({String? branchId}) async {
    final cached = await _cachedDocs(
      _billsIn(branchId).orderBy('createdAt', descending: true).limit(billsPageSize),
    );

    // Newest cached bill bounds the delta. Bills with no createdAt yet (the
    // serverTimestamp hasn't resolved on this client) are ignored for the
    // watermark, so one can never push it past bills we haven't seen.
    DateTime? newest;
    for (final doc in cached) {
      final at = _timestampOf(doc, 'createdAt');
      if (at != null && (newest == null || at.isAfter(newest))) newest = at;
    }

    Query<Map<String, dynamic>> q = _billsIn(branchId).orderBy('createdAt', descending: true);
    if (newest != null) {
      q = q.where('createdAt', isGreaterThan: Timestamp.fromDate(newest.subtract(_deltaOverlap)));
    }
    final fresh = await q.limit(billsPageSize).get(const GetOptions(source: Source.server));

    // A bill only ever changes by being cancelled, and a corrected one is
    // dated like the bill it replaces: neither is in the delta above, so
    // both carry changedAt. A change is never older than its bill.
    var changed = const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    final oldest = cached.isEmpty ? null : _timestampOf(cached.last, 'createdAt');
    if (oldest != null) {
      try {
        changed = (await _billsIn(branchId)
                .where('changedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(oldest))
                .get(const GetOptions(source: Source.server)))
            .docs;
      } catch (e) {
        debugPrint('[Stylux] could not check for changed bills: $e');
      }
    }

    return _mergeNewestFirst(
      [...fresh.docs, ...changed],
      cached,
      FSBill.fromFirestore,
      (b) => b.id,
      (b) => b.createdAt,
      billsPageSize,
    );
  }

  /// Runs [q] against the local cache only, returning nothing if there isn't
  /// one. Never throws: an unavailable cache is a cost question, not a
  /// correctness one, and every caller falls through to the server.
  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _cachedDocs(
    Query<Map<String, dynamic>> q,
  ) async {
    try {
      final snap = await q.get(const GetOptions(source: Source.cache));
      return snap.docs;
    } catch (_) {
      return const [];
    }
  }

  static DateTime? _timestampOf(QueryDocumentSnapshot<Map<String, dynamic>> doc, String field) {
    final raw = doc.data()[field];
    return raw is Timestamp ? raw.toDate() : null;
  }

  /// Folds a server delta over a cached page: newest first, one entry per id
  /// with the server's copy winning, capped at [limit] when one is given
  /// (null for collections that are read whole, like the client directory).
  static List<T> _mergeNewestFirst<T>(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> fresh,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> cached,
    T Function(QueryDocumentSnapshot<Map<String, dynamic>>) parse,
    String Function(T) idOf,
    DateTime? Function(T) dateOf,
    int? limit,
  ) {
    final byId = <String, T>{};
    // Cached first so a server copy of the same id overwrites it - the two
    // overlap whenever a bill was written by this client and is already in
    // its own cache.
    for (final doc in [...cached, ...fresh]) {
      final parsed = parse(doc);
      byId[idOf(parsed)] = parsed;
    }
    final merged = byId.values.toList()
      ..sort((a, b) {
        final at = dateOf(a);
        final bt = dateOf(b);
        // Undated rows sort newest: a serverTimestamp that hasn't resolved
        // belongs to something just written.
        if (at == null && bt == null) return 0;
        if (at == null) return -1;
        if (bt == null) return 1;
        return bt.compareTo(at);
      });
    if (limit == null || merged.length <= limit) return merged;
    return merged.sublist(0, limit);
  }

  // Used by a customer's profile view instead of filtering the capped
  // listBills() above, so an older customer's history doesn't silently
  // disappear once the salon has more than [billsPageSize] bills total.
  Future<List<FSBill>> listBillsForCustomer(String customerId, {int limit = 50, String? branchId}) async {
    final snap = await _billsIn(branchId)
        .where('customerId', isEqualTo: customerId)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .get();
    return snap.docs.map((d) => FSBill.fromFirestore(d)).toList();
  }

  /// One client's bills from before [before] that still owe money. [owed] is
  /// what their balance says those bills add up to: when this device's cache
  /// already adds up to it, the cache is right and the server isn't asked.
  /// shortcut: the balance covers every branch but the front desk reads only
  /// hers, so a client owing elsewhere is re-read each load; keep a balance
  /// per branch if that gets costly.
  Future<List<OwingBill>> olderUnpaidBills(
    String customerId, {
    required DateTime before,
    required double owed,
    String? branchId,
  }) async {
    final q = _billsIn(branchId)
        .where('customerId', isEqualTo: customerId)
        .where('createdAt', isLessThan: Timestamp.fromDate(before))
        .orderBy('createdAt', descending: true);

    Future<List<OwingBill>> read(Source source) async {
      final from = GetOptions(source: source);
      final bills = (await q.get(from)).docs.map((d) => FSBill.fromFirestore(d));
      return Future.wait([
        for (final b in bills.where((b) => !b.cancelled && b.finalAmount - b.amountPaid > 0.009))
          () async {
            final ref = db.collection('bills').doc(b.id);
            final (items, payments) = await (
              ref.collection('items').get(from),
              ref.collection('payments').get(from),
            ).wait;
            return (
              bill: b,
              items: items.docs.map(FSBillItem.fromFirestore).toList(),
              payments: payments.docs.map(FSPayment.fromFirestore).toList(),
            );
          }(),
      ]);
    }

    try {
      final cached = await read(Source.cache);
      final total = cached.fold(0.0,
          (t, o) => t + o.bill.finalAmount - o.bill.amountPaid - o.payments.fold(0.0, (p, e) => p + e.amount));
      if ((total - owed).abs() < 0.01) return cached;
    } catch (_) {
      // No usable cache: ask the server.
    }
    return read(Source.server);
  }

  // Single-doc re-read after createBill() so the caller can resolve the
  // FieldValue.serverTimestamp() it wrote into createdAt (the FSBill handed
  // back by the transaction itself only ever holds the client-side draft,
  // which never set createdAt) without re-fetching the whole bills list.
  Future<FSBill?> getBill(String id) async {
    final doc = await db.collection('bills').doc(id).get();
    return doc.exists ? FSBill.fromFirestore(doc) : null;
  }

  Future<List<FSBillItem>> listBillItems(String billId) async {
    final snap = await db.collection('bills').doc(billId).collection('items').get();
    return snap.docs.map(FSBillItem.fromFirestore).toList();
  }

  // Fetches the items for a whole page of bills.
  //
  // The naive version was one subcollection read per bill, so a login with
  // billsPageSize (300) bills fired 300 round trips before the dashboard
  // could paint. This does it with a single collectionGroup range query over
  // the denormalized items.billCreatedAt (see FSBillItem.toFirestore), which
  // is why firestore.rules carries a `/{path=**}/items/{itemId}` read rule and
  // firestore.indexes.json a COLLECTION_GROUP override for that field.
  //
  // Two deliberate fallbacks, because neither can be assumed on a project
  // that hasn't had the new rules/index deployed yet, or whose older items
  // predate billCreatedAt:
  //   - the whole query failing (missing index, rule not deployed) drops back
  //     to the per-bill reads wholesale;
  //   - any individual bill the query returned nothing for is re-read on its
  //     own. A bill always has at least one item (createBill rejects an empty
  //     one), so "no items" reliably means "not covered by the query" rather
  //     than "genuinely empty".
  Future<Map<String, List<FSBillItem>>> listBillItemsForBills(List<FSBill> bills) async {
    if (bills.isEmpty) return {};

    final wanted = {for (final b in bills) b.id};
    final byBill = <String, List<FSBillItem>>{};

    // bills come back newest-first, so the oldest in the page bounds the
    // range. The buffer absorbs any skew between the bill's serverTimestamp
    // and its items' - they are written in one transaction, but a day of
    // slack costs nothing and guarantees no item is missed at the boundary.
    final timestamps = bills.map((b) => b.createdAt).whereType<DateTime>().toList();
    if (timestamps.isNotEmpty) {
      final oldest = timestamps.reduce((a, b) => a.isBefore(b) ? a : b);
      final from = Timestamp.fromDate(oldest.subtract(const Duration(days: 1)));
      // Items are immutable like their bills, so the cache is read first and
      // the server is asked only for what it doesn't already hold. Both
      // queries share the same lower bound; the server's upper bound starts
      // where the cache leaves off.
      final cached = await _cachedDocs(
        db.collectionGroup('items').where('billCreatedAt', isGreaterThanOrEqualTo: from),
      );
      DateTime? newestCached;
      for (final doc in cached) {
        final at = _timestampOf(doc, 'billCreatedAt');
        if (at != null && (newestCached == null || at.isAfter(newestCached))) newestCached = at;
      }

      try {
        final Query<Map<String, dynamic>> q = db.collectionGroup('items').where(
              'billCreatedAt',
              isGreaterThanOrEqualTo:
                  newestCached == null ? from : Timestamp.fromDate(newestCached.subtract(_deltaOverlap)),
            );
        final snap = await q.get(const GetOptions(source: Source.server));
        for (final doc in [...cached, ...snap.docs]) {
          final billId = doc.reference.parent.parent?.id;
          if (billId == null || !wanted.contains(billId)) continue;
          final items = byBill[billId] ??= [];
          // The two results overlap at the boundary bill, so dedupe by id.
          final item = FSBillItem.fromFirestore(doc);
          items.removeWhere((existing) => existing.id == item.id);
          items.add(item);
        }
      } catch (e) {
        // Index or rule not deployed yet - fall through to per-bill reads.
        debugPrint('[Stylux] bill items collectionGroup query unavailable, falling back per bill: $e');
        byBill.clear();
      }
    }

    final missing = bills.where((b) => (byBill[b.id] ?? const []).isEmpty).toList();
    if (missing.isNotEmpty) {
      final fetched = await Future.wait(missing.map((b) => listBillItems(b.id)));
      for (var i = 0; i < missing.length; i++) {
        byBill[missing[i].id] = fetched[i];
      }
    }

    return byBill;
  }

  // --- Payments (settling a "pay later" balance) ---

  /// Records money collected against an already-raised bill and draws the
  /// client's outstanding balance down by the same amount, in one
  /// transaction so the ledger and the denormalized balance can't diverge.
  ///
  /// The bill is immutable, so this never touches it - the balance is
  /// [FSBill.finalAmount] minus [FSBill.amountPaid] minus everything in this
  /// subcollection.
  Future<FSPayment> recordPayment({
    required String billId,
    required double amount,
    required String method,
    required String receivedBy,
    String? note,
    /// When the money came in, if not now (an old bill paid two ways).
    DateTime? receivedAt,
  }) async {
    if (amount <= 0) throw Exception('Payment amount must be greater than zero');

    final billRef = db.collection('bills').doc(billId);
    final paymentRef = billRef.collection('payments').doc();

    // Refusals are handed back and thrown outside: on the web an error from
    // inside a transaction loses its text.
    final refused = await db.runTransaction<String?>((tx) async {
      final billDoc = await tx.get(billRef);
      if (!billDoc.exists) return 'Bill not found';
      final bill = FSBill.fromFirestore(billDoc);
      if (bill.cancelled) return 'This bill was cancelled';
      // Read before the payments below, and changed at the end: two devices
      // collecting at once then can't both finish. The second one runs again
      // and finds it paid. Without this the same due could be taken twice.
      final customerRef = bill.customerId.isEmpty ? null : db.collection('customers').doc(bill.customerId);
      if (customerRef != null) await tx.get(customerRef);

      // Sum what's already been settled so an over-payment is rejected here
      // rather than quietly pushing the customer's balance negative.
      final settled = await billRef.collection('payments').get();
      final alreadyPaid = _round2(
        bill.amountPaid +
            settled.docs.fold(0.0, (acc, d) => acc + ((d.data()['amount'] as num?)?.toDouble() ?? 0)),
      );
      final due = _round2(bill.finalAmount - alreadyPaid);
      if (due <= 0) return 'This bill is already fully paid';
      if (amount - due > 0.009) {
        return 'Only ₹${due.toStringAsFixed(0)} is due on this bill';
      }

      final applied = _round2(amount);
      tx.set(
        paymentRef,
        {
          ...FSPayment(
            id: paymentRef.id,
            billId: billId,
            amount: applied,
            method: method,
            receivedBy: receivedBy,
            note: note,
          ).toFirestore(isCreate: true),
          if (receivedAt != null) 'receivedAt': Timestamp.fromDate(receivedAt),
        },
      );
      if (customerRef != null) tx.update(customerRef, customerTouch({
        'outstandingBalance': FieldValue.increment(-applied),
      }));

      // Draw down the rollup for the day the *bill* was raised, not today.
      // The dashboard's outstanding figure is "billed today and not yet
      // collected", so settling a bill from last Tuesday belongs to last
      // Tuesday's doc - which is exactly what the bills-counting path
      // computed by re-reading bill.amountPaid. Skipped when the bill has no
      // createdAt (never observed, since it's set on write) because there'd
      // be no day to attribute it to.
      final billDay = bill.createdAt;
      if (billDay != null) {
        final day = DateTime(billDay.year, billDay.month, billDay.day);
        tx.set(
          db.collection('dailyStats').doc(dailyStatsDocId(day)),
          {
            'date': Timestamp.fromDate(day),
            'outstanding': FieldValue.increment(-applied),
            // Under the method this payment was actually taken by, not the
            // bill's: a UPI bill's balance cleared by card is card money, and
            // crediting it to UPI meant the day's card total never matched
            // the card machine. This also stops a PENDING bill's settlement
            // vanishing from every bucket.
            if (_isTillMethod(method)) 'collected_$method': FieldValue.increment(applied),
          },
          SetOptions(merge: true),
        );
      }
      return null;
    });
    if (refused != null) throw Exception(refused);

    return FSPayment.fromFirestore(await paymentRef.get());
  }

  Future<List<FSPayment>> listPaymentsForBill(String billId) async {
    final snap = await db.collection('bills').doc(billId).collection('payments').get();
    return snap.docs.map(FSPayment.fromFirestore).toList();
  }

  /// Batched equivalent of [listPaymentsForBill] for a whole page of bills -
  /// same collection-group trick (and the same rule carve-out) that
  /// [listBillItemsForBills] uses, for the same N+1 reason.
  ///
  /// Unlike items, most bills have no payments at all, so the per-bill
  /// fallback is deliberately limited to bills that actually still owe
  /// something - otherwise a failed group query would fan out into one read
  /// per bill on every single load.
  Future<Map<String, List<FSPayment>>> listPaymentsForBills(List<FSBill> bills) async {
    if (bills.isEmpty) return {};

    final wanted = {for (final b in bills) b.id};
    final byBill = <String, List<FSPayment>>{};
    var groupQueryWorked = false;

    final timestamps = bills.map((b) => b.createdAt).whereType<DateTime>().toList();
    if (timestamps.isNotEmpty) {
      final oldest = timestamps.reduce((a, b) => a.isBefore(b) ? a : b);
      final from = Timestamp.fromDate(oldest.subtract(const Duration(days: 1)));
      // Payments are append-only too, but unlike items they are NOT tied to
      // their bill's date: a balance from three weeks ago can be settled
      // this afternoon. So the watermark here is the newest receivedAt in
      // the cache, not anything about the bills - a delta on receivedAt
      // picks up late settlements against old bills exactly as a full read
      // of the window would.
      final cached = await _cachedDocs(
        db.collectionGroup('payments').where('receivedAt', isGreaterThanOrEqualTo: from),
      );
      DateTime? newestCached;
      for (final doc in cached) {
        final at = _timestampOf(doc, 'receivedAt');
        if (at != null && (newestCached == null || at.isAfter(newestCached))) newestCached = at;
      }

      try {
        final snap = await db
            .collectionGroup('payments')
            .where('receivedAt',
                isGreaterThanOrEqualTo:
                    newestCached == null ? from : Timestamp.fromDate(newestCached.subtract(_deltaOverlap)))
            .get(const GetOptions(source: Source.server));
        for (final doc in [...cached, ...snap.docs]) {
          final billId = doc.reference.parent.parent?.id;
          if (billId == null || !wanted.contains(billId)) continue;
          final payments = byBill[billId] ??= [];
          final payment = FSPayment.fromFirestore(doc);
          payments.removeWhere((existing) => existing.id == payment.id);
          payments.add(payment);
        }
        // An old bill's second part is dated back, behind the watermark.
        await Future.wait([
          for (final b in bills)
            if (b.addedLater &&
                b.finalAmount - b.amountPaid - (byBill[b.id] ?? const []).fold(0.0, (s, p) => s + p.amount) > 0.009)
              listPaymentsForBill(b.id).then((p) => byBill[b.id] = p),
        ]);
        groupQueryWorked = true;
      } catch (e) {
        debugPrint('[Stylux] payments collectionGroup query unavailable, falling back per bill: $e');
        byBill.clear();
      }
    }

    if (!groupQueryWorked) {
      final owing = bills.where((b) => b.finalAmount - b.amountPaid > 0.009).toList();
      if (owing.isNotEmpty) {
        final fetched = await Future.wait(owing.map((b) => listPaymentsForBill(b.id)));
        for (var i = 0; i < owing.length; i++) {
          byBill[owing[i].id] = fetched[i];
        }
      }
    }

    return byBill;
  }


  // --- Attendance ---
  // Doc id "{employeeId}_{yyyy-MM-dd}" reproduces the REST backend's
  // (employeeId, date) unique constraint without needing a query to check
  // "did I already clock in today".

  String attendanceDocId(String employeeId, DateTime date) =>
      '${employeeId}_${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  /// [day]'s record (today's by default) for each of [employeeIds], null
  /// when there is none. One get each: the front desk may fetch her branch's records by
  /// id but never list attendance.
  /// shortcut: a night shift that started yesterday reads as not in yet;
  /// also fetch yesterday's doc if the salon runs night shifts.
  Future<Map<String, FSAttendanceRecord?>> attendanceOn(List<String> employeeIds, [DateTime? day]) async {
    final on = day ?? DateTime.now();
    final snaps = await Future.wait(
        employeeIds.map((id) => db.collection('attendanceRecords').doc(attendanceDocId(id, on)).get()));
    return {
      for (var i = 0; i < employeeIds.length; i++)
        employeeIds[i]: snaps[i].exists ? FSAttendanceRecord.fromFirestore(snaps[i]) : null,
    };
  }

  /// Replaces a branch's attendance QR code (owner only) and returns the
  /// new token, which the owner's screen shows only once this has been
  /// saved - a code on screen that the server doesn't know would just
  /// refuse every scan.
  ///
  /// A transaction because the rules require prevToken/prevIssuedAt to be
  /// exactly the code being replaced (see attendanceQr in firestore.rules).
  /// That keeps a code scanned just before the change working for its last
  /// few seconds, and stays correct if two owner screens rotate the same
  /// branch at once - the second simply retries on top of the first.
  Future<String> rotateAttendanceQr(String branchId, String newToken) async {
    final ref = db.collection('attendanceQr').doc(branchId);
    await db.runTransaction((tx) async {
      final current = await tx.get(ref);
      final data = current.data();
      tx.set(ref, {
        'token': newToken,
        'issuedAt': FieldValue.serverTimestamp(),
        if (data != null) 'prevToken': data['token'],
        if (data != null) 'prevIssuedAt': data['issuedAt'],
      });
    });
    return newToken;
  }

  /// [punchFields] rides along with the clock time - for staff, the scanned
  /// attendance QR code (AttendanceQrCode.toPunchFields).
  ///
  /// Returns the record as written rather than reading it back: a read
  /// after the write is one more server round trip on every punch, and the
  /// only thing it would learn is the server's exact clock time, which the
  /// next load picks up anyway.
  Future<FSAttendanceRecord> clockIn(String employeeId, {Map<String, dynamic> punchFields = const {}}) async {
    final today = DateTime.now();
    final ref = db.collection('attendanceRecords').doc(attendanceDocId(employeeId, today));
    // Today's record and yesterday's together - one round trip, not two.
    final snaps = await Future.wait([ref.get(), _yesterdayRecord(employeeId, today).get()]);
    final existing = snaps[0];
    if (existing.exists && existing.data()?['clockIn'] != null) {
      throw Exception('Already clocked in today');
    }
    // A night shift that started yesterday is still running: a second
    // clock-in would start an overlapping shift (see attendance_shift.dart).
    if (_isOpen(snaps[1].data(), today)) {
      throw Exception('You are still clocked in from yesterday. Clock out first.');
    }
    // Two paths on purpose. If the owner has already confirmed the roster
    // there is a status-only record for today, and a blanket set() would
    // overwrite the status they chose - which the rules now refuse anyway,
    // since staff may write their own clock times and nothing else.
    if (existing.exists) {
      await ref.update({'clockIn': FieldValue.serverTimestamp(), ...punchFields});
      return FSAttendanceRecord.fromMap(ref.id, {...?existing.data(), 'clockIn': Timestamp.now()});
    }
    final fresh = {
      'employeeId': employeeId,
      'date': Timestamp.fromDate(DateTime(today.year, today.month, today.day)),
      'clockOut': null,
      'status': 'PRESENT',
      ...punchFields,
    };
    await ref.set({...fresh, 'clockIn': FieldValue.serverTimestamp()});
    return FSAttendanceRecord.fromMap(ref.id, {...fresh, 'clockIn': Timestamp.now()});
  }

  /// Closes the shift that is still open - today's, or a night shift that
  /// started yesterday (a shift belongs to the day it started). A shift left
  /// open past maxShiftLength is a forgotten clock-out and is not closed
  /// here: that would book a 30-hour shift. The owner corrects it instead.
  Future<FSAttendanceRecord> clockOut(String employeeId, {Map<String, dynamic> punchFields = const {}}) async {
    final now = DateTime.now();
    final todayRef = db.collection('attendanceRecords').doc(attendanceDocId(employeeId, now));
    final snaps = await Future.wait([todayRef.get(), _yesterdayRecord(employeeId, now).get()]);

    final open = snaps.where((snap) => _isOpen(snap.data(), now)).firstOrNull;
    if (open == null) {
      final today = snaps[0].data();
      if (today?['clockIn'] != null && today?['clockOut'] != null) {
        throw Exception('Already clocked out today');
      }
      if (today?['clockIn'] != null || snaps[1].data()?['clockIn'] != null && snaps[1].data()?['clockOut'] == null) {
        throw Exception("This shift was left open for more than ${maxShiftLength.inHours} hours, so it can't be clocked out now. Ask the owner to correct it.");
      }
      throw Exception('You have not clocked in today');
    }
    await open.reference.update({'clockOut': FieldValue.serverTimestamp(), ...punchFields});
    return FSAttendanceRecord.fromMap(open.id, {...?open.data(), 'clockOut': Timestamp.now()});
  }

  DocumentReference<Map<String, dynamic>> _yesterdayRecord(String employeeId, DateTime now) =>
      db.collection('attendanceRecords').doc(attendanceDocId(employeeId, DateTime(now.year, now.month, now.day - 1)));

  static bool _isOpen(Map<String, dynamic>? data, DateTime now) =>
      data != null &&
      isOpenShift(
        clockIn: (data['clockIn'] as Timestamp?)?.toDate(),
        clockOut: (data['clockOut'] as Timestamp?)?.toDate(),
        now: now,
      );

  /// Sets one day's status for one employee, leaving any clock times alone.
  ///
  /// An owner setting a day's status IS the confirmation of that day - it is
  /// the owner saying the person was there - so this stamps `confirmed`
  /// alongside the status. Nothing else sets it: a self-punch leaves it
  /// false, and the rules refuse to let staff write it at all.
  ///
  /// Returns what the merged doc now holds without reading it back, because
  /// confirming a roster writes one of these per employee and a read-back
  /// each time would double the cost of the biggest bulk action in the app.
  /// `confirmedAt` is the one field the caller cannot know - it is a server
  /// timestamp - so the returned record leaves it null until the next load.
  /// Nothing renders it; the boolean is what screens and payroll read.
  Future<FSAttendanceRecord> markAttendance({
    required String employeeId,
    required DateTime date,
    required String status,
    required String confirmedBy,
    DateTime? existingClockIn,
    DateTime? existingClockOut,
  }) async {
    final day = DateTime(date.year, date.month, date.day);
    final ref = db.collection('attendanceRecords').doc(attendanceDocId(employeeId, date));
    await ref.set({
      'employeeId': employeeId,
      'date': Timestamp.fromDate(day),
      'status': status,
      'confirmed': true,
      'confirmedBy': confirmedBy,
      'confirmedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return FSAttendanceRecord(
      id: ref.id,
      employeeId: employeeId,
      date: day,
      clockIn: existingClockIn,
      clockOut: existingClockOut,
      status: status,
      confirmed: true,
      confirmedBy: confirmedBy,
    );
  }

  /// Marks [days] with [status] for one person, all or nothing - leave for
  /// a range, or '' to take it off again. Merges, like [markAttendance].
  Future<List<FSAttendanceRecord>> markAttendanceDays({
    required String employeeId,
    required List<DateTime> days,
    required String status,
    required String confirmedBy,
  }) async {
    final batch = db.batch();
    final out = <FSAttendanceRecord>[];
    for (final day in days) {
      final ref = db.collection('attendanceRecords').doc(attendanceDocId(employeeId, day));
      batch.set(
          ref,
          {
            'employeeId': employeeId,
            'date': Timestamp.fromDate(day),
            'status': status,
            'confirmed': true,
            'confirmedBy': confirmedBy,
            'confirmedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true));
      out.add(FSAttendanceRecord(
          id: ref.id, employeeId: employeeId, date: day, status: status, confirmed: true, confirmedBy: confirmedBy));
    }
    await batch.commit();
    return out;
  }

  /// The most attendance records sign-in loads - a cap only; sign-in asks
  /// for just [attendanceWindowStart] onwards. Older ones come a page at a
  /// time when someone asks for them ([listAttendance] with `after`).
  static const attendanceFirstPage = 500;

  /// Sign-in loads attendance from the 1st of last month: today, the open
  /// shift, this month and last month (payroll, Reports' default
  /// comparison) are all inside it. It used to be the newest 500 records -
  /// up to 500 reads on every open, mostly history nobody was looking at.
  static DateTime attendanceWindowStart(DateTime now) => DateTime(now.year, now.month - 1, 1);

  /// Attendance, newest day first. [after] continues from a record already
  /// loaded - its date and id, the same two fields the query is ordered by,
  /// so a page boundary in the middle of a day (one record per person per
  /// day) neither skips nor repeats anyone.
  Future<List<FSAttendanceRecord>> listAttendance({
    String? employeeId,
    int limit = attendanceFirstPage,
    ({DateTime date, String id})? after,
    DateTime? since,
    DateTime? before,
  }) async {
    Query<Map<String, dynamic>> q = db.collection('attendanceRecords');
    if (employeeId != null) q = q.where('employeeId', isEqualTo: employeeId);
    if (since != null) q = q.where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(since));
    if (before != null) q = q.where('date', isLessThan: Timestamp.fromDate(before));
    q = q.orderBy('date', descending: true).orderBy(FieldPath.documentId, descending: true);
    if (after != null) q = q.startAfter([Timestamp.fromDate(after.date), after.id]);
    try {
      final snap = await q.limit(limit).get();
      return snap.docs.map(FSAttendanceRecord.fromFirestore).toList();
    } on FirebaseException catch (e) {
      // The first page must never fail the whole sign-in load: if the
      // id tie-breaker needs an index this project doesn't have yet, fall
      // back to the plain date order it always used.
      if (after != null || e.code != 'failed-precondition') rethrow;
      debugPrint('[Stylux] attendance id ordering unavailable, using date only: $e');
      Query<Map<String, dynamic>> plain = db.collection('attendanceRecords');
      if (employeeId != null) plain = plain.where('employeeId', isEqualTo: employeeId);
      if (since != null) plain = plain.where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(since));
      if (before != null) plain = plain.where('date', isLessThan: Timestamp.fromDate(before));
      final snap = await plain.orderBy('date', descending: true).limit(limit).get();
      return snap.docs.map(FSAttendanceRecord.fromFirestore).toList();
    }
  }

  // --- Sales targets ---

  Future<List<FSSalesTarget>> listSalesTargets({String? employeeId}) async {
    Query<Map<String, dynamic>> q = db.collection('salesTargets');
    if (employeeId != null) q = q.where('employeeId', isEqualTo: employeeId);
    final snap = await q.get();
    return snap.docs.map(FSSalesTarget.fromFirestore).toList();
  }

  Future<FSSalesTarget> createSalesTarget(FSSalesTarget target) async {
    final ref = await db.collection('salesTargets').add(target.toFirestore());
    return FSSalesTarget(
      id: ref.id,
      employeeId: target.employeeId,
      type: target.type,
      targetValue: target.targetValue,
      progressValue: target.progressValue,
      startDate: target.startDate,
      endDate: target.endDate,
      status: target.status,
    );
  }

  // --- Salary ---

  /// Salary slips for the recent period, newest first.
  ///
  /// This was the one query in the app with no bound at all - an owner read
  /// every slip ever written, for the whole team, so the cost grew with the
  /// salon's age rather than its size.
  ///
  /// Bounded by period rather than by row count on purpose: an owner's query
  /// spans every employee, so a flat `limit` would cut one person's history
  /// shorter as the roster grew - six staff and `limit(24)` is four months,
  /// not two years. A year window gives everyone the same span whatever the
  /// headcount, and the screens only ever show recent months anyway.
  ///
  /// [FSSalaryRecord] keeps month and year as separate integers with no
  /// timestamp, hence the two-field ordering and its composite indexes in
  /// firestore.indexes.json. Until those finish building the query throws,
  /// so this falls back to the old unbounded read rather than leaving
  /// Payroll broken - same shape as listPendingCommissions.
  Future<List<FSSalaryRecord>> listSalaryRecords({String? employeeId}) async {
    final cutoffYear = DateTime.now().year - 2;

    Query<Map<String, dynamic>> windowed = db.collection('salaryRecords');
    if (employeeId != null) windowed = windowed.where('employeeId', isEqualTo: employeeId);
    windowed = windowed
        .where('year', isGreaterThanOrEqualTo: cutoffYear)
        .orderBy('year', descending: true)
        .orderBy('month', descending: true);

    try {
      final snap = await windowed.get();
      return snap.docs.map(FSSalaryRecord.fromFirestore).toList();
    } catch (e) {
      debugPrint('[Stylux] salary period index unavailable, reading unbounded: $e');
      Query<Map<String, dynamic>> all = db.collection('salaryRecords');
      if (employeeId != null) all = all.where('employeeId', isEqualTo: employeeId);
      final snap = await all.get();
      return snap.docs.map(FSSalaryRecord.fromFirestore).toList();
    }
  }

  Future<void> createSalaryRecord(FSSalaryRecord record) => db.collection('salaryRecords').add(record.toFirestore());

  Future<void> markSalaryPaid(String id) async {
    final ref = db.collection('salaryRecords').doc(id);
    if (!(await ref.get()).exists) throw Exception('Salary record not found');
    await ref.update({'status': 'PAID'});
  }

  // Doc id "{employeeId}_{year}-{month}" (not .add()) so re-running for the
  // same employee/month/year upserts instead of duplicating - reproduces
  // Prisma's @@unique([employeeId, month, year]) without a query. Mirrors
  // backend/src/services/salary.service.ts: sum pending commissions in the
  // period, count LATE attendance in the period for the deduction, then
  // atomically write the salary record and flip those same commissions to
  // PAID so a later run never double-counts them.
  String _salaryRecordId(String employeeId, int month, int year) =>
      '${employeeId}_$year-${month.toString().padLeft(2, '0')}';

  Future<List<FSSalaryRecord>> generateSalary({required int month, required int year, String? employeeId}) async {
    final periodStart = DateTime(year, month, 1);
    final periodEnd = DateTime(year, month + 1, 1).subtract(const Duration(milliseconds: 1));

    // With pay merged in - the roster doc alone no longer carries it.
    final employees = (await listEmployeesWithPay())
        .where((e) => e.active && (employeeId == null || e.id == employeeId))
        .toList();
    if (employees.isEmpty) throw Exception('No matching active employees found');

    final settings = await getSettings();
    final results = <FSSalaryRecord>[];

    for (final employee in employees) {
      final recordId = _salaryRecordId(employee.id, month, year);
      final existing = await db.collection('salaryRecords').doc(recordId).get();
      if (existing.exists && existing.data()?['status'] == 'PAID') continue;

      final pendingSnap = await db
          .collection('commissionRecords')
          .where('employeeId', isEqualTo: employee.id)
          .where('status', isEqualTo: 'PENDING')
          .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(periodStart))
          .where('createdAt', isLessThanOrEqualTo: Timestamp.fromDate(periodEnd))
          .get();

      final lateSnap = await db
          .collection('attendanceRecords')
          .where('employeeId', isEqualTo: employee.id)
          .where('status', whereIn: ['LATE', kUnpaidLeave])
          .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(periodStart))
          .where('date', isLessThanOrEqualTo: Timestamp.fromDate(periodEnd))
          .get();
      // Only days the owner has confirmed. An unconfirmed LATE is a claim
      // nobody has vouched for, and docking pay on one would be exactly the
      // "rollup drifted, wage came out wrong" failure this design exists to
      // avoid. Filtered here rather than in the query: the LATE documents
      // are already fetched, so this costs nothing and needs no new index.
      final docked = lateSnap.docs.map(FSAttendanceRecord.fromFirestore).where((a) => a.confirmed).toList();
      final confirmedLate = docked.where((a) => a.status == 'LATE').length;
      // fromFirestore reads a leave day they came in on as PRESENT, so a
      // day worked is never cut.
      final unpaidDays = docked.where((a) => a.status == kUnpaidLeave).length;
      final deductions = _round2(confirmedLate * settings.lateAttendancePenalty +
          unpaidLeaveCut(employee.baseSalary, unpaidDays, year: year, month: month));

      final record = await db.runTransaction((tx) async {
        // READS before WRITES, same ordering constraint as createBill().
        final slipRef = db.collection('salaryRecords').doc(recordId);
        final draft = await tx.get(slipRef);
        if (draft.data()?['status'] == 'PAID') return FSSalaryRecord.fromFirestore(draft);
        final freshPending = <DocumentSnapshot<Map<String, dynamic>>>[];
        for (final d in pendingSnap.docs) {
          final fresh = await tx.get(d.reference);
          if (fresh.data()?['status'] == 'PENDING') freshPending.add(fresh);
        }
        // Updating a draft: the commission already on it was settled then, so
        // it is no longer pending. Keep it and add what has come in since.
        final commissionEarned = _round2(freshPending
            .map(FSCommissionRecord.fromFirestore)
            .fold((draft.data()?['commissionEarned'] as num? ?? 0).toDouble(), (s, c) => s + c.amount));
        final record = FSSalaryRecord(
          id: recordId,
          employeeId: employee.id,
          month: month,
          year: year,
          baseSalary: employee.baseSalary,
          commissionEarned: commissionEarned,
          deductions: deductions,
          totalPaid: _round2(employee.baseSalary + commissionEarned - deductions),
          status: 'DRAFT',
        );
        tx.set(slipRef, record.toFirestore());
        for (final d in freshPending) {
          tx.update(d.reference, {'status': 'PAID'});
        }
        return record;
      });

      results.add(record);
    }

    return results;
  }

  // --- Daily rollups ---
  //
  // One doc per calendar day holding that day's billing totals, written by
  // createBill's transaction and drawn down by recordPayment. The dashboard
  // needs today, the trailing week and the month to date; reading those from
  // the bills collection meant pulling every bill raised in ~37 days on
  // every load *and* after every bill - over a thousand documents for a
  // salon doing thirty bills a day. Thirty-seven rollup docs answer the same
  // question, and the write that maintains them is free at these volumes.

  static String dailyStatsDocId(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  /// Whether a bill's payment method represents money in the till today.
  /// PENDING doesn't - nothing was handed over - and neither would any
  /// method added later without a matching `collected_` field.
  static bool _isTillMethod(String method) =>
      method == 'CASH' || method == 'CARD' || method == 'UPI';

  /// The first day that has a rollup doc, or null if none exist.
  ///
  /// Salons provisioned before rollups existed have bills with no matching
  /// day docs, and a summary built from those would silently under-report
  /// real revenue. One cheap doc read tells [getDashboardSummary] whether
  /// the rollups actually cover the window it needs, or whether it has to
  /// fall back to counting bills. Once the oldest rollup is more than five
  /// weeks old the fallback can never trigger again.
  Future<DateTime?> _earliestRollupDay() async {
    final snap = await db.collection('dailyStats').orderBy('date').limit(1).get();
    if (snap.docs.isEmpty) return null;
    final raw = snap.docs.first.data()['date'];
    return raw is Timestamp ? raw.toDate() : null;
  }

  // --- Dashboard ---
  // Mirrors backend/src/services/dashboard.service.ts, returning the exact
  // same JSON shape so the existing DashboardSummary.fromJson (models.dart)
  // can parse it unchanged. One query for the widest window (month) instead
  // of three separate today/week/month queries - today and week are both
  // subsets of month, filtered client-side.
  //
  // The three non-bill figures are passed in rather than queried, because
  // every caller has already loaded the collections they come from and was
  // paying for them twice:
  //   - lowStockItemCount re-ran `inventoryItems.get()`, the identical
  //     unfiltered read listInventory() had just done (in loadAppData, and
  //     again concurrently with it inside createBill's own Future.wait);
  //   - todayAttendanceCount re-queried a subset of listAttendance(),
  //     which an owner loads unfiltered.
  // Deriving it caller-side is exact for any salon under that list's page
  // cap (500 attendance rows).
  Future<Map<String, dynamic>> getDashboardSummary({
    required int todayAttendanceCount,
    required int lowStockItemCount,
  }) async {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = todayStart.subtract(const Duration(days: 6));
    final monthStart = DateTime(now.year, now.month, 1);
    // One query has to cover both windows, so it starts at whichever is
    // earlier. Anchoring it on monthStart alone silently truncated weekSales
    // for the first six days of every month (on the 2nd, the trailing-7-day
    // figure only ever saw the 1st and the 2nd, so weekSales == monthSales).
    final queryStart = weekStart.isBefore(monthStart) ? weekStart : monthStart;

    // Rollups first, when they cover the whole window.
    final earliestRollup = await _earliestRollupDay();
    if (earliestRollup != null && !earliestRollup.isAfter(queryStart)) {
      return _summaryFromRollups(
        queryStart: queryStart,
        todayStart: todayStart,
        weekStart: weekStart,
        monthStart: monthStart,
        todayAttendanceCount: todayAttendanceCount,
        lowStockItemCount: lowStockItemCount,
      );
    }

    // Otherwise count the bills, exactly as before rollups existed - this is
    // the path a salon takes for its first five weeks after the rollups ship,
    // and the only path one takes if they were never written.
    final snap = await db
        .collection('bills')
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(queryStart))
        .get();

    final windowBills = snap.docs.map((d) => FSBill.fromFirestore(d)).where((b) => !b.cancelled).toList();
    final monthBills = windowBills.where((b) => b.createdAt != null && !b.createdAt!.isBefore(monthStart)).toList();
    final todayBills = windowBills.where((b) => b.createdAt != null && !b.createdAt!.isBefore(todayStart)).toList();
    final weekBills = windowBills.where((b) => b.createdAt != null && !b.createdAt!.isBefore(weekStart)).toList();

    // Settlements of today's pay-later bills live in each bill's payments
    // subcollection, not on the bill. Without them a balance cleared this
    // afternoon still showed as outstanding here, and its money appeared in
    // no bucket - while the rollup path (which recordPayment draws down) and
    // the Billing screen both showed it paid. This path serves every salon
    // for its first five weeks, so a new salon saw it on day one.
    final todayPayments = await listPaymentsForBills(todayBills);
    double laterPaid(FSBill b) => (todayPayments[b.id] ?? const <FSPayment>[]).fold(0.0, (s, p) => s + p.amount);

    double sumFinal(List<FSBill> bills) => _round2(bills.fold(0.0, (s, b) => s + b.finalAmount));
    // The payment breakdown is money actually in the till, so it sums what
    // was collected, not what was billed - a "pay later" bill contributes
    // the part handed over at the counter under its own method, plus each
    // later settlement under the method that settlement was taken by.
    // todaySales above stays on finalAmount: that's revenue booked, which is
    // a different question from cash received.
    double sumByMethod(String method) => _round2(
          todayBills.where((b) => b.paymentMethod == method).fold(0.0, (s, b) => s + b.amountPaid - b.packageAmount) +
              todayBills
                  .expand((b) => todayPayments[b.id] ?? const <FSPayment>[])
                  .where((p) => p.method == method)
                  .fold(0.0, (s, p) => s + p.amount),
        );

    return {
      'todaySales': sumFinal(todayBills),
      'weekSales': sumFinal(weekBills),
      'monthSales': sumFinal(monthBills),
      'todayPaymentBreakdown': {
        'CASH': sumByMethod('CASH'),
        'CARD': sumByMethod('CARD'),
        'UPI': sumByMethod('UPI'),
      },
      // Billed today but not collected today - the counterpart to the
      // breakdown above, so the dashboard can show both sides.
      'todayOutstanding': _round2(
        todayBills.fold(0.0, (s, b) => s + (b.finalAmount - b.amountPaid - laterPaid(b)).clamp(0, double.infinity)),
      ),
      'todayCustomersCount': todayBills.map((b) => b.customerId).toSet().length,
      'todayBillCount': todayBills.length,
      'todayAttendanceCount': todayAttendanceCount,
      'lowStockItemCount': lowStockItemCount,
      'todayPackageUsed': _round2(todayBills.fold(0.0, (s, b) => s + b.packageAmount)),
    };
  }

  /// Same shape as the bills-counting path above, assembled from one doc per
  /// day instead of one per bill.
  ///
  /// Every figure it returns is additive across days, which is why this works
  /// at all - except distinct clients, which is why each day's doc carries
  /// the set of customer ids it saw rather than a count.
  Future<Map<String, dynamic>> _summaryFromRollups({
    required DateTime queryStart,
    required DateTime todayStart,
    required DateTime weekStart,
    required DateTime monthStart,
    required int todayAttendanceCount,
    required int lowStockItemCount,
  }) async {
    final snap = await db
        .collection('dailyStats')
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(queryStart))
        .get();

    double sales(DateTime from) {
      var total = 0.0;
      for (final doc in snap.docs) {
        final day = _dayOf(doc);
        if (day == null || day.isBefore(from)) continue;
        total += _double(doc.data()['sales']);
      }
      return _round2(total);
    }

    Map<String, dynamic>? todayDoc;
    for (final doc in snap.docs) {
      final day = _dayOf(doc);
      if (day != null && !day.isBefore(todayStart)) todayDoc = doc.data();
    }
    final today = todayDoc ?? const <String, dynamic>{};

    return {
      'todaySales': sales(todayStart),
      'weekSales': sales(weekStart),
      'monthSales': sales(monthStart),
      'todayPaymentBreakdown': {
        'CASH': _round2(_double(today['collected_CASH'])),
        'CARD': _round2(_double(today['collected_CARD'])),
        'UPI': _round2(_double(today['collected_UPI'])),
      },
      // Clamped for the same reason the bills path clamps: a correction
      // could otherwise push the day negative.
      'todayOutstanding': _round2(_double(today['outstanding']).clamp(0, double.infinity)),
      'todayCustomersCount': (today['customerIds'] as List<dynamic>?)?.length ?? 0,
      'todayBillCount': (today['billCount'] as num?)?.toInt() ?? 0,
      'todayAttendanceCount': todayAttendanceCount,
      'lowStockItemCount': lowStockItemCount,
      'todayPackageUsed': _round2(_double(today['packageUsed'])),
      'todayPackageSold': _round2(_double(today['packageSales'])),
    };
  }

  /// Bills raised from now on, as a live stream.
  ///
  /// Scoped to `createdAt > from` deliberately. A listener over the whole
  /// bills page would be delivered every one of those documents on attach -
  /// billed all over again, right after listBills() had just read them from
  /// cache - which would have made the app more expensive, not less. Bounded
  /// this way the opening snapshot is empty and the only documents it ever
  /// delivers are bills that did not exist when the app loaded.
  ///
  /// A range and an order on the same field need no composite index.
  Stream<List<FSBill>> watchBillsSince(DateTime from, {String? branchId}) {
    return _billsIn(branchId)
        .where('createdAt', isGreaterThan: Timestamp.fromDate(from))
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs.map(FSBill.fromFirestore).toList());
  }

  /// Ids of the bills that were paid something from now on, on any device.
  Stream<Set<String>> watchPaidBillsSince(DateTime from) => db
      .collectionGroup('payments')
      .where('receivedAt', isGreaterThan: Timestamp.fromDate(from))
      .snapshots()
      .map((snap) => {for (final c in snap.docChanges) FSPayment.fromFirestore(c.doc).billId});

  // Daily closing: one day's money, live. Each is a range or an equality on
  // single fields, so none needs a composite index.

  Stream<List<FSPayment>> watchPaymentsOn(DateTime day) => db
      .collectionGroup('payments')
      .where('receivedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(day))
      .where('receivedAt', isLessThan: Timestamp.fromDate(DateTime(day.year, day.month, day.day + 1)))
      .snapshots()
      .map((s) => s.docs.map(FSPayment.fromFirestore).toList());

  Stream<List<ClientPackage>> watchPackagesSoldOn(DateTime day) => db
      .collection('clientPackages')
      .where('soldAt', isGreaterThanOrEqualTo: Timestamp.fromDate(day))
      .where('soldAt', isLessThan: Timestamp.fromDate(DateTime(day.year, day.month, day.day + 1)))
      .snapshots()
      .map((s) => s.docs.map(clientPackageFromDoc).toList());

  /// An expense's date is its day at midnight. The front desk must pass her
  /// branch: the rules let her read only the desk's own entries.
  Stream<List<FSExpense>> watchExpensesOn(DateTime day, {String? branchId}) {
    Query<Map<String, dynamic>> q = db.collection('expenses').where('date', isEqualTo: Timestamp.fromDate(day));
    if (branchId != null) q = q.where('branchId', isEqualTo: branchId);
    return q.snapshots().map((s) => s.docs.map(FSExpense.fromFirestore).toList());
  }

  Future<FSCustomer?> getCustomer(String id) async {
    final doc = await db.collection('customers').doc(id).get();
    return doc.exists ? FSCustomer.fromFirestore(doc) : null;
  }

  /// Bills cancelled or corrected on any device from now on, live.
  Stream<List<FSBill>> watchBillsChangedSince(DateTime from, {String? branchId}) => _billsIn(branchId)
      .where('changedAt', isGreaterThan: Timestamp.fromDate(from))
      .snapshots()
      .map((snap) => snap.docs.map(FSBill.fromFirestore).toList());

  /// Appointments from [from] on, live: a booking made at the front desk
  /// shows on the owner's phone straight away. A range and an order on the
  /// same field need no composite index.
  // shortcut: capped at 1000 bookings in the window, page it if a salon books more.
  Stream<List<Appointment>> watchAppointmentsSince(DateTime from) => db
      .collection('appointments')
      .where('startAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
      .orderBy('startAt')
      .limit(1000)
      .snapshots()
      .map((snap) => [for (final d in snap.docs) Appointment.fromMap(d.id, d.data())]);

  /// Every booking a client ever had (their data export).
  Future<List<Appointment>> listAppointmentsForCustomer(String customerId) async {
    final snap = await db.collection('appointments').where('customerId', isEqualTo: customerId).get();
    return [for (final d in snap.docs) Appointment.fromMap(d.id, d.data())];
  }

  /// Salary advances, newest first; pass the filter the caller's role needs.
  Stream<List<StaffAdvance>> watchStaffAdvances({String? branchId, String? employeeId}) {
    Query<Map<String, dynamic>> q = db.collection('staffAdvances');
    if (branchId != null) q = q.where('branchId', isEqualTo: branchId);
    if (employeeId != null) q = q.where('employeeId', isEqualTo: employeeId);
    // shortcut: newest 500 not guaranteed past 500 entries; add orderBy + an index then.
    return q.limit(500).snapshots().map((snap) {
      final list = [for (final d in snap.docs) StaffAdvance.fromMap(d.id, d.data())];
      // Sorted here, not in the query, so no composite index is needed.
      list.sort((a, b) => (b.createdAt ?? DateTime(9999)).compareTo(a.createdAt ?? DateTime(9999)));
      return list;
    });
  }

  Future<void> addStaffAdvance(StaffAdvance a) => db.collection('staffAdvances').add(a.toMap());

  Future<void> saveAppointment(Appointment a) => a.id.isEmpty
      ? db.collection('appointments').add(a.toMap())
      : db.collection('appointments').doc(a.id).set(a.toMap());

  /// Bookings saved before the owner's had a branch: the front desk can only
  /// see and change her own branch's. Owner only, from loadAppData.
  Future<void> placeBranchlessAppointments(String branchId) async {
    final snap = await db.collection('appointments').where('branchId', isEqualTo: '').limit(200).get();
    await Future.wait([for (final d in snap.docs) d.reference.update({'branchId': branchId})]);
  }

  /// An id for someone on the team who has no login (it's the login's id for
  /// everyone else).
  String newEmployeeId() => db.collection('employees').doc().id;

  /// Today's rollup document, as a live stream.
  ///
  /// The dashboard's figures all derive from these rollups, and every one of
  /// them that can move during a working day moves because today's document
  /// changed - a bill was raised, a payment was collected. Watching that one
  /// document is what makes the dashboard live, and it replaces the ~37
  /// rollup reads that used to follow every single bill.
  ///
  /// Only today's: the earlier days in the week and month window are settled
  /// history and cannot change while the app is open. Their totals are held
  /// as the difference between the aggregate and today, and today's new
  /// value is added back - see AppDataNotifier.
  Stream<Map<String, dynamic>> watchTodayStats() {
    final now = DateTime.now();
    return db
        .collection('dailyStats')
        .doc(dailyStatsDocId(DateTime(now.year, now.month, now.day)))
        .snapshots()
        .map((doc) {
      final d = doc.data() ?? const <String, dynamic>{};
      return {
        'todaySales': _round2(_double(d['sales'])),
        'todayPaymentBreakdown': {
          'CASH': _round2(_double(d['collected_CASH'])),
          'CARD': _round2(_double(d['collected_CARD'])),
          'UPI': _round2(_double(d['collected_UPI'])),
        },
        'todayOutstanding': _round2(_double(d['outstanding']).clamp(0, double.infinity)),
        'todayCustomersCount': (d['customerIds'] as List<dynamic>?)?.length ?? 0,
        'todayBillCount': (d['billCount'] as num?)?.toInt() ?? 0,
        'todayPackageUsed': _round2(_double(d['packageUsed'])),
        'todayPackageSold': _round2(_double(d['packageSales'])),
      };
    });
  }

  static DateTime? _dayOf(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final raw = doc.data()['date'];
    return raw is Timestamp ? raw.toDate() : null;
  }

  static double _double(dynamic v) => v is num ? v.toDouble() : 0.0;

  // --- Commissions ---

  /// Outstanding commission only - what someone is still owed.
  ///
  /// Filtered on status rather than taking the newest [limit] of everything,
  /// because a PAID record is never rendered anywhere: the only three things
  /// that read this list are AppData.pendingCommissionFor (which backs both
  /// the employee's Earnings screen and the owner's Payroll estimate) and
  /// the owner's two per-employee cards, and all three filter to PENDING
  /// before doing anything. The old query fetched a flat 1000 newest records
  /// and the app discarded every settled one - on an established salon that
  /// was most of them, on every single load.
  ///
  /// The limit stays as a ceiling, not a window: it now bounds how much is
  /// genuinely outstanding, which payroll drives back down, rather than how
  /// far back the history reaches.
  /// Falls back to the old unfiltered page if the status index isn't there.
  /// A composite index takes minutes to build after `firebase deploy`, and
  /// until it is ready the filtered query fails outright - so without this,
  /// shipping the code before the index finished would black out every
  /// owner's dashboard. Same defensive shape as listBillItemsForBills: the
  /// fallback just costs what this used to.
  Future<List<FSCommissionRecord>> listPendingCommissions({String? employeeId, int limit = 1000}) async {
    Query<Map<String, dynamic>> base = db.collection('commissionRecords');
    if (employeeId != null) base = base.where('employeeId', isEqualTo: employeeId);

    try {
      final snap = await base
          .where('status', isEqualTo: 'PENDING')
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get();
      return snap.docs.map(FSCommissionRecord.fromFirestore).toList();
    } catch (e) {
      debugPrint('[Stylux] pending-commission index unavailable, reading the unfiltered page: $e');
      final snap = await base.orderBy('createdAt', descending: true).limit(limit).get();
      return snap.docs
          .map(FSCommissionRecord.fromFirestore)
          .where((c) => c.status == 'PENDING')
          .toList();
    }
  }

  Future<List<FSCommissionRecord>> listCommissionsForBill(String billId) async {
    final snap = await db.collection('commissionRecords').where('billId', isEqualTo: billId).get();
    return snap.docs.map(FSCommissionRecord.fromFirestore).toList();
  }

  Future<void> markCommissionPaid(String id) async {
    final ref = db.collection('commissionRecords').doc(id);
    if (!(await ref.get()).exists) throw Exception('Commission record not found');
    await ref.update({'status': 'PAID'});
  }

  // --- Payment (settlement) requests ---

  /// Badge count only: an aggregate count() costs a fraction of reading the
  /// documents, and the owner's dashboard needs the number long before
  /// anyone opens the queue.
  Future<int> countPendingPaymentRequests() async {
    try {
      final snap = await db
          .collection('paymentRequests')
          .where('status', isEqualTo: 'PENDING')
          .count()
          .get();
      return snap.count ?? 0;
    } catch (e) {
      debugPrint('[Stylux] pending payment-request count failed, badge will read 0: $e');
      return 0;
    }
  }

  Future<List<FSPaymentRequest>> listPaymentRequests({String? requestedBy, int limit = 200}) async {
    Query<Map<String, dynamic>> q = db.collection('paymentRequests');
    if (requestedBy != null) q = q.where('requestedBy', isEqualTo: requestedBy);
    q = q.orderBy('createdAt', descending: true).limit(limit);
    final snap = await q.get();
    return snap.docs.map(FSPaymentRequest.fromFirestore).toList();
  }

  Future<FSPaymentRequest> createPaymentRequest(FSPaymentRequest request) async {
    final ref = await db.collection('paymentRequests').add(request.toFirestore(isCreate: true));
    return FSPaymentRequest.fromFirestore(await ref.get());
  }

  /// Marks a request decided. Deliberately does NOT write the payment: that
  /// goes through recordPayment's transaction, which is the one place that
  /// knows how to move the customer's outstanding balance with it. The
  /// caller approves the money first and stamps the request second, so a
  /// failure here leaves a PENDING request over a real payment (visible, and
  /// re-resolvable) rather than an APPROVED request over no payment at all.
  Future<FSPaymentRequest> resolvePaymentRequest(String id, {required bool approve}) async {
    final ref = db.collection('paymentRequests').doc(id);
    final doc = await ref.get();
    if (!doc.exists) throw Exception('Payment request not found');
    if (doc.data()?['status'] != 'PENDING') {
      throw Exception('Only pending requests can be ${approve ? 'approved' : 'rejected'}');
    }
    await ref.update({'status': approve ? 'APPROVED' : 'REJECTED'});
    return FSPaymentRequest.fromFirestore(await ref.get());
  }

  // --- Analytics rollups (Reports) ---

  /// Month rollups from [from] on - one doc per month, so a year is ~13
  /// reads. Docs without a `month` (the `_meta` doc) drop out of the order.
  /// Month rollups from [from] on. Months up to [cachedThrough] (a
  /// 'YYYY-MM' key) come from the device's cache when every one of
  /// [mustHave] is there - see [monthCachePlan] for when that is safe -
  /// and only the months after it are read from the server. Anything
  /// missing from the cache means one full server read instead.
  Future<Map<String, Map<String, dynamic>>> listMonthlyStats(
    DateTime from, {
    String? cachedThrough,
    Set<String> mustHave = const {},
  }) async {
    final all = db.collection('monthlyStats').where('month', isGreaterThanOrEqualTo: Timestamp.fromDate(from));
    if (cachedThrough != null) {
      final after = monthAfterKey(cachedThrough);
      final cached = {
        for (final d in await _cachedDocs(all.where('month', isLessThan: Timestamp.fromDate(after)))) d.id: d.data(),
      };
      if (mustHave.every(cached.containsKey)) {
        final fresh = await db
            .collection('monthlyStats')
            .where('month', isGreaterThanOrEqualTo: Timestamp.fromDate(after.isAfter(from) ? after : from))
            .get(const GetOptions(source: Source.server));
        return {...cached, for (final d in fresh.docs) d.id: d.data()};
      }
    }
    final snap = await all.get(const GetOptions(source: Source.server));
    return {for (final d in snap.docs) d.id: d.data()};
  }

  /// One month's totals, by "YYYY-MM": the Staff work page. One read.
  Future<Map<String, dynamic>> monthTotals(String key) async =>
      (await db.collection('monthlyStats').doc(key).get(const GetOptions(source: Source.server))).data() ?? const {};

  /// `backfilledAt`: Reports' one-time history backfill has run.
  /// `changedAt`: a finished month last changed (a bill cancelled or
  /// corrected). One read.
  Future<Map<String, dynamic>> monthlyMeta() async =>
      (await db.collection('monthlyStats').doc('_meta').get()).data() ?? const {};

  /// Day rollups from [from] on (the last-30-days chart): at most ~30 reads.
  Future<Map<String, Map<String, dynamic>>> listDailyStatsSince(DateTime from, {DateTime? before}) async {
    final snap = await db
        .collection('dailyStats')
        .where('date',
            isGreaterThanOrEqualTo: Timestamp.fromDate(from),
            isLessThan: before == null ? null : Timestamp.fromDate(before))
        .get();
    return {for (final d in snap.docs) d.id: d.data()};
  }

  /// Every bill raised in [from, to) with its items - the one-time history
  /// backfill only. Costs one read per bill and per item, once.
  Future<List<(FSBill, List<FSBillItem>)>> listBillsWithItemsBetween(DateTime from, DateTime to) async {
    final billsSnap = await db
        .collection('bills')
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
        .where('createdAt', isLessThan: Timestamp.fromDate(to))
        .get();
    // Corrected bills, and ones added later, are in the live figures already,
    // whatever their date.
    final bills = billsSnap.docs
        .map(FSBill.fromFirestore)
        .where((b) => !b.cancelled && b.replacesId == null && !b.addedLater)
        .toList();
    final byBill = <String, List<FSBillItem>>{};
    try {
      final itemsSnap = await db
          .collectionGroup('items')
          .where('billCreatedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from.subtract(const Duration(days: 1))))
          .where('billCreatedAt', isLessThan: Timestamp.fromDate(to.add(const Duration(days: 1))))
          .get();
      for (final doc in itemsSnap.docs) {
        final billId = doc.reference.parent.parent?.id;
        if (billId == null) continue;
        (byBill[billId] ??= []).add(FSBillItem.fromFirestore(doc));
      }
    } catch (e) {
      // Without the group query the totals still come out right; only the
      // service/product/staff split is missing for those months.
      debugPrint('[Stylux] backfill items query unavailable: $e');
    }
    return [for (final b in bills) (b, byBill[b.id] ?? const <FSBillItem>[])];
  }

  /// Saves backfilled month totals into each month doc's own `pre` field
  /// (replaced wholesale, so running it twice is harmless), then marks the
  /// backfill done.
  Future<void> saveMonthlyBackfill(Map<String, Map<String, num>> byMonth, DateTime cutoff) async {
    var batch = db.batch();
    var ops = 0;
    for (final e in byMonth.entries) {
      final parts = e.key.split('-');
      final month = DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
      batch.set(
        db.collection('monthlyStats').doc(e.key),
        {'month': Timestamp.fromDate(month), 'pre': nestRollupFields(e.value, (v) => v)},
        SetOptions(mergeFields: ['month', 'pre']),
      );
      if (++ops == 400) {
        await batch.commit();
        batch = db.batch();
        ops = 0;
      }
    }
    batch.set(db.collection('monthlyStats').doc('_meta'), {
      'backfilledAt': FieldValue.serverTimestamp(),
      'cutoff': Timestamp.fromDate(cutoff),
    }, SetOptions(merge: true));
    await batch.commit();
  }

  // --- Expenses ---

  Future<List<FSExpense>> listExpenses({int limit = 500}) async {
    final snap = await db.collection('expenses').orderBy('date', descending: true).limit(limit).get();
    return snap.docs.map(FSExpense.fromFirestore).toList();
  }

  Future<FSExpense> createExpense(FSExpense expense) async {
    final ref = await db.collection('expenses').add(expense.toFirestore());
    return FSExpense(
      id: ref.id,
      title: expense.title,
      amount: expense.amount,
      category: expense.category,
      date: expense.date,
      notes: expense.notes,
      method: expense.method,
      branchId: expense.branchId,
    );
  }

  /// The day's expenses as one figure. One doc per day, so entering it again
  /// corrects it, on any device; 0 takes it off.
  Future<void> setDayExpenses(DateTime day, double amount) {
    final doc = db.collection('expenses').doc(dayExpenseId(day));
    return amount <= 0
        ? doc.delete()
        : doc.set(FSExpense(id: doc.id, title: 'Daily expenses', amount: amount, category: 'MISC', date: day).toFirestore());
  }

  /// Expenses are the one collection here that genuinely can be deleted: a
  /// mistyped petty-cash entry is a data-entry error, not history worth
  /// keeping, and firestore.rules already scopes the whole collection to the
  /// owner. Bills stay immutable - see the rule above them for why.
  Future<void> deleteExpense(String id) => db.collection('expenses').doc(id).delete();
}

/// Everything [SalonFirestore.createBill]'s transaction wrote.
///
/// All of it is composed client-side - the transaction allocates its own refs
/// and computes its own figures - so the caller can fold a bill into the
/// loaded snapshot without re-reading anything. That used to cost a full
/// commissionRecords page (1000 docs), the whole inventory collection and
/// every sales target on *every bill*, to learn values this object already
/// carries.
///
/// The one thing genuinely unknowable here is the bill's createdAt
/// ([FieldValue.serverTimestamp]), which is why the caller still re-reads
/// that single doc. Commission createdAt has the same problem but no caller
/// needs it to be exact, so it's approximated client-side (see
/// AppDataNotifier.createBill).
class FSCreatedBill {
  final FSBill bill;
  final List<FSBillItem> items;

  /// One per line, already carrying the id the transaction allocated.
  final List<FSCommissionRecord> commissions;

  /// inventoryItemId -> units taken out of stock by this bill.
  final Map<String, int> stockDeltas;

  /// Sales targets this bill moved, keyed by id and holding their new
  /// progress (and ACHIEVED status, where it tipped over).
  final Map<String, FSSalesTarget> updatedTargets;

  /// clientPackages id -> credit this bill took from it.
  final Map<String, double> packageDraws;

  const FSCreatedBill({
    required this.bill,
    required this.items,
    required this.commissions,
    required this.stockDeltas,
    required this.updatedTargets,
    this.packageDraws = const {},
  });
}

// Input shape for one line of createBill() - deliberately not FSBillItem
// itself, since the caller doesn't know calculatedCommission (the
// transaction computes it) but does know the employee's commission rate to
// compute it with.
class BillItemDraft {
  final String type; // SERVICE | PRODUCT
  final String? serviceId;
  final String? serviceName;
  final String? inventoryItemId;
  final String? productName;
  final String employeeId;
  final String? employeeName;
  final int quantity;
  final double unitPrice;
  final double discountAmount;
  final double commissionPct;
  /// Product cost price per unit, for the margin figures in Reports.
  final double unitCost;
  /// The service's category, for Reports' category split.
  final String? categoryId;
  /// Why the price differs from the menu, saved on the line.
  final String? priceOverrideReason;

  BillItemDraft({
    required this.type,
    this.serviceId,
    this.serviceName,
    this.inventoryItemId,
    this.productName,
    required this.employeeId,
    this.employeeName,
    this.quantity = 1,
    required this.unitPrice,
    this.discountAmount = 0,
    required this.commissionPct,
    this.unitCost = 0,
    this.categoryId,
    this.priceOverrideReason,
  });
}

/// The first day of the month after a 'YYYY-MM' key.
DateTime monthAfterKey(String key) {
  final parts = key.split('-');
  return DateTime(int.parse(parts[0]), int.parse(parts[1]) + 1, 1);
}

/// Whether this device's copy of the service menu may be used: [note]
/// ([menuReadNote]) says it was read in full today, and the menu's change
/// stamp hasn't moved since. The day limit is for edits that leave no stamp
/// (the Firebase Console, an old copy of the app).
bool menuCacheTrusted(List<String>? note, DateTime? changedAt, DateTime now) =>
    note != null && listEquals(note, menuReadNote(changedAt, now));

List<String> menuReadNote(DateTime? changedAt, DateTime now) =>
    ['${changedAt?.microsecondsSinceEpoch}', '${now.year}-${now.month}-${now.day}'];

/// Which Reports months can come from the device's cache. A month only
/// stops changing once it is over, and a copy cached while it was still
/// running is out of date - so a month is trusted only if this device last
/// read it from the server *after* it ended. [settledThrough] is the newest
/// such month and [settledKeys] the months (up to it) that had a doc then;
/// both are saved on the device after each server read. Months inside
/// [from] are what has to be in the cache for the shortcut to be used.
({String? cachedThrough, Set<String> mustHave}) monthCachePlan({
  required String? settledThrough,
  required Set<String> settledKeys,
  required String fromKey,
}) {
  if (settledThrough == null || settledThrough.compareTo(fromKey) < 0) {
    return (cachedThrough: null, mustHave: const {});
  }
  return (
    cachedThrough: settledThrough,
    mustHave: {for (final k in settledKeys) if (k.compareTo(fromKey) >= 0 && k.compareTo(settledThrough) <= 0) k},
  );
}
