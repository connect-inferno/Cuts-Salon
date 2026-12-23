/// Ready-written WhatsApp messages the salon sends from its own phone (a
/// wa.me link) - no Meta account needed. Pure text, so tests check the wording.
library;

import 'appointment.dart';
import 'money.dart';

String _first(String name) => name.trim().split(RegExp(r'\s+')).first;

String _at(String? salon) => (salon ?? '').trim().isEmpty ? '' : ' at ${salon!.trim()}';

/// A polite reminder of what a client still owes.
String dueReminderText({required String name, required num amount, String? salon}) =>
    'Hi ${_first(name)}, a gentle reminder that ${formatInr(amount)} is still due${_at(salon)}. '
    'You can pay by cash or UPI on your next visit. Thank you!';

/// To a client whose booked time has passed without them.
String lateBookingText({required String name, required DateTime startAt, required DateTime now, String? salon}) {
  final day = appointmentDay(startAt, now);
  final when = day.contains(' ') ? day : day.toLowerCase();
  final ask = day == 'Today' ? 'Are you on your way, or' : 'Sorry we missed you.';
  return 'Hi ${_first(name)}, your appointment${_at(salon)} was $when at ${appointmentTime(startAt)}. '
      '$ask ${day == 'Today' ? 'shall' : 'Shall'} we find you another time?';
}

/// Confirms (or reminds about) a booking: day, time and services.
String bookingText({
  required String name,
  required DateTime startAt,
  required List<String> services,
  required DateTime now,
  String? salon,
}) {
  final what = services.isEmpty ? '' : ' for ${services.join(', ')}';
  final day = appointmentDay(startAt, now);
  // "Today" / "Tomorrow" read naturally in lower case mid-sentence.
  final when = day.contains(' ') ? day : day.toLowerCase();
  return 'Hi ${_first(name)}, your appointment${_at(salon)} is booked for $when at '
      '${appointmentTime(startAt)}$what. See you then!';
}

/// A birthday wish, signed by the salon when its name is set.
String birthdayText({required String name, String? salon}) {
  final from = (salon ?? '').trim().isEmpty ? '' : ' from all of us at ${salon!.trim()}';
  return 'Happy birthday, ${_first(name)}! Wishing you a wonderful year ahead$from.';
}

/// To a client whose own reminder is due: tomorrow, or already.
String serviceReminderText({required String name, required List<String> services, required bool tomorrow, String? salon}) {
  final what = services.join(' and ');
  const ask = 'When would you like to come in next? Reply here and we will book a time that suits you.';
  return tomorrow
      ? 'Hi ${_first(name)}, a small reminder that your $what${_at(salon)} is due tomorrow. $ask'
      : "Hi ${_first(name)}, it's time for your $what${_at(salon)}. $ask";
}

/// To a client whose package credit is about to end.
String packageEndingText({required String name, required num left, required String until, String? salon}) =>
    'Hi ${_first(name)}, you still have ${formatInr(left)} of package credit${_at(salon)}, and it ends on $until. '
    'Come in before then to use it. Shall we book you a time?';

/// The owner's message to a stylist: their work and earnings for a period
/// ("this month", "this week", "today").
String earningsText({
  required String name,
  required String period,
  required int services,
  required int products,
  required num billed,
  required num commission,
  num advances = 0,
  String? salon,
}) {
  final lines = [
    'Hi ${_first(name)}, your work${_at(salon)} $period:',
    '- Services: $services',
    if (products > 0) '- Products sold: $products',
    '- Billed: ${formatInr(billed)}',
    '- Commission: ${formatInr(commission)}',
    if (advances > 0) '- Advance taken: ${formatInr(advances)}',
    'Thank you for your hard work!',
  ];
  return lines.join('\n');
}
