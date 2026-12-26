import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../theme.dart';
import 'motion.dart';
import 'hiding_bars.dart';

/// The one header every page in the app wears.
///
/// Before this existed each screen drew its own top bar: Billing had a bare
/// back arrow and a title, Customers and Inventory each carried their own
/// copy of a "salon name + bell + avatar" row, Settings had a third variant
/// with a hardcoded subtitle. They disagreed on height, on what the leading
/// slot meant, and on which actions were even present - which is most of
/// why moving between pages felt like moving between different apps.
///
/// The contract is deliberately narrow so the pages can't drift again:
///
///  * **Leading** is the page's relationship to the rest of the app, not a
///    free slot. A top-level page shows the salon mark ([AppPageLeading.mark]);
///    anything pushed on top of one shows a back arrow
///    ([AppPageLeading.back]). There is no third option.
///  * **Title + subtitle** is where the page says what it is and what
///    scope it's showing (branch, filter, count).
///  * **Actions** are capped at two, and by convention they are the bell
///    and the section gear - in that order. Everything else a page can do
///    belongs *inside* the gear sheet, not spread across the header.
enum AppPageLeading { mark, back, none }

class AppPageAction {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final int badgeCount;

  /// When set, the action is drawn as a small filled button with this text
  /// (e.g. "Add") instead of a bare icon - for a page's main action, which
  /// shouldn't be a mystery glyph.
  final String? label;

  const AppPageAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.badgeCount = 0,
    this.label,
  });
}

class AppPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final AppPageLeading leading;
  final VoidCallback? onLeadingTap;
  final List<AppPageAction> actions;

  /// A control for the page's scope, before the actions - New Bill's branch
  /// switch. Kept out of [actions] because it shows a value, not an icon.
  final Widget? trailing;

  /// A small control under the title and subtitle - Home's branch pill.
  final Widget? below;

  /// Draws the hairline under the header. Pages that scroll their own
  /// content under a pinned header want it; pages where the header is the
  /// first item of a scroll view generally don't.
  final bool showDivider;

  /// The band's colour. Home sits its header on the page's own grey, as the
  /// design has it, so the greeting doesn't read as a separate white bar.
  final Color color;

  const AppPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading = AppPageLeading.mark,
    this.onLeadingTap,
    this.actions = const [],
    this.trailing,
    this.below,
    this.showDivider = true,
    this.color = Colors.white,
  // Normally two (bell + gear). Owner Home carries four - its payment and
  // review QR buttons sit beside them - which still leaves its short title
  // room on a 320px phone. Anything beyond that belongs in the gear sheet.
  }) : assert(actions.length <= 4, 'Move extra actions into the section gear sheet');

  @override
  Widget build(BuildContext context) {
    // On a phone "Products", its branch and Add don't fit one line: the branch
    // goes under the title.
    final tucked = trailing != null && subtitle == null && below == null && MediaQuery.sizeOf(context).width < 480;
    final heading = Text(
      title,
      style: TextStyle(
        // "Appointments" beside a branch, on the smallest phones.
        fontSize: switch (MediaQuery.sizeOf(context).width) { < 360 => 16, < 800 => 18, _ => 20 },
        fontWeight: FontWeight.w700,
        color: AppTheme.slateDark,
        letterSpacing: -0.3,
        height: 1.2,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return Container(
      decoration: BoxDecoration(
        color: color,
        border: showDivider
            ? const Border(bottom: BorderSide(color: AppTheme.borderSubtle, width: 1))
            : null,
      ),
      child: SafeArea(
        bottom: false,
        child: HidingHeader(child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Row(
            // With a line under the title (Home's branch chip), the icons
            // stay level with the title instead of floating mid-block.
            crossAxisAlignment: below != null ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              _buildLeading(context),
              // With nothing before it, the title lines up with the cards.
              if (leading == AppPageLeading.back || onLeadingTap != null) const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // "Products" beside a long branch name: smaller, not cut.
                    if (trailing != null && !tucked)
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: heading)
                    else
                      heading,
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: AppTheme.slateLight,
                          height: 1.35,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (below != null) ...[const SizedBox(height: 6), below!],
                    // Its own padding would set it in from the title.
                    if (tucked) Transform.translate(offset: const Offset(-8, 0), child: trailing!),
                  ],
                ),
              ),
              if (trailing != null && !tucked) ...[const SizedBox(width: 8), trailing!],
              for (final action in actions) ...[
                const SizedBox(width: 4),
                _AppHeaderIconButton(action: action),
              ],
            ],
          ),
        )),
      ),
    );
  }

  Widget _buildLeading(BuildContext context) {
    switch (leading) {
      case AppPageLeading.none:
        return const SizedBox(width: 4);
      case AppPageLeading.back:
        return _AppHeaderIconButton(
          action: AppPageAction(
            icon: PhosphorIconsBold.arrowLeft,
            tooltip: 'Back',
            onTap: onLeadingTap ?? () => Navigator.of(context).maybePop(),
          ),
        );
      case AppPageLeading.mark:
        // A top-level page leads with its title alone. The tinted shop badge
        // that used to sit here repeated on every page and said nothing the
        // title didn't. Kept as a quiet icon only when a page makes it do
        // something (onLeadingTap).
        if (onLeadingTap == null) return const SizedBox(width: 4);
        return _AppHeaderIconButton(
          action: AppPageAction(
            icon: PhosphorIconsRegular.storefront,
            tooltip: 'Salon',
            onTap: onLeadingTap!,
          ),
        );
    }
  }
}

class _AppHeaderIconButton extends StatelessWidget {
  final AppPageAction action;

  const _AppHeaderIconButton({required this.action});

  @override
  Widget build(BuildContext context) {
    final label = action.label;
    if (label != null) {
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Tooltip(
          message: action.tooltip,
          child: Material(
            color: AppTheme.primaryBlue,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: InkWell(
              onTap: action.onTap,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(action.icon, size: 13, color: Colors.white),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Tooltip(
      message: action.tooltip,
      child: InkWell(
        onTap: action.onTap,
        borderRadius: BorderRadius.circular(10),
        // Plain icon, no grey tile behind it - the tiles made every header
        // read as a row of buttons competing with the title.
        child: SizedBox(
          width: 44,
          height: 44,
          child: Blink(
            count: action.badgeCount,
            builder: (alpha) => Badge(
              isLabelVisible: action.badgeCount > 0,
              label: PopBadge(action.badgeCount),
              backgroundColor: AppTheme.accentRed.withValues(alpha: alpha),
              alignment: const AlignmentDirectional(0.5, -0.5),
              child: Center(child: Icon(action.icon, size: 21, color: AppTheme.slateDark)),
            ),
          ),
        ),
      ),
    );
  }
}
