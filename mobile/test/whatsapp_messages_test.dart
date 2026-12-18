import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/staff_advance.dart';
import 'package:mobile/data/whatsapp_messages.dart';
import 'package:mobile/widgets/whatsapp_send.dart';

void main() {
  test('due reminder: first name, amount, salon', () {
    final t = dueReminderText(name: '  Sarthak Patil ', amount: 500, salon: 'Amits Salon');
    expect(t, startsWith('Hi Sarthak, '));
    expect(t, contains('500'));
    expect(t, contains('due at Amits Salon.'));
  });

  test('due reminder without a salon name reads cleanly', () {
    expect(dueReminderText(name: 'Am La', amount: 5130, salon: ''), contains('still due. '));
  });

  test('booking: today in lower case, time and services', () {
    final now = DateTime(2026, 12, 13, 10);
    final t = bookingText(
      name: 'Rutuja Lad',
      startAt: DateTime(2026, 12, 13, 16, 30),
      services: ['Haircut', 'Beard Trim'],
      now: now,
      salon: 'Amits Salon',
    );
    expect(t, 'Hi Rutuja, your appointment at Amits Salon is booked for today at 4:30 PM '
        'for Haircut, Beard Trim. See you then!');
  });

  test('a late client is asked after, not told they are booked', () {
    final now = DateTime(2026, 12, 18, 18);
    expect(lateBookingText(name: 'Sarthak Patil', startAt: DateTime(2026, 12, 18, 17), now: now, salon: 'Amits Salon'),
        'Hi Sarthak, your appointment at Amits Salon was today at 5:00 PM. Are you on your way, or shall we find you another time?');
    expect(lateBookingText(name: 'Sarthak', startAt: DateTime(2026, 12, 14, 17), now: now),
        'Hi Sarthak, your appointment was Mon 14 Dec at 5:00 PM. Sorry we missed you. Shall we find you another time?');
  });

  test('booking on a later day keeps the date', () {
    final t = bookingText(name: 'Ravi', startAt: DateTime(2026, 12, 20, 11), services: const [], now: DateTime(2026, 12, 13));
    expect(t, contains('booked for Sun 20 Dec at 11:00 AM. See you then!'));
  });

  test('button only for numbers WhatsApp can take', () {
    expect(whatsappNumberOk('9766491532'), isTrue);
    expect(whatsappNumberOk('-'), isFalse);
    expect(whatsappNumberOk(''), isFalse);
  });

  test('birthday wish is signed by the salon', () {
    expect(birthdayText(name: 'Rutuja Lad', salon: 'Amits Salon'),
        'Happy birthday, Rutuja! Wishing you a wonderful year ahead from all of us at Amits Salon.');
    expect(birthdayText(name: 'Rutuja', salon: null), 'Happy birthday, Rutuja! Wishing you a wonderful year ahead.');
  });

  test('earnings message: figures, advance only when taken', () {
    final t = earningsText(
      name: 'Asha Test', period: 'this month', services: 42, products: 0,
      billed: 19600, commission: 3120, advances: 1000, salon: 'Amits Salon',
    );
    expect(t, startsWith('Hi Asha, your work at Amits Salon this month:'));
    expect(t, contains('- Services: 42'));
    expect(t, isNot(contains('Products sold'))); // none sold, so no line
    expect(t, contains('Commission'));
    expect(t, contains('Advance taken'));
    expect(earningsText(name: 'Asha', period: 'today', services: 1, products: 2, billed: 500, commission: 50),
        allOf(contains('- Products sold: 2'), isNot(contains('Advance'))));
  });

  test('advances counted from the period start, one person only', () {
    StaffAdvance a(String who, double amt, DateTime? at) =>
        StaffAdvance(employeeId: who, branchId: 'b', amount: amt, method: 'CASH', createdAt: at);
    final all = [
      a('asha', 500, DateTime(2026, 12, 2)),
      a('asha', 300, DateTime(2026, 11, 28)), // last month
      a('ravi', 900, DateTime(2026, 12, 5)), // someone else
      a('asha', 200, null), // just saved, server time not back yet
    ];
    expect(advancesSince(all, 'asha', DateTime(2026, 12, 1)), 700);
  });
}
