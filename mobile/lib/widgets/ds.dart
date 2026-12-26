import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'motion.dart';

/// The design system's building blocks for the deep-navy look (see the
/// palette notes in theme.dart).
///
/// Rules these encode, so screens don't each reinvent them:
///  * one card style - white, hairline border, 20 radius, the barely-there
///    AppTheme.cardShadow;
///  * navy for anything you act on (buttons, links, progress, selection);
///  * icon tiles in one quiet navy tint - flat, never a gradient or glow;
///  * amber / red (and muted green for "paid") only for status;
///  * small uppercase section labels (DsSectionLabel) to group cards.

/// A plain bordered surface. [onTap] makes the whole card one target, and
/// then it lifts slightly under the pointer so it reads as pressable.
class DsCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// White unless given; a coloured card has no hairline.
  final Color? color;

  const DsCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color});

  @override
  State<DsCard> createState() => _DsCardState();
}

class _DsCardState extends State<DsCard> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final padding = widget.padding;
    final child = widget.child;
    final onTap = widget.onTap;
    final body = Padding(padding: padding, child: child);
    final lifted = _hover && onTap != null;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      // A tappable card sinks a touch while pressed, so it feels physical.
      child: AnimatedScale(
      scale: _pressed && onTap != null ? 0.98 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      transform: Matrix4.translationValues(0, lifted ? -1.5 : 0, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: lifted
            ? [
                BoxShadow(color: AppTheme.slateDark.withValues(alpha: 0.06), blurRadius: 4, offset: const Offset(0, 2)),
                BoxShadow(color: AppTheme.slateDark.withValues(alpha: 0.08), blurRadius: 18, offset: const Offset(0, 8)),
              ]
            : AppTheme.cardShadow,
      ),
      child: Material(
        color: widget.color ?? AppTheme.cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: widget.color == null ? const BorderSide(color: AppTheme.borderSubtle) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? body
            : InkWell(
                onTap: onTap,
                onHighlightChanged: (v) => setState(() => _pressed = v),
                hoverColor: Colors.transparent,
                highlightColor: AppTheme.primaryLight.withValues(alpha: 0.7),
                splashColor: Colors.transparent,
                child: body,
              ),
      ),
      ),
      ),
    );
  }
}

/// A small uppercase label above a group of cards ("TODAY", "OVERVIEW") -
/// gives a long page a structure you can scan without adding more boxes.
class DsSectionLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const DsSectionLabel(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.slateLight,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// One row of a list inside a DsCard: leading avatar/icon, title, subtitle
/// and an optional trailing value, with a chevron when tappable.
class DsListRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  /// Rows whose trailing area already holds buttons can drop the chevron.
  final bool showChevron;

  const DsListRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.showChevron = true,
  });

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
          if (onTap != null && showChevron) ...[
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right_rounded, size: 20, color: AppTheme.textMuted),
          ],
        ],
      ),
    );
    return onTap == null
        ? row
        : InkWell(
            onTap: onTap,
            hoverColor: AppTheme.primaryLight.withValues(alpha: 0.5),
            highlightColor: AppTheme.primaryLight,
            splashColor: Colors.transparent,
            child: row,
          );
  }
}

/// Initials in a soft coloured circle - the avatar for people across the app.
class DsAvatar extends StatelessWidget {
  final String name;
  final double size;

  const DsAvatar(this.name, {super.key, this.size = 38});

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.isEmpty ? '?' : parts.take(2).map((p) => p[0].toUpperCase()).join();
    // Same name -> same colour, everywhere in the app.
    final (bg, fg) = AppTheme.avatarColorsFor(name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Text(initials, style: TextStyle(fontSize: math.max(12, size * 0.34), fontWeight: FontWeight.w700, color: fg)),
    );
  }
}

/// A [DsAvatar] that flies from the tapped row into the page it opens, where
/// the same [tag] is waiting. One tag per list (`payroll-<id>`), or two lists
/// showing the same people would swap circles when one opens over the other.
/// Off ([on] false) where list and page share one screen.
class FlyingAvatar extends StatelessWidget {
  final String tag;
  final String name;
  final double size;
  final bool on;

  const FlyingAvatar(this.tag, this.name, {super.key, this.size = 38, this.on = true});

  @override
  Widget build(BuildContext context) {
    final avatar = DsAvatar(name, size: size);
    if (!on || MediaQuery.disableAnimationsOf(context)) return avatar;
    return Hero(tag: tag, child: Material(type: MaterialType.transparency, child: avatar));
  }
}

/// A card's or section's title, with an optional text action on the right.
class DsSectionTitle extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const DsSectionTitle(this.title, {super.key, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppTheme.slateDark,
              letterSpacing: -0.2,
            ),
          ),
        ),
        if (actionLabel != null)
          SweepLink(actionLabel!, onTap: onAction),
      ],
    );
  }
}

/// A label over a number, with an optional soft icon tile ([icon] on
/// [tintBg], drawn in [tint]). [tone] colours the number itself only when it
/// means something (e.g. red for "3 items low on stock").
class DsStat extends StatelessWidget {
  final String label;
  final String value;
  final String? caption;
  final Color? tone;
  final IconData? icon;
  final Color tint;
  final Color tintBg;
  final VoidCallback? onTap;

  const DsStat({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.tone,
    this.icon,
    this.tint = AppTheme.tintTeal,
    this.tintBg = AppTheme.tintTealBg,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: tintBg, borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 18, color: tint),
            ),
            const SizedBox(height: 14),
          ],
          Text(label, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: tone ?? AppTheme.slateDark,
              letterSpacing: -0.6,
              fontFeatures: const [FontFeature.tabularFigures()],
              height: 1.1,
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: 4),
            Text(caption!, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
          ],
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
  }
}

/// One line of a key/value list: label on the left, value on the right.
class DsValueRow extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasise;
  final Color? valueColor;
  /// A small coloured dot before the label, for lists where each row is a
  /// different kind of thing (payment methods, categories).
  final Color? dot;

  const DsValueRow({
    super.key,
    required this.label,
    required this.value,
    this.emphasise = false,
    this.valueColor,
    this.dot,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          if (dot != null) ...[
            Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: emphasise ? FontWeight.w600 : FontWeight.w400,
                color: emphasise ? AppTheme.slateDark : AppTheme.slateMedium,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: valueColor ?? AppTheme.slateDark,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// A thin progress line - teal on light teal, green once complete.
class DsProgressBar extends StatelessWidget {
  final double value;

  final bool onNavy;

  const DsProgressBar({super.key, required this.value, this.onNavy = false});

  @override
  Widget build(BuildContext context) {
    // Fills from empty when it first shows, and slides when the value moves.
    final v = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: MediaQuery.of(context).disableAnimations ? v : 0, end: v),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (_, t, _) => LinearProgressIndicator(
          value: t,
          minHeight: 5,
          backgroundColor: onNavy ? Colors.white.withValues(alpha: 0.18) : AppTheme.primaryLight,
          color: value >= 1
              ? (onNavy ? AppTheme.onNavyGood : AppTheme.accentGreen)
              : (onNavy ? AppTheme.onNavyLine : AppTheme.primaryBlue),
        ),
      ),
    );
  }
}

/// A compact figure: icon tile on the left, label over value on the right.
/// Half the height of DsStat, for a grid of several figures in one card.
class DsStatTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String? caption;
  /// Colours the value (and icon) when the number itself is a warning.
  final Color? tone;
  /// The icon tile's colour pair - one per kind of figure.
  final Color tint;
  final Color tintBg;
  final VoidCallback? onTap;

  const DsStatTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.caption,
    this.tone,
    this.tint = AppTheme.primaryBlue,
    this.tintBg = AppTheme.primaryLight,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: tone == null ? tintBg : tone!.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: tone ?? tint),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: value,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: tone ?? AppTheme.slateDark,
                        letterSpacing: -0.4,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (caption != null)
                      TextSpan(
                        text: '  $caption',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.textMuted),
                      ),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    // A light navy wash on hover, not Material's grey - grey on one cell of
    // a white card read as a stuck or disabled state.
    return InkWell(
      onTap: onTap,
      hoverColor: AppTheme.primaryLight.withValues(alpha: 0.6),
      highlightColor: AppTheme.primaryLight,
      splashColor: Colors.transparent,
      child: content,
    );
  }
}

/// A small status pill ("Paid", "Due ₹200", "In since 9:40").
class DsPill extends StatelessWidget {
  final String text;
  final Color color;

  const DsPill(this.text, {super.key, this.color = AppTheme.slateLight});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(16)),
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
    );
  }
}

/// A money figure that counts up to [value] when it first shows (and
/// glides to a new value when it changes). Off when the phone asks for
/// reduced motion. Shrinks to its space: a wrapped figure misreads.
class DsCountUp extends StatelessWidget {
  final double value;
  final String Function(double) format;
  final TextStyle style;

  const DsCountUp({super.key, required this.value, required this.format, required this.style});

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: MediaQuery.of(context).disableAnimations
          ? Text(format(value), style: style)
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: value),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => Text(format(v.roundToDouble()), style: style),
            ),
    );
  }
}

/// Shrinks its child to 97% while a finger is on it, so a big button feels
/// pressed. Listens only; taps still reach the button underneath.
class DsPressable extends StatefulWidget {
  final Widget child;

  const DsPressable({super.key, required this.child});

  @override
  State<DsPressable> createState() => _DsPressableState();
}

class _DsPressableState extends State<DsPressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: AnimatedScale(
          scale: _down && !MediaQuery.of(context).disableAnimations ? 0.97 : 1,
          duration: const Duration(milliseconds: 110),
          child: widget.child,
        ),
      );
}

/// Cards one under the other on a phone, side by side in as many columns as
/// fit on a bigger screen, dealt left to right.
class DsColumns extends StatelessWidget {
  final List<Widget> children;
  final double minColumnWidth;
  final double gap;

  const DsColumns({super.key, required this.children, this.minColumnWidth = 440, this.gap = 14});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final fit = (c.maxWidth + gap) ~/ (minColumnWidth + gap);
      final count = fit.clamp(1, children.isEmpty ? 1 : children.length);
      Widget column(int n) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: [for (var i = n; i < children.length; i += count) RiseIn(index: i, child: children[i])],
          );
      if (count == 1) return column(0);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: gap,
        children: [for (var n = 0; n < count; n++) Expanded(child: column(n))],
      );
    });
  }
}

/// One choice in a row of filters ("All", "Dues", "VIP"). The picked one is
/// solid navy everywhere, so it never has to be looked for.
class DsFilterChip extends StatelessWidget {
  final String label;
  final int? count;

  /// After the label: a caret on a chip that opens a list.
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;

  const DsFilterChip({super.key, required this.label, this.count, this.icon, required this.selected, this.onTap});

  @override
  Widget build(BuildContext context) {
    const duration = Duration(milliseconds: 160);
    final color = selected ? Colors.white : AppTheme.slateMedium;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: AnimatedContainer(
            duration: duration,
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: ShapeDecoration(
              color: selected ? AppTheme.primaryBlue : Colors.white,
              shape: StadiumBorder(side: BorderSide(color: selected ? AppTheme.primaryBlue : AppTheme.borderSubtle)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // One weight for both states, so picking one never nudges the rest.
                Flexible(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
                ),
                if (icon != null) ...[const SizedBox(width: 6), Icon(icon, size: 12, color: color)],
                if (count != null) ...[
                  const SizedBox(width: 5),
                  Text('$count', style: TextStyle(fontSize: 13, color: color)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
