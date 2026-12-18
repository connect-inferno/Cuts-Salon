import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data.dart';
import '../../../data/app_data_provider.dart';
import '../../../data/money.dart';
import '../../../theme.dart';
import '../../../widgets/ds.dart';
import 'owner_customers_employees_tab.dart' show FollowUp, followUpFor;

enum AttentionKind { payNotSet, dues, lowStock, dueForVisit }

typedef AttentionItem = ({AttentionKind kind, IconData icon, String title, String subtitle, Color tone});

/// What's waiting on the owner besides staff payments: pay to set for
/// stylists the front desk added, money owed, stock
/// running low, clients due back. Shown in the bell, which counts these too.
List<AttentionItem> attentionItems(AppData state, DateTime now) {
  final owing = state.unpaidBills;
  final dueTotal = owing.fold<double>(0, (sum, b) => sum + b.amountDue);
  final dueClients = owing.map((b) => b.customerId).toSet().length;
  final lowStock = state.dashboard?.lowStockItemCount ?? 0;
  final overdue = state.customers.where((c) => followUpFor(c, now) == FollowUp.overdue).length;
  final noPay = state.employees.where((e) => e.active && e.payMissing).toList();
  String s(int n) => n == 1 ? '' : 's';
  return [
    if (noPay.isNotEmpty)
      (kind: AttentionKind.payNotSet, icon: PhosphorIconsRegular.userPlus,
          title: noPay.length == 1
              ? 'Set salary and commission for ${noPay.first.name}'
              : 'Set salary and commission for ${noPay.length} new team members',
          subtitle: 'Added by the front desk', tone: AppTheme.accentAmber),
    if (dueTotal > 0)
      (kind: AttentionKind.dues, icon: PhosphorIconsRegular.handCoins, title: '${formatInr(dueTotal)} to collect from $dueClients client${s(dueClients)}',
          subtitle: 'Owed by $dueClients client${s(dueClients)}', tone: AppTheme.accentAmber),
    if (lowStock > 0)
      (kind: AttentionKind.lowStock, icon: PhosphorIconsRegular.package, title: '$lowStock product${s(lowStock)} low on stock',
          subtitle: 'Restock before they run out', tone: AppTheme.accentRed),
    if (overdue > 0)
      (kind: AttentionKind.dueForVisit, icon: PhosphorIconsRegular.clockCounterClockwise,
          title: '$overdue client${s(overdue)} due back', subtitle: 'No visit in 21 days or more', tone: AppTheme.primaryBlue),
  ];
}

/// The bell's badge: payments to confirm plus one per attention row.
int bellCount(AppData state) => state.pendingPaymentRequestCount + attentionItems(state, DateTime.now()).length;

/// The "Needs attention" card at the top of the bell page, and on Home on a
/// big screen. A tap closes the bell and opens where the thing is dealt with.
class NeedsAttentionCard extends ConsumerWidget {
  final void Function(AttentionKind kind) onOpen;

  /// False on Home, where there is no bell page to close first.
  final bool closesPage;

  const NeedsAttentionCard({super.key, required this.onOpen, this.closesPage = true});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appDataProvider).valueOrNull;
    final items = state == null ? const <AttentionItem>[] : attentionItems(state, DateTime.now());
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DsCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
        // Rows that are handled fold away instead of vanishing.
        child: AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Needs attention',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
            const SizedBox(height: 4),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 48, color: AppTheme.bgMuted),
              InkWell(
                onTap: () {
                  if (closesPage) Navigator.of(context).pop();
                  onOpen(items[i].kind);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                            color: items[i].tone.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(10)),
                        child: Icon(items[i].icon, size: 17, color: items[i].tone),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(items[i].title, style: const TextStyle(fontSize: 14, color: AppTheme.slateDark)),
                      ),
                      const Icon(Icons.chevron_right_rounded, size: 20, color: AppTheme.textMuted),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        ),
      ),
    );
  }
}
