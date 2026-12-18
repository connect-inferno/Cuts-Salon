import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'app_dialog.dart';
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
  /// What was tapped. The list drops down from it, in place, instead of
  /// covering the page with a pop-up. On a phone only a short list does: one
  /// you search needs the room the keyboard leaves.
  BuildContext? anchor,
  /// Where a click outside the dropdown landed, once it has closed - so the
  /// card next to [anchor] can open on that same click.
  ValueChanged<Offset>? onTapOutside,
}) {
  final screen = MediaQuery.sizeOf(context);
  final inPlace = screen.width >= 900 || (!grid && _isShort(items, onCreate));
  final box = inPlace ? anchor?.findRenderObject() as RenderBox? : null;
  Widget sheet({bool dropdown = false}) => _SearchablePickerSheet<T>(
      dropdown: dropdown,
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
    );
  if (box == null) return showDialog<T>(context: context, builder: (_) => sheet());

  final rect = box.localToGlobal(Offset.zero) & box.size;
  final width = rect.width.clamp(280.0, 460.0).toDouble();
  final left = rect.left.clamp(12.0, screen.width - width - 12).toDouble();
  // Right under it, but never so low that there's no room for a list.
  final top = (rect.bottom + 6).clamp(12.0, math.max(12.0, screen.height - 360)).toDouble();
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close $title',
    barrierColor: Colors.transparent,
    transitionDuration:
        MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220),
    pageBuilder: (ctx, _, _) => Stack(
      children: [
        if (onTapOutside != null)
          Positioned.fill(
            child: GestureDetector(
              excludeFromSemantics: true, // the barrier behind already says "Close"
              behavior: HitTestBehavior.opaque,
              onTapUp: (tap) {
                Navigator.of(ctx).pop();
                onTapOutside(tap.globalPosition);
              },
            ),
          ),
        Positioned(
          left: left,
          top: top,
          width: width,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: math.min(620, screen.height - top - 16)),
            child: sheet(dropdown: true),
          ),
        ),
      ],
    ),
    transitionBuilder: (_, animation, _, child) {
      final t = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      // Grows out of what was tapped.
      final from = Alignment(
        (rect.center.dx / screen.width * 2 - 1).clamp(-1.0, 1.0),
        (top / screen.height * 2 - 1).clamp(-1.0, 1.0),
      );
      return FadeTransition(
        // Solid early, so the page doesn't show through the list.
        opacity: CurvedAnimation(parent: animation, curve: const Interval(0, 0.35)),
        child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(t), alignment: from, child: child),
      );
    },
  );
}

/// Few enough to see at once: no search box.
bool _isShort(List<Object?> items, Object? onCreate) => items.length <= 8 && onCreate == null;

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
  final bool dropdown;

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
    this.dropdown = false,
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

    // A few choices need no search box and take only the height they need; a
    // long list keeps its height while you type.
    final short = widget.grid ? widget.dropdown : _isShort(widget.items, widget.onCreate);
    final body = Column(
            mainAxisSize: short ? MainAxisSize.min : MainAxisSize.max,
            children: [
              SizedBox(height: short ? 8 : 16),
              if (widget.dropdown && widget.grid) _buildSectionLabel(widget.title),
              if (!widget.grid && !short)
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
              Flexible(
                fit: short ? FlexFit.loose : FlexFit.tight,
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
                            shrinkWrap: short,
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
                                shrinkWrap: short,
                                padding: EdgeInsets.only(bottom: short ? 8 : 16),
                                itemCount: filtered.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1, indent: 20, endIndent: 20, color: AppTheme.borderSubtle),
                                itemBuilder: (context, index) => _buildListRow(filtered[index], index),
                              ),
              ),
            ],
          );
    if (widget.dropdown) {
      return Material(
        color: Colors.white,
        elevation: 12,
        shadowColor: Colors.black38,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppTheme.borderSubtle),
        ),
        child: body,
      );
    }
    return AppDialog(
      title: widget.title,
      fills: true,
      child: short
          ? body
          : SizedBox(height: MediaQuery.sizeOf(context).height * (widget.grid ? 0.5 : 0.8), child: body),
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
