import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import '../theme.dart';

/// A single destination on [LiquidNavBar].
class LiquidNavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final int badgeCount;

  const LiquidNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.onTap,
    this.onLongPress,
    this.badgeCount = 0,
  });
}

/// iOS Liquid Glass Floating Dock shared by the owner and employee shells.
///
/// Sits over `Scaffold(extendBody: true)` with frosted `BackdropFilter`,
/// an `iosSpring` sliding glass lens across active tabs, tap-down scale spring
/// (`0.92`), and reduced-motion fallbacks.
class LiquidNavBar extends StatelessWidget {
  final List<LiquidNavItem?> items;
  final int? selectedIndex;
  final String centerLabel;
  final VoidCallback? onCenterTap;
  final IconData centerIcon;

  /// Spatial drawer open progress (`0.0` closed -> `1.0` open). Drives the
  /// subtle dock recession while the drawer pushes the background back.
  final double drawerProgress;

  static const int centerSlot = 2;
  static const double barInset = 86;

  const LiquidNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    this.onCenterTap,
    this.centerLabel = 'New',
    this.centerIcon = Icons.add_rounded,
    this.drawerProgress = 0.0,
  }) : assert(items.length == 5);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final t = drawerProgress.clamp(0.0, 1.0);
    final activeIdx = selectedIndex;
    final hasSelection = activeIdx != null && activeIdx >= 0 && activeIdx < items.length;

    final dock = SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.72 : 0.14),
                    blurRadius: 36,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(30),
                child: BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: disableAnim ? 0 : 28,
                    sigmaY: disableAnim ? 0 : 28,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color.fromRGBO(16, 16, 20, 0.64)
                          : const Color.fromRGBO(255, 255, 255, 0.66),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.14)
                            : Colors.white.withValues(alpha: 0.78),
                      ),
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final tabWidth = constraints.maxWidth / items.length;
                        final clampedIndex = hasSelection ? activeIdx : 0;
                        return SizedBox(
                          height: 54,
                          child: Stack(
                            children: [
                              AnimatedPositioned(
                                duration: disableAnim ? Duration.zero : const Duration(milliseconds: 400),
                                curve: AppTheme.iosSpring,
                                left: clampedIndex * tabWidth,
                                top: 0,
                                bottom: 0,
                                width: tabWidth,
                                child: AnimatedOpacity(
                                  duration: disableAnim ? Duration.zero : const Duration(milliseconds: 200),
                                  opacity: hasSelection ? 1.0 : 0.0,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(25),
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: isDark
                                            ? [
                                                Colors.white.withValues(alpha: 0.15),
                                                Colors.white.withValues(alpha: 0.05),
                                              ]
                                            : [
                                                Colors.white.withValues(alpha: 0.94),
                                                const Color(0xFFF8FAFC).withValues(alpha: 0.72),
                                              ],
                                      ),
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: isDark ? 0.18 : 0.96),
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.05),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              Row(
                                children: List.generate(items.length, (i) {
                                  final item = items[i];
                                  if (item == null) {
                                    return Expanded(child: _buildCenterAction());
                                  }
                                  return Expanded(
                                    child: _SpringNavTab(
                                      item: item,
                                      active: i == selectedIndex,
                                      isDark: isDark,
                                      disableAnimations: disableAnim,
                                    ),
                                  );
                                }),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (t == 0.0) return dock;

    return Opacity(
      opacity: (1 - 0.65 * t).clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, 8 * t),
        child: Transform.scale(
          scale: 1 - 0.05 * t,
          child: dock,
        ),
      ),
    );
  }

  Widget _buildCenterAction() {
    final onTap = onCenterTap;
    if (onTap == null) return const SizedBox.shrink();
    return Center(
      child: Material(
        color: AppTheme.primaryBlue,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(centerIcon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}

class _SpringNavTab extends StatefulWidget {
  final LiquidNavItem item;
  final bool active;
  final bool isDark;
  final bool disableAnimations;

  const _SpringNavTab({
    required this.item,
    required this.active,
    required this.isDark,
    required this.disableAnimations,
  });

  @override
  State<_SpringNavTab> createState() => _SpringNavTabState();
}

class _SpringNavTabState extends State<_SpringNavTab> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final active = widget.active;
    final activeColor = widget.isDark ? Colors.white : AppTheme.primaryBlue;
    final idleColor = widget.isDark ? Colors.white.withValues(alpha: 0.65) : const Color(0xFF525866);
    final color = active ? activeColor : idleColor;

    return Semantics(
      selected: active,
      button: true,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: item.onTap,
        onLongPress: item.onLongPress,
        child: AnimatedScale(
          scale: _pressed && !widget.disableAnimations ? 0.92 : 1.0,
          duration: widget.disableAnimations ? Duration.zero : const Duration(milliseconds: 160),
          curve: AppTheme.iosSpring,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge(
                isLabelVisible: item.badgeCount > 0,
                label: Text('${item.badgeCount}', style: const TextStyle(fontSize: 11)),
                backgroundColor: const Color(0xFFDC2626),
                child: Icon(
                  active ? item.activeIcon : item.icon,
                  size: 20,
                  color: color,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.15,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? (widget.isDark ? Colors.white : AppTheme.slateDark) : idleColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
