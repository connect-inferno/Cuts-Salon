import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/salon_plan.dart';
import '../features/support/help_page.dart';
import '../theme.dart';
import 'app_sub_page.dart';
import 'desktop_menu.dart';

/// One destination in the drawer.
class AppDrawerItem {
  final IconData icon;
  final String label;
  final String? trailingText;

  /// Something waiting here (low stock...) - a small amber count badge.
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

/// A labelled group of destinations.
class AppDrawerSection {
  final String title;
  final List<AppDrawerItem> items;

  const AppDrawerSection({required this.title, required this.items});
}

/// ChatGPT / iOS-style spatial push-back drawer shell.
///
/// Layer 1 recedes and scales (`1.0 -> 0.95`, `translateX(-10)`), rounds
/// its corners (`22 * t`), dims (`brightness ~0.84`), and locks background
/// scroll & taps with `AbsorbPointer`. Layer 2 is a dark scrim (no blur: too slow on phones).
/// Layer 3 floats in on the right (`widthFactor: 0.85`, `maxWidth: 326`,
/// `borderRadius: 26`) with staggered item entrance animations driven by the
/// same `400ms` [AppTheme.iosSpring] `AnimationController`.
class SpatialDrawerShell extends StatefulWidget {
  final bool enabled;
  final Widget Function(BuildContext context, double drawerT, VoidCallback openMenu) bodyBuilder;
  final Widget Function(BuildContext context, Animation<double> animation, VoidCallback closeMenu) drawerBuilder;

  const SpatialDrawerShell({
    super.key,
    required this.enabled,
    required this.bodyBuilder,
    required this.drawerBuilder,
  });

  @override
  State<SpatialDrawerShell> createState() => SpatialDrawerShellState();
}

class SpatialDrawerShellState extends State<SpatialDrawerShell> with SingleTickerProviderStateMixin {
  late final AnimationController _drawerCtrl;
  // Keeps the tabs' state (an open bill, scroll) when the menu wraps them.
  final _bodyKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _drawerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
  }

  @override
  void didUpdateWidget(covariant SpatialDrawerShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _drawerCtrl.value > 0) {
      _drawerCtrl.value = 0;
    }
  }

  @override
  void dispose() {
    _drawerCtrl.dispose();
    super.dispose();
  }

  void _open() {
    if (!widget.enabled) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _drawerCtrl.value = 1.0;
    } else {
      _drawerCtrl.forward();
    }
  }

  void close() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _drawerCtrl.value = 0.0;
    } else {
      _drawerCtrl.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.bodyBuilder(context, 0.0, _open);
    }

    final disableAnim = MediaQuery.disableAnimationsOf(context);

    // Built once per real change, not every animation frame: rebuilding every
    // tab 60 times a second is what made the menu lag on phones.
    final body = RepaintBoundary(
      child: KeyedSubtree(key: _bodyKey, child: widget.bodyBuilder(context, 0.0, _open)),
    );
    final drawer = RepaintBoundary(child: widget.drawerBuilder(context, _drawerCtrl, close));

    return AnimatedBuilder(
      animation: _drawerCtrl,
      child: body,
      builder: (context, body) {
        final raw = _drawerCtrl.value;
        final t = disableAnim ? (raw > 0 ? 1.0 : 0.0) : AppTheme.iosSpring.transform(raw);
        final isOpen = raw > 0.001;

        Widget canvas = body!;

        // The app behind stays still: shrinking, rounding and darkening it
        // redrew the whole screen every frame. The scrim below darkens it.
        canvas = AbsorbPointer(absorbing: isOpen, child: canvas);

        return PopScope(
          canPop: !isOpen,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && isOpen) close();
          },
          child: Container(
            color: const Color(0xFF0B111B),
            child: Stack(
              children: [
                // Layer 1: Background App Canvas
                Positioned.fill(child: canvas),

                // Layer 2: Dark scrim
                if (isOpen)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: close,
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.42 * t),
                      ),
                    ),
                  ),

                // Layer 3: Floating Drawer Card + Staggered Items
                if (isOpen)
                  Positioned.fill(
                    child: SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 326),
                            child: FractionallySizedBox(
                              widthFactor: 0.85,
                              heightFactor: 1.0,
                              child: GestureDetector(
                                onHorizontalDragEnd: (details) {
                                  if ((details.primaryVelocity ?? 0) > 250) {
                                    close();
                                  }
                                },
                                child: FractionalTranslation(
                                  translation: Offset(1.08 * (1 - t), 0),
                                  child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(26),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: 0.24 * t),
                                            blurRadius: 36,
                                            offset: const Offset(-8, 12),
                                          ),
                                        ],
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(26),
                                        child: drawer,
                                      ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The app's unified Menu panel, rendered as a floating frosted glass card on
/// mobile (inside [SpatialDrawerShell]) and a fixed sidebar on desktop.
class AppDrawer extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String userName;
  final String userRole;
  final String avatarInitials;
  final List<AppDrawerSection> sections;
  final VoidCallback? onProfileTap;
  final bool isModal;

  /// Optional animation driving staggered item reveals when floating open.
  final Animation<double>? entranceAnimation;

  /// Optional close callback (falls back to `Navigator.of(context).pop()`).
  final VoidCallback? onClose;

  /// The item whose page is open beside this menu (desktop), by its label.
  final String? openPage;

  /// For Help, which answers only about screens this salon has.
  final SalonPlan plan;

  const AppDrawer({
    super.key,
    this.openPage,
    this.plan = SalonPlan.full,
    required this.title,
    this.subtitle,
    required this.userName,
    required this.userRole,
    required this.avatarInitials,
    required this.sections,
    this.onProfileTap,
    this.isModal = true,
    this.entranceAnimation,
    this.onClose,
  });

  static const Color _panel = AppTheme.primaryDarker;
  static Color _white(double a) => Colors.white.withValues(alpha: a);

  @override
  Widget build(BuildContext context) {
    if (isModal) return _panelAt(context, 1, null);
    final fold = MenuFold.maybeOf(context);
    return SafeArea(
      child: LayoutBuilder(builder: (context, box) {
        const from = MenuBeside.foldedWidth, to = MenuBeside.openWidth;
        return _panelAt(context, ((box.maxWidth - from) / (to - from)).clamp(0.0, 1.0), fold);
      }),
    );
  }

  /// [open] runs from 0 (icons only) to 1. The icons stay put; words fade in.
  Widget _panelAt(BuildContext context, double open, MenuFold? fold) {
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    var staggerIdx = 0;

    Widget buildAnimatedItem(AppDrawerItem item) {
      final idx = staggerIdx++;
      final tile = _buildItem(item, open, fold);
      final anim = entranceAnimation;
      if (anim == null || disableAnim) return tile;

      final itemAnim = CurvedAnimation(
        parent: anim,
        curve: Interval((idx * 0.08).clamp(0.0, 0.55), 1.0, curve: AppTheme.iosSpring),
      );
      return FadeTransition(
        opacity: itemAnim,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.06, 0),
            end: Offset.zero,
          ).animate(itemAnim),
          child: tile,
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      child: Material(
        color: _panel,
        shape: isModal
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
                side: BorderSide(color: _white(0.14)),
              )
            : null,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            fold == null ? _buildSalonHeader(context) : _buildFoldingHeader(open, fold),
            Divider(height: 1, indent: 16, endIndent: 16, color: _white(0.10)),
            Expanded(
              child: ListView(
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                children: [
                  for (var i = 0; i < sections.length; i++) ...[
                    if (i > 0) const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
                      child: Text(
                        sections[i].title,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _white(0.6 * open),
                        ),
                      ),
                    ),
                    for (final item in sections[i].items) buildAnimatedItem(item),
                  ],
                  // Every role's menu ends with Help, so nobody is stuck.
                  const SizedBox(height: 14),
                  buildAnimatedItem(AppDrawerItem(
                    icon: PhosphorIconsRegular.lifebuoy,
                    label: 'Help & support',
                    onTap: () {
                      openAppSubPage(
                        context,
                        title: 'Help & support',
                        child: HelpSupportPage(salonName: title, role: userRole, plan: plan),
                      );
                    },
                  )),
                ],
              ),
            ),
            _buildAccountCard(open, fold),
          ],
        ),
      ),
    );

  }

  /// A menu button that stays in one place, then the salon.
  Widget _buildFoldingHeader(double open, MenuFold fold) => SizedBox(
        height: 68,
        child: Row(children: [
          const SizedBox(width: 12),
          IconButton(
            key: const Key('foldMenu'),
            tooltip: fold.folded ? 'Keep the menu open' : 'Fold the menu',
            style: IconButton.styleFrom(
              fixedSize: const Size.square(48),
              foregroundColor: Colors.white,
              hoverColor: _white(0.1),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(PhosphorIconsRegular.list, size: 22),
            onPressed: fold.toggle,
          ),
          Expanded(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                minWidth: 200,
                maxWidth: 200,
                child: Opacity(
                  opacity: open,
                  child: Padding(padding: const EdgeInsets.fromLTRB(4, 0, 12, 0), child: _salon()),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ]),
      );

  Widget _buildSalonHeader(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, isModal ? 12 : 16, 14),
      child: Row(
        children: [
          Expanded(child: _salon()),
          if (isModal)
            Tooltip(
              message: 'Close menu',
              child: Material(
                color: _white(0.12),
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onClose ?? () => Navigator.of(context).pop(),
                  overlayColor: WidgetStatePropertyAll(_white(0.12)),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Icon(PhosphorIconsRegular.x, size: 16, color: _white(0.85)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _salon() => Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _initialsOf(title),
              style: const TextStyle(color: _panel, fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 11),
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
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: _white(0.62)),
                  ),
              ],
            ),
          ),
        ],
      );

  Widget _buildAccountCard(double open, MenuFold? fold) {
    final person = Row(
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _white(0.14), shape: BoxShape.circle),
          child: Text(
            avatarInitials,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
        Expanded(
          child: Opacity(
            opacity: open,
            child: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                userName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
              ),
              Text(
                userRole,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: _white(0.60)),
              ),
            ],
              ),
            ),
          ),
        ),
      ],
    );

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: Material(
        color: _white(0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: _white(0.12)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: onProfileTap == null
                    ? Padding(padding: EdgeInsets.symmetric(horizontal: 6 * open, vertical: 4), child: person)
                    : Tooltip(
                        message: 'Your profile',
                        child: InkWell(
                          key: const Key('drawerProfile'),
                          onTap: () {
                            fold?.picked();
                            onProfileTap!();
                          },
                          borderRadius: BorderRadius.circular(12),
                          hoverColor: _white(0.06),
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6 * open, vertical: 4),
                            child: Row(
                              children: [
                                Expanded(child: person),
                                if (open == 1) Icon(PhosphorIconsBold.caretRight, size: 13, color: _white(0.60)),
                              ],
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildItem(AppDrawerItem item, double open, MenuFold? fold) {
    final selected = item.selected || item.label == openPage;
    return Padding(
      // Closer together beside a page, so a tablet or laptop shows the whole menu.
      padding: EdgeInsets.only(bottom: isModal ? 4 : 0),
      child: Material(
        color: selected ? _white(0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            fold?.picked();
            item.onTap();
          },
          borderRadius: BorderRadius.circular(12),
          hoverColor: _white(0.06),
          splashColor: _white(0.08),
          highlightColor: _white(0.06),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: isModal ? 7 : 5),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  height: 34,
                  child: Badge(
                    isLabelVisible: open < 1 && item.badgeCount > 0,
                    backgroundColor: const Color(0xFFFBBF24),
                    smallSize: 8,
                    child: Center(
                      child: Icon(item.icon,
                          size: 20,
                          color: selected ? Colors.white : _white(0.75),
                          semanticLabel: open == 0 ? item.label : null),
                    ),
                  ),
                ),
                Expanded(
                  child: Opacity(
                    opacity: open,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Text(
                        item.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: open < 1 ? TextOverflow.clip : TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected ? Colors.white : _white(0.86),
                        ),
                      ),
                    ),
                  ),
                ),
                if (open < 1)
                  const SizedBox.shrink()
                else if (item.badgeCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBBF24),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${item.badgeCount}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _panel,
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
    );
  }

  static String _initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return 'S';
    return words.take(2).map((w) => w[0].toUpperCase()).join();
  }
}
