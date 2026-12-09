import 'package:flutter/material.dart';
import '../theme.dart';


/// The bottom bar shared by the owner and employee dashboards.
///
/// A white pill floating above the bottom edge (Stitch redesign): hairline,
/// one soft shadow, the current tab on a navy-tinted pill. It used to be a floating
/// "liquid glass" capsule with a stretching, bouncing indicator, blur and a
/// specular highlight - impressive in a demo, but it was the single most
/// "generated-looking" thing in the app and it drew the eye away from the
/// page above it. The class keeps its old name so callers didn't change.
///
/// The slot list is always 5 wide, and [selectedIndex] is the slot index
/// directly - exactly the numbering both dashboards keep their nav state in.
/// If [onCenterTap] is supplied, the entry at [centerSlot] must be null and
/// that slot carries the action button instead.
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

class LiquidNavBar extends StatefulWidget {
  /// Exactly 5 entries. All non-null unless [onCenterTap] is supplied, in
  /// which case the one at [centerSlot] must be null.
  final List<LiquidNavItem?> items;

  /// The selected slot, or null when no slot is current - which is what a
  /// pure-action slot like "Menu" leaves behind, since opening the drawer
  /// doesn't move the user off the page they were on.
  final int? selectedIndex;
  final String centerLabel;
  final VoidCallback? onCenterTap;
  final IconData centerIcon;

  static const int centerSlot = 2;

  /// How much vertical space the bar occupies above the safe area.
  ///
  /// The footer is transparent, so page content scrolls underneath the
  /// whole assembly. Any scrollable on a screen that shows this bar wants
  /// this as bottom padding, or its last row is permanently parked behind
  /// the capsule. Add MediaQuery's bottom padding to it on a device with a
  /// home indicator.
  static const double barInset = 84;

  const LiquidNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    this.onCenterTap,
    this.centerLabel = 'New',
    this.centerIcon = Icons.add_rounded,
    // No assert on items[centerSlot] being null when onCenterTap is set:
    // indexing a list isn't a constant expression, so it can't run in a
    // const constructor. The build below simply draws whatever is in the
    // slot, and the button over it.
  }) : assert(items.length == 5);

  @override
  State<LiquidNavBar> createState() => _LiquidNavBarState();
}

class _LiquidNavBarState extends State<LiquidNavBar> {
  static const Color _activeIcon = AppTheme.primaryBlue;
  static const Color _activeLabel = AppTheme.slateDark;
  static const Color _idle = Color(0xFF525866);
  static const double _barHeight = 64;

  @override
  Widget build(BuildContext context) {
    // A white pill floating just above the bottom edge (the Scaffold's
    // extendBody lets the page scroll under it, hence barInset).
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Container(
            height: _barHeight,
            margin: const EdgeInsets.symmetric(horizontal: 14),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: AppTheme.borderSubtle),
              boxShadow: const [
                BoxShadow(color: Color(0x140F172A), blurRadius: 20, offset: Offset(0, 6)),
                BoxShadow(color: Color(0x0A0F172A), blurRadius: 4, offset: Offset(0, 1)),
              ],
            ),
            // One grey pill behind the slots slides to the tab you pick.
            child: LayoutBuilder(builder: (context, box) {
              final n = widget.items.length;
              final i = widget.selectedIndex;
              final slot = box.maxWidth / n;
              final show = i != null && i >= 0 && i < n && widget.items[i] != null;
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    left: (show ? i : 0) * slot + (slot - 50) / 2,
                    top: (_barHeight - 46) / 2,
                    width: 50,
                    height: 30,
                    child: AnimatedOpacity(
                      opacity: show ? 1 : 0,
                      duration: const Duration(milliseconds: 150),
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: const Color(0xFFEAEDF2), borderRadius: BorderRadius.circular(99)),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < n; i++)
                        Expanded(
                          child: widget.items[i] == null
                              ? _buildCenterAction()
                              : _buildSlot(widget.items[i]!, i == widget.selectedIndex),
                        ),
                    ],
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _buildSlot(LiquidNavItem item, bool selected) {
    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      child: InkResponse(
        onTap: item.onTap,
        onLongPress: item.onLongPress,
        radius: 32,
        highlightColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Badge(
                isLabelVisible: item.badgeCount > 0,
                label: Text('${item.badgeCount}', style: const TextStyle(fontSize: 11)),
                backgroundColor: const Color(0xFFDC2626),
                child: Icon(
                  selected ? item.activeIcon : item.icon,
                  size: 20,
                  color: selected ? _activeIcon : _idle,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? _activeLabel : _idle,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCenterAction() {
    final onTap = widget.onCenterTap;
    if (onTap == null) return const SizedBox.shrink();
    return Center(
      child: Material(
        color: _activeIcon,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(widget.centerIcon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}
