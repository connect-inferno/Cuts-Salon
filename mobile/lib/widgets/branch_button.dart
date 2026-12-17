import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/app_data_provider.dart';
import '../data/models.dart';
import '../theme.dart';
import 'searchable_picker.dart';

/// "Which branch?" for any page. Nothing at all in a salon with one branch
/// (or none): there it is just the salon.
class BranchFilter extends ConsumerWidget {
  /// Null = all branches.
  final String? value;
  final String title;
  final ValueChanged<String?> onChanged;
  final bool allowAll;
  final bool pill;

  const BranchFilter({
    super.key,
    required this.value,
    required this.title,
    required this.onChanged,
    this.allowAll = true,
    this.pill = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final branches = ref.watch(appDataProvider).valueOrNull?.branches ?? const <Branch>[];
    if (branches.length < 2) return const SizedBox.shrink();
    const all = '';
    final names = {for (final b in branches) b.id: b.name};
    final button = BranchButton(
      label: names[value] ?? 'All branches',
      tooltip: title,
      pill: pill,
      onTap: () async {
        final picked = await showSearchablePicker<String>(
          context: context,
          title: title,
          items: [if (allowAll) all, ...names.keys],
          labelOf: (id) => names[id] ?? 'All branches',
          selected: value ?? (allowAll ? all : null),
          searchHint: 'Search branches',
        );
        if (picked != null) onChanged(names.containsKey(picked) ? picked : null);
      },
    );
    // A pill stands on its own line in a page; a header button doesn't.
    return pill
        ? Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(bottom: 12), child: button))
        : button;
  }
}

/// The branch switch in a page header (Billing, Services): the chosen
/// branch's name and a caret. Shown only to a salon with several branches.
class BranchButton extends StatelessWidget {
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool pill;

  const BranchButton({
    super.key,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.pill = false,
  });

  @override
  Widget build(BuildContext context) {
    if (pill) {
      return Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.white,
          shape: StadiumBorder(side: BorderSide(color: AppTheme.borderSubtle)),
          child: InkWell(
            onTap: onTap,
            customBorder: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150, minHeight: 34),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      PhosphorIconsRegular.storefront,
                      size: 14,
                      color: AppTheme.slateMedium,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.slateDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      PhosphorIconsBold.caretDown,
                      size: 11,
                      color: AppTheme.slateMedium,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 150, minHeight: 44),
          // Plain text and a caret, as the design has it - a boxed button
          // squeezed the page title in a phone's app bar.
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.slateDark,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                PhosphorIconsBold.caretDown,
                size: 12,
                color: AppTheme.slateMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
