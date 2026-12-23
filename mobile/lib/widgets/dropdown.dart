import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Opens [builder]'s list right where [anchor] was tapped, growing out of it:
/// under it, or above it when there is no room below. For choices. A form or
/// a question is a pop-up (AppDialog).
Future<T?> showDropdown<T>({
  required BuildContext anchor,
  required String title,
  required WidgetBuilder builder,
  /// Where a click outside landed, once the list has closed.
  ValueChanged<Offset>? onTapOutside,
}) {
  final screen = MediaQuery.sizeOf(anchor);
  final box = anchor.findRenderObject()! as RenderBox;
  final rect = box.localToGlobal(Offset.zero) & box.size;
  return showGeneralDialog<T>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'Close $title',
    // Just enough to lift the list off the page.
    barrierColor: Colors.black.withValues(alpha: 0.06),
    transitionDuration:
        MediaQuery.disableAnimationsOf(anchor) ? Duration.zero : const Duration(milliseconds: 250),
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
        CustomSingleChildLayout(
          // A tablet's keyboard takes room off the bottom too.
          delegate: _Beside(
            rect,
            EdgeInsets.only(
              top: MediaQuery.paddingOf(ctx).top,
              bottom: math.max(MediaQuery.paddingOf(ctx).bottom, MediaQuery.viewInsetsOf(ctx).bottom),
            ),
          ),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: title,
            child: Material(
              color: Colors.white,
              elevation: 12,
              shadowColor: Colors.black38,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppTheme.borderSubtle),
              ),
              child: builder(ctx),
            ),
          ),
        ),
      ],
    ),
    transitionBuilder: (_, animation, _, child) => FadeTransition(
      // Solid early, so the page doesn't show through the list.
      // Leaving, it is gone after 160 of the 250 ms.
      opacity: CurvedAnimation(
          parent: animation, curve: const Interval(0, 0.35), reverseCurve: const Interval(0.36, 1)),
      child: ScaleTransition(
        scale: Tween(begin: 0.9, end: 1.0).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: const Interval(0.36, 1, curve: Curves.easeInCubic)),
        ),
        alignment: Alignment(
          (rect.center.dx / screen.width * 2 - 1).clamp(-1.0, 1.0),
          (rect.center.dy / screen.height * 2 - 1).clamp(-1.0, 1.0),
        ),
        child: child,
      ),
    ),
  );
}

/// Under [rect] if the list fits there, else above it, else whichever side
/// has more room. Always inside the screen.
class _Beside extends SingleChildLayoutDelegate {
  final Rect rect;
  final EdgeInsets safe;

  _Beside(this.rect, this.safe);

  static const _gap = 6.0;
  static const _edge = 12.0;

  double _below(Size s) => s.height - safe.bottom - _edge - rect.bottom - _gap;
  double get _above => rect.top - _gap - safe.top - _edge;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) {
    final width = math.min(rect.width.clamp(280.0, 460.0), c.maxWidth - 2 * _edge);
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: math.max(_below(c.biggest), _above).clamp(0.0, 620.0),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final below = child.height <= _below(size) || _below(size) >= _above;
    return Offset(
      rect.left.clamp(_edge, math.max(_edge, size.width - child.width - _edge)),
      below ? rect.bottom + _gap : rect.top - _gap - child.height,
    );
  }

  @override
  bool shouldRelayout(_Beside old) => old.rect != rect || old.safe != safe;
}
