import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../theme.dart';

/// Option item displayed inside [showAppChoiceSheet] and [AppSelectField].
class AppChoiceOption<T> {
  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Color? iconBackground;

  const AppChoiceOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.iconBackground,
  });
}

/// Opens a clean rounded modal bottom sheet for single-choice selection.
///
/// Returns a record wrapping the chosen value so nullable `T` choices (e.g.
/// `null` for "Unassigned") remain distinguishable from dismissing the sheet.
Future<({T value})?> showAppChoiceSheet<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required List<AppChoiceOption<T>> options,
  T? selected,
}) {
  return showModalBottomSheet<({T value})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.72),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE4E4E7),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.slateDark,
                            letterSpacing: -0.2,
                          ),
                        ),
                        if (subtitle != null && subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                          ),
                        ],
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(ctx),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF4F4F5),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(PhosphorIconsRegular.x, size: 16, color: AppTheme.slateMedium),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (i, opt) in options.indexed) ...[
                        if (i > 0) const SizedBox(height: 6),
                        _ChoiceRow<T>(
                          option: opt,
                          isSelected: opt.value == selected,
                          onTap: () => Navigator.pop(ctx, (value: opt.value)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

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
    final bg = isSelected ? AppTheme.primaryLight.withValues(alpha: 0.75) : Colors.white;
    final border = isSelected ? AppTheme.primarySoft : AppTheme.borderSubtle;
    final iconBg = option.iconBackground ??
        (isSelected ? AppTheme.primaryBlue.withValues(alpha: 0.12) : const Color(0xFFF3F4F6));
    final iconFg = option.iconColor ?? (isSelected ? AppTheme.primaryBlue : AppTheme.slateMedium);

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                        color: AppTheme.slateDark,
                      ),
                    ),
                    if (option.subtitle != null && option.subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        option.subtitle!,
                        maxLines: 1,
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

/// Tappable field control that opens [showAppChoiceSheet] instead of a generic
/// Material dropdown popup menu.
class AppSelectField<T> extends StatelessWidget {
  final String? label;
  final String hint;
  final String sheetTitle;
  final String? sheetSubtitle;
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
    this.sheetSubtitle,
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
    final bg = fillColor ?? (showLabelAbove ? Colors.white : AppTheme.bgSubtle);

    final control = Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppTheme.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          FocusScope.of(context).unfocus();
          final picked = await showAppChoiceSheet<T>(
            context: context,
            title: sheetTitle,
            subtitle: sheetSubtitle,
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
                          fontSize: 11,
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
