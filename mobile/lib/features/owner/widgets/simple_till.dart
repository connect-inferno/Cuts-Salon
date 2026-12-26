import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/fuzzy_search.dart';
import '../../../data/models.dart';
import '../../../data/service_menu.dart';
import '../../../theme.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/searchable_picker.dart';

/// A picture for a service, from its name or else its category.
IconData serviceIcon(SalonService s) {
  for (final text in [s.name, s.categoryName ?? '']) {
    final t = text.toLowerCase();
    bool any(List<String> words) => words.any(t.contains);
    if (any(['beard', 'shav', 'moustache'])) return PhosphorIconsRegular.smiley;
    if (any(['colour', 'color', 'highlight', 'balayage', 'root'])) return PhosphorIconsRegular.paintBrush;
    if (any(['brow', 'lash'])) return PhosphorIconsRegular.eye;
    if (any(['wax', 'thread'])) return PhosphorIconsRegular.feather;
    if (any(['pedi', 'foot'])) return PhosphorIconsRegular.footprints;
    if (any(['mani', 'nail', 'massage'])) return PhosphorIconsRegular.hand;
    if (any(['facial', 'clean', 'tan', 'bleach', 'face'])) return PhosphorIconsRegular.flower;
    if (any(['makeup', 'make up', 'bridal', 'groom'])) return PhosphorIconsRegular.crown;
    if (any(['spa', 'wash', 'shampoo', 'keratin', 'smooth', 'botox', 'treatment'])) return PhosphorIconsRegular.drop;
    if (any(['blow', 'styl', 'iron', 'curl', 'straight'])) return PhosphorIconsRegular.hairDryer;
    if (any(['cut', 'trim'])) return PhosphorIconsRegular.scissors;
  }
  return PhosphorIconsRegular.scissors;
}

/// A big button that is either picked (blue, with a tick) or not.
class TillTile extends StatelessWidget {
  final bool picked;
  final VoidCallback onTap;
  final EdgeInsets padding;
  final Widget child;

  const TillTile({
    super.key,
    required this.picked,
    required this.onTap,
    required this.child,
    this.padding = const EdgeInsets.all(8),
  });

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: picked,
        child: DsPressable(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: picked ? AppTheme.primaryLight : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: picked ? AppTheme.primaryBlue : AppTheme.borderSubtle, width: 1.5),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
            ),
          ),
        ),
      );
}

class TillTick extends StatelessWidget {
  const TillTick({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 20,
        height: 20,
        decoration: const BoxDecoration(color: AppTheme.primaryBlue, shape: BoxShape.circle),
        child: const Icon(PhosphorIconsBold.check, size: 12, color: Colors.white),
      );
}

const _title = TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark);

/// Basic's New Bill on one screen: who did it, the services as big buttons,
/// the bill. Side by side when [wide]; on a phone the bill waits at the foot.
/// Never the whole menu at once (150 services is a very long page): the popular
/// ones, or one category, or what was searched for.
/// It only shows and reports taps - OwnerBillingTab holds the bill and saves it.
class SimpleTill extends StatefulWidget {
  final bool wide, roomy;
  final List<EmployeeProfile> staff;
  final String? staffId;
  final ValueChanged<String> onStaff;
  final List<SalonService> menu, popular;
  final String Function(SalonService) nameOf;
  final Set<String> picked;
  final ValueChanged<SalonService> onService;

  /// The client's card, when this bill has or needs one.
  final Widget? client;
  final List<Widget> lines;

  /// Add products, when the salon sells any.
  final Widget? products;

  /// Under the lines: discount, split or later, a client.
  final Widget extras;
  final Widget dock;
  final VoidCallback onClear;

  const SimpleTill({
    super.key,
    required this.wide,
    required this.roomy,
    required this.staff,
    required this.staffId,
    required this.onStaff,
    required this.menu,
    required this.popular,
    required this.nameOf,
    required this.picked,
    required this.onService,
    required this.client,
    required this.lines,
    required this.products,
    required this.extras,
    required this.dock,
    required this.onClear,
  });

  @override
  State<SimpleTill> createState() => _SimpleTillState();
}

const _all = 'All services';

enum _Sort {
  az('A–Z'),
  za('Z–A'),
  low('Lowest price'),
  high('Highest price');

  final String label;
  const _Sort(this.label);
}

class _SimpleTillState extends State<SimpleTill> {
  final _search = TextEditingController();
  _Sort _sort = _Sort.az;
  String? _category; // null = the popular ones
  bool? _open; // the bill's lines, on a phone; null = open if there is room
  final _searchFocus = FocusNode();

  @override
  void dispose() {
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  List<SalonService> _sorted(List<SalonService> list) {
    int name(SalonService a, SalonService b) =>
        widget.nameOf(a).toLowerCase().compareTo(widget.nameOf(b).toLowerCase());
    int price(SalonService a, SalonService b) => a.price == b.price ? name(a, b) : a.price.compareTo(b.price);
    return [...list]..sort(switch (_sort) {
        _Sort.az => name,
        _Sort.za => (a, b) => name(b, a),
        _Sort.low => price,
        _Sort.high => (a, b) => price(b, a),
      });
  }

  Widget _staffTile(EmployeeProfile e) {
    final picked = e.id == widget.staffId;
    final name = Text(e.name,
        maxLines: widget.wide ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark));
    return TillTile(
      key: Key('tillStaff_${e.id}'),
      picked: picked,
      onTap: () => widget.onStaff(e.id),
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: widget.wide ? 12 : 8),
      child: Row(
        mainAxisSize: widget.wide ? MainAxisSize.max : MainAxisSize.min,
        children: [
          // Short of room, the tick takes the circle's place, so picking never
          // moves or cuts a name.
          if (picked && !widget.roomy)
            const SizedBox.square(dimension: 30, child: Center(child: TillTick()))
          else
            DsAvatar(e.name, size: 30),
          const SizedBox(width: 8),
          widget.wide
              ? Expanded(child: name)
              : ConstrainedBox(constraints: const BoxConstraints(maxWidth: 180), child: name),
          if (picked && widget.roomy) const TillTick(),
        ],
      ),
    );
  }

  Widget _serviceTile(SalonService s) {
    final picked = widget.picked.contains(s.id);
    // Names repeat on the two sides of a menu, so say which one it is.
    final side = s.audience == null ? null : serviceAudienceLabel(s.audience);
    return TillTile(
      key: Key('till_${s.id}'),
      picked: picked,
      onTap: () => widget.onService(s),
      child: Stack(
        children: [
          Positioned.fill(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(serviceIcon(s), size: 26, color: AppTheme.primaryBlue),
                const SizedBox(height: 6),
                Flexible(
                  child: Text(widget.nameOf(s),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                ),
                const SizedBox(height: 3),
                FittedBox(
                  child: Text(servicePriceLabel(s),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue)),
                ),
                if (side != null) Text(side, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
              ],
            ),
          ),
          if (picked) const Positioned(top: 0, right: 0, child: TillTick()),
        ],
      ),
    );
  }

  Widget _searchBox() => SizedBox(
        height: 44,
        child: TextField(
          key: const Key('tillSearch'),
          controller: _search,
          focusNode: _searchFocus,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search service',
            prefixIcon: const Icon(PhosphorIconsRegular.magnifyingGlass, size: 18),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(PhosphorIconsRegular.x, size: 16),
                    onPressed: () => setState(_search.clear),
                  ),
          ),
        ),
      );

  Future<void> _pickCategory(BuildContext chip, List<ServiceGroup> groups) async {
    final counts = {for (final g in groups) g.name: g.services.length, _all: widget.menu.length};
    final picked = await showSearchablePicker<String>(
      context: context,
      anchor: chip,
      title: 'Which services?',
      items: [...groups.map((g) => g.name), _all],
      labelOf: (name) => name,
      subtitleOf: (name) => '${counts[name]} service${counts[name] == 1 ? '' : 's'}',
      selected: _category,
      searchHint: 'Search categories',
    );
    if (picked != null && mounted) setState(() => _category = picked);
  }

  List<Widget> _services() {
    final typed = _search.text.trim();
    final groups = groupServices(widget.menu);
    // A short menu is all in view already, so there is nothing to pick from.
    final short = widget.menu.length <= 12;
    var category = short || _category == _all || groups.any((g) => g.name == _category) ? _category : null;
    if (short) {
      category = _all;
    } else if (category == null && widget.popular.isEmpty) {
      category = groups.first.name; // no bills yet to be popular on
    }
    final popular = typed.isEmpty && category == null;
    final list = typed.isNotEmpty
        ? forgivingSearch(_sorted(widget.menu), typed,
            (s) => [s.name, s.categoryName ?? '', if (s.audience != null) serviceAudienceLabel(s.audience)])
        : popular
            ? widget.popular
            : _sorted(category == _all ? widget.menu : groups.firstWhere((g) => g.name == category).services);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              _searchBox(),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!short && typed.isEmpty) ...[
                    if (widget.popular.isNotEmpty)
                      DsFilterChip(
                        label: 'Popular',
                        selected: popular,
                        onTap: () => setState(() => _category = null),
                      ),
                    Builder(
                      builder: (chip) => DsFilterChip(
                        key: const Key('tillCategory'),
                        label: category ?? 'More services',
                        icon: PhosphorIconsBold.caretDown,
                        selected: !popular,
                        onTap: () => _pickCategory(chip, groups),
                      ),
                    ),
                  ],
                  // The popular ones stay in their own order, most billed first.
                  if (!popular)
                    DsFilterChip(
                      key: const Key('tillSort'),
                      label: _sort.label,
                      icon: PhosphorIconsBold.arrowsDownUp,
                      selected: false,
                      onTap: () => setState(() => _sort = _Sort.values[(_sort.index + 1) % _Sort.values.length]),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      if (list.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              typed.isEmpty ? 'No services yet. Add them in Menu › Services.' : 'No service matches "$typed"',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: AppTheme.textMuted),
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: widget.roomy ? 180 : 150,
              mainAxisExtent: 138, // a two-line name with Gents or Ladies under it
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: list.length,
            itemBuilder: (_, i) => _serviceTile(list[i]),
          ),
        ),
    ];
  }

  Widget get _clear =>
      TextButton(key: const Key('clearBill'), onPressed: widget.onClear, child: const Text('Clear'));

  @override
  Widget build(BuildContext context) => widget.wide ? _sideBySide() : _phone();

  Widget _sideBySide() {
    const line = VerticalDivider(width: 1, thickness: 1, color: AppTheme.borderSubtle);
    final count = widget.lines.length;
    // The bottom menu floats over the page where there is no side menu.
    final foot = MediaQuery.paddingOf(context).bottom;
    return ColoredBox(
      color: Colors.white,
      child: LayoutBuilder(
        builder: (context, box) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: widget.roomy ? 220 : 156,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text('Who did it?', style: _title),
                  const SizedBox(height: 12),
                  for (final e in widget.staff) Padding(padding: const EdgeInsets.only(bottom: 10), child: _staffTile(e)),
                ],
              ),
            ),
            line,
            Expanded(
              child: CustomScrollView(slivers: [..._services(), SliverToBoxAdapter(child: SizedBox(height: foot))]),
            ),
            line,
            SizedBox(
              width: widget.roomy ? 360 : 280,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + foot),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ListView(
                        children: [
                          if (widget.client != null) ...[widget.client!, const SizedBox(height: 14)],
                          SizedBox(
                            height: 44,
                            child: Row(children: [
                              Expanded(child: Text('On the bill${count == 0 ? '' : ' ($count)'}', style: _title)),
                              if (count > 0) _clear,
                            ]),
                          ),
                          if (count == 0)
                            const Text('Tap a service to add it', style: TextStyle(fontSize: 14, color: AppTheme.textMuted))
                          else
                            ...widget.lines,
                          if (widget.products != null) Align(alignment: Alignment.centerLeft, child: widget.products),
                          if (count > 0) widget.extras,
                        ],
                      ),
                    ),
                    const Divider(height: 24, color: AppTheme.borderSubtle),
                    // Gives way in a very short window.
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: box.maxHeight * 0.7),
                      child: SingleChildScrollView(child: widget.dock),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _phone() {
    final count = widget.lines.length;
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    Widget foot(bool open) => Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppTheme.borderSubtle)),
            ),
            padding: EdgeInsets.fromLTRB(16, 4, 16, 12 + MediaQuery.paddingOf(context).bottom),
            alignment: Alignment.center,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                      child: InkWell(
                        key: const Key('tillLines'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _open = !open),
                        child: SizedBox(
                          height: 44,
                          child: Row(children: [
                            Flexible(child: Text('On the bill ($count)', maxLines: 1, overflow: TextOverflow.ellipsis, style: _title)),
                            const SizedBox(width: 6),
                            Icon(open ? PhosphorIconsBold.caretDown : PhosphorIconsBold.caretUp,
                                size: 14, color: AppTheme.slateMedium),
                          ]),
                        ),
                      ),
                    ),
                    _clear,
                  ]),
                  // From the bottom up, so Save stays in view and a long bill
                  // scrolls behind it.
                  Flexible(
                    child: SingleChildScrollView(
                      reverse: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [if (open) ...[...widget.lines, widget.extras], widget.dock],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
    return LayoutBuilder(
      builder: (context, box) {
        // A phone on its side has no room to keep the bill in view.
        // The keyboard's height is added back: moving the bill while someone
        // types a discount in it would close the keyboard.
        final height = box.maxHeight + keyboard;
        final pinned = height >= 400;
        final bill = count == 0 ? null : foot(_open ?? height >= 560);
        return Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.client != null) ...[const SizedBox(height: 8), widget.client!],
                          SizedBox(
                            height: 44,
                            child: Row(children: [
                              const Expanded(child: Text('Who did it?', style: _title)),
                              if (widget.products != null) widget.products!,
                            ]),
                          ),
                          Wrap(spacing: 8, runSpacing: 8, children: [for (final e in widget.staff) _staffTile(e)]),
                        ],
                      ),
                    ),
                  ),
                  ..._services(),
                  if (!pinned && bill != null) SliverToBoxAdapter(child: bill),
                  if (bill == null) SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom)),
                ],
              ),
            ),
            // Out of the way while searching.
            if (pinned && bill != null && !(keyboard > 0 && _searchFocus.hasFocus))
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * (keyboard > 0 ? 1 : 0.65)),
                child: bill,
              ),
          ],
        );
      },
    );
  }
}
