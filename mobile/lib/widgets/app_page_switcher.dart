import 'package:flutter/material.dart';

import '../theme.dart';

/// Wraps in-app tab/screen content with directional spatial transitions
/// (`FadeTransition` + `SlideTransition` + `ScaleTransition`)
/// using [AppTheme.iosSpring] and respecting `MediaQuery.disableAnimationsOf`.
class AppPageSwitcher extends StatefulWidget {
  final Widget child;
  final int? index;
  final Duration duration;

  const AppPageSwitcher({
    super.key,
    required this.child,
    this.index,
    this.duration = const Duration(milliseconds: 180),
  });

  @override
  State<AppPageSwitcher> createState() => _AppPageSwitcherState();
}

class _AppPageSwitcherState extends State<AppPageSwitcher> {
  int _prevIndex = 0;

  @override
  void initState() {
    super.initState();
    _prevIndex = widget.index ?? 0;
  }

  @override
  void didUpdateWidget(covariant AppPageSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.index;
    if (next != null && next != _prevIndex) {
      _prevIndex = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.disableAnimationsOf(context);

    return AnimatedSwitcher(
      duration: disableAnim ? Duration.zero : widget.duration,
      switchInCurve: AppTheme.iosSpring,
      switchOutCurve: AppTheme.iosSpring,
      transitionBuilder: (child, anim) {
        if (disableAnim) return child;
        // Only the incoming tab fades in; the old one is gone at once (see
        // layoutBuilder), so a phone draws one screen layer, not two.
        return FadeTransition(opacity: anim, child: child);
      },
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.topCenter,
          children: [
            for (final c in previousChildren) Offstage(child: c),
            if (currentChild != null) currentChild,
          ],
        );
      },
      child: widget.child,
    );
  }
}

/// Keep-alive multi-tab container with iOS spatial directional transitions.
///
/// Preserves the state of all tab pages (e.g. an in-progress bill or scroll
/// offset) while animating between [index] and the outgoing tab using the exact
/// `380ms` [AppTheme.iosSpring] fade + slide + scale curve.
class SpatialTabView extends StatefulWidget {
  final int index;
  final List<Widget> children;

  const SpatialTabView({
    super.key,
    required this.index,
    required this.children,
  });

  @override
  State<SpatialTabView> createState() => _SpatialTabViewState();
}

class _SpatialTabViewState extends State<SpatialTabView> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late int _currentIndex = widget.index;
  int? _outgoingIndex;
  // 1 = the new tab comes from the right (a tab to the right of the old one).
  double _dir = 1;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: 1.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _outgoingIndex != null) {
          setState(() => _outgoingIndex = null);
        }
      });
  }

  @override
  void didUpdateWidget(covariant SpatialTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != _currentIndex) {
      _dir = widget.index > _currentIndex ? 1 : -1;
      _outgoingIndex = _currentIndex;
      _currentIndex = widget.index;
      if (MediaQuery.disableAnimationsOf(context)) {
        _outgoingIndex = null;
        _ctrl.value = 1.0;
      } else {
        _ctrl.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.disableAnimationsOf(context);

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = disableAnim ? 1.0 : AppTheme.iosSpring.transform(_ctrl.value);

        // ClipRect keeps the sliding tabs from drawing outside the body.
        return ClipRect(child: Stack(
          fit: StackFit.expand,
          children: List.generate(widget.children.length, (i) {
            final isIncoming = i == _currentIndex;
            final isOutgoing = i == _outgoingIndex && _ctrl.isAnimating;
            final active = isIncoming || isOutgoing;

            Widget child = TickerMode(
              enabled: isIncoming,
              // Drawn once and moved as a picture while the tabs slide.
              child: RepaintBoundary(child: widget.children[i]),
            );

            if (!active) {
              return Offstage(offstage: true, child: child);
            }

            // Swipe: the new tab slides in, the old one slides out. Moving
            // only (no fade or scale), which phones draw cheaply.
            if (!disableAnim && _ctrl.isAnimating) {
              final dx = isIncoming ? _dir * (1 - t) : -_dir * t;
              child = FractionalTranslation(translation: Offset(dx, 0), child: child);
              if (isOutgoing) child = IgnorePointer(child: child);
            }

            return child;
          }),
        ));
      },
    );
  }
}
