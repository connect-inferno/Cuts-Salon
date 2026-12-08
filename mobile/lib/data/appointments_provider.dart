import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth_provider.dart';
import '../firebase/salon_auth.dart';
import '../firebase/salon_firestore.dart';
import 'appointment.dart';

/// The appointment book from the 1st of last month on, kept live by a
/// Firestore listener - so a save shows up everywhere without a reload, and
/// Home and the Appointments page share one listener. Owner and front desk
/// only (the rules refuse stylists).
final appointmentsProvider = StreamProvider<List<Appointment>>((ref) {
  final auth = ref.watch(authControllerProvider);
  if (!auth.isAuthenticated || !auth.canBill) return Stream.value(const []);
  final app = SalonAuth.currentApp(auth.salonId!);
  if (app == null) return Stream.value(const []);
  final now = DateTime.now();
  return SalonFirestore(app).watchAppointmentsSince(DateTime(now.year, now.month - 1, 1));
});

/// All of one client's bookings, for their data export.
Future<List<Appointment>> loadAppointmentsFor(WidgetRef ref, String customerId) async {
  final app = SalonAuth.currentApp(ref.read(authControllerProvider).salonId ?? '');
  if (app == null) return const [];
  return SalonFirestore(app).listAppointmentsForCustomer(customerId);
}

/// Saves a new or changed booking, stamped with who made it.
Future<void> saveAppointment(WidgetRef ref, Appointment a) {
  final auth = ref.read(authControllerProvider);
  final problem = a.problem;
  if (problem != null) throw Exception(problem);
  final app = SalonAuth.currentApp(auth.salonId ?? '');
  if (app == null) throw Exception('Not signed in');
  return SalonFirestore(app).saveAppointment(Appointment(
    id: a.id,
    customerId: a.customerId,
    employeeId: a.employeeId,
    branchId: a.branchId,
    startAt: a.startAt,
    serviceIds: a.serviceIds,
    serviceNames: a.serviceNames,
    serviceStaff: a.serviceStaff,
    notes: a.notes.trim(),
    status: a.status,
    // An edit keeps the original booker (the rules check it).
    createdBy: a.createdBy.isEmpty ? auth.userId! : a.createdBy,
  ));
}
