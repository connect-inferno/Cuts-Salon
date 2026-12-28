import 'client_package.dart';
import 'models.dart';
import 'money.dart';

/// Who a service is for, as stored on services/{id}.audience. A service with
/// no audience is for both, which is also what every service saved before
/// this field existed reads as.
const String kAudienceGents = 'GENTS';
const String kAudienceLadies = 'LADIES';

String serviceAudienceLabel(String? audience) => switch (audience) {
      kAudienceGents => 'Gents',
      kAudienceLadies => 'Ladies',
      _ => 'Gents and Ladies',
    };

/// The tab a client's bill opens on. Clients with no gender on file keep
/// whichever tab is showing.
String? audienceForGender(String? gender) => switch ((gender ?? '').toUpperCase()) {
      'MALE' || 'M' => kAudienceGents,
      'FEMALE' || 'F' => kAudienceLadies,
      _ => null,
    };

/// True when two services could be offered to the same client.
bool audiencesOverlap(String? a, String? b) => a == null || b == null || a == b;

/// The category chips under the service form's Category box, matching what's
/// [typed] so far: only the ones this salon uses, most used first.
List<String> categorySuggestions(String typed, Iterable<SalonService> services, {int limit = 8}) {
  final uses = <String, int>{};
  for (final s in services) {
    final name = (s.categoryName ?? '').trim();
    if (name.isNotEmpty) uses[name] = (uses[name] ?? 0) + 1;
  }
  final q = typed.trim().toLowerCase();
  final matches = uses.keys.where((c) => c.toLowerCase().contains(q) && c.toLowerCase() != q).toList()
    ..sort((a, b) => uses[b]!.compareTo(uses[a]!));
  return matches.take(limit).toList();
}

class ServiceGroup {
  final String name;
  final List<SalonService> services;

  const ServiceGroup(this.name, this.services);
}

/// The heading for services with no category of their own.
const String kUncategorised = 'Other';

/// [services] under the salon's own categories, A-Z, with anything that has
/// no category last. By name inside each one, since Firestore hands them back
/// in no useful order.
List<ServiceGroup> groupServices(Iterable<SalonService> services) {
  final byName = <String, List<SalonService>>{};
  for (final s in services) {
    final name = (s.categoryName ?? '').trim();
    byName.putIfAbsent(name.isEmpty ? kUncategorised : name, () => []).add(s);
  }
  final names = byName.keys.toList()
    ..sort((a, b) {
      if (a == kUncategorised || b == kUncategorised) return a == b ? 0 : (a == kUncategorised ? 1 : -1);
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
  return [
    for (final name in names)
      ServiceGroup(name, byName[name]!..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()))),
  ];
}

/// The services billed most often in [bills], for the top of the pick screen.
/// Worked out from the bills sign-in already loaded, so it costs no read, and
/// a new salon simply has none yet.
///
/// Ranked on the bills up to yesterday: counting today's too, the buttons
/// swapped places between one bill and the next and got mis-tapped.
List<SalonService> popularServices(Iterable<Bill> bills, Iterable<SalonService> services, {int limit = 8}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final earlier = bills.where((b) => b.createdAt?.isBefore(today) ?? false);
  final settled = _mostBilled(earlier, services, limit);
  // A salon's first day has nothing earlier to go on.
  return settled.isEmpty ? _mostBilled(bills, services, limit) : settled;
}

List<SalonService> _mostBilled(Iterable<Bill> bills, Iterable<SalonService> services, int limit) {
  final counts = <String, int>{};
  for (final bill in bills) {
    for (final item in bill.items) {
      final id = item.serviceId;
      if (id != null) counts[id] = (counts[id] ?? 0) + item.quantity;
    }
  }
  return services.where((s) => counts.containsKey(s.id)).toList()
    ..sort((a, b) {
      final byCount = counts[b.id]!.compareTo(counts[a.id]!);
      return byCount != 0 ? byCount : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    })
    ..length = counts.keys.where((id) => services.any((s) => s.id == id)).length.clamp(0, limit);
}

/// New Bill's Popular row for a client on [side] (Gents / Ladies, or null
/// when their gender isn't on file), ranked by how often each is billed:
/// 1. that side's own menu - services tagged for it - so a ladies client
///    sees ladies work, the same list the Ladies tab shows;
/// 2. if none of those has been billed yet, untagged services billed to
///    clients of the same gender (a salon whose Haircut / Beard Trim carry
///    no tag still gets a row for men, and never shows them to ladies);
/// 3. no side: the salon's overall favourites.
List<SalonService> popularForSide(
  Iterable<Bill> bills,
  Iterable<SalonService> services,
  Iterable<Customer> customers,
  String? side,
) {
  if (side == null) return popularServices(bills, services);
  final tagged = popularServices(bills, services.where((s) => s.audience == side));
  if (tagged.isNotEmpty) return tagged;
  final sameSide = {for (final c in customers) if (audienceForGender(c.gender) == side) c.id};
  return popularServices(
    bills.where((b) => sameSide.contains(b.customerId)),
    services.where((s) => s.audience == null),
  );
}

/// The name a bill line and Reports show. The menu repeats names across
/// categories ("Regular" is a clean up, a manicure and a pedicure), so a
/// shared name carries its category or the invoice wouldn't say which it was.
///
/// With the [price] charged, it also says which of the service's named prices
/// that was: "Hair Colour - Shoulder length".
String billLineName(SalonService service, Iterable<SalonService> all, {double? price}) {
  final option = priceName(service, price);
  if (option != null) return '${billLineName(service, all)} - $option';
  final category = (service.categoryName ?? '').trim();
  // "Haircut (Haircut)" says nothing more.
  if (category.isEmpty || category.toLowerCase() == service.name.trim().toLowerCase()) return service.name;
  final shared = all.any((s) =>
      s.id != service.id &&
      s.name.toLowerCase() == service.name.toLowerCase() &&
      (s.categoryName ?? '').toLowerCase() != category.toLowerCase());
  return shared ? '${service.name} ($category)' : service.name;
}

/// A service's price as a list shows it. One that varies has no single price
/// to quote, so it says the range, or that it depends.
String servicePriceLabel(SalonService service) {
  if (!service.priceVaries) return formatInr(service.price);
  final options = service.priceOptions;
  if (options.isEmpty) return service.price > 0 ? 'From ${formatInr(service.price)}' : 'On consultation';
  if (options.length == 1) return formatInr(options.first);
  return '${formatInr(options.reduce((a, b) => a < b ? a : b))} - ${formatInr(options.reduce((a, b) => a > b ? a : b))}';
}

/// What [price] is called on this service ("Shoulder length"), or null: an
/// amount typed by hand, or two names at the same price (can't tell which).
String? priceName(SalonService service, double? price) {
  final names = [
    for (final (i, name) in service.priceNames.indexed)
      if (i < service.priceOptions.length && service.priceOptions[i] == price && name.isNotEmpty) name,
  ];
  return names.length == 1 ? names.single : null;
}

/// The service form's (name, price) rows as typed -> lowest price first.
/// Blank rows are left out; null if a row's price is missing or not a number.
({List<String> names, List<double> prices})? parsePriceRows(Iterable<(String, String)> typed) {
  final rows = <(String, double)>[];
  for (final (name, raw) in typed) {
    if (name.trim().isEmpty && raw.trim().isEmpty) continue;
    final price = double.tryParse(raw.replaceAll(',', '').trim()) ?? 0;
    if (price <= 0) return null;
    rows.add((name.trim(), price));
  }
  rows.sort((a, b) => a.$2.compareTo(b.$2));
  return (names: [for (final r in rows) r.$1], prices: [for (final r in rows) r.$2]);
}

/// The ready-made menu file for a salon, for salons that have one. Bundled
/// because a menu is owned by the salon that printed it, not shared.
const Map<String, String> kSalonMenuAssets = {
  'cuts-salon': 'assets/menus/cuts.json',
  'test-salon-ee06a': 'assets/menus/cuts.json',
  'instyle-salon': 'assets/menus/instyle.json',
};

class MenuEntry {
  final String category;
  final String name;
  final String? audience;
  final double price;
  final bool priceVaries;
  final List<double> priceOptions;

  const MenuEntry({
    required this.category,
    required this.name,
    required this.price,
    this.audience,
    this.priceVaries = false,
    this.priceOptions = const [],
  });

  factory MenuEntry.fromMap(Map<String, dynamic> m) => MenuEntry(
        category: m['category'] as String,
        name: m['name'] as String,
        audience: m['audience'] as String?,
        price: (m['price'] as num).toDouble(),
        priceVaries: m['priceVaries'] as bool? ?? false,
        priceOptions: [for (final o in m['priceOptions'] as List? ?? const []) (o as num).toDouble()],
      );
}

class SalonMenu {
  final List<MenuEntry> services;
  final List<PackagePlan> packagePlans;

  const SalonMenu({required this.services, this.packagePlans = const []});

  factory SalonMenu.fromMap(Map<String, dynamic> m) => SalonMenu(
        services: [for (final s in m['services'] as List) MenuEntry.fromMap(s as Map<String, dynamic>)],
        packagePlans: [
          for (final p in m['packagePlans'] as List? ?? const []) PackagePlan.fromMap(p as Map<String, dynamic>),
        ],
      );
}

/// The entries a salon doesn't have yet, by the same test the Add Service form
/// uses. Loading a menu twice therefore adds nothing the second time.
List<MenuEntry> menuEntriesToAdd(Iterable<MenuEntry> entries, Iterable<SalonService> existing) {
  bool same(MenuEntry e, SalonService s) =>
      s.name.toLowerCase() == e.name.toLowerCase() &&
      (s.categoryName ?? '').toLowerCase() == e.category.toLowerCase() &&
      audiencesOverlap(s.audience, e.audience);
  return [
    for (final e in entries)
      if (!existing.any((s) => same(e, s))) e,
  ];
}
