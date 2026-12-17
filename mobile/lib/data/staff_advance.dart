/// Salary advances: money a stylist took early, recorded by the owner or the
/// front desk with how much, cash or UPI, and who handed it over. Stored in
/// `staffAdvances/{id}` (see firestore.rules: create only, never edited).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth_provider.dart';
import '../firebase/salon_auth.dart';
import '../firebase/salon_firestore.dart';

class StaffAdvance {
  final String id;
  final String employeeId;
  final String branchId;
  final double amount;
  final String method; // CASH or UPI
  final String givenBy;
  final String givenByName;
  /// Who handed the money over (owner or front desk), picked in the form;
  /// [givenBy] is who typed it in.
  final String paidBy;
  final String paidByName;
  final String note;
  final DateTime? createdAt;

  /// The name to show as "given by": the person picked, else who noted it.
  String get giverName => paidByName.isNotEmpty ? paidByName : givenByName;

  const StaffAdvance({
    this.id = '',
    required this.employeeId,
    required this.branchId,
    required this.amount,
    required this.method,
    this.givenBy = '',
    this.givenByName = '',
    this.paidBy = '',
    this.paidByName = '',
    this.note = '',
    this.createdAt,
  });

  factory StaffAdvance.fromMap(String id, Map<String, dynamic> m) => StaffAdvance(
        id: id,
        employeeId: m['employeeId'] as String? ?? '',
        branchId: m['branchId'] as String? ?? '',
        amount: (m['amount'] as num?)?.toDouble() ?? 0,
        method: m['method'] as String? ?? 'CASH',
        givenBy: m['givenBy'] as String? ?? '',
        givenByName: m['givenByName'] as String? ?? '',
        paidBy: m['paidBy'] as String? ?? '',
        paidByName: m['paidByName'] as String? ?? '',
        note: m['note'] as String? ?? '',
        createdAt: (m['createdAt'] as Timestamp?)?.toDate(),
      );

  Map<String, dynamic> toMap() => {
        'employeeId': employeeId,
        'branchId': branchId,
        'amount': amount,
        'method': method,
        'givenBy': givenBy,
        'givenByName': givenByName,
        if (paidBy.isNotEmpty) 'paidBy': paidBy,
        if (paidBy.isNotEmpty) 'paidByName': paidByName,
        'note': note,
        'createdAt': FieldValue.serverTimestamp(),
      };
}

/// Advances the signed-in person may see, newest first, kept live: the
/// owner sees all, the front desk her branch, a stylist their own (the
/// rules refuse any wider query).
final staffAdvancesProvider = StreamProvider<List<StaffAdvance>>((ref) {
  final auth = ref.watch(authControllerProvider);
  final app = auth.isAuthenticated ? SalonAuth.currentApp(auth.salonId!) : null;
  if (app == null) return Stream.value(const []);
  final fs = SalonFirestore(app);
  if (auth.isOwner) return fs.watchStaffAdvances();
  if (auth.isReceptionist) return fs.watchStaffAdvances(branchId: auth.branchId ?? '');
  return fs.watchStaffAdvances(employeeId: auth.userId);
});

/// Records an advance, stamped with who gave it.
Future<void> recordStaffAdvance(
  WidgetRef ref, {
  required String employeeId,
  required String branchId,
  required double amount,
  required String method,
  required String paidBy,
  required String paidByName,
  String note = '',
}) {
  final auth = ref.read(authControllerProvider);
  if (!auth.canBill) throw Exception('Only the owner or front desk can record an advance.');
  if (amount <= 0) throw Exception('Enter an amount above zero.');
  if (branchId.isEmpty) throw Exception('This person has no branch yet.');
  final app = SalonAuth.currentApp(auth.salonId ?? '');
  if (app == null) throw Exception('Not signed in');
  return SalonFirestore(app).addStaffAdvance(StaffAdvance(
    employeeId: employeeId,
    branchId: branchId,
    amount: amount,
    method: method,
    givenBy: auth.userId!,
    givenByName: auth.name ?? '',
    paidBy: paidBy,
    paidByName: paidByName,
    note: note.trim(),
  ));
}

/// One person's advances from [start] on (the earnings message's period).
double advancesSince(List<StaffAdvance> all, String employeeId, DateTime start) => all
    .where((a) => a.employeeId == employeeId && (a.createdAt == null || !a.createdAt!.isBefore(start)))
    .fold<double>(0, (t, a) => t + a.amount);
