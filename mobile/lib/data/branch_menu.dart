// Branch-wise service menus: a service may be offered at only some branches
// (SalonService.branchIds, empty = all) and cost a different price at one
// (SalonService.branchPrices). Everything that shows or bills a service for a
// branch goes through servicesAt, so New Bill, the picker, Popular and
// createBill can't disagree.
import 'models.dart';
import 'money.dart';

/// Whether [branchId]'s menu has [s]. No branch chosen yet = everything.
bool offeredAt(SalonService s, String? branchId) =>
    branchId == null || s.branchIds.isEmpty || s.branchIds.contains(branchId);

/// What [s] costs at [branchId]: its own price there, or the usual one.
double priceAt(SalonService s, String? branchId) => s.branchPrices[branchId] ?? s.price;

/// One branch's menu: only what it offers, each at that branch's price.
List<SalonService> servicesAt(List<SalonService> all, String? branchId) => [
      for (final s in all)
        if (offeredAt(s, branchId)) priceAt(s, branchId) == s.price ? s : s.copyWith(price: priceAt(s, branchId)),
    ];

/// [s]'s branches after turning [branchId] on or off on the Services page
/// ([allBranchIds] in branch order). Every branch saves as "all" (empty), so
/// a branch opened later gets it too. Turning off its only branch is the
/// caller's job to refuse - that's removing it from the menu.
List<String> branchIdsWith(SalonService s, String branchId, List<String> allBranchIds, {required bool offered}) {
  final now = {...(s.branchIds.isEmpty ? allBranchIds : s.branchIds)};
  offered ? now.add(branchId) : now.remove(branchId);
  if (allBranchIds.every(now.contains)) return const [];
  return [for (final id in allBranchIds) if (now.contains(id)) id];
}

/// [s]'s branch prices with [branchId] at [price]; the usual price, or null,
/// clears it.
Map<String, double> branchPricesWith(SalonService s, String branchId, double? price) => {
      for (final e in s.branchPrices.entries) if (e.key != branchId) e.key: e.value,
      if (price != null && price != s.price) branchId: price,
    };

/// Whether [branchId] is the only branch [s] is offered at.
bool onlyAt(SalonService s, String branchId) => s.branchIds.length == 1 && s.branchIds.single == branchId;

/// The Services page's note on a branch-wise service, e.g. "Only at Main
/// Branch • ₹300 at cuts 2"; empty for one offered everywhere at one price.
String branchNote(SalonService s, List<Branch> branches) {
  String name(String id) => branches.where((b) => b.id == id).firstOrNull?.name ?? 'a removed branch';
  return [
    if (s.branchIds.isNotEmpty) 'Only at ${s.branchIds.map(name).join(', ')}',
    for (final e in s.branchPrices.entries)
      if (offeredAt(s, e.key)) '${formatInr(e.value)} at ${name(e.key)}',
  ].join(' • ');
}
