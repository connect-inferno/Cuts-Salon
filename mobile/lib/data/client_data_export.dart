import 'appointment.dart';
import 'birthday.dart';
import 'client_package.dart';
import 'models.dart';

/// Everything the salon holds on one client, as CSV rows - their copy under
/// the DPDP Act's right to access. Details first, then one row per bill
/// line, then any prepaid packages. Feed it to `toCsv`.
List<List<Object?>> clientDataRows(
  Customer c,
  List<Bill> bills,
  List<ClientPackage> packages, {
  required String salonName,
  required DateTime now,
  List<Appointment> appointments = const [],
}) {
  String day(DateTime? d) => d == null ? '' : d.toIso8601String().substring(0, 10);
  String money(double v) => v.toStringAsFixed(2);
  final sorted = [...bills]..sort((a, b) => (a.createdAt ?? now).compareTo(b.createdAt ?? now));
  return [
    ['Data held by $salonName about this client', 'Exported ${day(now)}'],
    [],
    ['Detail', 'Value'],
    ['Name', c.name],
    ['Phone', c.phone],
    ['Email', c.email ?? ''],
    // Stored as a code ('FEMALE' / 'F'...), never shown raw.
    ['Gender', switch (c.gender) { 'FEMALE' || 'F' => 'Female', 'MALE' || 'M' => 'Male', _ => '' }],
    ['Birthday', formatBirthday(c.birthday) ?? ''],
    ['Notes', c.notes ?? ''],
    ['Reminders', [for (final r in c.serviceReminders.values) '${r.name} every ${r.days} days'].join(', ')],
    ['Client since', day(c.createdAt)],
    ['Visits', c.visitCount],
    ['Total spent', money(c.totalSpent)],
    ['Due', money(c.outstandingBalance)],
    ['WhatsApp messages', c.whatsappOptIn ? 'Agreed' : 'Not agreed'],
    ['WhatsApp agreement recorded', day(c.whatsappConsentAt)],
    [],
    ['Date', 'Bill', 'Item', 'Qty', 'Price', 'Bill total', 'Paid by'],
    for (final b in sorted)
      for (final i in b.lines)
        [
          day(b.createdAt),
          b.invoiceNumber,
          i.serviceName ?? i.productName ?? '',
          i.quantity,
          money(i.unitPrice),
          money(b.finalAmount),
          b.isCancelled ? 'Cancelled' : paymentMethodLabel(b.paymentMethod),
        ],
    if (packages.isNotEmpty) ...[
      [],
      ['Package bought', 'Paid', 'Credit', 'Balance left', 'Expires'],
      for (final p in packages) [day(p.soldAt), money(p.paidAmount), money(p.creditValue), money(p.balance), day(p.expiresAt)],
    ],
    if (appointments.isNotEmpty) ...[
      [],
      ['Appointment', 'Time', 'Services', 'Status', 'Notes'],
      for (final a in [...appointments]..sort((x, y) => x.startAt.compareTo(y.startAt)))
        [
          day(a.startAt),
          appointmentTime(a.startAt),
          a.serviceNames.join(', '),
          switch (a.status) { kAppointmentDone => 'Done', kAppointmentCancelled => 'Cancelled', _ => 'Booked' },
          a.notes,
        ],
    ],
  ];
}
