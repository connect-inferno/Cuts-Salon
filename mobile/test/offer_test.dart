import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/client_package.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/data/offer.dart';

final _now = DateTime(2026, 11, 6, 12); // a Friday

Customer _client({String? gender, int visits = 3, String? birthday}) => Customer(
    id: 'c', name: 'Priya', phone: '', isVip: false, branchId: 'b1', gender: gender, visitCount: visits, birthday: birthday);

const List<OfferLine> _lines = [
  (id: 'cut', categoryId: 'hair', product: false, amount: 300),
  (id: 'colour', categoryId: 'colour', product: false, amount: 2000),
  (id: 'gel', categoryId: null, product: true, amount: 200),
];

({double off, String? hint})? _fit(Offer o, {Customer? client, List<OfferLine> lines = _lines, DateTime? now}) =>
    offerFit(o, lines: lines, client: client, branchId: 'b1', now: now ?? _now);

void main() {
  test('percent off the whole bill, a category, a service or products', () {
    expect(_fit(const Offer(id: '1', name: 'A', value: 10))!.off, 250);
    expect(_fit(const Offer(id: '1', name: 'A', value: 10, on: OfferOn.categories, ids: ['colour']))!.off, 200);
    expect(_fit(const Offer(id: '1', name: 'A', value: 10, on: OfferOn.services, ids: ['cut']))!.off, 30);
    expect(_fit(const Offer(id: '1', name: 'A', value: 10, on: OfferOn.products))!.off, 20);
    expect(_fit(const Offer(id: '1', name: 'A', value: 50, maxOff: 500))!.off, 500);
  });

  test('rupees off never go past what the offer covers', () {
    const o = Offer(id: '1', name: 'A', kind: OfferKind.amount, value: 500, on: OfferOn.services, ids: ['cut']);
    expect(_fit(o)!.off, 300);
  });

  test('a free service needs the rest of the bill to reach the amount', () {
    const o =
        Offer(id: '1', name: 'A', kind: OfferKind.freeService, on: OfferOn.services, ids: ['cut'], minBill: 2200);
    expect(_fit(o)!.off, 300);
    final short = _fit(o, lines: _lines.take(2).toList())!;
    expect(short.off, 0);
    expect(short.hint, 'Add ₹200 more to use this');
  });

  test('who it is for', () {
    const fresh = Offer(id: '1', name: 'A', value: 10, who: OfferFor.newClients);
    expect(_fit(fresh)!.hint, 'Choose the client first');
    expect(_fit(fresh, client: _client()), isNull);
    expect(_fit(fresh, client: _client(visits: 0))!.off, 250);
    const bday = Offer(id: '1', name: 'A', value: 10, who: OfferFor.birthdayMonth);
    expect(_fit(bday, client: _client(birthday: '11-28'))!.off, 250);
    expect(_fit(bday, client: _client(birthday: '12-01')), isNull);
    expect(_fit(bday, client: _client()), isNull);
    const ladies = Offer(id: '1', name: 'A', value: 10, who: OfferFor.ladies);
    expect(_fit(ladies, client: _client(gender: 'Female'))!.off, 250);
    expect(_fit(ladies, client: _client(gender: 'Male')), isNull);
  });

  test('both its first and last day count; other days, branches and off do not', () {
    const o = Offer(id: '1', name: 'A', value: 10, from: '2026-11-06', until: '2026-11-06');
    expect(_fit(o)!.off, 250);
    expect(_fit(o, now: DateTime(2026, 11, 5, 23)), isNull);
    expect(_fit(o, now: DateTime(2026, 11, 7)), isNull);
    expect(_fit(const Offer(id: '1', name: 'A', value: 10, weekdays: [1, 2])), isNull);
    expect(_fit(const Offer(id: '1', name: 'A', value: 10, branchIds: ['b2'])), isNull);
    expect(_fit(o.withActive(false)), isNull);
  });

  test('saves and reads back the same, and reads in plain words', () {
    const o = Offer(
      id: '1',
      name: 'Diwali',
      value: 20,
      maxOff: 500,
      on: OfferOn.categories,
      ids: ['colour'],
      minBill: 1000,
      who: OfferFor.ladies,
      until: '2026-11-10',
      weekdays: [3, 2],
    );
    final back = Offer.fromMap(o.toMap());
    expect(back.toMap(), o.toMap());
    expect(offerSummary(back, (_) => 'Hair Colour'), '20% off Hair Colour, up to ₹500');
    expect(offerTerms(back), 'Bills from ₹1,000 · Ladies · Tue, Wed · Until 10 Nov 2026');
  });

  test('what cannot be saved', () {
    expect(const Offer(id: '1', name: '', value: 10).problem, isNotNull);
    expect(const Offer(id: '1', name: 'A', value: 101).problem, isNotNull);
    expect(const Offer(id: '1', name: 'A', kind: OfferKind.freeService).problem, isNotNull);
    expect(const Offer(id: '1', name: 'A', value: 5, from: '2026-11-07', until: '2026-11-06').problem, isNotNull);
    expect(const Offer(id: '1', name: 'A', value: 5).problem, isNull);
  });

  test('a package sells up to and on its last day', () {
    const p = PackagePlan(pay: 5000, worth: 7000, months: 6, name: 'Diwali', until: '2026-11-06');
    expect(p.onSaleAt(DateTime(2026, 11, 6, 22)), isTrue);
    expect(p.onSaleAt(DateTime(2026, 11, 7)), isFalse);
    expect(PackagePlan.fromMap(p.toMap()).toMap(), p.toMap());
  });
}
