import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../theme.dart';

/// One destination in the drawer.
class AppDrawerItem {
  final IconData icon;
  final String label;
  final String? trailingText;

  /// Something waiting here (low stock...) - a small amber count, a nudge
  /// rather than an alarm.
  final int badgeCount;
  final bool selected;
  final VoidCallback onTap;

  const AppDrawerItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailingText,
    this.badgeCount = 0,
    this.selected = false,
  });
}

/// A labelled group of destinations. Grouping is the point: the old sidebar
/// was a flat list of twelve equally-weighted rows, which gives no hint that
/// "Attendance" and "Expenses" are different kinds of thing, or that most of
/// the list is visited once a month rather than once an hour.
class AppDrawerSection {
  final String title;
  final List<AppDrawerItem> items;

  const AppDrawerSection({required this.title, required this.items});
}

/// The app's single drawer, shared by the owner and employee shells.
///
/// It is reached one way only - the "Menu" slot at the end of the bottom bar
/// - so there is no question of whether a given screen has a drawer, a
/// hamburger, or a bottom sheet with the same contents. On a laptop the same
/// panel is pinned beside the content as the sidebar ([isModal] false).
///
/// A dark navy panel, like the sidebar of a professional workspace app:
/// the salon at the top (whose app this is), the destinations in the
/// middle, and the person signed in at the bottom with their profile and
/// log out. It reads as the app's frame, set apart from the light pages
/// beside it - the white version looked like just another page. Logging
/// out is a quiet icon (it was a large pink button, the loudest thing in
/// the panel for the rarest action).
///
/// White-on-navy steps: 85% for labels, 70% for icons, 60% for small text -
/// all 4.5:1 or better, on the panel and on the highlighted row.
class AppDrawer extends StatelessWidget {
  /// The salon's name - the "workspace".
  final String title;
  /// Under the salon's name: its branch, or how many.
  final String? subtitle;

  /// The signed-in person, shown in the account row at the bottom.
  final String userName;
  final String userRole;
  final String avatarInitials;
  final List<AppDrawerSection> sections;
  /// Null hides the icon: the owner logs out from Profile.
  final VoidCallback? onLogout;

  /// The account row at the bottom, tapped to open the profile.
  final VoidCallback? onProfileTap;

  /// When false the drawer renders as a plain panel for the desktop layout,
  /// where it is pinned beside the content instead of sliding over it.
  final bool isModal;

  const AppDrawer({
    super.key,
    required this.title,
    this.subtitle,
    required this.userName,
    required this.userRole,
    required this.avatarInitials,
    required this.sections,
    this.onLogout,
    this.onProfileTap,
    this.isModal = true,
  });

  static const double _width = 280;
  static const Color _panel = AppTheme.primaryDarker;
  static Color _white(double a) => Colors.white.withValues(alpha: a);

  @override
  Widget build(BuildContext context) {
    final panel = Container(
      width: _width,
      color: _panel,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildSalonHeader(context),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
                children: [
                  for (var i = 0; i < sections.length; i++) ...[
                    if (i > 0) const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                      child: Text(
                        sections[i].title,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _white(0.6)),
                      ),
                    ),
                    for (final item in sections[i].items) _buildItem(item),
                  ],
                ],
              ),
            ),
            Divider(height: 1, color: _white(0.1)),
            _buildAccountRow(),
          ],
        ),
      ),
    );

    // Opened as the Scaffold's endDrawer (from the right, beside the Menu
    // button), so it is the left-hand corners that round.
    return isModal
        ? Drawer(
            width: _width,
            backgroundColor: _panel,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.horizontal(left: Radius.circular(16)),
            ),
            child: panel,
          )
        : panel;
  }

  /// The salon, as the app's "workspace": a navy monogram tile and its name.
  /// On a phone, a close button sits opposite.
  Widget _buildSalonHeader(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 14, isModal ? 6 : 16, 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(9)),
            child: Text(
              _initialsOf(title),
              style: const TextStyle(color: AppTheme.primaryDarker, fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.2,
                  ),
                ),
                if (subtitle != null)
                  Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: _white(0.6))),
              ],
            ),
          ),
          if (isModal)
            IconButton(
              tooltip: 'Close menu',
              // The app's icon-button hover is a light tint for light pages; on the
              // navy panel it showed as a white block.
              style: ButtonStyle(overlayColor: WidgetStatePropertyAll(_white(0.1))),
              onPressed: () => Navigator.of(context).pop(),
              icon: Icon(PhosphorIconsRegular.x, size: 18, color: _white(0.7)),
            ),
        ],
      ),
    );
  }

  /// Who is signed in: tap for the profile; log out sits beside it.
  Widget _buildAccountRow() {
    final person = Row(
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _white(0.12), shape: BoxShape.circle),
          child: Text(
            avatarInitials,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                userName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Colors.white),
              ),
              Text(
                userRole,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: _white(0.6)),
              ),
            ],
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
      child: Row(
        children: [
          Expanded(
            child: onProfileTap == null
                ? Padding(padding: const EdgeInsets.all(8), child: person)
                : Tooltip(
                    message: 'Your profile',
                    child: InkWell(
                      key: const Key('drawerProfile'),
                      onTap: onProfileTap,
                      borderRadius: BorderRadius.circular(10),
                      hoverColor: _white(0.06),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        // No log out here: the › says the profile opens (log out is in it).
                        child: onLogout == null
                            ? Row(children: [Expanded(child: person), Icon(PhosphorIconsBold.caretRight, size: 14, color: _white(0.6))])
                            : person,
                      ),
                    ),
                  ),
          ),
          if (onLogout != null)
          IconButton(
            key: const Key('drawerLogout'),
            tooltip: 'Log out',
            // The app's icon-button hover is a light tint for light pages; on the
            // navy panel it showed as a white block.
            style: ButtonStyle(overlayColor: WidgetStatePropertyAll(_white(0.1))),
            onPressed: onLogout,
            icon: Icon(PhosphorIconsRegular.signOut, size: 19, color: _white(0.7)),
          ),
        ],
      ),
    );
  }

  Widget _buildItem(AppDrawerItem item) {
    final selected = item.selected;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? _white(0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: item.onTap,
          borderRadius: BorderRadius.circular(10),
          hoverColor: _white(0.06),
          splashColor: _white(0.08),
          highlightColor: _white(0.06),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(item.icon, size: 19, color: selected ? Colors.white : _white(0.7)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? Colors.white : _white(0.85),
                      ),
                    ),
                  ),
                  if (item.badgeCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0xFFFBBF24), borderRadius: BorderRadius.circular(10)),
                      child: Text(
                        '${item.badgeCount}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primaryDarker,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    )
                  else if (item.trailingText != null)
                    Text(item.trailingText!, style: TextStyle(fontSize: 12, color: _white(0.6))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return 'S';
    return words.take(2).map((w) => w[0].toUpperCase()).join();
  }
}
