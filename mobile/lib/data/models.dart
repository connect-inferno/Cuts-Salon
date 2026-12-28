import 'staff_leave.dart' show SalonHoliday;
import 'client_package.dart';
import 'client_reminders.dart';
import 'offer.dart';

// Shared app-facing data shapes, built from Firestore documents (see
// firebase/firestore_models.dart's `xFromFS` converters). Numeric fields
// still go through `_num`/`_int` defensively rather than a direct cast.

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

DateTime? _date(dynamic v) => v == null ? null : DateTime.tryParse(v.toString());

class Branch {
  final String id;
  final String name;
  final String? address;
  final String? phone;
  final bool active;
  final String? managerId;
  final String? managerName;
  final int employeeCount;
  final int customerCount;
  final double monthlyRevenue;

  /// Where the branch is, for comparing against where a punch was made.
  /// Null until an owner sets it by standing in the salon and saving.
  final double? lat;
  final double? lng;

  bool get hasLocation => lat != null && lng != null;

  Branch({
    required this.id,
    required this.name,
    this.address,
    this.phone,
    required this.active,
    this.managerId,
    this.managerName,
    required this.employeeCount,
    required this.customerCount,
    required this.monthlyRevenue,
    this.lat,
    this.lng,
  });

  factory Branch.fromJson(Map<String, dynamic> json) => Branch(
        id: json['id'],
        name: json['name'],
        address: json['address'],
        phone: json['phone'],
        active: json['active'] ?? true,
        managerId: json['managerId'],
        managerName: json['managerName'],
        employeeCount: _int(json['employeeCount']),
        customerCount: _int(json['customerCount']),
        monthlyRevenue: _num(json['monthlyRevenue']),
      );
}

class EmployeeProfile {
  final String id;
  final String userId;
  final String email;
  final String name;
  final String phone;
  final String roleTitle;
  final bool active;
  final double baseSalary;
  final double serviceCommissionPct;
  final double productCommissionPct;
  final String branchId;
  final String? branchName;
  /// 'OWNER', 'EMPLOYEE' or 'RECEPTIONIST'.
  final String role;
  /// The front desk added them and the owner hasn't set their pay yet. Only
  /// ever true in the owner's app.
  final bool payMissing;

  EmployeeProfile({
    required this.id,
    required this.userId,
    required this.email,
    required this.name,
    required this.phone,
    required this.roleTitle,
    required this.active,
    required this.baseSalary,
    required this.serviceCommissionPct,
    required this.productCommissionPct,
    required this.branchId,
    this.branchName,
    this.role = 'EMPLOYEE',
    this.payMissing = false,
  });

  bool get isReceptionist => role == 'RECEPTIONIST';

  /// Null = the whole salon. The owner works at every branch: their own
  /// record often has none, which used to hide them from the front desk.
  bool worksAt(String? branchId) => branchId == null || role == 'OWNER' || this.branchId == branchId;

  factory EmployeeProfile.fromJson(Map<String, dynamic> json) => EmployeeProfile(
        id: json['id'],
        userId: json['userId'] ?? '',
        email: json['email'] ?? '',
        name: json['name'],
        phone: json['phone'],
        roleTitle: json['roleTitle'],
        active: json['active'] ?? true,
        baseSalary: _num(json['baseSalary']),
        serviceCommissionPct: _num(json['serviceCommissionPct']),
        productCommissionPct: _num(json['productCommissionPct']),
        branchId: json['branchId'] ?? '',
        branchName: json['branchName'],
      );
}

/// What an erased client's name becomes - on their record, their bills,
/// payment requests and WhatsApp log. firestore.rules lets a bill's
/// customerName be changed to exactly this and nothing else, so the two
/// must match.
const kErasedClientName = 'Removed client';

/// The name on a bill made without a client.
const kWalkInName = 'Walk-in';

class Customer {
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
  /// What this client still owes across all their bills - see FSCustomer's
  /// comment for why it lives on the customer doc rather than being summed.
  final double outstandingBalance;
  final DateTime? lastVisitAt;
  /// When the WhatsApp come-back reminder last went to this client (set by
  /// functions/index.js, cleared by the bill that follows it). Reports
  /// counts that bill as a reminder bringing someone back.
  final DateTime? lastReminderAt;
  /// Services this client has on their own schedule, by service id
  /// (data/client_reminders.dart).
  final Map<String, ServiceReminder> serviceReminders;
  // Archived clients are hidden from every list in the app but their
  // documents (and all their past bills) stay exactly where they were -
  // firestore.rules blocks customer deletes on purpose.
  final bool archived;
  /// Who added this client. The name is denormalized alongside the uid on
  /// purpose: the client directory renders hundreds of rows and looking each
  /// creator up in employees would be a join the loaded snapshot cannot
  /// always satisfy (staff who have since left are no longer in the list).
  final String? createdById;
  final String? createdByName;
  /// "MM-DD", no year - see FSCustomer.birthday.
  final String? birthday;
  final bool whatsappOptIn;
  /// When the current WhatsApp agreement was recorded and by whom - the
  /// salon's proof of consent (DPDP Act, Meta's opt-in rule). Null for ticks
  /// recorded before this was kept.
  final DateTime? whatsappConsentAt;
  final String? whatsappConsentByName;
  /// Set when the owner erased this client's personal details (see
  /// AppDataNotifier.eraseCustomer). [erasureDone] turns true once their
  /// bills and logs were scrubbed too; until then the archive offers to
  /// finish the job.
  final DateTime? erasedAt;
  final bool erasureDone;

  bool get erased => erasedAt != null;

  Customer copyWith({bool? isVip, Map<String, ServiceReminder>? serviceReminders}) => Customer(
        id: id,
        name: name,
        phone: phone,
        email: email,
        gender: gender,
        notes: notes,
        isVip: isVip ?? this.isVip,
        branchId: branchId,
        createdAt: createdAt,
        visitCount: visitCount,
        totalSpent: totalSpent,
        outstandingBalance: outstandingBalance,
        lastVisitAt: lastVisitAt,
        lastReminderAt: lastReminderAt,
        serviceReminders: serviceReminders ?? this.serviceReminders,
        archived: archived,
        createdById: createdById,
        createdByName: createdByName,
        birthday: birthday,
        whatsappOptIn: whatsappOptIn,
        whatsappConsentAt: whatsappConsentAt,
        whatsappConsentByName: whatsappConsentByName,
        erasedAt: erasedAt,
        erasureDone: erasureDone,
      );

  Customer({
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

  factory Customer.fromJson(Map<String, dynamic> json) => Customer(
        id: json['id'],
        name: json['name'],
        phone: json['phone'],
        email: json['email'],
        gender: json['gender'],
        notes: json['notes'],
        isVip: json['isVip'] ?? false,
        branchId: json['branchId'] ?? '',
        createdAt: _date(json['createdAt']),
        visitCount: _int(json['visitCount']),
        totalSpent: _num(json['totalSpent']),
        outstandingBalance: _num(json['outstandingBalance']),
        lastVisitAt: _date(json['lastVisitAt']),
        lastReminderAt: _date(json['lastReminderAt']),
        createdById: json['createdById'],
        createdByName: json['createdByName'],
        birthday: json['birthday'],
        whatsappOptIn: json['whatsappOptIn'] ?? false,
      );
}

class ServiceCategory {
  final String id;
  final String name;

  ServiceCategory({required this.id, required this.name});

  factory ServiceCategory.fromJson(Map<String, dynamic> json) =>
      ServiceCategory(id: json['id'], name: json['name']);
}

/// Something a branch may or may not sell, at its own price there - a
/// service or a product (data/branch_menu.dart).
abstract interface class BranchListed {
  String get id;
  String get name;
  double get price;
  List<String> get branchIds;
  Map<String, double> get branchPrices;
}

class SalonService implements BranchListed {
  @override
  final String id;
  @override
  final String name;
  @override
  final double price;
  final String categoryId;
  final String? categoryName;
  /// Days after a visit with this service before the WhatsApp come-back
  /// reminder goes - see FSService.reminderDays. Null = the salon's general
  /// gap (SalonSettings.whatsappReminderDays).
  final int? reminderDays;
  /// Who it's for: kAudienceGents, kAudienceLadies (data/service_menu.dart),
  /// or null for both.
  final String? audience;
  /// The price is settled on the bill, not fixed on the menu: a treatment
  /// that depends on consultation, or one with several tiers. [price] is then
  /// the lowest it can be, or 0 if the menu doesn't say.
  final bool priceVaries;
  /// The usual prices to offer on the bill, lowest first. Optional.
  final List<double> priceOptions;
  /// What each of [priceOptions] is for ("Shoulder length"), in the same
  /// order. Missing or '' = no name.
  final List<String> priceNames;
  /// The branches that offer it; empty = every branch (all older services).
  @override
  final List<String> branchIds;
  /// A branch's own price where it differs from [price] (branch id -> price).
  @override
  final Map<String, double> branchPrices;

  SalonService({
    required this.id,
    required this.name,
    required this.price,
    required this.categoryId,
    this.categoryName,
    this.reminderDays,
    this.audience,
    this.priceVaries = false,
    this.priceOptions = const [],
    this.priceNames = const [],
    this.branchIds = const [],
    this.branchPrices = const {},
  });

  SalonService copyWith({double? price, List<String>? branchIds, Map<String, double>? branchPrices}) => SalonService(
        id: id,
        name: name,
        price: price ?? this.price,
        categoryId: categoryId,
        categoryName: categoryName,
        reminderDays: reminderDays,
        audience: audience,
        priceVaries: priceVaries,
        priceOptions: priceOptions,
        priceNames: priceNames,
        branchIds: branchIds ?? this.branchIds,
        branchPrices: branchPrices ?? this.branchPrices,
      );

  factory SalonService.fromJson(Map<String, dynamic> json) => SalonService(
        id: json['id'],
        name: json['name'],
        price: _num(json['price']),
        categoryId: json['categoryId'] ?? '',
        categoryName: (json['category'] is Map) ? json['category']['name'] : null,
      );
}

class InventoryItem implements BranchListed {
  @override
  final String id;
  final String sku;
  @override
  final String name;
  final String category;
  @override
  final double price;
  final double costPrice;
  final int stockCount;
  final int minAlertThreshold;
  /// Sold only at these branches (empty = every branch) and at its own price
  /// at some - same as SalonService.branchIds / branchPrices.
  @override
  final List<String> branchIds;
  @override
  final Map<String, double> branchPrices;
  /// Units on the shelf at each branch. [stockCount] is their total, kept in
  /// step on every write so Reports and older app versions read the salon's
  /// stock. A branch's own view (productsAt) holds just that branch here.
  final Map<String, int> branchStock;

  InventoryItem({
    required this.id,
    required this.sku,
    required this.name,
    required this.category,
    required this.price,
    required this.costPrice,
    required this.stockCount,
    required this.minAlertThreshold,
    this.branchIds = const [],
    this.branchPrices = const {},
    this.branchStock = const {},
  });

  /// Running low at any branch that sells it (or overall, before stock was
  /// split per branch).
  bool get isLowStock => branchStock.isEmpty
      ? stockCount <= minAlertThreshold
      : branchStock.entries.any((e) => (branchIds.isEmpty || branchIds.contains(e.key)) && e.value <= minAlertThreshold);

  InventoryItem copyWith({
    String? name,
    String? category,
    double? price,
    double? costPrice,
    int? stockCount,
    int? minAlertThreshold,
    List<String>? branchIds,
    Map<String, double>? branchPrices,
    Map<String, int>? branchStock,
  }) =>
      InventoryItem(
        id: id,
        sku: sku,
        name: name ?? this.name,
        category: category ?? this.category,
        price: price ?? this.price,
        costPrice: costPrice ?? this.costPrice,
        stockCount: stockCount ?? this.stockCount,
        minAlertThreshold: minAlertThreshold ?? this.minAlertThreshold,
        branchIds: branchIds ?? this.branchIds,
        branchPrices: branchPrices ?? this.branchPrices,
        branchStock: branchStock ?? this.branchStock,
      );

  factory InventoryItem.fromJson(Map<String, dynamic> json) => InventoryItem(
        id: json['id'],
        sku: json['sku'],
        name: json['name'],
        category: json['category'],
        price: _num(json['price']),
        costPrice: _num(json['costPrice']),
        stockCount: _int(json['stockCount']),
        minAlertThreshold: _int(json['minAlertThreshold']),
      );
}

class BillItem {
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

  BillItem({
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

  factory BillItem.fromJson(Map<String, dynamic> json) => BillItem(
        id: json['id'],
        type: json['type'],
        serviceId: json['serviceId'],
        serviceName: (json['service'] is Map) ? json['service']['name'] : null,
        inventoryItemId: json['inventoryItemId'],
        productName: (json['inventoryItem'] is Map) ? json['inventoryItem']['name'] : null,
        quantity: _int(json['quantity']),
        unitPrice: _num(json['unitPrice']),
        discountAmount: _num(json['discountAmount']),
        employeeId: json['employeeId'] ?? '',
        employeeName: (json['employee'] is Map) ? json['employee']['name'] : null,
        calculatedCommission: _num(json['calculatedCommission']),
      );
}

/// Bill.status once the owner has cancelled it.
const kBillCancelled = 'CANCELLED';

class Bill {
  final String id;
  final String invoiceNumber;
  final String customerId;
  final String? customerName;
  final String branchId;
  final double subTotal;
  final double discountAmount;
  final double taxAmount;
  final double finalAmount;
  final String paymentMethod; // CASH | CARD | UPI | PENDING
  /// Everything collected against this bill so far: what was taken at the
  /// counter plus every later settlement folded in by loadAppData.
  final double amountPaid;
  /// The later settlements folded into [amountPaid], by the method each one
  /// actually arrived by. Kept apart because a pay-later balance cleared by
  /// card is card money, whatever the bill's own [paymentMethod] says -
  /// crediting it to that method put card takings under UPI.
  final Map<String, double> laterPaymentsByMethod;
  final String status;
  final DateTime? createdAt;
  final List<BillItem> items;
  /// The approved discount request this bill used (see FSBill).
  final String? discountRequestId;
  /// Prepaid credit spent on this bill. Part of [amountPaid], but no money
  /// changed hands for it.
  final double packageAmount;
  /// clientPackages id -> credit this bill took from it.
  final Map<String, double> packageDraws;
  final String? cancelReason;
  final String? cancelledByName;
  final DateTime? cancelledAt;
  /// The invoice number of the cancelled bill this one corrects, and why.
  final String? replacesInvoice;
  final String? editReason;
  /// Why there was a discount: the offer's name, or what the desk typed.
  final String? discountReason;

  Bill({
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
    this.amountPaid = 0,
    this.laterPaymentsByMethod = const {},
    required this.status,
    this.createdAt,
    required this.items,
    this.discountRequestId,
    this.packageAmount = 0,
    this.packageDraws = const {},
    this.cancelReason,
    this.cancelledByName,
    this.cancelledAt,
    this.replacesInvoice,
    this.editReason,
    this.discountReason,
  });

  bool get isCancelled => status == kBillCancelled;

  bool get isWalkIn => customerId.isEmpty;

  /// [items] as a client should read them. A service shared by two stylists is
  /// saved as one line each, for their commission; here it is one line at its
  /// full price, "by Ravi & Meena", so it never looks charged twice.
  List<BillItem> get lines {
    final out = <BillItem>[];
    for (final i in items) {
      final at = i.serviceId == null ? -1 : out.indexWhere((o) => o.serviceId == i.serviceId && o.quantity == i.quantity);
      if (at < 0) {
        out.add(i);
        continue;
      }
      final o = out[at];
      out[at] = BillItem(
        id: o.id,
        type: o.type,
        serviceId: o.serviceId,
        serviceName: o.serviceName,
        quantity: o.quantity,
        unitPrice: o.unitPrice + i.unitPrice,
        discountAmount: o.discountAmount + i.discountAmount,
        employeeId: o.employeeId,
        employeeName: {...(o.employeeName ?? '').split(' & '), i.employeeName ?? ''}.where((n) => n.isNotEmpty).join(' & '),
        calculatedCommission: o.calculatedCommission + i.calculatedCommission,
      );
    }
    return out;
  }

  /// Everyone who worked on it: "Ravi & Neha". What lists show in place of a
  /// walk-in's name.
  String get doneBy => {for (final i in items) if (i.employeeName?.isNotEmpty ?? false) i.employeeName!}.join(' & ');

  /// "Haircut ×2, Beard trim".
  String get whatDone => [
        for (final i in lines)
          if ((i.serviceName ?? i.productName ?? '').isNotEmpty)
            '${i.serviceName ?? i.productName}${i.quantity > 1 ? ' ×${i.quantity}' : ''}',
      ].join(', ');

  /// This bill with [later] as everything collected after the counter. Giving
  /// the same payments twice changes nothing.
  Bill withLaterPayments(Map<String, double> later) {
    double sum(Map<String, double> m) => m.values.fold(0.0, (s, v) => s + v);
    return Bill(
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
      amountPaid: double.parse((amountPaid - sum(laterPaymentsByMethod) + sum(later)).toStringAsFixed(2)),
      laterPaymentsByMethod: later,
      status: status,
      createdAt: createdAt,
      items: items,
      discountRequestId: discountRequestId,
      packageAmount: packageAmount,
      packageDraws: packageDraws,
      cancelReason: cancelReason,
      cancelledByName: cancelledByName,
      cancelledAt: cancelledAt,
      replacesInvoice: replacesInvoice,
      editReason: editReason,
      discountReason: discountReason,
    );
  }

  /// Everything received on this bill, keyed by how it was received: the
  /// counter payment under the bill's own [paymentMethod], each later
  /// settlement under its own method, package credit under PACKAGE. Sums to
  /// [amountPaid].
  Map<String, double> get collectedByMethod {
    final later = laterPaymentsByMethod.values.fold(0.0, (s, v) => s + v);
    final atCounter = amountPaid - later - packageAmount;
    final out = <String, double>{};
    if (atCounter > 0.009) out[paymentMethod] = atCounter;
    if (packageAmount > 0.009) out[kPackageMethod] = packageAmount;
    laterPaymentsByMethod.forEach((method, amount) => out[method] = (out[method] ?? 0) + amount);
    return out;
  }

  /// Still owed on this bill. Clamped at zero so an overpayment (recorded to
  /// correct an earlier mistake) can't show as a negative debt.
  double get amountDue {
    final due = finalAmount - amountPaid;
    return due <= 0.009 ? 0 : double.parse(due.toStringAsFixed(2));
  }

  bool get isFullyPaid => amountDue == 0;

  /// Units on the bill (2 shampoos = 2 items) - the one count every screen shows.
  int get itemCount => lines.fold<int>(0, (s, i) => s + i.quantity);

  /// PAID - nothing owed. PARTIAL - something was collected but not all.
  /// PENDING - nothing has been collected at all.
  String get paymentStatus {
    if (isFullyPaid) return 'PAID';
    return amountPaid > 0 ? 'PARTIAL' : 'PENDING';
  }

  factory Bill.fromJson(Map<String, dynamic> json) => Bill(
        id: json['id'],
        invoiceNumber: json['invoiceNumber'],
        customerId: json['customerId'] ?? '',
        customerName: (json['customer'] is Map) ? json['customer']['name'] : null,
        branchId: json['branchId'] ?? '',
        subTotal: _num(json['subTotal']),
        discountAmount: _num(json['discountAmount']),
        taxAmount: _num(json['taxAmount']),
        finalAmount: _num(json['finalAmount']),
        paymentMethod: json['paymentMethod'],
        amountPaid: _num(json['amountPaid'] ?? json['finalAmount']),
        status: json['status'] ?? 'COMPLETED',
        createdAt: _date(json['createdAt']),
        items: (json['items'] as List<dynamic>? ?? [])
            .map((e) => BillItem.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class Expense {
  final String id;
  final String title;
  final double amount;
  final String category;
  final DateTime? date;
  final String? notes;
  /// CASH or UPI. Ones logged before this was asked read as cash.
  final String method;
  /// Set on the front desk's own entries only.
  final String? branchId;

  Expense({
    required this.id,
    required this.title,
    required this.amount,
    required this.category,
    this.date,
    this.notes,
    this.method = 'CASH',
    this.branchId,
  });

  factory Expense.fromJson(Map<String, dynamic> json) => Expense(
        id: json['id'],
        title: json['title'],
        amount: _num(json['amount']),
        category: json['category'],
        date: _date(json['date']),
        notes: json['notes'],
      );
}

/// A staff member asking the owner to accept a settlement against an unpaid
/// bill.
///
/// Staff can see who owes what - the dues list is derived from bills they can
/// already read - but taking money off a balance is the owner's call, the
/// same shape as a discount. The employee raises one of these; approving it
/// is what writes the real payment.
class PaymentRequest {
  final String id;
  final String billId;
  final String customerId;
  /// Denormalized so the owner's queue reads without joining two more
  /// collections, and still reads after a client is archived.
  final String? customerName;
  final String? invoiceNumber;
  final double amount;
  final String method; // CASH | CARD | UPI
  final String requestedBy;
  final String? requestedByName;
  final String? note;
  final String status; // PENDING | APPROVED | REJECTED
  final DateTime? createdAt;

  PaymentRequest({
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
    required this.status,
    this.createdAt,
  });
}

class SalesTarget {
  final String id;
  final String employeeId;
  final String type; // SERVICE_VOLUME | PRODUCT_SALES_COUNT
  final double targetValue;
  final double progressValue;
  final DateTime? startDate;
  final DateTime? endDate;
  final String status; // ACTIVE | ACHIEVED | FAILED

  SalesTarget({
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

  factory SalesTarget.fromJson(Map<String, dynamic> json) => SalesTarget(
        id: json['id'],
        employeeId: json['employeeId'] ?? '',
        type: json['type'],
        targetValue: _num(json['targetValue']),
        progressValue: _num(json['progressValue']),
        startDate: _date(json['startDate']),
        endDate: _date(json['endDate']),
        status: json['status'] ?? 'ACTIVE',
      );
}

class SalaryRecord {
  final String id;
  final String employeeId;
  final int month;
  final int year;
  final double baseSalary;
  final double commissionEarned;
  final double deductions;
  final double totalPaid;
  final String status; // DRAFT | PAID

  SalaryRecord({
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

  factory SalaryRecord.fromJson(Map<String, dynamic> json) => SalaryRecord(
        id: json['id'],
        employeeId: json['employeeId'] ?? '',
        month: _int(json['month']),
        year: _int(json['year']),
        baseSalary: _num(json['baseSalary']),
        commissionEarned: _num(json['commissionEarned']),
        deductions: _num(json['deductions']),
        totalPaid: _num(json['totalPaid']),
        status: json['status'] ?? 'DRAFT',
      );
}

class CommissionRecord {
  final String id;
  final String employeeId;
  final String billItemId;
  final double amount;
  final String status; // PENDING | PAID
  final DateTime? calculatedAt;

  CommissionRecord({
    required this.id,
    required this.employeeId,
    required this.billItemId,
    required this.amount,
    required this.status,
    this.calculatedAt,
  });

  factory CommissionRecord.fromJson(Map<String, dynamic> json) => CommissionRecord(
        id: json['id'],
        employeeId: json['employeeId'] ?? '',
        billItemId: json['billItemId'] ?? '',
        amount: _num(json['amount']),
        status: json['status'] ?? 'PENDING',
        calculatedAt: _date(json['calculatedAt']),
      );
}

class AttendanceRecord {
  final String id;
  final String employeeId;
  final DateTime? date;
  final DateTime? clockIn;
  final DateTime? clockOut;
  final String status; // PRESENT | LATE | ABSENT | kOffStatuses (staff_leave.dart)

  /// The owner has vouched for this day. A self-punch alone does not.
  /// Payroll only deducts for a LATE day that carries this.
  final bool confirmed;
  final String? confirmedBy;

  AttendanceRecord({
    required this.id,
    required this.employeeId,
    this.date,
    this.clockIn,
    this.clockOut,
    required this.status,
    this.confirmed = false,
    this.confirmedBy,
  });

  factory AttendanceRecord.fromJson(Map<String, dynamic> json) => AttendanceRecord(
        id: json['id'],
        employeeId: json['employeeId'] ?? '',
        date: _date(json['date']),
        clockIn: _date(json['clockIn']),
        clockOut: _date(json['clockOut']),
        status: json['status'] ?? 'PRESENT',
      );
}

class DashboardSummary {
  final double todaySales;
  final double weekSales;
  final double monthSales;
  final double todayCash;
  final double todayCard;
  final double todayUpi;
  /// Billed today but not yet collected.
  final double todayOutstanding;
  final int todayCustomersCount;
  final int todayBillCount;
  final int todayAttendanceCount;
  final int lowStockItemCount;
  /// Package credit spent on today's bills: takings with no money behind it.
  final double todayPackageUsed;
  /// Money taken for packages today. Already inside the cash and UPI figures.
  final double todayPackageSold;

  DashboardSummary({
    required this.todaySales,
    required this.weekSales,
    required this.monthSales,
    required this.todayCash,
    required this.todayCard,
    required this.todayUpi,
    this.todayOutstanding = 0,
    required this.todayCustomersCount,
    required this.todayBillCount,
    required this.todayAttendanceCount,
    required this.lowStockItemCount,
    this.todayPackageUsed = 0,
    this.todayPackageSold = 0,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    final breakdown = json['todayPaymentBreakdown'] as Map<String, dynamic>? ?? {};
    return DashboardSummary(
      todaySales: _num(json['todaySales']),
      weekSales: _num(json['weekSales']),
      monthSales: _num(json['monthSales']),
      todayCash: _num(breakdown['CASH']),
      todayCard: _num(breakdown['CARD']),
      todayUpi: _num(breakdown['UPI']),
      todayOutstanding: _num(json['todayOutstanding']),
      todayCustomersCount: _int(json['todayCustomersCount']),
      todayBillCount: _int(json['todayBillCount']),
      todayAttendanceCount: _int(json['todayAttendanceCount']),
      lowStockItemCount: _int(json['lowStockItemCount']),
      todayPackageUsed: _num(json['todayPackageUsed']),
      todayPackageSold: _num(json['todayPackageSold']),
    );
  }

  factory DashboardSummary.empty() => DashboardSummary(
        todaySales: 0,
        weekSales: 0,
        monthSales: 0,
        todayCash: 0,
        todayCard: 0,
        todayUpi: 0,
        todayOutstanding: 0,
        todayCustomersCount: 0,
        todayBillCount: 0,
        todayAttendanceCount: 0,
        lowStockItemCount: 0,
      );
}

class SalonSettings {
  final String salonName;
  final String? phone;
  final String? address;
  // GST is off until the owner turns it on in Settings. Kept separate from
  // the rate so switching tax off doesn't make them retype the rate (and
  // lose it) - the configured rate survives a disable/enable round trip.
  final bool gstEnabled;
  final double gstRate;
  /// The salon's GST number (data/gstin.dart). GST can only be switched on
  /// with one, and it is printed on bills.
  final String? gstin;
  final double lateAttendancePenalty;
  /// What the salon aims to take in a day. 0 means "never set", which is
  /// what makes the dashboard fall back to the running daily average rather
  /// than showing a target of zero and a permanently met goal.
  final double dailyRevenueTarget;
  /// Automatic WhatsApp messages on/off - see FSSettings.whatsappEnabled.
  final bool whatsappEnabled;
  /// Whether WhatsApp has actually been set up for this salon (Meta number,
  /// token, functions deployed). Read from whatsappSetup/status, which only
  /// the operator can write - see SalonFirestore.isWhatsAppReady. Until it's
  /// true the app offers "contact us" instead of the on/off switch.
  final bool whatsappReady;
  /// Per-message switches and timing - see FSSettings.whatsappBillOn.
  final bool whatsappBillOn;
  final bool whatsappBirthdayOn;
  final int whatsappBirthdayDaysBefore;
  final bool whatsappReminderOn;
  final int whatsappReminderDays;
  /// QR image URLs - see FSSettings.paymentQrUrl / reviewQrUrl.
  final String? paymentQrUrl;
  final String? reviewQrUrl;
  /// The prepaid packages this salon sells - see FSSettings.packagePlans.
  final List<PackagePlan> packagePlans;
  /// The salon's promotional offers (data/offer.dart).
  final List<Offer> offers;
  /// Total spend that makes a client VIP automatically (data/vip.dart).
  /// 0 = off: only clients the owner marked are VIP.
  final double vipSpendFrom;
  /// Days the salon is closed (staff_leave.dart).
  final List<SalonHoliday> holidays;

  SalonSettings({
    required this.salonName,
    this.phone,
    this.address,
    this.gstEnabled = false,
    required this.gstRate,
    this.gstin,
    required this.lateAttendancePenalty,
    this.dailyRevenueTarget = 0,
    this.whatsappEnabled = false,
    this.whatsappReady = false,
    this.whatsappBillOn = true,
    this.whatsappBirthdayOn = true,
    this.whatsappBirthdayDaysBefore = 0,
    this.whatsappReminderOn = true,
    this.whatsappReminderDays = 21,
    this.paymentQrUrl,
    this.reviewQrUrl,
    this.packagePlans = const [],
    this.offers = const [],
    this.vipSpendFrom = 0,
    this.holidays = const [],
  });

  /// The rate that actually applies to a bill. Every caller should use this
  /// rather than reading [gstRate] directly, so a disabled-but-configured
  /// rate can never leak into a total or an invoice line.
  double get effectiveGstRate => gstEnabled ? gstRate : 0;

  factory SalonSettings.fromJson(Map<String, dynamic> json) {
    final rate = _num(json['gstRate']);
    return SalonSettings(
      salonName: json['salonName'] ?? 'Salon',
      phone: json['phone'],
      address: json['address'],
      gstRate: rate,
      // Same default as FSSettings.fromFirestore - see the comment there for
      // why an absent flag now means off rather than "on iff a rate was set".
      gstEnabled: json['gstEnabled'] ?? false,
      gstin: json['gstin'],
      lateAttendancePenalty: _num(json['lateAttendancePenalty']),
      dailyRevenueTarget: _num(json['dailyRevenueTarget']),
      whatsappEnabled: json['whatsappEnabled'] ?? false,
      paymentQrUrl: json['paymentQrUrl'],
      reviewQrUrl: json['reviewQrUrl'],
    );
  }
}

// Draft of one bill line item, built up by the billing UI and resolved
// against the live catalog/employee lists in AppDataNotifier.createBill
// before being written to Firestore.
class BillItemInput {
  final String type; // SERVICE | PRODUCT
  final String? serviceId;
  final String? inventoryItemId;
  final String employeeId;
  final int? quantity;
  final double? unitPrice;
  final String? priceOverrideReason;
  final double? discountAmount;

  BillItemInput({
    required this.type,
    this.serviceId,
    this.inventoryItemId,
    required this.employeeId,
    this.quantity,
    this.unitPrice,
    this.priceOverrideReason,
    this.discountAmount,
  });
}

/// How a stored payment method reads on screen. The stored values are
/// upper-case codes (CASH/UPI/CARD/PENDING) and used to be printed as-is,
/// so a bill said "via CASH".
String paymentMethodLabel(String method) => switch (method) {
      'CASH' => 'Cash',
      'UPI' => 'UPI',
      'CARD' => 'Card',
      'PENDING' => 'Pay later',
      kPackageMethod => 'Package',
      _ => method,
    };

/// A bill settled wholly from prepaid credit, and the key that credit has in
/// [Bill.collectedByMethod]. Never counted as money received.
const String kPackageMethod = 'PACKAGE';

/// How a stored expense category code (RENT, UTILITIES, ...) reads on screen.
String expenseCategoryLabel(String category) => switch (category) {
      'MISC' => 'Other',
      _ => category.isEmpty
          ? category
          : category[0].toUpperCase() + category.substring(1).toLowerCase(),
    };

/// Who on the roster, removed staff included, has [phone] - someone still on
/// the team first. Digits only: "79-72959746" and "7972959746" are one number.
EmployeeProfile? staffWithPhone(Iterable<EmployeeProfile> staff, String phone) {
  String last10(String p) {
    final d = p.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  final wanted = last10(phone);
  if (wanted.isEmpty) return null;
  final same = staff.where((e) => last10(e.phone) == wanted);
  return same.where((e) => e.active).firstOrNull ?? same.firstOrNull;
}
