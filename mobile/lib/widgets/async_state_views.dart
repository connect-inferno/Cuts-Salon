import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../theme.dart';

/// Shown for every tab's `asyncData.when(loading: ...)`, which in practice
/// means it is the first thing a user sees after tapping Log In while the
/// salon snapshot loads. A bare CircularProgressIndicator on an empty canvas
/// read as "broken", so this carries the brand mark, a determinate-looking
/// sweep and a line of copy that says what is happening.
/// The page a loading skeleton stands in for.
enum SkeletonShape { cards, home, list, detail, form, billing, report }

class AppLoadingView extends StatefulWidget {
  final String? message;
  /// Which page it stands in for, so the grey shapes sit where the real
  /// content will and the page doesn't jump when it fills in.
  final SkeletonShape shape;

  const AppLoadingView({super.key, this.message, this.shape = SkeletonShape.cards});

  @override
  State<AppLoadingView> createState() => _AppLoadingViewState();
}

class _AppLoadingViewState extends State<AppLoadingView> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Grey shapes of the cards about to appear, gently pulsing: the page
    // feels like it is filling in rather than waiting.
    Widget block(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(color: AppTheme.borderSubtle, borderRadius: BorderRadius.circular(8)),
        );
    Widget card(List<Widget> lines) => Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.borderSubtle),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: lines),
        );
    final still = MediaQuery.of(context).disableAnimations;
    return Semantics(
      label: widget.message ?? 'Loading your salon...',
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) => Opacity(
          opacity: still ? 1 : 0.55 + 0.45 * Curves.easeInOut.transform(_pulse.value),
          child: child,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            // Not scrollable: it only fills the screen, and on a short phone
            // the bottom is simply cut off rather than overflowing.
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: switch (widget.shape) {
                  SkeletonShape.home => _homeShape(block, card),
                  SkeletonShape.list => _listShape(block, card),
                  SkeletonShape.detail => _detailShape(block, card),
                  SkeletonShape.form => _formShape(block, card),
                  SkeletonShape.billing => _billingShape(block, card),
                  SkeletonShape.report => _reportShape(block, card),
                  SkeletonShape.cards => [
                  card([block(90, 12), const SizedBox(height: 12), block(150, 28)]),
                  for (var i = 0; i < 3; i++)
                    card([
                      Row(children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(color: AppTheme.borderSubtle, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            block(140, 12),
                            const SizedBox(height: 8),
                            block(90, 10),
                          ]),
                        ),
                      ]),
                    ]),
                ],
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _circle(double size) => Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(color: AppTheme.borderSubtle, shape: BoxShape.circle),
      );

  Widget _person(Widget Function(double, double) block, {bool top = true}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: top ? const Border(top: BorderSide(color: AppTheme.borderSubtle)) : null),
        child: Row(children: [
          _circle(36),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(130, 12), const SizedBox(height: 6), block(80, 10)])),
          block(50, 14),
        ]),
      );

  Widget _title(Widget Function(double, double) block) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(children: [Expanded(child: Align(alignment: Alignment.centerLeft, child: block(120, 22))), block(70, 32)]),
      );

  /// Clients, Team, Attendance, Birthdays...: title, search, chips, one card of rows.
  List<Widget> _listShape(Widget Function(double, double) block, Widget Function(List<Widget>) card) => [
        _title(block),
        block(double.infinity, 44),
        const SizedBox(height: 12),
        Row(children: [block(56, 30), const SizedBox(width: 8), block(80, 30), const SizedBox(width: 8), block(80, 30)]),
        const SizedBox(height: 14),
        card([for (var i = 0; i < 6; i++) _person(block, top: i > 0)]),
      ];

  /// A client's or staff member's page: avatar header, three figures, cards.
  List<Widget> _detailShape(Widget Function(double, double) block, Widget Function(List<Widget>) card) => [
        Row(children: [
          _circle(52),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(160, 20), const SizedBox(height: 8), block(110, 12)])),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: card([block(50, 10), const SizedBox(height: 8), block(60, 18)])),
          ],
        ]),
        card([block(80, 16), const SizedBox(height: 14), block(double.infinity, 12), const SizedBox(height: 10), block(double.infinity, 12), const SizedBox(height: 10), block(200, 12)]),
        card([block(120, 16), const SizedBox(height: 14), block(double.infinity, 60)]),
      ];

  /// Settings: cards of label + field.
  List<Widget> _formShape(Widget Function(double, double) block, Widget Function(List<Widget>) card) => [
        for (var c = 0; c < 3; c++)
          card([
            block(90, 16),
            for (var f = 0; f < 2; f++) ...[const SizedBox(height: 14), block(80, 10), const SizedBox(height: 8), block(double.infinity, 44)],
          ]),
      ];

  /// New Bill: client + done-by, services, total and Create bill.
  List<Widget> _billingShape(Widget Function(double, double) block, Widget Function(List<Widget>) card) => [
        Row(children: [
          Expanded(child: block(double.infinity, 40)),
          const SizedBox(width: 10),
          Expanded(child: block(double.infinity, 40)),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: card([block(50, 10), const SizedBox(height: 8), block(100, 14)])),
          const SizedBox(width: 10),
          Expanded(child: card([block(50, 10), const SizedBox(height: 8), block(100, 14)])),
        ]),
        card([
          block(90, 18),
          const SizedBox(height: 12),
          Row(children: [block(70, 30), const SizedBox(width: 8), block(80, 30), const SizedBox(width: 8), block(80, 30)]),
          const SizedBox(height: 14),
          block(double.infinity, 46),
        ]),
        card([Row(children: [block(50, 18), const Spacer(), block(60, 22)]), const SizedBox(height: 14), block(double.infinity, 48)]),
      ];

  /// Reports: month stepper, figure tiles, a chart card.
  List<Widget> _reportShape(Widget Function(double, double) block, Widget Function(List<Widget>) card) => [
        _title(block),
        Row(children: [block(56, 30), const SizedBox(width: 8), block(80, 30), const SizedBox(width: 8), block(80, 30)]),
        const SizedBox(height: 14),
        for (var r = 0; r < 2; r++)
          Row(children: [
            Expanded(child: card([block(60, 10), const SizedBox(height: 8), block(90, 22), const SizedBox(height: 6), block(50, 10)])),
            const SizedBox(width: 10),
            Expanded(child: card([block(60, 10), const SizedBox(height: 8), block(90, 22), const SizedBox(height: 6), block(50, 10)])),
          ]),
        card([block(120, 16), const SizedBox(height: 14), block(double.infinity, 140)]),
      ];

  List<Widget> _homeShape(Widget Function(double, double) block, Widget Function(List<Widget>) card) {
    Widget row() => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(color: AppTheme.borderSubtle, shape: BoxShape.circle),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(120, 12), const SizedBox(height: 6), block(70, 10)])),
            block(60, 20),
          ]),
        );
    return [
      // Greeting + date, then the branch chip.
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(210, 26), const SizedBox(height: 8), block(150, 12)])),
        Container(width: 40, height: 40, decoration: const BoxDecoration(color: AppTheme.borderSubtle, shape: BoxShape.circle)),
      ]),
      const SizedBox(height: 14),
      Align(alignment: Alignment.centerLeft, child: block(130, 30)),
      const SizedBox(height: 16),
      // Today's takings: label, amount, chart, three figures.
      card([
        block(100, 12),
        const SizedBox(height: 12),
        block(110, 32),
        const SizedBox(height: 16),
        block(double.infinity, 56),
        const SizedBox(height: 16),
        Row(children: [
          for (var i = 0; i < 3; i++) Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(40, 10), const SizedBox(height: 6), block(36, 16)])),
        ]),
      ]),
      // New bill + Attendance.
      Row(children: [Expanded(child: block(double.infinity, 48)), const SizedBox(width: 10), Expanded(child: block(double.infinity, 48))]),
      const SizedBox(height: 16),
      card([block(170, 16), const SizedBox(height: 14), block(120, 12)]),
      card([block(100, 16), row(), row()]),
    ];
  }
}

/// Icon + friendly message + Retry button, used for every tab's
/// `asyncData.when(error: ...)` instead of dumping the raw
/// `err.toString()` on screen with no way to recover.
class AppErrorView extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const AppErrorView({super.key, required this.error, required this.onRetry});

  String get _message {
    final text = error.toString();
    return text.startsWith('Exception: ') ? text.substring('Exception: '.length) : text;
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(PhosphorIconsRegular.warningCircle, color: AppTheme.accentRed, size: 32),
            const SizedBox(height: 12),
            Text(_message, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.slateMedium)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
