/// Appointments: a client booked with one stylist for one or more services
/// at a date and time. Stored in `appointments/{id}` (owner and front desk
/// only - see firestore.rules).
///
/// Held by customerId and employeeId with no copy of the client's name, so
/// the name shown is always the client record's (an erased client reads
/// "Removed client" with nothing here to clean but the notes).
library;

import 'package:cloud_firestore/cloud_firestore.dart';

const kAppointmentBooked = 'BOOKED';
const kAppointmentDone = 'DONE';
const kAppointmentCancelled = 'CANCELLED';

class Appointment {
  final String id;
  final String customerId;
  final String employeeId;
  final String branchId;
  final DateTime startAt;
  final List<String> serviceIds;
  /// A copy of each service's name, so a booking still reads right after a
  /// service is renamed or removed from the menu.
  final List<String> serviceNames;
  /// serviceId -> employeeId for a service someone other than [employeeId]
  /// does. Only those - absent means the main stylist does it all.
  final Map<String, String> serviceStaff;
  final String notes;
  final String status;
  final String createdBy;

  const Appointment({
    this.id = '',
    required this.customerId,
    required this.employeeId,
    required this.branchId,
    required this.startAt,
    required this.serviceIds,
    required this.serviceNames,
    this.serviceStaff = const {},
    this.notes = '',
    this.status = kAppointmentBooked,
    this.createdBy = '',
  });

  bool get isBooked => status == kAppointmentBooked;

  /// Who does [serviceId]: its own stylist, else the main one.
  String staffFor(String serviceId) => serviceStaff[serviceId] ?? employeeId;

  Appointment withStatus(String value) => Appointment(
        id: id,
        customerId: customerId,
        employeeId: employeeId,
        branchId: branchId,
        startAt: startAt,
        serviceIds: serviceIds,
        serviceNames: serviceNames,
        serviceStaff: serviceStaff,
        notes: notes,
        status: value,
        createdBy: createdBy,
      );

  factory Appointment.fromMap(String id, Map<String, dynamic> m) => Appointment(
        id: id,
        customerId: m['customerId'] as String? ?? '',
        employeeId: m['employeeId'] as String? ?? '',
        branchId: m['branchId'] as String? ?? '',
        startAt: (m['startAt'] as Timestamp?)?.toDate() ?? DateTime(2000),
        serviceIds: List<String>.from(m['serviceIds'] as List? ?? const []),
        serviceNames: List<String>.from(m['serviceNames'] as List? ?? const []),
        serviceStaff: Map<String, String>.from(m['serviceStaff'] as Map? ?? const {}),
        notes: m['notes'] as String? ?? '',
        status: m['status'] as String? ?? kAppointmentBooked,
        createdBy: m['createdBy'] as String? ?? '',
      );

  /// Exactly the fields firestore.rules (validAppointment) accepts.
  Map<String, dynamic> toMap() => {
        'customerId': customerId,
        'employeeId': employeeId,
        'branchId': branchId,
        'startAt': Timestamp.fromDate(startAt),
        'serviceIds': serviceIds,
        'serviceNames': serviceNames,
        // Left out when one stylist does it all, so those docs don't change.
        if (serviceStaff.isNotEmpty) 'serviceStaff': serviceStaff,
        'notes': notes,
        'status': status,
        'createdBy': createdBy,
      };

  /// Why it can't be saved yet, or null. In form order, so the first gap
  /// named is the first one on screen.
  String? get problem {
    if (customerId.isEmpty) return 'Choose a client';
    if (employeeId.isEmpty) return 'Choose who will do it';
    if (serviceIds.isEmpty) return 'Add at least one service';
    if (notes.length > 1000) return 'Keep the notes under 1,000 characters';
    return null;
  }
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// The days that have at least one booking still on (the calendar's dots).
Set<DateTime> bookedDays(Iterable<Appointment> all) =>
    {for (final a in all) if (a.isBooked) dayOf(a.startAt)};

/// Every appointment on [day], earliest first - cancelled ones last.
List<Appointment> appointmentsOn(Iterable<Appointment> all, DateTime day) {
  final d = dayOf(day);
  return all.where((a) => dayOf(a.startAt) == d).toList()
    ..sort((a, b) {
      if (a.isBooked != b.isBooked) return a.isBooked ? -1 : 1;
      return a.startAt.compareTo(b.startAt);
    });
}

/// Bookings still to come, soonest first. One that started up to an hour ago
/// still shows: the client may be in the chair, or running late.
List<Appointment> upcomingAppointments(Iterable<Appointment> all, DateTime now, {String? branchId}) =>
    all
        .where((a) =>
            a.isBooked &&
            a.startAt.isAfter(now.subtract(const Duration(hours: 1))) &&
            (branchId == null || a.branchId == branchId))
        .toList()
      ..sort((a, b) => a.startAt.compareTo(b.startAt));

/// Still booked 15 minutes after its start: the client is late or a no-show.
bool isLate(Appointment a, DateTime now) =>
    a.isBooked && now.isAfter(a.startAt.add(const Duration(minutes: 15)));

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "3:30 PM".
String appointmentTime(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// "Today", "Tomorrow", or "Wed 10 Dec".
String appointmentDay(DateTime d, DateTime now) {
  final diff = dayOf(d).difference(dayOf(now)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff == -1) return 'Yesterday';
  return '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}
