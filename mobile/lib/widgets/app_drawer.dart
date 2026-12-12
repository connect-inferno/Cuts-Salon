import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../theme.dart';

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
/// scroll & taps with `AbsorbPointer`. Layer 2 blurs with a frosted dark scrim.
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
  State<SpatialDrawerShell> createState() => _SpatialDrawerShellState();
}

class _SpatialDrawerShellState extends State<SpatialDrawerShell> with SingleTickerProviderStateMixin {
  late final AnimationController _drawerCtrl;

  @override
  void initState() {
    super.initState();
    _drawerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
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

  void _close() {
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

    return AnimatedBuilder(
      animation: _drawerCtrl,
      builder: (context, _) {
        final raw = _drawerCtrl.value;
        final t = disableAnim ? (raw > 0 ? 1.0 : 0.0) : AppTheme.iosSpring.transform(raw);
        final isOpen = raw > 0.001;

        Widget canvas = widget.bodyBuilder(context, t, _open);

        if (isOpen) {
          canvas = Transform.translate(
            offset: Offset(-10 * t, 0),
            child: Transform.scale(
              scale: 1.0 - (0.05 * t),
              alignment: Alignment.centerLeft,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22 * t),
                child: ColorFiltered(
                  colorFilter: ColorFilter.mode(
                    Colors.black.withValues(alpha: 0.16 * t),
                    BlendMode.darken,
                  ),
                  child: AbsorbPointer(
                    absorbing: t > 0.01,
                    child: canvas,
                  ),
                ),
              ),
            ),
          );
        }

        return PopScope(
          canPop: !isOpen,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && isOpen) _close();
          },
          child: Container(
            color: const Color(0xFF0B111B),
            child: Stack(
              children: [
                // Layer 1: Background App Canvas
                Positioned.fill(child: canvas),

                // Layer 2: Frosted Scrim
                if (isOpen)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _close,
                      child: BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: disableAnim ? 0 : 14 * t,
                          sigmaY: disableAnim ? 0 : 14 * t,
                        ),
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.42 * t),
                        ),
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
                                    _close();
                                  }
                                },
                                child: FractionalTranslation(
                                  translation: Offset(1.08 * (1 - t), 0),
                                  child: Transform.scale(
                                    scale: 0.96 + (0.04 * t),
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
                                        child: BackdropFilter(
                                          filter: ImageFilter.blur(
                                            sigmaX: disableAnim ? 0 : 24,
                                            sigmaY: disableAnim ? 0 : 24,
                                          ),
                                          child: widget.drawerBuilder(context, _drawerCtrl, _close),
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
  final VoidCallback? onLogout;
  final VoidCallback? onProfileTap;
  final bool isModal;

  /// Optional animation driving staggered item reveals when floating open.
  final Animation<double>? entranceAnimation;

  /// Optional close callback (falls back to `Navigator.of(context).pop()`).
  final VoidCallback? onClose;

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
    this.entranceAnimation,
    this.onClose,
  });

  static const double _sidebarWidth = 272;
  static const Color _panel = AppTheme.primaryDarker;
  static Color _white(double a) => Colors.white.withValues(alpha: a);

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    var staggerIdx = 0;

    Widget buildAnimatedItem(AppDrawerItem item) {
      final idx = staggerIdx++;
      final tile = _buildItem(item);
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

    final content = SizedBox(
      width: isModal ? double.infinity : _sidebarWidth,
      child: Material(
        color: isModal ? _panel.withValues(alpha: 0.95) : _panel,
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
            _buildSalonHeader(context),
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
                        sections[i].title.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _white(0.55),
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    for (final item in sections[i].items) buildAnimatedItem(item),
                  ],
                ],
              ),
            ),
            _buildAccountCard(),
          ],
        ),
      ),
    );

    return isModal ? content : SafeArea(child: content);
  }

  Widget _buildSalonHeader(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, isModal ? 12 : 16, 14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Text(
              _initialsOf(title),
              style: const TextStyle(color: _panel, fontSize: 13.5, fontWeight: FontWeight.w800),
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

  Widget _buildAccountCard() {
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
                style: TextStyle(fontSize: 11.5, color: _white(0.60)),
              ),
            ],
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
                    ? Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), child: person)
                    : Tooltip(
                        message: 'Your profile',
                        child: InkWell(
                          key: const Key('drawerProfile'),
                          onTap: onProfileTap,
                          borderRadius: BorderRadius.circular(12),
                          hoverColor: _white(0.06),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                            child: onLogout == null
                                ? Row(
                                    children: [
                                      Expanded(child: person),
                                      Icon(PhosphorIconsBold.caretRight, size: 13, color: _white(0.60)),
                                    ],
                                  )
                                : person,
                          ),
                        ),
                      ),
              ),
              if (onLogout != null)
                IconButton(
                  key: const Key('drawerLogout'),
                  tooltip: 'Log out',
                  style: ButtonStyle(overlayColor: WidgetStatePropertyAll(_white(0.1))),
                  onPressed: onLogout,
                  icon: Icon(PhosphorIconsRegular.signOut, size: 18, color: _white(0.75)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildItem(AppDrawerItem item) {
    final selected = item.selected;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? _white(0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: item.onTap,
          borderRadius: BorderRadius.circular(14),
          hoverColor: _white(0.06),
          splashColor: _white(0.08),
          highlightColor: _white(0.06),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: _white(selected ? 0.16 : 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    item.icon,
                    size: 17,
                    color: selected ? Colors.white : _white(0.75),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? Colors.white : _white(0.86),
                    ),
                  ),
                ),
                if (item.badgeCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBBF24),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${item.badgeCount}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _panel,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  )
                else if (item.trailingText != null)
                  Text(item.trailingText!, style: TextStyle(fontSize: 12, color: _white(0.6)))
                else if (!selected)
                  Icon(PhosphorIconsRegular.caretRight, size: 13, color: _white(0.45)),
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
