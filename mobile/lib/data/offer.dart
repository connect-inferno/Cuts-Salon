/// Promotional offers the owner sets up ("Diwali: 20% off Hair Colour"),
/// stored in settings/main.offers and picked on New Bill. An offer is the
/// bill's discount with its name as the reason, so reports, commission and
/// the rules need nothing new.
///
/// Pure Dart, unit-tested in test/offer_test.dart.
library;

import 'birthday.dart';
import 'models.dart';
import 'money.dart';
import 'service_menu.dart';

enum OfferKind { percent, amount, freeService }

enum OfferOn { everything, categories, services, products }

enum OfferFor { everyone, newClients, birthdayMonth, gents, ladies }

T _named<T extends Enum>(List<T> values, Object? name) => values.asNameMap()[name] ?? values.first;

/// "YYYY-MM-DD", which also sorts and compares as a date.
String offerDay(DateTime d) => d.toIso8601String().substring(0, 10);

class Offer {
  final String id;
  final String name;
  final OfferKind kind;

  /// Percent or rupees; unused for a free service.
  final double value;

  /// The most a percent offer takes off. 0 = no limit.
  final double maxOff;
  final OfferOn on;

  /// Category or service ids, as [on] says.
  final List<String> ids;
  final double minBill;
  final OfferFor who;

  /// "YYYY-MM-DD", both days included; null = no limit on that side.
  final String? from;
  final String? until;

  /// DateTime.weekday numbers; empty = every day.
  final List<int> weekdays;

  /// Empty = every branch.
  final List<String> branchIds;
  final bool active;

  const Offer({
    required this.id,
    required this.name,
    this.kind = OfferKind.percent,
    this.value = 0,
    this.maxOff = 0,
    this.on = OfferOn.everything,
    this.ids = const [],
    this.minBill = 0,
    this.who = OfferFor.everyone,
    this.from,
    this.until,
    this.weekdays = const [],
    this.branchIds = const [],
    this.active = true,
  });

  factory Offer.fromMap(Map<String, dynamic> m) => Offer(
        id: m['id'] as String? ?? '',
        name: m['name'] as String? ?? '',
        kind: _named(OfferKind.values, m['kind']),
        value: (m['value'] as num?)?.toDouble() ?? 0,
        maxOff: (m['maxOff'] as num?)?.toDouble() ?? 0,
        on: _named(OfferOn.values, m['on']),
        ids: [...?(m['ids'] as List?)?.cast<String>()],
        minBill: (m['minBill'] as num?)?.toDouble() ?? 0,
        who: _named(OfferFor.values, m['who']),
        from: m['from'] as String?,
        until: m['until'] as String?,
        weekdays: [for (final d in m['weekdays'] as List? ?? const []) (d as num).toInt()],
        branchIds: [...?(m['branchIds'] as List?)?.cast<String>()],
        active: m['active'] as bool? ?? true,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'value': value,
        'maxOff': maxOff,
        'on': on.name,
        'ids': ids,
        'minBill': minBill,
        'who': who.name,
        'from': from,
        'until': until,
        'weekdays': weekdays,
        'branchIds': branchIds,
        'active': active,
      };

  Offer withActive(bool value) => Offer.fromMap({...toMap(), 'active': value});

  /// Why it can't be saved, or null.
  String? get problem {
    if (name.trim().isEmpty) return 'Give the offer a name';
    if (kind == OfferKind.percent && (value <= 0 || value > 100)) return 'Percent off must be 1 to 100';
    if (kind == OfferKind.amount && value <= 0) return 'Enter how many rupees off';
    if (minBill < 0 || maxOff < 0) return 'Amounts cannot be below zero';
    if (kind == OfferKind.freeService && (on != OfferOn.services || ids.isEmpty)) return 'Choose the free service';
    if (on == OfferOn.categories && ids.isEmpty) return 'Choose at least one category';
    if (on == OfferOn.services && ids.isEmpty) return 'Choose at least one service';
    if (from != null && until != null && until!.compareTo(from!) < 0) return 'The last day is before the first day';
    return null;
  }

  bool endedBy(DateTime now) => until != null && offerDay(now).compareTo(until!) > 0;
  bool startsAfter(DateTime now) => from != null && offerDay(now).compareTo(from!) < 0;
}

/// One line of the bill being made: what it is and what it costs here.
typedef OfferLine = ({String id, String? categoryId, bool product, double amount});

/// What [offer] does for this bill: the rupees off, or a hint saying what is
/// still missing. Null when it isn't on today, here, or for this client.
({double off, String? hint})? offerFit(
  Offer offer, {
  required List<OfferLine> lines,
  required Customer? client,
  required String? branchId,
  required DateTime now,
}) {
  if (!offer.active || offer.endedBy(now) || offer.startsAfter(now)) return null;
  if (offer.weekdays.isNotEmpty && !offer.weekdays.contains(now.weekday)) return null;
  if (offer.branchIds.isNotEmpty && !offer.branchIds.contains(branchId)) return null;
  if (offer.who != OfferFor.everyone) {
    if (client == null) return (off: 0, hint: 'Choose the client first');
    final fits = switch (offer.who) {
      OfferFor.newClients => client.visitCount == 0,
      OfferFor.birthdayMonth => client.birthday?.startsWith(offerDay(now).substring(5, 7)) ?? false,
      OfferFor.gents => audienceForGender(client.gender) == kAudienceGents,
      OfferFor.ladies => audienceForGender(client.gender) == kAudienceLadies,
      OfferFor.everyone => true,
    };
    if (!fits) return null;
  }
  final hits = [
    for (final l in lines)
      if (switch (offer.on) {
        OfferOn.everything => true,
        OfferOn.products => l.product,
        OfferOn.categories => !l.product && offer.ids.contains(l.categoryId),
        OfferOn.services => !l.product && offer.ids.contains(l.id),
      })
        l.amount,
  ];
  if (hits.isEmpty) return (off: 0, hint: 'Nothing on this bill is in the offer');
  final total = lines.fold(0.0, (s, l) => s + l.amount);
  final eligible = hits.fold(0.0, (s, a) => s + a);
  final free = hits.reduce((a, b) => a < b ? a : b);
  // The free one doesn't count towards the bill it needs.
  final short = offer.minBill - (offer.kind == OfferKind.freeService ? total - free : total);
  if (short > 0.009) return (off: 0, hint: 'Add ${formatInr(short.ceil())} more to use this');
  final percentOff = eligible * offer.value / 100;
  return (
    off: switch (offer.kind) {
      OfferKind.percent => offer.maxOff > 0 && percentOff > offer.maxOff ? offer.maxOff : percentOff,
      OfferKind.amount => offer.value < eligible ? offer.value : eligible,
      OfferKind.freeService => free,
    },
    hint: null,
  );
}

const kWeekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String offerDayLabel(String day) {
  final d = DateTime.parse(day);
  return '${d.day} ${birthdayMonthNames[d.month - 1]} ${d.year}';
}

String offerForLabel(OfferFor who) => switch (who) {
      OfferFor.everyone => 'Everyone',
      OfferFor.newClients => 'New clients',
      OfferFor.birthdayMonth => 'Birthday month',
      OfferFor.gents => 'Gents',
      OfferFor.ladies => 'Ladies',
    };

/// "20% off Hair Colour, up to ₹500". [nameOf] turns an id into its name.
String offerSummary(Offer o, String? Function(String id) nameOf) {
  final names = [for (final id in o.ids) nameOf(id)].nonNulls.toList();
  final listed = names.isEmpty
      ? 'chosen items'
      : names.length > 2
          ? '${names.take(2).join(', ')} + ${names.length - 2} more'
          : names.join(o.kind == OfferKind.freeService ? ' or ' : ' and ');
  if (o.kind == OfferKind.freeService) return 'Free $listed';
  final what = switch (o.on) {
    OfferOn.everything => 'the whole bill',
    OfferOn.products => 'products',
    _ => listed,
  };
  String number(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
  return o.kind == OfferKind.percent
      ? '${number(o.value)}% off $what${o.maxOff > 0 ? ', up to ${formatInr(o.maxOff)}' : ''}'
      : '${formatInr(o.value)} off $what';
}

/// The conditions, shortest first: "Bills over ₹1,000 · New clients · Tue, Wed".
String offerTerms(Offer o) => [
      if (o.minBill > 0) 'Bills from ${formatInr(o.minBill)}',
      if (o.who != OfferFor.everyone) offerForLabel(o.who),
      if (o.weekdays.isNotEmpty) [for (final d in [...o.weekdays]..sort()) kWeekdayShort[d - 1]].join(', '),
      if (o.from != null && o.until != null)
        '${offerDayLabel(o.from!)} to ${offerDayLabel(o.until!)}'
      else if (o.until != null)
        'Until ${offerDayLabel(o.until!)}'
      else if (o.from != null)
        'From ${offerDayLabel(o.from!)}',
    ].join(' · ');
