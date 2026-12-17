import '../data/text_case.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../theme.dart';

/// The one pop-up in the app: a navy title bar with a close button over a
/// white body. On a phone it sits at the bottom, near the thumb; on a laptop
/// it opens in the middle. Open it with [showDialog].
class AppDialog extends StatelessWidget {
  final String title;
  final String? subtitle;

  /// Sits beside the close button, on navy.
  final Widget? trailing;
  final Widget child;

  /// Stays in view under the scrolling body.
  final Widget? actions;

  /// The child brings its own scrolling and padding (long lists, pickers).
  final bool fills;

  const AppDialog({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.actions,
    this.fills = false,
  });

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 600;
    void close() => Navigator.maybePop(context);

    // Its own Scaffold, so a message shown while the pop-up is open ("Enter a
    // name") appears above it rather than hidden behind it.
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: close,
        child: Dialog(
          alignment: phone ? Alignment.bottomCenter : Alignment.center,
          insetPadding: phone ? const EdgeInsets.all(12) : const EdgeInsets.all(24),
          clipBehavior: Clip.antiAlias,
          // Taps on the card itself must not reach the "close" behind it.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () {},
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Theme(
                data: _formTheme(Theme.of(context)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(close),
                    Flexible(
                      child: fills
                          ? child
                          : SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 20), child: child),
                    ),
                    if (actions != null) Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: actions),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(VoidCallback close) => Container(
        color: AppTheme.primaryDarker,
        padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
        constraints: const BoxConstraints(minHeight: 60),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!,
                          style: TextStyle(fontSize: 13, height: 1.35, color: Colors.white.withValues(alpha: 0.8))),
                    ],
                  ],
                ),
              ),
            ),
            if (trailing != null) trailing!,
            IconButton(
              tooltip: 'Close',
              onPressed: close,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              style: IconButton.styleFrom(foregroundColor: Colors.white, hoverColor: Colors.white12),
              icon: const Icon(PhosphorIconsBold.x, size: 16, color: Colors.white),
            ),
          ],
        ),
      );

  /// Every box in a pop-up: soft grey, its small label always on show, and a
  /// navy ring on the one being typed in.
  static ThemeData _formTheme(ThemeData base) {
    _FieldBorder ring([Color? color]) => _FieldBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: color == null ? BorderSide.none : BorderSide(color: color, width: 1.5),
        );
    return base.copyWith(
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        fillColor: const Color(0xFFF4F4F3),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        // Flutter draws a raised label at three quarters of its size: 12.
        floatingLabelStyle: (base.inputDecorationTheme.labelStyle ?? const TextStyle())
            .copyWith(fontSize: 16, fontWeight: FontWeight.w400, color: AppTheme.slateLight),
        contentPadding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        border: ring(),
        enabledBorder: ring(),
        disabledBorder: ring(),
        focusedBorder: ring(AppTheme.primaryBlue),
        errorBorder: ring(AppTheme.accentRed),
        focusedErrorBorder: ring(AppTheme.accentRed),
      ),
    );
  }
}

/// A full ring with the label inside the box. Flutter's own outline border
/// cuts a gap in the ring and sits the label on the line.
class _FieldBorder extends OutlineInputBorder {
  const _FieldBorder({super.borderSide, super.borderRadius});

  @override
  bool get isOutline => false;

  @override
  _FieldBorder copyWith({BorderSide? borderSide, BorderRadius? borderRadius, double? gapPadding}) =>
      _FieldBorder(borderSide: borderSide ?? this.borderSide, borderRadius: borderRadius ?? this.borderRadius);

  // No fade between two rings: the faded one would be Flutter's own again.
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => this;

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b;

  @override
  void paint(Canvas canvas, Rect rect,
          {double? gapStart, double gapExtent = 0, double gapPercentage = 0, TextDirection? textDirection}) =>
      super.paint(canvas, rect, textDirection: textDirection);
}

/// Standard footer for [AppDialog]: one full-width button, since the title
/// bar's X already backs out. A risky action (or one that names its way out
/// with [cancelLabel]) gets that way out beside it.
/// Asks for a reason that must be given. The text, or null if they backed
/// out.
Future<String?> askReason(
  BuildContext context, {
  required String title,
  required String subtitle,
  required String hint,
  required String submitLabel,
  Color? submitColor,
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AppDialog(
        title: title,
        subtitle: subtitle,
        actions: AppDialogActions(
          cancelLabel: submitColor == null ? null : 'Go back',
          submitLabel: submitLabel,
          submitColor: submitColor,
          onSubmit: controller.text.trim().isEmpty ? null : () => Navigator.pop(ctx, controller.text.trim()),
        ),
        child: TextField(
          inputFormatters: kCapitalFirst,
          textCapitalization: TextCapitalization.sentences,
          controller: controller,
          autofocus: true,
          maxLength: 200,
          onChanged: (_) => setLocal(() {}),
          decoration: appDialogFieldDecoration(label: 'Reason', hint: hint),
        ),
      ),
    ),
  );
}

class AppDialogActions extends StatelessWidget {
  final String? cancelLabel;
  final String submitLabel;
  final VoidCallback? onSubmit;
  final bool submitting;
  final Color? submitColor;

  const AppDialogActions({
    super.key,
    this.cancelLabel,
    required this.submitLabel,
    required this.onSubmit,
    this.submitting = false,
    this.submitColor,
  });

  @override
  Widget build(BuildContext context) {
    final submit = SizedBox(
      height: 50,
      child: ElevatedButton(
        onPressed: submitting ? null : onSubmit,
        style: submitColor == null ? null : ElevatedButton.styleFrom(backgroundColor: submitColor),
        child: submitting
            ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Text(submitLabel),
      ),
    );
    if (cancelLabel == null && submitColor == null) {
      return SizedBox(width: double.infinity, child: submit);
    }
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 50,
            child: OutlinedButton(
              onPressed: submitting ? null : () => Navigator.pop(context),
              child: Text(cancelLabel ?? 'Cancel'),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: submit),
      ],
    );
  }
}

InputDecoration appDialogFieldDecoration({required String label, String? hint}) =>
    InputDecoration(labelText: label, hintText: hint);
