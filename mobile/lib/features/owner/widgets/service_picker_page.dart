import 'package:flutter/material.dart';
import '../../../widgets/app_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../../data/fuzzy_search.dart';
import '../../../data/money.dart';
import '../../../data/service_menu.dart';
import '../../../data/branch_menu.dart';
import '../../../theme.dart';
import '../../../widgets/app_page_header.dart';
import '../../../widgets/ds.dart';
import '../../auth/auth_provider.dart';
import 'owner_billing_inventory_expenses_tab.dart' show showAddServiceDialog;

const String _popular = '__popular';
const String _products = '__products';

/// Gents / Ladies / both as one segmented row. [options] pairs each stored
/// value with its label: the pick screen calls null "All", the forms "Both".
class AudienceChoice extends StatelessWidget {
  final String? value;
  final List<(String?, String)> options;
  final ValueChanged<String?> onChanged;

  const AudienceChoice({super.key, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppTheme.bgMuted, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          for (final (option, label) in options)
            Expanded(
              child: Semantics(
                selected: option == value,
                button: true,
                child: InkWell(
                  onTap: () => onChanged(option),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: option == value ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: option == value ? AppTheme.cardShadow : null,
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: option == value ? FontWeight.w600 : FontWeight.w500,
                        color: option == value ? AppTheme.slateDark : AppTheme.slateMedium,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class MenuRailEntry {
  final String id;
  final String label;
  /// Shown as a small badge when above zero.
  final int count;
  /// The badge is a warning (low stock), not a tally of what's been picked.
  final bool warning;

  const MenuRailEntry(this.id, this.label, {this.count = 0, this.warning = false});
}

/// The list of categories down the left of the Add services and Services
/// screens. The same on both, so finding something works the same way.
class MenuRail extends StatelessWidget {
  final List<MenuRailEntry> entries;
  final String selected;
  final ValueChanged<String> onSelected;

  const MenuRail({super.key, required this.entries, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppTheme.bgSurface,
      child: ListView.builder(
        padding: EdgeInsets.zero,
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final entry = entries[i];
          final isSelected = entry.id == selected;
          return Semantics(
            selected: isSelected,
            button: true,
            child: InkWell(
              onTap: () => onSelected(entry.id),
              child: Container(
                constraints: const BoxConstraints(minHeight: 50),
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: isSelected ? Colors.white : null,
                  border: Border(
                    left: BorderSide(color: isSelected ? AppTheme.primaryBlue : Colors.transparent, width: 3),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.label,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.25,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected ? AppTheme.primaryBlue : AppTheme.slateMedium,
                        ),
                      ),
                    ),
                    if (entry.count > 0)
                      Container(
                        margin: const EdgeInsets.only(left: 4),
                        constraints: const BoxConstraints(minWidth: 18),
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: entry.warning ? AppTheme.accentAmber : AppTheme.primaryBlue,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${entry.count}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Settles a price-varies service's price for this bill: one of its usual
/// prices, or any amount typed. Null means they backed out.
Future<double?> askServicePrice(BuildContext context, SalonService svc) {
  final controller = TextEditingController();
  var tried = false;
  return showAppDialog<double>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) {
      void done() {
        final value = double.tryParse(controller.text.trim()) ?? 0;
        if (value > 0) return Navigator.pop(ctx, value);
        setDialogState(() => tried = true);
      }

      return AppDialog(
        // With its category: "O3+" alone doesn't say which O3+.
        title: svc.categoryName == null ? svc.name : '${svc.name} (${svc.categoryName})',
        subtitle: svc.priceOptions.isEmpty ? 'Type the price for this client' : 'Pick a price, or type one',
        actions: AppDialogActions(submitLabel: 'Add', onSubmit: done),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, option) in svc.priceOptions.indexed)
              Builder(builder: (_) {
                final name = i < svc.priceNames.length ? svc.priceNames[i] : '';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(name.isEmpty ? formatInr(option) : name),
                  trailing: name.isEmpty ? null : Text(formatInr(option), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  shape: const Border(bottom: BorderSide(color: AppTheme.borderSubtle)),
                  onTap: () => Navigator.pop(ctx, option),
                );
              }),
            if (svc.priceOptions.isNotEmpty) const SizedBox(height: 14),
            TextField(
              controller: controller,
              autofocus: svc.priceOptions.isEmpty,
              keyboardType: TextInputType.number,
              onSubmitted: (_) => done(),
              decoration: appDialogFieldDecoration(
                label: svc.priceOptions.isEmpty ? 'Price (₹)' : 'Other price (₹)',
                error: tried ? 'Type a price' : null,
              ),
            ),
          ],
        ),
      );
    }),
  );
}

/// Where a bill's services are picked: categories down the left, one
/// category's services on the right, like the food and grocery apps staff
/// already use. New Bill stays one short screen because the menu lives here.
///
/// It edits New Bill's own collections and calls [onChanged], so leaving by
/// Done or by the back arrow both keep what was picked.
class ServicePickerPage extends ConsumerStatefulWidget {
  final String? clientName;
  final String? audience;
  final ValueChanged<String?> onAudienceChanged;
  final Set<String> services;
  final Map<String, double> prices;
  final Map<String, int> products;
  final VoidCallback onChanged;
  /// New Bill's "Add products": the salon's products with their stock and a
  /// quantity each, instead of the service menu. They used to share this
  /// screen as one more category, easy to miss.
  final bool productsOnly;
  /// The bill's branch: only its services, at its prices (data/branch_menu.dart).
  final String? branchId;
  /// On a laptop the menu sits inside New Bill, as cards: no header, no Done.
  final bool embedded;
  /// Goes up each time New Bill's "Add products" is tapped beside the menu:
  /// shows the Products entry there instead of opening a page.
  final int productsAsked;

  const ServicePickerPage({
    this.embedded = false,
    this.productsAsked = 0,
    this.productsOnly = false,
    this.branchId,
    super.key,
    required this.clientName,
    required this.audience,
    required this.onAudienceChanged,
    required this.services,
    required this.prices,
    required this.products,
    required this.onChanged,
  });

  @override
  ConsumerState<ServicePickerPage> createState() => _ServicePickerPageState();
}

class _ServicePickerPageState extends ConsumerState<ServicePickerPage> {
  final _search = TextEditingController();
  late String? _audience = widget.audience;
  String? _entry;

  // Inside New Bill it stays open, so it follows the client's side.
  @override
  void didUpdateWidget(ServicePickerPage old) {
    super.didUpdateWidget(old);
    if (widget.audience != old.audience) _audience = widget.audience;
    if (widget.productsAsked != old.productsAsked) {
      _entry = _products;
      _search.clear();
    }
    // The bill was saved or cleared: the next client starts on the whole menu.
    if (widget.clientName == null && old.clientName != null) {
      _entry = null;
      _search.clear();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _changed() {
    setState(() {});
    widget.onChanged();
  }

  Future<void> _toggle(SalonService svc) async {
    if (widget.services.contains(svc.id)) {
      widget.services.remove(svc.id);
      widget.prices.remove(svc.id);
    } else {
      if (svc.priceVaries) {
        final price = await askServicePrice(context, svc);
        if (price == null || !mounted) return;
        widget.prices[svc.id] = price;
      }
      widget.services.add(svc.id);
    }
    _changed();
  }

  void _setQuantity(InventoryItem item, int quantity) {
    if (quantity <= 0) {
      widget.products.remove(item.id);
    } else {
      widget.products[item.id] = quantity;
    }
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appDataProvider).valueOrNull;
    if (state == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final query = _search.text.trim().toLowerCase();
    final shown = servicesAt(state.services, widget.branchId).where((s) => audiencesOverlap(s.audience, _audience)).toList();
    final groups = groupServices(shown);
    final popular = popularServices(state.bills, shown);

    // On a phone products have their own page (productsOnly); beside the bill
    // they are one more entry, up top where a long menu can't hide it.
    final shelf = widget.embedded ? productsAt(state.inventory, widget.branchId) : const <InventoryItem>[];
    final entries = [
      if (popular.isNotEmpty) _popular,
      if (shelf.isNotEmpty) _products,
      for (final g in groups) g.name,
    ];
    final opening = entries.where((e) => e != _products).firstOrNull ?? entries.firstOrNull;
    final current = entries.contains(_entry) ? _entry : opening;

    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppTheme.borderSubtle),
    );

    // Only the owner adds to the menu (rules refuse the front desk).
    final canAddService = !widget.productsOnly && !ref.watch(authControllerProvider).isReceptionist;
    void addService() => showAddServiceDialog(context, ref, audience: _audience);
    final audience = AudienceChoice(
      value: _audience,
      options: const [(null, 'All'), (kAudienceGents, 'Gents'), (kAudienceLadies, 'Ladies')],
      onChanged: (audience) {
        setState(() => _audience = audience);
        widget.onAudienceChanged(audience);
      },
    );
    final search = TextField(
      controller: _search,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.productsOnly
            ? 'Search products'
            : shelf.isEmpty
                ? 'Search services'
                : 'Search services and products',
        hintStyle: const TextStyle(fontSize: 14, color: AppTheme.slateLight),
        filled: widget.productsOnly,
        fillColor: widget.productsOnly ? Colors.white : null,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: const Icon(PhosphorIconsRegular.magnifyingGlass, size: 18, color: AppTheme.slateLight),
        border: widget.productsOnly ? border : null,
        enabledBorder: widget.productsOnly ? border : null,
        focusedBorder: widget.productsOnly
            ? border.copyWith(borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5))
            : null,
        suffixIcon: query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(PhosphorIconsRegular.x, size: 16),
                onPressed: () => setState(_search.clear),
              ),
      ),
    );
    final newButton = TextButton.icon(
      onPressed: addService,
      icon: const Icon(PhosphorIconsBold.plus, size: 13),
      label: const Text('New'),
    );
    // [narrow]: beside the bill on a tablet, too tight for one row of controls.
    Widget menu({required bool narrow}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
    Padding(
      padding: widget.productsOnly
          ? const EdgeInsets.fromLTRB(16, 12, 16, 10)
          : const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: widget.embedded && !narrow
          ? Row(
              children: [
                SizedBox(width: 210, child: audience),
                const SizedBox(width: 10),
                Expanded(child: search),
                if (canAddService) newButton,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!widget.productsOnly) ...[
                  Row(children: [Expanded(child: audience), if (widget.embedded && canAddService) newButton]),
                  const SizedBox(height: 8),
                ],
                search,
              ],
            ),
    ),
    if (!widget.productsOnly) const Divider(height: 1, color: AppTheme.borderSubtle),
    Expanded(
      child: widget.productsOnly
          ? _buildProductList(state, query)
          : query.isNotEmpty
          ? _buildSearchResults(shelf, shown, query)
          : entries.isEmpty
              ? const _Empty('Nothing on this side of the menu yet.')
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: !narrow && MediaQuery.sizeOf(context).width >= 900 ? 180 : 116, // fits names on a laptop
                      child: MenuRail(
                        entries: _railEntries(entries, groups),
                        selected: current!,
                        onSelected: (entry) => setState(() => _entry = entry),
                      ),
                    ),
                    const VerticalDivider(width: 1, thickness: 1, color: AppTheme.borderSubtle),
                    Expanded(child: _buildList(state, current, groups, popular)),
                  ],
                ),
    ),
    if (!widget.embedded) _buildDock(state),
      ],
    );
    if (widget.embedded) {
      return Material(
        color: Colors.white,
        child: LayoutBuilder(builder: (context, c) => menu(narrow: c.maxWidth < 500)),
      );
    }

    return Scaffold(
      backgroundColor: widget.productsOnly ? AppTheme.bgSurface : Colors.white,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeader(
            title: widget.productsOnly ? 'Add products' : 'Add services',
            subtitle: widget.productsOnly ? null : widget.clientName,
            leading: AppPageLeading.back,
            actions: [
              if (canAddService)
                AppPageAction(
                  icon: PhosphorIconsBold.plus,
                  label: 'New',
                  tooltip: 'Add a new service to the menu',
                  onTap: addService,
                ),
            ],
          ),
          // On a laptop the rows were a screen wide, name at one edge and
          // price at the other; the header stays full width.
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: menu(narrow: false),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<MenuRailEntry> _railEntries(List<String> entries, List<ServiceGroup> groups) {
    int picked(String entry) {
      if (entry == _popular) return 0;
      if (entry == _products) return widget.products.length;
      return groups
          .firstWhere((g) => g.name == entry)
          .services
          .where((s) => widget.services.contains(s.id))
          .length;
    }

    return [
      for (final entry in entries)
        MenuRailEntry(
          entry,
          switch (entry) {
            _popular => 'Popular',
            _products => 'Products',
            _ => entry,
          },
          count: picked(entry),
        ),
    ];
  }

  Widget _buildList(AppData state, String current, List<ServiceGroup> groups, List<SalonService> popular) {
    if (current == _products) {
      return _grid([
        for (final item in _sorted(productsAt(state.inventory, widget.branchId))) _productTile(item),
      ]);
    }
    final isPopular = current == _popular;
    final services = isPopular ? popular : groups.firstWhere((g) => g.name == current).services;
    return _serviceList(services, showCategory: isPopular);
  }

  List<InventoryItem> _sorted(Iterable<InventoryItem> items) =>
      [...items]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  List<InventoryItem> _matching(List<InventoryItem> items, String query) =>
      forgivingSearch(items, query, (p) => [p.name, p.category]);

  Widget _buildSearchResults(List<InventoryItem> shelf, List<SalonService> shown, String query) {
    final products = _sorted(_matching(shelf, query));
    final services = forgivingSearch(shown, query, (s) => [s.name, s.categoryName ?? '']);
    if (services.isEmpty && products.isEmpty) {
      return _Empty('${shelf.isEmpty ? 'No service' : 'Nothing'} matches "${_search.text.trim()}"');
    }
    return _serviceList(services, showCategory: true, products: products);
  }

  Widget _grid(List<Widget> tiles) => GridView.extent(
        padding: const EdgeInsets.all(12),
        maxCrossAxisExtent: 190,
        mainAxisExtent: 108,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        children: tiles,
      );

  Widget _serviceList(List<SalonService> services,
          {required bool showCategory, List<InventoryItem> products = const []}) =>
      widget.embedded
      ? _grid([
          for (final svc in services) _serviceTile(svc, showCategory: showCategory),
          for (final item in products) _productTile(item),
        ])
      : ListView(
          padding: const EdgeInsets.only(bottom: 12),
          children: [for (final svc in services) _serviceRow(svc, showCategory: showCategory)],
        );

  String _detail(SalonService svc, bool showCategory) => [
        if (showCategory && svc.categoryName != null) svc.categoryName!,
        if (svc.audience != null && _audience == null) serviceAudienceLabel(svc.audience),
      ].join(' • ');

  String _price(SalonService svc) =>
      widget.prices.containsKey(svc.id) ? formatInr(widget.prices[svc.id]!) : servicePriceLabel(svc);

  /// A laptop card: one tap puts the service on the bill, another takes it off.
  Widget _serviceTile(SalonService svc, {required bool showCategory}) {
    final picked = widget.services.contains(svc.id);
    final detail = _detail(svc, showCategory);
    return Semantics(
      checked: picked,
      button: true,
      child: Material(
        color: picked ? AppTheme.primaryLight : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: picked ? AppTheme.primaryBlue : AppTheme.borderSubtle, width: picked ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('tile_${svc.id}'),
          onTap: () => _toggle(svc),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  svc.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, height: 1.25, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                  ),
                const Spacer(),
                Row(
                  children: [
                    Expanded(
                      // A long range shrinks rather than losing its top price.
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _price(svc),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.slateDark,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    if (picked) const Icon(PhosphorIconsFill.checkCircle, size: 18, color: AppTheme.primaryBlue),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// "Add products": every product A-Z with its stock and a quantity.
  Widget _buildProductList(AppData state, String query) {
    final shelf = productsAt(state.inventory, widget.branchId);
    final items = _sorted(_matching(shelf, query));
    if (shelf.isEmpty) return const _Empty('No products here yet.');
    if (items.isEmpty) return _Empty('No product matches "${_search.text.trim()}"');
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        DsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
                _productRow(items[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _serviceRow(SalonService svc, {required bool showCategory}) {
    final picked = widget.services.contains(svc.id);
    final detail = _detail(svc, showCategory);
    final price = _price(svc);

    return Semantics(
      checked: picked,
      button: true,
      child: InkWell(
        onTap: () => _toggle(svc),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppTheme.borderSubtle)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      svc.name,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      price,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.slateLight,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (detail.isNotEmpty)
                      Text(detail, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: picked ? AppTheme.primaryBlue : Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: picked ? AppTheme.primaryBlue : AppTheme.borderStrong, width: 1.5),
                ),
                child: picked ? const Icon(PhosphorIconsBold.check, size: 12, color: Colors.white) : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  (String, Color, Color) _stock(InventoryItem item) {
    final out = item.stockCount <= 0;
    final low = !out && item.isLowStock;

    final badgeBg = out
        ? AppTheme.accentRedBg
        : low
            ? AppTheme.accentAmberBg
            : AppTheme.bgMuted;
    final badgeFg = out
        ? AppTheme.accentRed
        : low
            ? AppTheme.accentAmber
            : AppTheme.slateMedium;
    final badgeLabel = out
        ? 'Out of stock'
        : low
            ? '${item.stockCount} left'
            : '${item.stockCount} in stock';
    return (badgeLabel, badgeBg, badgeFg);
  }

  /// - 2 + for a product already on the bill.
  Widget _quantityControl(InventoryItem item, int quantity) {
    Widget roundStep({
      required IconData icon,
      required String tip,
      required VoidCallback? onTap,
      required Color bg,
      required Color fg,
    }) =>
        Tooltip(
          message: tip,
          child: Material(
            color: bg,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                width: 28,
                height: 28,
                child: Icon(icon, size: 13, color: fg),
              ),
            ),
          ),
        );

    return Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: AppTheme.bgMuted,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  roundStep(
                    icon: PhosphorIconsBold.minus,
                    tip: 'Less',
                    onTap: () => _setQuantity(item, quantity - 1),
                    bg: Colors.white,
                    fg: AppTheme.slateDark,
                  ),
                  SizedBox(
                    width: 26,
                    child: Text(
                      '$quantity',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.slateDark,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  roundStep(
                    icon: PhosphorIconsBold.plus,
                    tip: 'More',
                    onTap: quantity >= item.stockCount ? null : () => _setQuantity(item, quantity + 1),
                    bg: quantity >= item.stockCount ? AppTheme.borderStrong : AppTheme.primaryBlue,
                    fg: Colors.white,
                  ),
                ],
              ),
            );
  }

  /// A product as a laptop card: tap to add one, then - and + on the card.
  Widget _productTile(InventoryItem item) {
    final quantity = widget.products[item.id] ?? 0;
    final (stockLabel, _, stockColor) = _stock(item);
    final canAdd = quantity < item.stockCount;
    return Semantics(
      button: true,
      child: Material(
        color: quantity > 0 ? AppTheme.primaryLight : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
              color: quantity > 0 ? AppTheme.primaryBlue : AppTheme.borderSubtle, width: quantity > 0 ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('tile_${item.id}'),
          onTap: canAdd ? () => _setQuantity(item, quantity + 1) : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: quantity > 0 ? 1 : 2, // the - and + need the height
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.25,
                    fontWeight: FontWeight.w500,
                    color: item.stockCount <= 0 ? AppTheme.textMuted : AppTheme.slateDark,
                  ),
                ),
                // Picked, the price moves up here: beside - and + a tablet's
                // card has no width for it.
                Text.rich(
                  TextSpan(children: [
                    if (quantity > 0)
                      TextSpan(
                        text: '${formatInr(item.price)}  ',
                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                      ),
                    TextSpan(text: stockLabel),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: stockColor),
                ),
                const Spacer(),
                if (quantity > 0)
                  Align(alignment: Alignment.centerRight, child: _quantityControl(item, quantity))
                else
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatInr(item.price),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.slateDark,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _productRow(InventoryItem item) {
    final quantity = widget.products[item.id] ?? 0;
    final out = item.stockCount <= 0;
    final (badgeLabel, badgeBg, badgeFg) = _stock(item);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: out ? AppTheme.textMuted : AppTheme.slateDark,
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      formatInr(item.price),
                      style: TextStyle(
                        fontSize: 14,
                        color: out ? AppTheme.textMuted : AppTheme.slateLight,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(99)),
                      child: Text(
                        badgeLabel,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: badgeFg),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (quantity == 0)
            Material(
              color: Colors.white,
              shape: StadiumBorder(
                side: BorderSide(color: out ? AppTheme.borderSubtle.withValues(alpha: 0.7) : AppTheme.borderStrong),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: out ? null : () => _setQuantity(item, 1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                  child: Text(
                    'Add',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: out ? AppTheme.textMuted : AppTheme.slateDark,
                    ),
                  ),
                ),
              ),
            )
          else
            _quantityControl(item, quantity),
        ],
      ),
    );
  }

  Widget _buildDock(AppData state) {
    final count = widget.productsOnly
        ? widget.products.values.fold<int>(0, (s, q) => s + q)
        : widget.services.length + widget.products.length;
    final label = widget.productsOnly
        ? (count == 0 ? 'Done' : 'Done · $count ${count == 1 ? 'item' : 'items'}')
        : (count == 0 ? 'Done' : 'Done · $count selected');
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppTheme.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: SizedBox(
            height: 50,
            child: ElevatedButton(
              key: const Key('pickerDone'),
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(label),
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String text;

  const _Empty(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
    );
  }
}
