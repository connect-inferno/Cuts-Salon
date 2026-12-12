import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Wraps in-app tab/screen content with directional spatial transitions
/// (`FadeTransition` + `SlideTransition` + `ScaleTransition` + subtle blur fade-out)
/// using [AppTheme.iosSpring] and respecting `MediaQuery.disableAnimationsOf`.
class AppPageSwitcher extends StatefulWidget {
  final Widget child;
  final int? index;
  final Duration duration;

  const AppPageSwitcher({
    super.key,
    required this.child,
    this.index,
    this.duration = const Duration(milliseconds: 380),
  });

  @override
  State<AppPageSwitcher> createState() => _AppPageSwitcherState();
}

class _AppPageSwitcherState extends State<AppPageSwitcher> {
  int _prevIndex = 0;
  bool _isForward = true;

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
      _isForward = next >= _prevIndex;
      _prevIndex = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final forward = _isForward;

    return AnimatedSwitcher(
      duration: disableAnim ? Duration.zero : widget.duration,
      switchInCurve: AppTheme.iosSpring,
      switchOutCurve: AppTheme.iosSpring,
      transitionBuilder: (child, anim) {
        if (disableAnim) return child;
        final dx = forward ? 0.07 : -0.07;
        final shifted = FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(dx, 0.015),
              end: Offset.zero,
            ).animate(anim),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.976, end: 1.0).animate(anim),
              child: child,
            ),
          ),
        );
        return AnimatedBuilder(
          animation: anim,
          child: shifted,
          builder: (context, inner) {
            if (anim.isCompleted || anim.value >= 0.995) return inner!;
            final sigma = 4 * (1 - anim.value);
            return ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: inner,
            );
          },
        );
      },
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.topCenter,
          children: [
            ...previousChildren,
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
/// `380ms` [AppTheme.iosSpring] fade + slide + scale + blur curve.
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
  bool _isForward = true;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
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
      _isForward = widget.index >= _currentIndex;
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
    final dx = _isForward ? 0.07 : -0.07;

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = disableAnim ? 1.0 : AppTheme.iosSpring.transform(_ctrl.value);

        return Stack(
          fit: StackFit.expand,
          children: List.generate(widget.children.length, (i) {
            final isIncoming = i == _currentIndex;
            final isOutgoing = i == _outgoingIndex && _ctrl.isAnimating;
            final active = isIncoming || isOutgoing;

            Widget child = TickerMode(
              enabled: isIncoming,
              child: widget.children[i],
            );

            if (!active) {
              return Offstage(offstage: true, child: child);
            }

            if (!disableAnim && _ctrl.isAnimating) {
              if (isIncoming) {
                final sigma = 4 * (1 - t);
                child = Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: FractionalTranslation(
                    translation: Offset(dx * (1 - t), 0.015 * (1 - t)),
                    child: Transform.scale(
                      scale: 0.976 + 0.024 * t,
                      child: sigma > 0.05
                          ? ImageFiltered(
                              imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                              child: child,
                            )
                          : child,
                    ),
                  ),
                );
              } else {
                // Outgoing page gently recedes opposite to incoming direction.
                final outOpacity = (1 - t).clamp(0.0, 1.0);
                child = IgnorePointer(
                  child: Opacity(
                    opacity: outOpacity,
                    child: FractionalTranslation(
                      translation: Offset(-dx * 0.65 * t, -0.008 * t),
                      child: Transform.scale(
                        scale: 1.0 - 0.024 * t,
                        child: child,
                      ),
                    ),
                  ),
                );
              }
            }

            return child;
          }),
        );
      },
    );
  }
}
