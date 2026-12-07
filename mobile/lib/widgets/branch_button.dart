import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../theme.dart';

/// The branch switch in a page header (Billing, Services): the chosen
/// branch's name and a caret. Shown only to a salon with several branches.
class BranchButton extends StatelessWidget {
  final String label;
  final String tooltip;
  final VoidCallback onTap;

  const BranchButton({super.key, required this.label, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 150, minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.bgSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppTheme.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(PhosphorIconsRegular.storefront, size: 15, color: AppTheme.primaryBlue),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(PhosphorIconsBold.caretDown, size: 11, color: AppTheme.slateLight),
            ],
          ),
        ),
      ),
    );
  }
}
