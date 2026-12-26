import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/fuzzy_search.dart';
import '../../../data/models.dart';
import '../../../data/money.dart';
import '../../../data/service_menu.dart';
import '../../../theme.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/searchable_picker.dart';
import 'service_picker_page.dart' show AudienceChoice;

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

  /// Gents, Ladies, or null for both. [popular] is already that side's.
  final String? side;
  final ValueChanged<String?> onSide;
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

  /// A phone's whole bill in one line - Cash, UPI, Save - so the services stay
  /// in view. Null when the bill has more to say.
  final Widget? bar;
  final double total;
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
    required this.side,
    required this.onSide,
    required this.picked,
    required this.onService,
    required this.client,
    required this.lines,
    required this.products,
    required this.extras,
    required this.dock,
    required this.bar,
    required this.total,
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
  bool _open = false; // the whole bill, on a phone
  final _searchFocus = FocusNode();
  final _billScroll = ScrollController();

  @override
  void didUpdateWidget(SimpleTill old) {
    super.didUpdateWidget(old);
    if (widget.lines.isEmpty) _open = false; // the next bill starts small
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    _billScroll.dispose();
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
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark));
    return TillTile(
      key: Key('tillStaff_${e.id}'),
      picked: picked,
      onTap: () => widget.onStaff(e.id),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Row(
        children: [
          // Short of room, the tick takes the circle's place, so picking never
          // moves or cuts a name.
          if (picked && !widget.roomy)
            const SizedBox.square(dimension: 30, child: Center(child: TillTick()))
          else
            DsAvatar(e.name, size: 30),
          const SizedBox(width: 8),
          Expanded(child: name),
          if (picked && widget.roomy) const TillTick(),
        ],
      ),
    );
  }

  /// A phone's staff: equal tiles, four to a row, so eight people are two tidy
  /// rows and nobody is hidden off the side.
  Widget _staffGrid([String key = 'tillStaff']) => LayoutBuilder(builder: (context, box) {
        const gap = 8.0;
        final fit = ((box.maxWidth + gap) / (64 + gap)).floor().clamp(1, 8);
        final across = widget.staff.length < fit ? widget.staff.length : fit;
        final width = across == 0 ? 0.0 : (box.maxWidth - gap * (across - 1)) / across - 0.01;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final e in widget.staff) SizedBox(width: width.clamp(0, 180), child: _staffFace(e, key)),
        ]);
      });

  Widget _staffFace(EmployeeProfile e, String key) {
    final picked = e.id == widget.staffId;
    final words = e.name.trim().split(RegExp(r'\s+'));
    // The first name is enough, unless two people share it.
    final shared = widget.staff.any((o) =>
        o.id != e.id && o.name.trim().split(RegExp(r'\s+')).first.toLowerCase() == words.first.toLowerCase());
    return Semantics(
      label: e.name,
      child: TillTile(
        key: Key('${key}_${e.id}'),
        picked: picked,
        onTap: () => widget.onStaff(e.id),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: ExcludeSemantics(
          child: Column(children: [
            SizedBox.square(
              dimension: 34,
              child: Stack(clipBehavior: Clip.none, children: [
                DsAvatar(e.name, size: 34),
                if (picked) const Positioned(right: -7, bottom: -4, child: TillTick()),
              ]),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(shared ? e.name : words.first,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
            ),
          ]),
        ),
      ),
    );
  }

  /// On a phone the picture lines up along the top of a row and the price along
  /// the foot, however long the names between them are.
  Widget _phoneTile(SalonService s) {
    final picked = widget.picked.contains(s.id);
    // Once a side is picked every tile is that side's.
    final side = s.audience == null || widget.side != null ? null : serviceAudienceLabel(s.audience);
    // "₹2,900 - ₹3,900" only fits when shrunk; tapping lists every price.
    final price = servicePriceLabel(s).split(' - ');
    return TillTile(
      key: Key('till_${s.id}'),
      picked: picked,
      onTap: () => widget.onService(s),
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
      child: Stack(
        children: [
          Positioned.fill(
            child: Column(children: [
              Icon(serviceIcon(s), size: 24, color: AppTheme.primaryBlue),
              const SizedBox(height: 4),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Flexible(
                    child: Text(widget.nameOf(s),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                  ),
                  if (side != null) Text(side, style: const TextStyle(fontSize: 12, height: 1.2, color: AppTheme.textMuted)),
                ]),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(price.length > 1 ? '${price.first}+' : price.first,
                    style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue)),
              ),
            ]),
          ),
          if (picked) const Positioned(top: 0, right: 0, child: TillTick()),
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
            hintText: widget.wide ? 'Search service' : 'Search',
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
    final counts = {for (final g in groups) g.name: g.services.length, _all: groups.fold(0, (n, g) => n + g.services.length)};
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
    final side = widget.side;
    // A service marked for nobody in particular is on both sides.
    final menu = side == null ? widget.menu : widget.menu.where((s) => audiencesOverlap(s.audience, side)).toList();
    final groups = groupServices(menu);
    // A short menu is all in view already, so there is nothing to pick from.
    final short = menu.length <= 12;
    var category = short || _category == _all || groups.any((g) => g.name == _category) ? _category : null;
    if (short) {
      category = _all;
    } else if (category == null && widget.popular.isEmpty) {
      category = groups.first.name; // no bills yet to be popular on
    }
    final popular = typed.isEmpty && category == null;
    final list = typed.isNotEmpty
        ? forgivingSearch(_sorted(menu), typed,
            (s) => [s.name, s.categoryName ?? '', if (s.audience != null) serviceAudienceLabel(s.audience)])
        : popular
            ? widget.popular
            : _sorted(category == _all ? menu : groups.firstWhere((g) => g.name == category).services);
    final popularChip = DsFilterChip(
      label: 'Popular',
      selected: popular,
      onTap: () => setState(() => _category = null),
    );
    final categoryChip = Builder(
      builder: (chip) => DsFilterChip(
        key: const Key('tillCategory'),
        label: category ?? 'More services',
        icon: PhosphorIconsBold.caretDown,
        selected: !popular,
        onTap: () => _pickCategory(chip, groups),
      ),
    );
    final sortChip = DsFilterChip(
      key: const Key('tillSort'),
      label: _sort.label,
      icon: PhosphorIconsBold.arrowsDownUp,
      selected: false,
      onTap: () => setState(() => _sort = _Sort.values[(_sort.index + 1) % _Sort.values.length]),
    );
    final sideChoice = AudienceChoice(
      key: const Key('tillSide'),
      value: side,
      options: const [(null, 'All'), (kAudienceGents, 'Gents'), (kAudienceLadies, 'Ladies')],
      onChanged: widget.onSide,
    );
    final sided = widget.menu.any((s) => s.audience != null);
    final whole = short || typed.isNotEmpty; // nothing to pick a category from
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: widget.wide ? [
              _searchBox(),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!whole) ...[if (widget.popular.isNotEmpty) popularChip, categoryChip],
                  // The popular ones stay in their own order, most billed first.
                  if (!popular) sortChip,
                  if (sided) SizedBox(width: 240, child: sideChoice),
                ],
              ),
            ] : [
              Row(spacing: 8, children: [
                Expanded(child: _searchBox()),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: whole ? sortChip : categoryChip,
                ),
              ]),
              if (sided) sideChoice,
              if (!whole && !popular)
                Row(spacing: 8, children: [if (widget.popular.isNotEmpty) popularChip, sortChip]),
            ],
          ),
        ),
      ),
      if (list.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              typed.isNotEmpty
                  ? 'No ${side == null ? '' : '${serviceAudienceLabel(side)} '}service matches "$typed"'
                  : side == null
                      ? 'No services yet. Add them in Menu › Services.'
                      : 'No ${serviceAudienceLabel(side)} services yet. Add them in Menu › Services.',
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
              mainAxisExtent: widget.wide ? 138 : 124, // a two-line name with Gents or Ladies under it
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: list.length,
            itemBuilder: (_, i) => widget.wide ? _serviceTile(list[i]) : _phoneTile(list[i]),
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
    // [room] is the height it may take; null on a page that scrolls as one.
    Widget foot(bool open, double? room) {
      final below = 12 + MediaQuery.paddingOf(context).bottom;
      final inside = room == null ? double.infinity : (room - 48 - below).clamp(0.0, double.infinity);
      return Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppTheme.borderSubtle)),
            ),
            padding: EdgeInsets.fromLTRB(16, 4, 16, below),
            child: Center(
              heightFactor: 1, // only as tall as the bill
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
                            Expanded(
                              child: Row(children: [
                                Flexible(child: Text('On the bill ($count)', maxLines: 1, overflow: TextOverflow.ellipsis, style: _title)),
                                const SizedBox(width: 6),
                                Icon(open ? PhosphorIconsBold.caretDown : PhosphorIconsBold.caretUp,
                                    size: 14, color: AppTheme.slateMedium),
                              ]),
                            ),
                            if (!open && widget.bar != null)
                              Text(formatInr(widget.total),
                                  key: const Key('tillBarTotal'), style: _title.copyWith(fontSize: 18)),
                          ]),
                        ),
                      ),
                    ),
                    _clear,
                  ]),
                  // Every line from the first; a long bill scrolls here, above
                  // the total and Save, which stay put.
                  if (open)
                    Flexible(
                      // Always drawn when there is more, or lines below look lost.
                      child: Scrollbar(
                        controller: _billScroll,
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                        key: const Key('tillBill'),
                        controller: _billScroll,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // The page's own tiles are behind the open bill.
                            if (widget.staffId == null) ...[
                              const Text('Who did it?', style: TextStyle(fontSize: 14, color: AppTheme.slateMedium)),
                              const SizedBox(height: 8),
                              _staffGrid('billStaff'),
                              const SizedBox(height: 8),
                            ],
                            ...widget.lines,
                            widget.extras,
                          ],
                        ),
                      )),
                    ),
                  if (open) const Divider(height: 16, color: AppTheme.borderSubtle),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: open ? inside * (keyboard > 0 ? 0.5 : 0.7) : inside),
                    child: SingleChildScrollView(reverse: true, child: (open ? null : widget.bar) ?? widget.dock),
                  ),
                ],
              ),
            )),
          );
    }

    return LayoutBuilder(
      builder: (context, box) {
        // A phone on its side has no room to keep the bill in view.
        // The keyboard's height is added back: moving the bill while someone
        // types a discount in it would close the keyboard.
        final height = box.maxHeight + keyboard;
        final pinned = height >= 400;
        final bill = count == 0 ? null : foot(_open, pinned ? box.maxHeight : null);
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
                          _staffGrid(),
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
                constraints: BoxConstraints(maxHeight: box.maxHeight),
                child: bill,
              ),
          ],
        );
      },
    );
  }
}
