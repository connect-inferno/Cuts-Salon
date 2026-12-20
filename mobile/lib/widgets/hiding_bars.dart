import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme.dart';

/// On a phone, scrolling down a page slides its header and the bottom menu
/// away, and scrolling up brings them back. Wrap a page in this, and each bar
/// in [HidingHeader] or [HidingBottomBar]. Laptops keep their bars.
class HidingBars extends StatefulWidget {
  /// The tab being shown: a change brings the bars back.
  final int page;
  final Widget child;

  const HidingBars({super.key, this.page = 0, required this.child});

  static bool shownOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BarsShown>()?.shown ?? true;

  @override
  State<HidingBars> createState() => _HidingBarsState();
}

class _HidingBarsState extends State<HidingBars> {
  /// Finger travel in one direction before the bars move, so a small wobble
  /// doesn't flick them.
  static const _travel = 12.0;

  /// Hiding the header gives the list its room, so a page that barely scrolls
  /// would fit whole and have nothing left to scroll up with.
  static const _longEnough = 300.0;

  bool _shown = true;
  double _run = 0;

  void _show(bool shown) {
    _run = 0;
    if (shown != _shown && mounted) setState(() => _shown = shown);
  }

  void _moved(double delta) {
    _run = delta.sign == _run.sign ? _run + delta : delta;
  }

  bool _onScroll(ScrollUpdateNotification n) {
    final m = n.metrics;
    if (m.axis != Axis.vertical) return false;
    if (m.pixels <= m.minScrollExtent) {
      _show(true);
    } else if (m.pixels < m.maxScrollExtent) {
      // Past the end is iPhone's bounce, not someone scrolling up.
      _moved(n.scrollDelta ?? 0);
      if (_run < -_travel) _show(true);
      if (_run > _travel && m.maxScrollExtent > _longEnough) _show(false);
    }
    return false;
  }

  @override
  void didUpdateWidget(HidingBars old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page) {
      _shown = true;
      _run = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 800;
    return _BarsShown(
      shown: _shown || !phone,
      // Pulling down brings the bars back even where nothing is left to
      // scroll, such as a search that found no one.
      child: Listener(
        onPointerMove: (e) {
          if (!_shown && e.delta.dy > 6) _show(true);
        },
        onPointerSignal: (e) {
          if (!_shown && e is PointerScrollEvent && e.scrollDelta.dy < 0) _show(true);
        },
        // A form that empties itself (New Bill after a bill) can end up with
        // nothing to scroll and no menu in sight.
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) {
            if (n.metrics.axis == Axis.vertical && n.metrics.maxScrollExtent <= 0) _show(true);
            return false;
          },
          child: NotificationListener<ScrollUpdateNotification>(onNotification: _onScroll, child: widget.child),
        ),
      ),
    );
  }
}

class _BarsShown extends InheritedWidget {
  final bool shown;

  const _BarsShown({required this.shown, required super.child});

  @override
  bool updateShouldNotify(_BarsShown old) => old.shown != shown;
}

Duration _time(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 260);

/// Folds up out of the way, giving its room to the page.
class HidingHeader extends StatelessWidget {
  final Widget child;

  const HidingHeader({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final shown = HidingBars.shownOf(context);
    return ClipRect(
      child: AnimatedAlign(
        alignment: Alignment.bottomCenter,
        heightFactor: shown ? 1 : 0,
        duration: _time(context),
        curve: AppTheme.iosSpring,
        child: AnimatedOpacity(opacity: shown ? 1 : 0, duration: _time(context), child: child),
      ),
    );
  }
}

/// Slides down off the screen.
class HidingBottomBar extends StatelessWidget {
  final Widget child;

  const HidingBottomBar({super.key, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedSlide(
        offset: HidingBars.shownOf(context) ? Offset.zero : const Offset(0, 1.3),
        duration: _time(context),
        curve: AppTheme.iosSpring,
        child: child,
      );
}
