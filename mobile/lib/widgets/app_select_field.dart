import 'package:flutter/material.dart';
import 'dropdown.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../theme.dart';

/// Option item displayed inside [showAppChoices] and [AppSelectField].
class AppChoiceOption<T> {
  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Color? iconBackground;

  /// Red: takes something away.
  final bool danger;

  const AppChoiceOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.iconBackground,
    this.danger = false,
  });
}

/// A short list to pick one thing from, dropped down from [anchor] - a menu
/// button or a field.
///
/// Returns a record wrapping the chosen value so nullable `T` choices (e.g.
/// `null` for "Unassigned") remain distinguishable from dismissing the list.
Future<({T value})?> showAppChoices<T>({
  required BuildContext anchor,
  required String title,
  required List<AppChoiceOption<T>> options,
  T? selected,
}) =>
    showDropdown<({T value})>(
      anchor: anchor,
      title: title,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final opt in options)
              _ChoiceRow<T>(
                option: opt,
                isSelected: opt.value == selected,
                onTap: () => Navigator.pop(ctx, (value: opt.value)),
              ),
          ],
        ),
      ),
    );

class _ChoiceRow<T> extends StatelessWidget {
  final AppChoiceOption<T> option;
  final bool isSelected;
  final VoidCallback onTap;

  const _ChoiceRow({
    required this.option,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final iconBg = option.iconBackground ??
        (isSelected ? AppTheme.primaryBlue.withValues(alpha: 0.12) : const Color(0xFFF3F4F6));
    final iconFg = option.iconColor ?? (isSelected ? AppTheme.primaryBlue : AppTheme.slateMedium);

    return Material(
      color: isSelected ? AppTheme.primaryLight : Colors.white,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            children: [
              if (option.icon != null) ...[
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(option.icon, size: 18, color: iconFg),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      option.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                        color: option.danger ? AppTheme.accentRed : AppTheme.slateDark,
                      ),
                    ),
                    if (option.subtitle != null && option.subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        option.subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                      ),
                    ],
                  ],
                ),
              ),
              if (isSelected) ...[
                const SizedBox(width: 8),
                const Icon(PhosphorIconsBold.check, size: 17, color: AppTheme.primaryBlue),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Tappable field control that opens [showAppChoices] instead of a generic
/// Material dropdown popup menu.
class AppSelectField<T> extends StatelessWidget {
  final String? label;
  final String hint;
  final String sheetTitle;
  final T? value;
  final List<AppChoiceOption<T>> options;
  final ValueChanged<T> onChanged;
  final IconData? icon;
  final Color? fillColor;
  final bool showLabelAbove;

  const AppSelectField({
    super.key,
    this.label,
    this.hint = 'Select',
    required this.sheetTitle,
    required this.value,
    required this.options,
    required this.onChanged,
    this.icon,
    this.fillColor,
    this.showLabelAbove = false,
  });

  @override
  Widget build(BuildContext context) {
    final match = options.where((o) => o.value == value).firstOrNull;
    final activeIcon = match?.icon ?? icon;
    final activeIconColor = match?.iconColor ?? AppTheme.slateLight;
    // The same fill and edge as the text boxes around it, so a form in a
    // pop-up (AppDialog) reads as one set of boxes.
    final boxes = Theme.of(context).inputDecorationTheme;
    final bg = fillColor ?? (showLabelAbove ? Colors.white : boxes.fillColor);

    final control = Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: boxes.enabledBorder?.borderSide ?? BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          FocusScope.of(context).unfocus();
          final picked = await showAppChoices<T>(
            anchor: context,
            title: sheetTitle,
            options: options,
            selected: value,
          );
          if (picked != null) {
            onChanged(picked.value);
          }
        },
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 13,
            vertical: (!showLabelAbove && label != null) ? 9 : 12,
          ),
          child: Row(
            children: [
              if (activeIcon != null) ...[
                Icon(activeIcon, size: 18, color: activeIconColor),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!showLabelAbove && label != null) ...[
                      Text(
                        label!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.slateLight,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      match?.label ?? hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: match != null ? FontWeight.w500 : FontWeight.w400,
                        color: match != null ? AppTheme.slateDark : AppTheme.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(PhosphorIconsRegular.caretDown, size: 15, color: AppTheme.slateLight),
            ],
          ),
        ),
      ),
    );

    if (!showLabelAbove || label == null) return control;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label!,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
        ),
        const SizedBox(height: 6),
        control,
      ],
    );
  }
}
