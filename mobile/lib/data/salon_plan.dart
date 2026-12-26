/// What a salon pays for: the Full plan (everything) or Basic (billing, who
/// did what, daily and monthly totals) plus any add-ons picked for it.
///
/// It decides which screens show, not who may read or write what: that stays
/// with firestore.rules. Set from the operator dashboard; the app only reads
/// it (firebase/salon_plan_store.dart).
library;

/// The parts of the app Basic leaves out. Each can be switched on alone; the
/// name is what's stored, and operator-dashboard/src/utils/plan.js lists the
/// same ones (test/salon_plan_test.dart checks they match).
enum SalonFeature {
  /// The client list. On Basic a bill needs no client, with it or without.
  clients,
  appointments,
  products,

  /// Prepaid packages and offers.
  packages,

  /// The Expenses page, and Daily closing for the front desk. The owner always
  /// has that one (End of day, on Basic).
  expenses,

  /// Attendance, leave and holidays.
  attendance,

  /// Commission, salary slips, advances and sales targets.
  pay,
  reports,

  /// The automatic WhatsApp messages.
  whatsapp,

  /// The receptionist's own login.
  frontDesk,

  /// More than one branch.
  branches,
}

/// Add-ons that are no use without the client list, so they bring it along.
const _needClients = {SalonFeature.appointments, SalonFeature.packages, SalonFeature.whatsapp};

/// Where a plan stands today. Only a notice for the owner: nothing in the app
/// stops working when a plan ends.
enum PlanStatus { noDate, active, endingSoon, ended }

class SalonPlan {
  /// null = the Full plan.
  final Set<SalonFeature>? _addOns;

  /// The last day that is paid for, when the operator has set one.
  final DateTime? paidUntil;

  const SalonPlan._(this._addOns, [this.paidUntil]);

  static const full = SalonPlan._(null);

  factory SalonPlan.basic([Iterable<SalonFeature> addOns = const [], DateTime? paidUntil]) => SalonPlan._({
        ...addOns,
        if (addOns.any(_needClients.contains)) SalonFeature.clients,
      }, paidUntil);

  /// From `salonPlans/{salonId}`. No doc, or anything that isn't plainly
  /// BASIC, is Full: a slip must never take away what a salon paid for.
  factory SalonPlan.fromDoc(Map<String, dynamic>? doc) {
    final until = doc?['paidUntil'];
    final paidUntil = until is String ? DateTime.tryParse(until) : null;
    if (doc?['plan'] != 'BASIC') return SalonPlan._(null, paidUntil);
    final extras = doc!['extras'];
    return SalonPlan.basic([
      for (final f in SalonFeature.values)
        if (extras is List && extras.contains(f.name)) f,
    ], paidUntil);
  }

  /// For everyone but the owner: what the salon pays is not theirs to see.
  SalonPlan get withoutEnd => SalonPlan._(_addOns);

  String get name => isFull ? 'Full' : 'Basic';

  /// Whole days left, today not counted; negative once it has ended.
  int? daysLeft(DateTime now) {
    final end = paidUntil;
    // In UTC, so a day is always 24 hours.
    return end == null
        ? null
        : DateTime.utc(end.year, end.month, end.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  }

  PlanStatus status(DateTime now) => switch (daysLeft(now)) {
        null => PlanStatus.noDate,
        < 0 => PlanStatus.ended,
        <= 30 => PlanStatus.endingSoon,
        _ => PlanStatus.active,
      };

  bool get isFull => _addOns == null;
  bool has(SalonFeature f) => _addOns?.contains(f) ?? true;
}
