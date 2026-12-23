import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/plain_error.dart';
import '../theme.dart';

/// The app's small movements. All of them stand still when the phone asks for
/// reduced motion, and none bounces.

bool _still(BuildContext context) => MediaQuery.disableAnimationsOf(context);

/// Every message at the foot of the screen goes through here: the newest shows
/// at once instead of waiting behind older ones, a good one draws its tick, a
/// bad one says what to do.
class AppMessenger extends ScaffoldMessenger {
  const AppMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _AppMessengerState();
}

class _AppMessengerState extends ScaffoldMessengerState {
  /// One with a button (Undo) is never cut short by the next message.
  int _held = 0;

  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    if (_held == 0) removeCurrentSnackBar();
    final hasAction = snackBar.action != null;
    final shown = super.showSnackBar(_dressed(snackBar), snackBarAnimationStyle: snackBarAnimationStyle);
    if (hasAction) {
      _held++;
      shown.closed.then((_) => _held--);
    }
    return shown;
  }

  SnackBar _dressed(SnackBar s) {
    final text = s.content;
    final good = s.backgroundColor == AppTheme.accentGreen;
    final bad = s.backgroundColor == AppTheme.accentRed;
    return SnackBar(
      key: s.key,
      content: text is! Text || text.data == null
          ? text
          : Row(children: [
              if (good) ...[const DrawnTick(size: 20, color: Colors.white), const SizedBox(width: 10)],
              if (bad) ...[
                const Icon(PhosphorIconsRegular.warningCircle, size: 20, color: Colors.white),
                const SizedBox(width: 10),
              ],
              Expanded(child: Text(plainError(text.data!), style: text.style)),
            ]),
      backgroundColor: s.backgroundColor,
      behavior: s.behavior,
      // On a laptop, short: a button at the far edge is a long way from its words.
      width: s.width ?? (s.margin == null && MediaQuery.sizeOf(context).width >= 800 ? 480 : null),
      margin: s.margin,
      padding: s.padding,
      shape: s.shape,
      elevation: s.elevation,
      action: s.action,
      // Long enough to reach the button, but it doesn't stay for good.
      duration: s.action == null ? s.duration : const Duration(seconds: 6),
      persist: false,
    );
  }
}

/// Does it now and offers it back, instead of asking first. Only for what can
/// really be put back.
void showUndo(ScaffoldMessengerState messenger, String done, Future<void> Function() undo) {
  messenger.showSnackBar(SnackBar(
    content: Text(done),
    action: SnackBarAction(
      label: 'Undo',
      textColor: Colors.white,
      onPressed: () async {
        try {
          await undo();
        } catch (e) {
          messenger.showSnackBar(SnackBar(content: Text('Could not undo: $e'), backgroundColor: AppTheme.accentRed));
        }
      },
    ),
  ));
}

/// A tick that draws itself. With [pulse], one ring spreads out as it lands.
class DrawnTick extends StatelessWidget {
  final double size;
  final Color color;
  final bool pulse;

  const DrawnTick({super.key, required this.size, required this.color, this.pulse = false});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: _still(context) ? 1 : 0, end: 1),
        duration: Duration(milliseconds: pulse ? 700 : 350),
        builder: (_, t, _) => CustomPaint(size: Size.square(size), painter: _TickPainter(t, color, pulse)),
      );
}

class _TickPainter extends CustomPainter {
  final double t;
  final Color color;
  final bool pulse;

  const _TickPainter(this.t, this.color, this.pulse);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    if (pulse && t > 0.4 && t < 1) {
      final p = Curves.easeOut.transform((t - 0.4) / 0.6);
      canvas.drawCircle(
        size.center(Offset.zero),
        s * (0.9 + 0.7 * p),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color.withValues(alpha: 0.35 * (1 - p)),
      );
    }
    final whole = Path()
      ..moveTo(s * 0.2, s * 0.53)
      ..lineTo(s * 0.42, s * 0.74)
      ..lineTo(s * 0.8, s * 0.3);
    final line = whole.computeMetrics().first;
    final drawn = Curves.easeInOutCubic.transform((pulse ? t / 0.5 : t).clamp(0.0, 1.0));
    canvas.drawPath(
      line.extractPath(0, line.length * drawn),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.t != t || old.color != color;
}

/// The count on a bell or tab. Grows in when it appears or changes.
class PopBadge extends StatelessWidget {
  final int count;

  const PopBadge(this.count, {super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        key: ValueKey(count),
        tween: Tween(begin: _still(context) ? 1 : 0.5, end: 1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        builder: (_, t, child) => Transform.scale(scale: t, child: child),
        child: Text('$count', style: const TextStyle(fontSize: 12)),
      );
}

/// Blinks a bell's badge three times when the app opens, when it comes back to
/// the screen and when [count] goes up. Never on and on: something is nearly
/// always due, so an endless blink would only be ignored.
class Blink extends StatefulWidget {
  final int count;

  /// Draws the badge at this strength, 0 to 1.
  final Widget Function(double alpha) builder;

  const Blink({super.key, required this.count, required this.builder});

  @override
  State<Blink> createState() => _BlinkState();
}

class _BlinkState extends State<Blink> with SingleTickerProviderStateMixin {
  // Every page has its own bell, so opening one is no news by itself. Header
  // buttons that never count anything (always 0) mustn't touch this.
  static int _last = 0;

  late final _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 2100));
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onShow: _run);
    if (widget.count > _last) _blink.forward();
    if (widget.count > 0) _last = widget.count;
  }

  @override
  void didUpdateWidget(Blink old) {
    super.didUpdateWidget(old);
    if (widget.count == old.count) return;
    if (widget.count > old.count) _run();
    _last = widget.count;
  }

  void _run() {
    if (widget.count > 0) _blink.forward(from: 0);
  }

  @override
  void dispose() {
    _life.dispose();
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _blink,
        builder: (context, _) =>
            widget.builder(_still(context) ? 1 : 1 - 0.9 * math.pow(math.sin(_blink.value * 3 * math.pi), 2)),
      );
}

/// Rises into place the first time it shows, [index] places after the first.
class RiseIn extends StatelessWidget {
  final int index;
  final Widget child;

  const RiseIn({super.key, required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    final wait = 45 * index.clamp(0, 6);
    final total = wait + 240;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: _still(context) ? 1 : 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(wait / total, 1, curve: Curves.easeOutCubic),
      // Moved, not faded: fading a whole card redraws it every frame.
      builder: (_, t, child) => Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
      child: child,
    );
  }
}

typedef SwipeDo = ({IconData icon, String label, Color color, VoidCallback run});

/// On a phone, pulling a row sideways does [right] (pulled to the right) or
/// [left], and the row slides back. Always a second way to a button that is
/// also on screen somewhere, so nobody has to find it.
class SwipeRow extends StatelessWidget {
  final SwipeDo? right;
  final SwipeDo? left;
  final Widget child;

  const SwipeRow({super.key, this.right, this.left, required this.child});

  @override
  Widget build(BuildContext context) {
    if ((right == null && left == null) || MediaQuery.sizeOf(context).width >= 800) return child;
    Widget behind(SwipeDo? d, Alignment side) => ColoredBox(
          color: d?.color ?? Colors.transparent,
          child: Align(
            alignment: side,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: d == null
                  ? null
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(d.icon, size: 20, color: Colors.white),
                      const SizedBox(width: 8),
                      Text(d.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
                    ]),
            ),
          ),
        );
    return Dismissible(
      key: key ?? ObjectKey(child),
      direction: right == null
          ? DismissDirection.endToStart
          : (left == null ? DismissDirection.startToEnd : DismissDirection.horizontal),
      dismissThresholds: const {DismissDirection.startToEnd: 0.28, DismissDirection.endToStart: 0.28},
      background: behind(right, Alignment.centerLeft),
      secondaryBackground: behind(left, Alignment.centerRight),
      // Never removed here: the action decides, and the list follows the data.
      confirmDismiss: (d) async {
        (d == DismissDirection.startToEnd ? right : left)?.run();
        return false;
      },
      // A Material, so the row's own tap ripple still shows.
      child: Material(color: Colors.white, child: child),
    );
  }
}

/// A text link. On a laptop a line sweeps under it as the mouse arrives.
class SweepLink extends StatefulWidget {
  final String text;
  final VoidCallback? onTap;

  const SweepLink(this.text, {super.key, this.onTap});

  @override
  State<SweepLink> createState() => _SweepLinkState();
}

class _SweepLinkState extends State<SweepLink> {
  bool _on = false;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: widget.onTap,
        onHover: (v) => setState(() => _on = v),
        onFocusChange: (v) => setState(() => _on = v),
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(minHeight: 36, minWidth: 44),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          alignment: Alignment.centerRight,
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.text,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.primaryBlue)),
                AnimatedScale(
                  scale: _on ? 1 : 0,
                  alignment: Alignment.centerLeft,
                  duration: _still(context) ? Duration.zero : const Duration(milliseconds: 220),
                  curve: Curves.easeInOutCubic,
                  child: Container(height: 1.5, color: AppTheme.primaryBlue),
                ),
              ],
            ),
          ),
        ),
      );
}
