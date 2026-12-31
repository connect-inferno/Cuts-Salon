import 'package:cloud_firestore/cloud_firestore.dart';

import '../data/staff_leave.dart';
import '../data/client_package.dart' show PackagePlan;
import '../data/client_reminders.dart';
import '../data/offer.dart' show Offer;
import '../data/models.dart' show kBillCancelled;

// Firestore-native equivalents of mobile/lib/data/models.dart. No salonId
// anywhere - each salon is its own Firebase project, so the project itself
// is the tenant boundary (see salon_directory.dart). Every id comes from
// doc.id, never duplicated inside the document body.

double _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

int _int(dynamic v) {
  if (v == null) return 0;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}

DateTime? _ts(dynamic v) {
  if (v == null) return null;
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is String) return DateTime.tryParse(v);
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  return null;
}

class FSBranch {
  final String id;
  final String name;
  final String? address;
  final String? phone;
  final bool active;
  final String? managerId;
  final String? managerName;

  /// Where this branch physically is, set by the owner standing in it.
  /// Null until someone does that - every location feature degrades to
  /// "recorded, nothing to compare against" rather than breaking.
  final double? lat;
  final double? lng;

  FSBranch({
    required this.id,
    required this.name,
    this.address,
    this.phone,
    required this.active,
    this.managerId,
    this.managerName,
    this.lat,
    this.lng,
  });

  factory FSBranch.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSBranch(
      id: doc.id,
      name: d['name'] ?? '',
      address: d['address'],
      phone: d['phone'],
      active: d['active'] ?? true,
      managerId: d['managerId'],
      managerName: d['managerName'],
      lat: (d['lat'] as num?)?.toDouble(),
      lng: (d['lng'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'name': name,
        'address': address,
        'phone': phone,
        'active': active,
        'managerId': managerId,
        'managerName': managerName,
        'lat': lat,
        'lng': lng,
      };
}

class FSEmployee {
  final String id;
  final String userId; // Firebase Auth uid
  final String email;
  final String name;
  final String phone;
  final String roleTitle;
  final String role; // 'OWNER' | 'EMPLOYEE'
  final bool active;
  final double baseSalary;
  final double serviceCommissionPct;
  final double productCommissionPct;
  final String branchId;
  final String? branchName;

  /// Pay fields still sitting on the employees/{uid} doc itself, from
  /// before pay moved to employeePay/{uid} (see [FSEmployeePay]). Empty once
  /// the owner's app has moved them (SalonFirestore.moveLegacyPay). Only the
  /// keys actually present on the doc - absent is not the same as 0.
  final Map<String, double> legacyPay;

  /// False until the owner has set their pay: the front desk adds stylists
  /// without it. Only [withPay] can tell, so it defaults to true.
  final bool paySet;

  FSEmployee({
    required this.id,
    required this.userId,
    required this.email,
    required this.name,
    required this.phone,
    required this.roleTitle,
    required this.role,
    required this.active,
    required this.baseSalary,
    required this.serviceCommissionPct,
    required this.productCommissionPct,
    required this.branchId,
    this.branchName,
    this.legacyPay = const {},
    this.paySet = true,
  });

  factory FSEmployee.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    final legacy = <String, double>{
      for (final key in FSEmployeePay.fields)
        if (d[key] is num) key: (d[key] as num).toDouble(),
    };
    return FSEmployee(
      id: doc.id,
      userId: d['userId'] ?? doc.id,
      email: d['email'] ?? '',
      name: d['name'] ?? '',
      phone: d['phone'] ?? '',
      roleTitle: d['roleTitle'] ?? '',
      role: d['role'] ?? 'EMPLOYEE',
      active: d['active'] ?? true,
      baseSalary: legacy['baseSalary'] ?? 0,
      serviceCommissionPct: legacy['serviceCommissionPct'] ?? 0,
      productCommissionPct: legacy['productCommissionPct'] ?? 0,
      branchId: d['branchId'] ?? '',
      branchName: d['branchName'],
      legacyPay: legacy,
    );
  }

  /// This employee with pay filled in from their employeePay doc.
  /// [mergePay] decides which source wins.
  FSEmployee withPay(FSEmployeePay? pay) {
    final merged = mergePay(legacy: legacyPay, payDoc: pay);
    return FSEmployee(
      id: id,
      userId: userId,
      email: email,
      name: name,
      phone: phone,
      roleTitle: roleTitle,
      role: role,
      active: active,
      baseSalary: merged.baseSalary,
      serviceCommissionPct: merged.serviceCommissionPct,
      productCommissionPct: merged.productCommissionPct,
      branchId: branchId,
      branchName: branchName,
      legacyPay: legacyPay,
      paySet: pay != null || legacyPay.isNotEmpty,
    );
  }

  /// The roster document. Pay is deliberately NOT here - every active
  /// employee can read this doc; pay lives in employeePay/{uid}, which only
  /// the owner and that employee can (see [toPay] and firestore.rules).
  Map<String, dynamic> toFirestore() => {
        'userId': userId,
        'email': email,
        'name': name,
        'phone': phone,
        'roleTitle': roleTitle,
        'role': role,
        'active': active,
        'branchId': branchId,
        'branchName': branchName,
      };

  FSEmployeePay toPay() => FSEmployeePay(
        baseSalary: baseSalary,
        serviceCommissionPct: serviceCommissionPct,
        productCommissionPct: productCommissionPct,
      );
}

/// employeePay/{uid}: one employee's pay, kept apart from employees/{uid}
/// because Firestore rules grant whole documents, not fields. The roster
/// doc has to be readable by every active employee (names are everywhere);
/// this one only by the owner and the employee it describes.
class FSEmployeePay {
  static const fields = ['baseSalary', 'serviceCommissionPct', 'productCommissionPct'];

  final double baseSalary;
  final double serviceCommissionPct;
  final double productCommissionPct;

  const FSEmployeePay({
    required this.baseSalary,
    required this.serviceCommissionPct,
    required this.productCommissionPct,
  });

  factory FSEmployeePay.fromMap(Map<String, dynamic> d) => FSEmployeePay(
        baseSalary: _num(d['baseSalary']),
        serviceCommissionPct: _num(d['serviceCommissionPct']),
        productCommissionPct: _num(d['productCommissionPct']),
      );

  Map<String, dynamic> toFirestore() => {
        'baseSalary': baseSalary,
        'serviceCommissionPct': serviceCommissionPct,
        'productCommissionPct': productCommissionPct,
      };
}

/// Pay for one employee from the two places it can be while salons move
/// over: fields left on the employees doc ([legacy]) and the employeePay
/// doc. A legacy field that is present wins, because only an app from
/// before the move writes there - so if one is present it is either the
/// only copy (not moved yet) or a newer edit from an old cached app. The
/// current app always writes employeePay and removes the legacy fields in
/// the same batch.
FSEmployeePay mergePay({required Map<String, double> legacy, FSEmployeePay? payDoc}) => FSEmployeePay(
      baseSalary: legacy['baseSalary'] ?? payDoc?.baseSalary ?? 0,
      serviceCommissionPct: legacy['serviceCommissionPct'] ?? payDoc?.serviceCommissionPct ?? 0,
      productCommissionPct: legacy['productCommissionPct'] ?? payDoc?.productCommissionPct ?? 0,
    );

class FSCustomer {
  final String id;
  final String name;
  final String phone;
  final String? email;
  final String? gender;
  final String? notes;
  final bool isVip;
  final String branchId;
  final DateTime? createdAt;
  final int visitCount;
  final double totalSpent;
  // Running total this client still owes across all their bills. Kept on the
  // customer doc (like visitCount/totalSpent) so the dues list doesn't have
  // to scan every bill ever raised; createBill increments it, recordPayment
  // decrements it, both inside their transaction.
  final double outstandingBalance;
  final DateTime? lastVisitAt;
  final DateTime? lastReminderAt;
  final Map<String, ServiceReminder> serviceReminders;
  final bool archived;
  /// Who added this client, stamped once at create. Denormalizing the name
  /// beside the uid keeps the directory readable after that staff member
  /// leaves - see Customer.createdByName.
  final String? createdById;
  final String? createdByName;
  /// "MM-DD" (no year - most clients won't give one). The format is what
  /// the WhatsApp birthday function matches on (functions/index.js).
  final String? birthday;
  /// The client agreed to WhatsApp messages (bill, birthday, reminders).
  /// Meta's rules and Indian data law both need this before messaging them.
  final bool whatsappOptIn;
  /// Proof of that agreement: when it was recorded and by whom
  /// (whatsappConsentBy holds the uid). Written whenever the tick goes on;
  /// turning it off stamps whatsappOptOutAt instead.
  final DateTime? whatsappConsentAt;
  final String? whatsappConsentByName;
  /// Personal details erased (see SalonFirestore.eraseCustomer). The rules
  /// read erasedAt before letting a bill's name be scrubbed.
  final DateTime? erasedAt;
  final bool erasureDone;

  FSCustomer({
    required this.id,
    required this.name,
    required this.phone,
    this.email,
    this.gender,
    this.notes,
    required this.isVip,
    required this.branchId,
    this.createdAt,
    this.visitCount = 0,
    this.totalSpent = 0,
    this.outstandingBalance = 0,
    this.lastVisitAt,
    this.lastReminderAt,
    this.serviceReminders = const {},
    this.archived = false,
    this.createdById,
    this.createdByName,
    this.birthday,
    this.whatsappOptIn = false,
    this.whatsappConsentAt,
    this.whatsappConsentByName,
    this.erasedAt,
    this.erasureDone = false,
  });

  factory FSCustomer.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSCustomer(
      id: doc.id,
      name: d['name'] ?? '',
      phone: d['phone'] ?? '',
      email: d['email'],
      gender: d['gender'],
      notes: d['notes'],
      isVip: d['isVip'] ?? false,
      branchId: d['branchId'] ?? '',
      createdAt: _ts(d['createdAt']),
      visitCount: _int(d['visitCount']),
      totalSpent: _num(d['totalSpent']),
      outstandingBalance: _num(d['outstandingBalance']),
      lastVisitAt: _ts(d['lastVisitAt']),
      lastReminderAt: _ts(d['lastReminderAt']),
      serviceReminders: parseServiceReminders(d['serviceReminders']),
      archived: d['archived'] ?? false,
      createdById: d['createdById'],
      createdByName: d['createdByName'],
      birthday: d['birthday'],
      whatsappOptIn: d['whatsappOptIn'] ?? false,
      whatsappConsentAt: _ts(d['whatsappConsentAt']),
      whatsappConsentByName: d['whatsappConsentByName'],
      erasedAt: _ts(d['erasedAt']),
      erasureDone: d['erasureDone'] ?? false,
    );
  }

  Map<String, dynamic> toFirestore({bool isCreate = false}) => {
        'name': name,
        'phone': phone,
        'email': email,
        'gender': gender,
        'notes': notes,
        'isVip': isVip,
        'branchId': branchId,
        'archived': archived,
        'birthday': birthday,
        'whatsappOptIn': whatsappOptIn,
        // Stamped on every write, including the stat bumps inside createBill
        // and recordPayment - see SalonFirestore.customerTouch. It's what
        // lets listCustomers read the directory from cache and ask the server
        // only for the handful of clients that changed, instead of pulling
        // every client on every load.
        'updatedAt': FieldValue.serverTimestamp(),
        if (isCreate) 'createdAt': FieldValue.serverTimestamp(),
        if (isCreate) 'visitCount': 0,
        if (isCreate) 'totalSpent': 0,
        if (isCreate) 'outstandingBalance': 0,
        // Create-only: who added the client is a fact about the moment the
        // record was made, so later edits (a rename, a VIP flag, the stat
        // bumps inside createBill) must never rewrite it.
        if (isCreate && createdById != null) 'createdById': createdById,
        if (isCreate && createdByName != null) 'createdByName': createdByName,
        // A client ticked as agreeing when added: whoever added them recorded
        // it, now. Later changes go through SalonFirestore.consentChanges.
        if (isCreate && whatsappOptIn) 'whatsappConsentAt': FieldValue.serverTimestamp(),
        if (isCreate && whatsappOptIn) 'whatsappConsentBy': createdById,
        if (isCreate && whatsappOptIn) 'whatsappConsentByName': createdByName,
      };
}

class FSServiceCategory {
  final String id;
  final String name;

  FSServiceCategory({required this.id, required this.name});

  factory FSServiceCategory.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSServiceCategory(id: doc.id, name: d['name'] ?? '');
  }

  Map<String, dynamic> toFirestore() => {'name': name};
}

class FSService {
  final String id;
  final String name;
  final double price;
  final String categoryId;
  final String? categoryName;
  /// Taken off the menu. Never deleted - past bills and reports still point
  /// at it - so the app just doesn't load it (firestore_app_data.dart).
  final bool archived;
  /// This service's own come-back reminder gap in days (7-120), or null for
  /// the salon's general one. createBill turns the earliest gap on a bill
  /// into customers/{id}.reminderDueOn, which functions/index.js sends on.
  final int? reminderDays;
  /// 'GENTS' or 'LADIES'; absent means both, which is what every service
  /// saved before this field existed reads as.
  final String? audience;
  /// Settled on the bill rather than fixed here - see SalonService.priceVaries.
  final bool priceVaries;
  final List<double> priceOptions;
  /// Same order as [priceOptions].
  final List<String> priceNames;
  /// Branches that offer it (empty/absent = all) and a branch's own price
  /// where it differs - see SalonService.branchIds / branchPrices.
  final List<String> branchIds;
  final Map<String, double> branchPrices;

  FSService({
    required this.id,
    required this.name,
    required this.price,
    required this.categoryId,
    this.categoryName,
    this.archived = false,
    this.reminderDays,
    this.audience,
    this.priceVaries = false,
    this.priceOptions = const [],
    this.priceNames = const [],
    this.branchIds = const [],
    this.branchPrices = const {},
  });

  factory FSService.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSService(
      id: doc.id,
      name: d['name'] ?? '',
      price: _num(d['price']),
      categoryId: d['categoryId'] ?? '',
      categoryName: d['categoryName'],
      archived: d['archived'] ?? false,
      reminderDays: d['reminderDays'] == null ? null : _int(d['reminderDays']),
      audience: d['audience'],
      priceVaries: d['priceVaries'] ?? false,
      priceOptions: [for (final o in d['priceOptions'] as List? ?? const []) _num(o)],
      priceNames: [for (final n in d['priceNames'] as List? ?? const []) n as String],
      branchIds: [for (final b in d['branchIds'] as List? ?? const []) b as String],
      branchPrices: {
        for (final e in (d['branchPrices'] as Map? ?? const {}).entries) e.key as String: _num(e.value),
      },
    );
  }

  Map<String, dynamic> toFirestore() => {
        'name': name,
        'price': price,
        'categoryId': categoryId,
        'categoryName': categoryName,
        if (reminderDays != null) 'reminderDays': reminderDays,
        if (audience != null) 'audience': audience,
        if (priceVaries) 'priceVaries': true,
        if (priceOptions.isNotEmpty) 'priceOptions': priceOptions,
        if (priceNames.isNotEmpty) 'priceNames': priceNames,
        if (branchIds.isNotEmpty) 'branchIds': branchIds,
        if (branchPrices.isNotEmpty) 'branchPrices': branchPrices,
      };
}

class FSInventoryItem {
  final String id;
  final String sku;
  final String name;
  final String category;
  final double price;
  final double costPrice;
  final int stockCount;
  final int minAlertThreshold;
  /// Removed from the catalog - see FSService.archived.
  final bool archived;
  /// See InventoryItem.branchIds / branchPrices / branchStock.
  final List<String> branchIds;
  final Map<String, double> branchPrices;
  final Map<String, int> branchStock;

  FSInventoryItem({
    required this.id,
    required this.sku,
    required this.name,
    required this.category,
    required this.price,
    required this.costPrice,
    required this.stockCount,
    required this.minAlertThreshold,
    this.archived = false,
    this.branchIds = const [],
    this.branchPrices = const {},
    this.branchStock = const {},
  });

  bool get isLowStock => stockCount <= minAlertThreshold;

  factory FSInventoryItem.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSInventoryItem(
      id: doc.id,
      sku: d['sku'] ?? '',
      name: d['name'] ?? '',
      category: d['category'] ?? '',
      price: _num(d['price']),
      costPrice: _num(d['costPrice']),
      stockCount: _int(d['stockCount']),
      minAlertThreshold: _int(d['minAlertThreshold']),
      archived: d['archived'] ?? false,
      branchIds: [for (final b in d['branchIds'] as List? ?? const []) b as String],
      branchPrices: {
        for (final e in (d['branchPrices'] as Map? ?? const {}).entries) e.key as String: _num(e.value),
      },
      branchStock: {
        for (final e in (d['branchStock'] as Map? ?? const {}).entries) e.key as String: _int(e.value),
      },
    );
  }

  Map<String, dynamic> toFirestore() => {
        'sku': sku,
        'name': name,
        'category': category,
        'price': price,
        'costPrice': costPrice,
        'stockCount': stockCount,
        'minAlertThreshold': minAlertThreshold,
        if (branchIds.isNotEmpty) 'branchIds': branchIds,
        if (branchPrices.isNotEmpty) 'branchPrices': branchPrices,
        if (branchStock.isNotEmpty) 'branchStock': branchStock,
      };
}

class FSBillItem {
  final String id;
  final String type; // SERVICE | PRODUCT
  final String? serviceId;
  final String? serviceName;
  final String? inventoryItemId;
  final String? productName;
  final int quantity;
  final double unitPrice;
  final double discountAmount;
  final String employeeId;
  final String? employeeName;
  final double calculatedCommission;

  FSBillItem({
    required this.id,
    required this.type,
    this.serviceId,
    this.serviceName,
    this.inventoryItemId,
    this.productName,
    required this.quantity,
    required this.unitPrice,
    required this.discountAmount,
    required this.employeeId,
    this.employeeName,
    required this.calculatedCommission,
  });

  factory FSBillItem.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSBillItem(
      id: doc.id,
      type: d['type'] ?? 'SERVICE',
      serviceId: d['serviceId'],
      serviceName: d['serviceName'],
      inventoryItemId: d['inventoryItemId'],
      productName: d['productName'],
      quantity: _int(d['quantity']),
      unitPrice: _num(d['unitPrice']),
      discountAmount: _num(d['discountAmount']),
      employeeId: d['employeeId'] ?? '',
      employeeName: d['employeeName'],
      calculatedCommission: _num(d['calculatedCommission']),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'type': type,
        'serviceId': serviceId,
        'serviceName': serviceName,
        'inventoryItemId': inventoryItemId,
        'productName': productName,
        'quantity': quantity,
        'unitPrice': unitPrice,
        'discountAmount': discountAmount,
        'employeeId': employeeId,
        'employeeName': employeeName,
        'calculatedCommission': calculatedCommission,
        // Denormalized copy of the parent bill's createdAt, written with the
        // same serverTimestamp() in the same transaction. It exists purely so
        // every item for a page of bills can be fetched with ONE
        // collectionGroup range query instead of one subcollection read per
        // bill - see SalonFirestore.listBillItemsForBills.
        'billCreatedAt': FieldValue.serverTimestamp(),
      };
}

class FSBill {
  final String id;
  final String invoiceNumber;
  final String customerId;
  final String? customerName;
  final String branchId;
  final double subTotal;
  final double discountAmount;
  final double taxAmount;
  final double finalAmount;
  // How the amount collected at billing time was taken. PENDING means
  // nothing was collected then - the whole bill is owed.
  final String paymentMethod; // CASH | CARD | UPI | PENDING
  // What was actually handed over when the bill was raised. Anything less
  // than finalAmount is owed, and is settled later through the payments
  // subcollection (the bill itself is immutable).
  final double amountPaid;
  final String createdBy;
  final DateTime? createdAt;
  final List<FSBillItem> items;
  /// The approved discount request this bill used, if any. A request on a
  /// bill is used up - the staff bill screen stops offering it.
  final String? discountRequestId;
  /// Prepaid credit spent on this bill: inside [amountPaid], but not money
  /// received. A bill settled wholly by it has paymentMethod PACKAGE.
  final double packageAmount;
  /// clientPackages id -> credit taken from it, so a package's history can be
  /// read off the client's bills without a ledger of its own.
  final Map<String, double> packageDraws;
  /// Set when the owner cancelled it (SalonFirestore.cancelBill). The bill
  /// stays, with its number, but counts towards nothing.
  final bool cancelled;
  final String? cancelReason;
  final String? cancelledByName;
  final DateTime? cancelledAt;
  /// A corrected bill: the cancelled one it stands in for, and why.
  final String? replacesId;
  final String? replacesInvoice;
  final String? editReason;
  final String? discountReason;
  /// Typed in on a later day than the one it is dated (Billing > Old bills).
  final bool addedLater;

  FSBill({
    required this.id,
    required this.invoiceNumber,
    required this.customerId,
    this.customerName,
    required this.branchId,
    required this.subTotal,
    required this.discountAmount,
    required this.taxAmount,
    required this.finalAmount,
    required this.paymentMethod,
    required this.amountPaid,
    required this.createdBy,
    this.createdAt,
    this.items = const [],
    this.discountRequestId,
    this.packageAmount = 0,
    this.packageDraws = const {},
    this.cancelled = false,
    this.cancelReason,
    this.cancelledByName,
    this.cancelledAt,
    this.replacesId,
    this.replacesInvoice,
    this.editReason,
    this.discountReason,
    this.addedLater = false,
  });

  /// The same bill with a time on it, for when the server's can't be read back.
  FSBill at(DateTime when) => FSBill(
        id: id,
        invoiceNumber: invoiceNumber,
        customerId: customerId,
        customerName: customerName,
        branchId: branchId,
        subTotal: subTotal,
        discountAmount: discountAmount,
        taxAmount: taxAmount,
        finalAmount: finalAmount,
        paymentMethod: paymentMethod,
        amountPaid: amountPaid,
        createdBy: createdBy,
        createdAt: when,
        items: items,
        discountRequestId: discountRequestId,
        packageAmount: packageAmount,
        packageDraws: packageDraws,
        replacesId: replacesId,
        replacesInvoice: replacesInvoice,
        editReason: editReason,
        discountReason: discountReason,
      );

  factory FSBill.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc, {List<FSBillItem> items = const []}) {
    final d = doc.data() ?? {};
    return FSBill(
      id: doc.id,
      invoiceNumber: d['invoiceNumber'] ?? '',
      customerId: d['customerId'] ?? '',
      customerName: d['customerName'],
      branchId: d['branchId'] ?? '',
      subTotal: _num(d['subTotal']),
      discountAmount: _num(d['discountAmount']),
      taxAmount: _num(d['taxAmount']),
      finalAmount: _num(d['finalAmount']),
      paymentMethod: d['paymentMethod'] ?? 'CASH',
      // Bills written before part-payment existed carry no amountPaid, and
      // every one of them was settled in full at the counter - defaulting to
      // finalAmount keeps them out of the dues list rather than resurrecting
      // the entire back catalogue as unpaid.
      amountPaid: _num(d['amountPaid'] ?? d['finalAmount']),
      packageAmount: _num(d['packageAmount']),
      createdBy: d['createdBy'] ?? '',
      createdAt: _ts(d['createdAt']),
      items: items,
      discountRequestId: d['discountRequestId'],
      packageDraws: {
        for (final e in ((d['packageDraws'] as Map?) ?? const {}).entries) e.key as String: _num(e.value),
      },
      cancelled: d['status'] == kBillCancelled,
      cancelReason: d['cancelReason'],
      cancelledByName: d['cancelledByName'],
      cancelledAt: _ts(d['cancelledAt']),
      addedLater: d['addedLater'] == true,
      replacesId: d['replacesId'],
      replacesInvoice: d['replacesInvoice'],
      editReason: d['editReason'],
      discountReason: d['discountReason'],
    );
  }

  Map<String, dynamic> toFirestore({bool isCreate = false}) => {
        'invoiceNumber': invoiceNumber,
        'customerId': customerId,
        'customerName': customerName,
        'branchId': branchId,
        'subTotal': subTotal,
        'discountAmount': discountAmount,
        'taxAmount': taxAmount,
        'finalAmount': finalAmount,
        'paymentMethod': paymentMethod,
        'amountPaid': amountPaid,
        'createdBy': createdBy,
        if (discountRequestId != null) 'discountRequestId': discountRequestId,
        if (packageAmount > 0) 'packageAmount': packageAmount,
        if (packageDraws.isNotEmpty) 'packageDraws': packageDraws,
        if (replacesId != null) ...{
          'replacesId': replacesId,
          'replacesInvoice': replacesInvoice,
          'editReason': editReason,
        },
        if (isCreate) 'createdAt': FieldValue.serverTimestamp(),
      };
}

class FSAttendanceRecord {
  final String id; // "{employeeId}_{yyyy-MM-dd}"
  final String employeeId;
  final DateTime? date;
  final DateTime? clockIn;
  final DateTime? clockOut;
  final String status; // PRESENT | LATE | ABSENT | kOffStatuses (staff_leave.dart)

  /// Whether the owner has vouched for this day.
  ///
  /// A self-punch is a claim, not a fact - the app cannot tell whether
  /// somebody was really at the salon. Confirmation is the owner saying
  /// they were, and it is the only version payroll will act on. The rules
  /// refuse to let staff write any of these three.
  final bool confirmed;
  final String? confirmedBy;
  final DateTime? confirmedAt;

  FSAttendanceRecord({
    required this.id,
    required this.employeeId,
    this.date,
    this.clockIn,
    this.clockOut,
    required this.status,
    this.confirmed = false,
    this.confirmedBy,
    this.confirmedAt,
  });

  factory FSAttendanceRecord.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      FSAttendanceRecord.fromMap(doc.id, doc.data() ?? {});

  /// From a document's fields - also used to build the record a punch just
  /// wrote without reading it back (see SalonFirestore.clockIn).
  factory FSAttendanceRecord.fromMap(String id, Map<String, dynamic> d) {
    return FSAttendanceRecord(
      id: id,
      employeeId: d['employeeId'] ?? '',
      date: _ts(d['date']),
      clockIn: _ts(d['clockIn']),
      clockOut: _ts(d['clockOut']),
      status: effectiveStatus(d['status'] ?? 'PRESENT', _ts(d['clockIn'])),
      confirmed: d['confirmed'] == true,
      confirmedBy: d['confirmedBy'],
      confirmedAt: _ts(d['confirmedAt']),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'employeeId': employeeId,
        'date': date == null ? null : Timestamp.fromDate(date!),
        'clockIn': clockIn == null ? null : Timestamp.fromDate(clockIn!),
        'clockOut': clockOut == null ? null : Timestamp.fromDate(clockOut!),
        'status': status,
        'confirmed': confirmed,
        'confirmedBy': confirmedBy,
        'confirmedAt': confirmedAt == null ? null : Timestamp.fromDate(confirmedAt!),
      };
}

class FSSalaryRecord {
  final String id;
  final String employeeId;
  final int month;
  final int year;
  final double baseSalary;
  final double commissionEarned;
  final double deductions;
  final double totalPaid;
  final String status; // DRAFT | PAID

  FSSalaryRecord({
    required this.id,
    required this.employeeId,
    required this.month,
    required this.year,
    required this.baseSalary,
    required this.commissionEarned,
    required this.deductions,
    required this.totalPaid,
    required this.status,
  });

  factory FSSalaryRecord.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSSalaryRecord(
      id: doc.id,
      employeeId: d['employeeId'] ?? '',
      month: _int(d['month']),
      year: _int(d['year']),
      baseSalary: _num(d['baseSalary']),
      commissionEarned: _num(d['commissionEarned']),
      deductions: _num(d['deductions']),
      totalPaid: _num(d['totalPaid']),
      status: d['status'] ?? 'DRAFT',
    );
  }

  Map<String, dynamic> toFirestore() => {
        'employeeId': employeeId,
        'month': month,
        'year': year,
        'baseSalary': baseSalary,
        'commissionEarned': commissionEarned,
        'deductions': deductions,
        'totalPaid': totalPaid,
        'status': status,
      };
}

class FSCommissionRecord {
  final String id;
  final String employeeId;
  final String billId;
  final String billItemId;
  final double amount;
  final String status; // PENDING | PAID
  final DateTime? createdAt;

  FSCommissionRecord({
    required this.id,
    required this.employeeId,
    required this.billId,
    required this.billItemId,
    required this.amount,
    required this.status,
    this.createdAt,
  });

  factory FSCommissionRecord.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSCommissionRecord(
      id: doc.id,
      employeeId: d['employeeId'] ?? '',
      billId: d['billId'] ?? '',
      billItemId: d['billItemId'] ?? '',
      amount: _num(d['amount']),
      status: d['status'] ?? 'PENDING',
      createdAt: _ts(d['createdAt']),
    );
  }

  Map<String, dynamic> toFirestore({bool isCreate = false}) => {
        'employeeId': employeeId,
        'billId': billId,
        'billItemId': billItemId,
        'amount': amount,
        'status': status,
        if (isCreate) 'createdAt': FieldValue.serverTimestamp(),
      };
}

class FSSalesTarget {
  final String id;
  final String employeeId;
  final String type; // SERVICE_VOLUME | PRODUCT_SALES_COUNT
  final double targetValue;
  final double progressValue;
  final DateTime? startDate;
  final DateTime? endDate;
  final String status; // ACTIVE | ACHIEVED | FAILED

  FSSalesTarget({
    required this.id,
    required this.employeeId,
    required this.type,
    required this.targetValue,
    required this.progressValue,
    this.startDate,
    this.endDate,
    required this.status,
  });

  double get progressFraction => targetValue == 0 ? 0 : (progressValue / targetValue).clamp(0, 1);

  factory FSSalesTarget.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSSalesTarget(
      id: doc.id,
      employeeId: d['employeeId'] ?? '',
      type: d['type'] ?? 'SERVICE_VOLUME',
      targetValue: _num(d['targetValue']),
      progressValue: _num(d['progressValue']),
      startDate: _ts(d['startDate']),
      endDate: _ts(d['endDate']),
      status: d['status'] ?? 'ACTIVE',
    );
  }

  Map<String, dynamic> toFirestore() => {
        'employeeId': employeeId,
        'type': type,
        'targetValue': targetValue,
        'progressValue': progressValue,
        'startDate': startDate == null ? null : Timestamp.fromDate(startDate!),
        'endDate': endDate == null ? null : Timestamp.fromDate(endDate!),
        'status': status,
      };
}

// One settlement against a partly-paid bill, living at
// bills/{billId}/payments/{paymentId}. The amount collected when the bill was
// first raised is NOT in here - it's denormalized onto FSBill.amountPaid, so
// this subcollection stays empty for the ordinary paid-in-full bill and only
// carries what was cleared afterwards.
class FSPayment {
  final String id;
  final String billId;
  final double amount;
  final String method; // CASH | CARD | UPI
  final String receivedBy; // employees/{uid}
  final DateTime? receivedAt;
  final String? note;

  FSPayment({
    required this.id,
    required this.billId,
    required this.amount,
    required this.method,
    required this.receivedBy,
    this.receivedAt,
    this.note,
  });

  factory FSPayment.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSPayment(
      id: doc.id,
      // The parent bill's id, denormalized so a collection-group result can
      // be bucketed without walking back up each doc's reference.
      billId: d['billId'] ?? doc.reference.parent.parent?.id ?? '',
      amount: _num(d['amount']),
      method: d['method'] ?? 'CASH',
      receivedBy: d['receivedBy'] ?? '',
      receivedAt: _ts(d['receivedAt']),
      note: d['note'],
    );
  }

  Map<String, dynamic> toFirestore({bool isCreate = false}) => {
        'billId': billId,
        'amount': amount,
        'method': method,
        'receivedBy': receivedBy,
        'note': note,
        if (isCreate) 'receivedAt': FieldValue.serverTimestamp(),
      };
}

class FSPaymentRequest {
  final String id;
  final String billId;
  final String customerId;
  final String? customerName;
  final String? invoiceNumber;
  final double amount;
  final String method;
  final String requestedBy;
  final String? requestedByName;
  final String? note;
  final String status;
  final DateTime? createdAt;

  FSPaymentRequest({
    required this.id,
    required this.billId,
    required this.customerId,
    this.customerName,
    this.invoiceNumber,
    required this.amount,
    required this.method,
    required this.requestedBy,
    this.requestedByName,
    this.note,
    this.status = 'PENDING',
    this.createdAt,
  });

  factory FSPaymentRequest.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSPaymentRequest(
      id: doc.id,
      billId: d['billId'] ?? '',
      customerId: d['customerId'] ?? '',
      customerName: d['customerName'],
      invoiceNumber: d['invoiceNumber'],
      amount: _num(d['amount']),
      method: d['method'] ?? 'CASH',
      requestedBy: d['requestedBy'] ?? '',
      requestedByName: d['requestedByName'],
      note: d['note'],
      status: d['status'] ?? 'PENDING',
      createdAt: _ts(d['createdAt']),
    );
  }

  Map<String, dynamic> toFirestore({bool isCreate = false}) => {
        'billId': billId,
        'customerId': customerId,
        'customerName': customerName,
        'invoiceNumber': invoiceNumber,
        'amount': amount,
        'method': method,
        'requestedBy': requestedBy,
        'requestedByName': requestedByName,
        'note': note,
        'status': status,
        if (isCreate) 'createdAt': FieldValue.serverTimestamp(),
      };
}

class FSExpense {
  final String id;
  final String title;
  final double amount;
  final String category;
  final DateTime? date;
  final String? notes;
  final String method; // CASH | UPI
  final String? branchId;

  FSExpense({
    required this.id,
    required this.title,
    required this.amount,
    required this.category,
    this.date,
    this.notes,
    this.method = 'CASH',
    this.branchId,
  });

  factory FSExpense.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return FSExpense(
      id: doc.id,
      title: d['title'] ?? '',
      amount: _num(d['amount']),
      category: d['category'] ?? 'MISC',
      date: _ts(d['date']),
      notes: d['notes'],
      method: d['method'] ?? 'CASH',
      branchId: d['branchId'],
    );
  }

  Map<String, dynamic> toFirestore() => {
        'title': title,
        'amount': amount,
        'category': category,
        'date': date == null ? null : Timestamp.fromDate(date!),
        'notes': notes,
        'method': method,
        if (branchId != null) 'branchId': branchId,
      };
}

/// The come-back reminder's default gap - the 21 days it has always used,
/// matching WHATSAPP_REMINDER_DAYS in functions/.env.
const int kDefaultReminderDays = 21;

class FSSettings {
  final String salonName;
  final String? phone;
  final String? address;
  final String? gstin;
  final bool gstEnabled;
  final double gstRate;
  final double lateAttendancePenalty;
  /// The salon's own daily takings goal. 0 = never set; see
  /// SalonSettings.dailyRevenueTarget for what the dashboard does then.
  final double dailyRevenueTarget;
  /// The owner's on/off switch for automatic WhatsApp messages. Off unless
  /// turned on; the functions in functions/index.js check it before every send.
  final bool whatsappEnabled;
  /// Each automatic message's own switch and timing, under [whatsappEnabled]
  /// (the WhatsApp page, owner_whatsapp_page.dart). Absent = the behaviour
  /// before these existed: all on, birthday on the day, reminder after
  /// [kDefaultReminderDays]. functions/index.js reads the same fields.
  final bool whatsappBillOn;
  final bool whatsappBirthdayOn;
  /// 0 = on the birthday, 1 = the day before.
  final int whatsappBirthdayDaysBefore;
  final bool whatsappReminderOn;
  /// Days since the last visit before the come-back reminder goes.
  final int whatsappReminderDays;
  /// Download URLs of the owner's payment QR and Google review QR images,
  /// shown from the Home header. The images live in the shared
  /// salon-saas-87b6a Storage (salonQr/{salonId}/...), uploaded through the
  /// uploadSalonQr function - see directory-project/functions/index.js.
  /// Null until the owner adds them in their Profile.
  final String? paymentQrUrl;
  final String? reviewQrUrl;
  /// The packages this salon sells: "pay X, get services worth Y for Z
  /// months". On the settings doc because every screen already has it, so
  /// offering them costs no read.
  final List<PackagePlan> packagePlans;
  final List<Offer> offers;
  /// See SalonSettings.vipSpendFrom. Absent = 0 = off.
  final double vipSpendFrom;
  /// Days the salon is closed (staff_leave.dart).
  final List<SalonHoliday> holidays;
  /// When a service or category last changed (SalonFirestore.loadMenu).
  final DateTime? menuChangedAt;

  FSSettings({
    required this.salonName,
    this.phone,
    this.address,
    this.gstin,
    this.gstEnabled = false,
    required this.gstRate,
    required this.lateAttendancePenalty,
    this.dailyRevenueTarget = 0,
    this.whatsappEnabled = false,
    this.whatsappBillOn = true,
    this.whatsappBirthdayOn = true,
    this.whatsappBirthdayDaysBefore = 0,
    this.whatsappReminderOn = true,
    this.whatsappReminderDays = kDefaultReminderDays,
    this.paymentQrUrl,
    this.reviewQrUrl,
    this.packagePlans = const [],
    this.offers = const [],
    this.vipSpendFrom = 0,
    this.holidays = const [],
    this.menuChangedAt,
  });

  factory FSSettings.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    final rate = _num(d['gstRate'] ?? 0);
    return FSSettings(
      salonName: d['salonName'] ?? 'Salon',
      phone: d['phone'],
      address: d['address'],
      gstin: d['gstin'],
      gstRate: rate,
      // GST is off unless the salon has explicitly switched it on. This used
      // to read `?? (rate > 0)` so that salons provisioned before the toggle
      // existed kept charging tax on an absent flag; that inferred an opt-in
      // nobody made, so a salon could charge GST it had never agreed to.
      // Consequence of the change: any salon that was relying on the inferred
      // value needs `gstEnabled: true` written to its settings doc once (one
      // Console edit per salon), or it silently stops charging tax.
      gstEnabled: d['gstEnabled'] ?? false,
      lateAttendancePenalty: _num(d['lateAttendancePenalty']),
      dailyRevenueTarget: _num(d['dailyRevenueTarget']),
      whatsappEnabled: d['whatsappEnabled'] ?? false,
      whatsappBillOn: d['whatsappBillOn'] ?? true,
      whatsappBirthdayOn: d['whatsappBirthdayOn'] ?? true,
      whatsappBirthdayDaysBefore: _int(d['whatsappBirthdayDaysBefore']),
      whatsappReminderOn: d['whatsappReminderOn'] ?? true,
      whatsappReminderDays: d['whatsappReminderDays'] == null ? kDefaultReminderDays : _int(d['whatsappReminderDays']),
      paymentQrUrl: d['paymentQrUrl'],
      reviewQrUrl: d['reviewQrUrl'],
      packagePlans: [
        for (final p in d['packagePlans'] as List? ?? const [])
          PackagePlan.fromMap(Map<String, dynamic>.from(p as Map)),
      ],
      offers: [
        for (final o in d['offers'] as List? ?? const []) Offer.fromMap(Map<String, dynamic>.from(o as Map)),
      ],
      vipSpendFrom: _num(d['vipSpendFrom']),
      holidays: [
        for (final h in d['holidays'] as List? ?? const [])
          SalonHoliday.fromMap(Map<String, dynamic>.from(h as Map)),
      ],
      menuChangedAt: (d['menuChangedAt'] as Timestamp?)?.toDate(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'salonName': salonName,
        'phone': phone,
        'address': address,
        'gstin': gstin,
        'gstEnabled': gstEnabled,
        'gstRate': gstRate,
        'lateAttendancePenalty': lateAttendancePenalty,
        'dailyRevenueTarget': dailyRevenueTarget,
      };
}
