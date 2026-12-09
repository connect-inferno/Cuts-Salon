import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../theme.dart';

/// Opens a search-as-you-type bottom sheet over [items] and resolves with
/// the tapped item (or null if dismissed). Used in place of a plain
/// `DropdownButtonFormField` for lists that can grow large (customers,
/// employees) - a native dropdown forces scrolling through every record
/// with no way to filter, which gets unusable past a handful of entries
/// and is worse still on a small touchscreen.
/// [onCreate] adds a "create one" action to the sheet. It is awaited with the
/// sheet still open, so whatever it returns (a newly created record, or null
/// if the user backed out) becomes the picker's own result - the caller gets
/// the new item selected without having to search for what they just typed.
Future<T?> showSearchablePicker<T>({
  required BuildContext context,
  required String title,
  required List<T> items,
  required String Function(T) labelOf,
  String Function(T)? subtitleOf,
  Future<T?> Function(BuildContext)? onCreate,
  String createLabel = 'Add new',
  /// Replaces the plain "label or subtitle contains" test - the client
  /// picker passes customerMatchesQuery (data/client_search.dart).
  bool Function(T item, String query)? matches,
  String searchHint = 'Search...',
  /// The current choice, marked with a navy check.
  T? selected,
  /// Optional top section before all items when search is empty.
  List<T>? recentItems,
  String recentTitle = 'Recent',
  String allTitle = 'All clients',
  /// Custom trailing widget for list mode (e.g., VIP / Owes / Last visit + check).
  Widget? Function(T item, bool isSelected)? trailingBuilder,
  /// Big avatar tiles in a grid instead of rows - for short lists of people
  /// (the staff picker), where faces beat scrolling.
  bool grid = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _SearchablePickerSheet<T>(
      title: title,
      items: items,
      labelOf: labelOf,
      subtitleOf: subtitleOf,
      onCreate: onCreate,
      createLabel: createLabel,
      matches: matches,
      searchHint: searchHint,
      selected: selected,
      recentItems: recentItems,
      recentTitle: recentTitle,
      allTitle: allTitle,
      trailingBuilder: trailingBuilder,
      grid: grid,
    ),
  );
}

class _SearchablePickerSheet<T> extends StatefulWidget {
  final String title;
  final List<T> items;
  final String Function(T) labelOf;
  final String Function(T)? subtitleOf;
  final Future<T?> Function(BuildContext)? onCreate;
  final String createLabel;
  final bool Function(T item, String query)? matches;
  final String searchHint;
  final T? selected;
  final List<T>? recentItems;
  final String recentTitle;
  final String allTitle;
  final Widget? Function(T item, bool isSelected)? trailingBuilder;
  final bool grid;

  const _SearchablePickerSheet({
    required this.title,
    required this.items,
    required this.labelOf,
    this.subtitleOf,
    this.onCreate,
    this.createLabel = 'Add new',
    this.matches,
    this.searchHint = 'Search...',
    this.selected,
    this.recentItems,
    this.recentTitle = 'Recent',
    this.allTitle = 'All clients',
    this.trailingBuilder,
    this.grid = false,
  });

  @override
  State<_SearchablePickerSheet<T>> createState() => _SearchablePickerSheetState<T>();
}

class _SearchablePickerSheetState<T> extends State<_SearchablePickerSheet<T>> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final created = await widget.onCreate!(context);
    // Sheet stayed open behind the create flow; close it with the new record
    // so the caller treats it exactly like a picked one. Backing out returns
    // null, which leaves the picker open to carry on searching.
    if (created != null && mounted) {
      Navigator.pop(context, created);
    }
  }

  Widget _buildCreateAction() {
    return InkWell(
      onTap: _create,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(
                color: Color(0xFFF1F2F4),
                shape: BoxShape.circle,
              ),
              child: const Icon(PhosphorIconsRegular.userPlus, size: 17, color: AppTheme.primaryBlue),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                widget.createLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primaryBlue,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListRow(T item, int index) {
    final subtitle = widget.subtitleOf?.call(item);
    final label = widget.labelOf(item);
    final isSelected = item == widget.selected;
    final trailing = widget.trailingBuilder != null
        ? widget.trailingBuilder!(item, isSelected)
        : (isSelected ? const Icon(PhosphorIconsBold.check, color: AppTheme.primaryBlue, size: 17) : null);

    return _riseIn(
      index,
      InkWell(
        onTap: () => Navigator.pop(context, item),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
          child: Row(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: const Color(0xFFF1F2F4),
                child: Text(
                  _initials(label),
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: AppTheme.slateDark),
                    ),
                    if (subtitle != null && subtitle.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.slateLight, fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionLabel(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: Text(
          label,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final query = _query.toLowerCase().trim();
    final filtered = query.isEmpty
        ? widget.items
        : widget.items.where((item) {
            if (widget.matches != null) return widget.matches!(item, query);
            final label = widget.labelOf(item).toLowerCase();
            final subtitle = widget.subtitleOf?.call(item).toLowerCase() ?? '';
            return label.contains(query) || subtitle.contains(query);
          }).toList();
    final showRecent = !widget.grid && query.isEmpty && (widget.recentItems?.isNotEmpty ?? false);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppTheme.borderSubtle),
    );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * (widget.grid ? 0.5 : 0.86),
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 10),
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: AppTheme.borderStrong, borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                    ),
                    Material(
                      color: const Color(0xFFF1F2F4),
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.pop(context),
                        child: const SizedBox(
                          width: 34,
                          height: 34,
                          child: Icon(PhosphorIconsRegular.x, size: 16, color: AppTheme.slateDark),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!widget.grid)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: TextField(
                    controller: _searchController,
                    autofocus: true,
                    onChanged: (val) => setState(() => _query = val),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      hintText: widget.searchHint,
                      hintStyle: const TextStyle(fontSize: 14, color: AppTheme.slateLight),
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      prefixIcon: const Icon(PhosphorIconsRegular.magnifyingGlass, size: 18, color: AppTheme.slateLight),
                      border: border,
                      enabledBorder: border,
                      focusedBorder: border.copyWith(
                        borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5),
                      ),
                    ),
                  ),
                ),
              if (widget.onCreate != null) ...[
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: _buildCreateAction(),
                ),
              ],
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          // With a create action present, an empty list is a
                          // prompt rather than a dead end.
                          widget.onCreate == null
                              ? 'No matches found.'
                              : 'No matches - add them above.',
                          style: const TextStyle(color: AppTheme.slateLight),
                        ),
                      )
                    : widget.grid
                        ? GridView.count(
                            crossAxisCount: 3,
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 0.9,
                            children: [
                              for (var i = 0; i < filtered.length; i++)
                                _riseIn(i, _tile(filtered[i])),
                            ],
                          )
                        : showRecent
                            ? ListView(
                                padding: const EdgeInsets.only(bottom: 16),
                                children: [
                                  _buildSectionLabel(widget.recentTitle),
                                  for (var i = 0; i < widget.recentItems!.length; i++) ...[
                                    if (i > 0)
                                      const Divider(height: 1, indent: 20, endIndent: 20, color: AppTheme.borderSubtle),
                                    _buildListRow(widget.recentItems![i], i),
                                  ],
                                  _buildSectionLabel(widget.allTitle),
                                  for (var i = 0; i < filtered.length; i++) ...[
                                    if (i > 0)
                                      const Divider(height: 1, indent: 20, endIndent: 20, color: AppTheme.borderSubtle),
                                    _buildListRow(filtered[i], i + widget.recentItems!.length),
                                  ],
                                ],
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.only(bottom: 16),
                                itemCount: filtered.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1, indent: 20, endIndent: 20, color: AppTheme.borderSubtle),
                                itemBuilder: (context, index) => _buildListRow(filtered[index], index),
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The first rows rise 8px and fade in, one after another.
  Widget _riseIn(int index, Widget child) {
    if (index > 7 || MediaQuery.of(context).disableAnimations) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 220 + index * 30),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 8 * (1 - t)), child: child),
      ),
      child: child,
    );
  }

  /// One person in the grid: big initials, name, role; navy ring when picked.
  Widget _tile(T item) {
    final label = widget.labelOf(item);
    final picked = item == widget.selected;
    final (bg, fg) = AppTheme.avatarColorsFor(label);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: picked ? AppTheme.primaryBlue : AppTheme.borderSubtle, width: picked ? 2 : 1),
      ),
      child: InkWell(
        customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onTap: () => Navigator.pop(context, item),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: picked ? AppTheme.primaryBlue : bg,
                child: Text(_initials(label),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: picked ? Colors.white : fg)),
              ),
              const SizedBox(height: 8),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
              if (widget.subtitleOf != null)
                Text(widget.subtitleOf!(item), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
            ],
          ),
        ),
      ),
    );
  }
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return parts.take(2).map((p) => p[0].toUpperCase()).join();
}
