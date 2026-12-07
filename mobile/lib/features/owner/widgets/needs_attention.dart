import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data.dart';
import '../../../data/app_data_provider.dart';
import '../../../data/money.dart';
import '../../../theme.dart';
import '../../../widgets/ds.dart';
import 'owner_customers_employees_tab.dart' show FollowUp, followUpFor;

enum AttentionKind { dues, lowStock, dueForVisit }

typedef AttentionItem = ({AttentionKind kind, IconData icon, String title, String subtitle, Color tone});

/// What's waiting on the owner besides staff payments: money owed, stock
/// running low, clients due back. Shown in the bell, which counts these too.
List<AttentionItem> attentionItems(AppData state, DateTime now) {
  final owing = state.bills.where((b) => b.amountDue > 0).toList();
  final dueTotal = owing.fold<double>(0, (sum, b) => sum + b.amountDue);
  final dueClients = owing.map((b) => b.customerId).toSet().length;
  final lowStock = state.dashboard?.lowStockItemCount ?? 0;
  final overdue = state.customers.where((c) => followUpFor(c, now) == FollowUp.overdue).length;
  String s(int n) => n == 1 ? '' : 's';
  return [
    if (dueTotal > 0)
      (kind: AttentionKind.dues, icon: PhosphorIconsRegular.handCoins, title: '${formatInr(dueTotal)} to collect',
          subtitle: 'Owed by $dueClients client${s(dueClients)}', tone: AppTheme.accentAmber),
    if (lowStock > 0)
      (kind: AttentionKind.lowStock, icon: PhosphorIconsRegular.package, title: '$lowStock product${s(lowStock)} low on stock',
          subtitle: 'Restock before they run out', tone: AppTheme.accentRed),
    if (overdue > 0)
      (kind: AttentionKind.dueForVisit, icon: PhosphorIconsRegular.clockCounterClockwise,
          title: '$overdue client${s(overdue)} due for a visit', subtitle: 'No visit in 21 days or more', tone: AppTheme.primaryBlue),
  ];
}

/// The bell's badge: payments to confirm plus one per attention row.
int bellCount(AppData state) => state.pendingPaymentRequestCount + attentionItems(state, DateTime.now()).length;

/// The "Needs attention" card at the top of the bell page. A tap closes the
/// bell and opens where the thing is dealt with.
class NeedsAttentionCard extends ConsumerWidget {
  final void Function(AttentionKind kind) onOpen;

  const NeedsAttentionCard({super.key, required this.onOpen});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appDataProvider).valueOrNull;
    final items = state == null ? const <AttentionItem>[] : attentionItems(state, DateTime.now());
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DsSectionLabel('Needs attention'),
          DsCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const Divider(height: 1, indent: 64, color: AppTheme.borderSubtle),
                  DsListRow(
                    leading: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                          color: items[i].tone.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(10)),
                      child: Icon(items[i].icon, size: 18, color: items[i].tone),
                    ),
                    title: items[i].title,
                    subtitle: items[i].subtitle,
                    onTap: () {
                      Navigator.of(context).pop();
                      onOpen(items[i].kind);
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
