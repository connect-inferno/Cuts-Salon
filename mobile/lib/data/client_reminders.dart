import 'models.dart';

/// A client is due back three weeks after their last visit, unless they have
/// reminders of their own ([ServiceReminder]).
const int kFollowUpDays = 21;

/// Whole calendar days, not elapsed 24-hour periods: a visit late yesterday
/// evening is "1 day ago" the next morning, which is how anyone reading the
/// screen counts it.
int daysSinceVisit(DateTime last, DateTime now) =>
    // UTC, so a clock change can never make a day 23 hours long.
    DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(last.year, last.month, last.day)).inDays;

/// "YYYY-MM-DD", as customers/{id}.reminderDueOn is stored.
String reminderDay(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// One service this client has on their own schedule ("beard every 5 days"):
/// customers/{id}.serviceReminders.{serviceId}.
class ServiceReminder {
  /// The service's name when it was set, so a renamed or removed one still reads.
  final String name;
  final int days;

  /// The day they last had it; null = never, so it starts from their first bill.
  final DateTime? last;

  /// [last] before the latest bill moved it, which cancelling that bill puts back.
  final DateTime? before;

  const ServiceReminder({required this.name, required this.days, this.last, this.before});

  DateTime? get dueOn => last == null ? null : DateTime(last!.year, last!.month, last!.day + days);

  Map<String, dynamic> toMap() => {
        'name': name,
        'days': days,
        if (last != null) 'last': reminderDay(last!),
        if (before != null) 'before': reminderDay(before!),
      };
}

Map<String, ServiceReminder> parseServiceReminders(Object? raw) => {
      if (raw is Map)
        for (final e in raw.entries)
          if (e.value case {'name': final String name, 'days': final num days})
            e.key as String: ServiceReminder(
              name: name,
              days: days.toInt(),
              last: DateTime.tryParse('${e.value['last']}'),
              before: DateTime.tryParse('${e.value['before']}'),
            ),
    };

/// The reminders a bill for [serviceIds] on [visit] restarts - only those.
Map<String, ServiceReminder> restartedBy(Map<String, ServiceReminder> all, Iterable<String?> serviceIds, DateTime visit) {
  final day = DateTime(visit.year, visit.month, visit.day);
  return {
    for (final MapEntry(key: id, value: r) in all.entries)
      if (serviceIds.contains(id) && (r.last == null || r.last!.isBefore(day)))
        id: ServiceReminder(name: r.name, days: r.days, last: day, before: r.last),
  };
}

/// The reminders cancelling that bill puts back.
// shortcut: remembers one step, so cancelling the last two bills in a row
// leaves the reminder off until the next one; keep a history if that matters.
Map<String, ServiceReminder> putBackBy(Map<String, ServiceReminder> all, Iterable<String?> serviceIds, DateTime visit) {
  final day = reminderDay(visit);
  return {
    for (final MapEntry(key: id, value: r) in all.entries)
      if (serviceIds.contains(id) && r.last != null && reminderDay(r.last!) == day)
        id: ServiceReminder(name: r.name, days: r.days, last: r.before),
  };
}

/// The next day one of them falls due after [now] ("YYYY-MM-DD"), for the
/// automatic WhatsApp reminder; null when none is ahead.
String? nextReminderDay(Map<String, ServiceReminder> all, DateTime now) {
  final today = reminderDay(now);
  final ahead = [
    for (final r in all.values)
      if (r.dueOn != null && reminderDay(r.dueOn!).compareTo(today) > 0) reminderDay(r.dueOn!),
  ]..sort();
  return ahead.firstOrNull;
}

/// The services this client is due for by their own reminders, longest overdue first.
List<ServiceReminder> dueReminders(Customer c, DateTime now) => [
      for (final r in c.serviceReminders.values)
        if (r.dueOn != null && daysSinceVisit(r.dueOn!, now) >= 0) r,
    ]..sort((a, b) => a.dueOn!.compareTo(b.dueOn!));

/// How far along the 21-day scale a client is - the one number behind the
/// bell, the client list and Reports. Normally the days since their last
/// visit. With their own reminders it's counted from the first one due: 21 on
/// the day it falls due, then up by the day, but never past the days since
/// they were in (someone in yesterday isn't "at risk" for skipping a beard).
int? followUpDays(Customer c, DateTime now) {
  if (c.lastVisitAt == null) return null;
  final since = daysSinceVisit(c.lastVisitAt!, now);
  final dues = [for (final r in c.serviceReminders.values) if (r.dueOn != null) daysSinceVisit(r.dueOn!, now)]..sort();
  if (dues.isEmpty) return since;
  final scaled = kFollowUpDays + dues.last;
  if (dues.last < 0 || scaled <= since) return scaled;
  return since < kFollowUpDays ? kFollowUpDays : since;
}

/// "Beard Trim due" / "Haircut + 1 more due".
String dueReminderLabel(List<ServiceReminder> due) =>
    '${due.first.name}${due.length > 1 ? ' + ${due.length - 1} more' : ''} due';
