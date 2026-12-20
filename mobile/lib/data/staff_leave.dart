import 'models.dart';

/// Staff leave and salon holidays.
///
/// Leave is an ordinary attendance record, one per day, with one of these
/// statuses - so the owner's existing write rule covers it and every history
/// list shows it. Removing leave sets the status back to '' ("not marked"),
/// because attendance records are never deleted.
const kPaidLeave = 'LEAVE';
const kUnpaidLeave = 'UNPAID_LEAVE';
const kWeekOff = 'WEEK_OFF';
const kOffStatuses = [kPaidLeave, kUnpaidLeave, kWeekOff];

bool isOffStatus(String? status) => kOffStatuses.contains(status);

/// For the front desk, who never sees pay: not whether leave is paid.
String offLabel(String status) => status == kWeekOff ? 'Week off' : 'On leave';

/// The status a day really has. Staff can only write their clock times, so
/// someone who comes in on a day marked off still carries the old status:
/// turning up wins, and they are never docked for it.
String effectiveStatus(String status, DateTime? clockIn) =>
    clockIn != null && (status.isEmpty || isOffStatus(status)) ? 'PRESENT' : status;

/// "2026-12-25" - how a holiday's day is stored.
String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// What [days] of unpaid leave take off a month's base salary: that month's
/// own day count, so a whole month off is exactly the whole salary.
double unpaidLeaveCut(double baseSalary, int days, {required int year, required int month}) {
  final inMonth = DateTime(year, month + 1, 0).day;
  return (baseSalary / inMonth * days * 100).round() / 100;
}

/// What comes off [e]'s pay for a month so far: unpaid leave and confirmed
/// late days, the same sum as the salary slip (SalonFirestore.generateSalary).
/// Leave booked for later in the month counts already.
double payCutFor(EmployeeProfile e, Iterable<AttendanceRecord> attendance,
    {required double latePenalty, required int year, required int month}) {
  final days = attendance.where(
      (a) => a.employeeId == e.id && a.confirmed && a.date?.year == year && a.date?.month == month);
  return days.where((a) => a.status == 'LATE').length * latePenalty +
      unpaidLeaveCut(e.baseSalary, days.where((a) => a.status == kUnpaidLeave).length, year: year, month: month);
}

/// Every day from [from] to [to], both included.
List<DateTime> daysBetween(DateTime from, DateTime to) => [
      for (var d = DateTime(from.year, from.month, from.day); !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) d,
    ];

/// One person's unbroken run of the same kind of leave.
class LeaveSpell {
  final String employeeId;
  final String status;
  final DateTime from;
  final DateTime to;

  const LeaveSpell(this.employeeId, this.status, this.from, this.to);

  int get days => daysBetween(from, to).length;
}

/// [records]' leave days joined into spells, soonest first.
List<LeaveSpell> leaveSpells(Iterable<AttendanceRecord> records) {
  final off = records.where((r) => r.date != null && isOffStatus(r.status)).toList()
    ..sort((a, b) {
      final byPerson = a.employeeId.compareTo(b.employeeId);
      return byPerson != 0 ? byPerson : a.date!.compareTo(b.date!);
    });
  final out = <LeaveSpell>[];
  for (final r in off) {
    final last = out.lastOrNull;
    final d = DateTime(r.date!.year, r.date!.month, r.date!.day);
    if (last != null &&
        last.employeeId == r.employeeId &&
        last.status == r.status &&
        DateTime(last.to.year, last.to.month, last.to.day + 1) == d) {
      out.last = LeaveSpell(last.employeeId, last.status, last.from, d);
    } else {
      out.add(LeaveSpell(r.employeeId, r.status, d, d));
    }
  }
  return out..sort((a, b) => a.from.compareTo(b.from));
}

/// A day the whole salon is closed: settings/main.holidays. A list, not a
/// map, because settings are saved with merge, which can't remove a map key.
class SalonHoliday {
  final String date; // ymd
  final String name;

  const SalonHoliday(this.date, this.name);

  factory SalonHoliday.fromMap(Map<String, dynamic> m) =>
      SalonHoliday(m['date'] as String? ?? '', m['name'] as String? ?? '');

  Map<String, dynamic> toMap() => {'date': date, 'name': name};
}

SalonHoliday? holidayOn(SalonSettings? settings, DateTime day) {
  final key = ymd(day);
  return settings?.holidays.where((h) => h.date == key).firstOrNull;
}
