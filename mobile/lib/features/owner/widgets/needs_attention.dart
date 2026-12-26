import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/client_reminders.dart';
import '../../../data/models.dart';
import '../../../data/money.dart';
import '../../../data/notices.dart';
import '../../../data/salon_plan.dart';
import '../../../theme.dart';
import '../../../router.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/motion.dart';
import '../../../widgets/whatsapp_send.dart';
import 'owner_customers_employees_tab.dart' show FollowUp, OwnerCustomerDetailPage, followUpFor;

enum AttentionKind { planEnding, payNotSet, dues, lowStock, dueForVisit }

typedef AttentionItem = ({AttentionKind kind, IconData icon, String title, String subtitle, Color tone});

/// What's waiting on the owner besides staff payments: pay to set for
/// stylists the front desk added, money owed, stock
/// running low, clients due back. Shown in the bell, which counts these too.
List<AttentionItem> attentionItems(AppData state, DateTime now) {
  final owing = state.unpaidBills;
  final dueTotal = owing.fold<double>(0, (sum, b) => sum + b.amountDue);
  final dueClients = owing.map((b) => b.customerId).toSet().length;
  final lowStock = state.dashboard?.lowStockItemCount ?? 0;
  // Without the client list there is no page to call them back from.
  final hasClients = state.plan.has(SalonFeature.clients);
  final back = state.customers.where((c) => followUpFor(c, now) == FollowUp.overdue).toList();
  // Clients with their own reminder are named one by one (clientNotices), so
  // this row is only needed when someone else is due too. It still counts
  // everybody, because that is the list it opens.
  final overdue = back.any((c) => dueReminders(c, now).isEmpty) ? back.length : 0;
  final noPay = state.employees.where((e) => e.active && e.payMissing).toList();
  String s(int n) => n == 1 ? '' : 's';
  // Owner only: nobody else's copy of the plan carries its end date.
  final daysLeft = state.plan.daysLeft(now);
  return [
    if (daysLeft != null && daysLeft <= 30)
      (kind: AttentionKind.planEnding, icon: PhosphorIconsRegular.calendarCheck,
          title: switch (daysLeft) {
            < 0 => 'Your plan has ended. Renew it',
            0 => 'Your plan ends today',
            1 => 'Your plan ends tomorrow',
            _ => 'Your plan ends in $daysLeft days',
          },
          subtitle: 'See your plan', tone: daysLeft < 0 ? AppTheme.accentRed : AppTheme.accentAmber),
    if (noPay.isNotEmpty)
      (kind: AttentionKind.payNotSet, icon: PhosphorIconsRegular.userPlus,
          title: noPay.length == 1
              ? 'Set salary and commission for ${noPay.first.name}'
              : 'Set salary and commission for ${noPay.length} new team members',
          subtitle: 'Added by the front desk', tone: AppTheme.accentAmber),
    if (dueTotal > 0)
      (kind: AttentionKind.dues, icon: PhosphorIconsRegular.handCoins, title: '${formatInr(dueTotal)} due from $dueClients client${s(dueClients)}',
          subtitle: 'Open Dues to collect it', tone: AppTheme.accentAmber),
    if (lowStock > 0)
      (kind: AttentionKind.lowStock, icon: PhosphorIconsRegular.package, title: '$lowStock product${s(lowStock)} low on stock',
          subtitle: 'Restock before they run out', tone: AppTheme.accentRed),
    if (overdue > 0 && hasClients)
      (kind: AttentionKind.dueForVisit, icon: PhosphorIconsRegular.clockCounterClockwise,
          title: '$overdue client${s(overdue)} due back', subtitle: 'Call or message them', tone: AppTheme.accentBlue),
  ];
}

/// The client notices not yet marked done.
List<ClientNotice> openNotices(AppData state, Set<String> done, DateTime now) =>
    [
      if (state.plan.has(SalonFeature.clients))
        for (final n in clientNotices(state, now)) if (!done.contains(n.id)) n,
    ];

/// The bell's badge: payments to confirm plus one per row on its page.
int bellCount(AppData state, Set<String> done) {
  final now = DateTime.now();
  return state.pendingPaymentRequestCount + attentionItems(state, now).length + openNotices(state, done, now).length;
}

/// What needs doing: clients to message (birthdays, reminders, packages about
/// to end), then the salon's own jobs. In full on the bell page; on Home
/// ([onSeeAll] set) one card with the first few.
class NeedsAttentionCard extends ConsumerStatefulWidget {
  final void Function(AttentionKind kind) onOpen;
  final ValueChanged<Customer>? onStartBill;
  final VoidCallback? onSeeAll;

  /// How many rows Home shows.
  final int limit;

  const NeedsAttentionCard({super.key, required this.onOpen, this.onStartBill, this.onSeeAll, this.limit = 3});

  @override
  ConsumerState<NeedsAttentionCard> createState() => _NeedsAttentionCardState();
}

class _NeedsAttentionCardState extends ConsumerState<NeedsAttentionCard> {
  static const _firstFew = 6;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appDataProvider).valueOrNull;
    if (state == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final notices = openNotices(state, ref.watch(doneNoticesProvider), now);
    final items = attentionItems(state, now);
    final salon = state.settings?.salonName;
    final total = notices.length + items.length;

    Widget notice(ClientNotice n) => _NoticeRow(n,
        key: ValueKey(n.id), list: widget.onSeeAll == null ? 'bell' : 'home', salon: salon, onStartBill: widget.onStartBill);

    if (widget.onSeeAll != null) {
      if (total == 0) return const SizedBox.shrink();
      // One place is kept for the salon's own jobs, so a day full of
      // birthdays doesn't hide the dues.
      final clients = notices.take(items.isEmpty ? widget.limit : widget.limit - 1).toList();
      final jobs = items.take(widget.limit - clients.length).toList();
      return _card('Needs attention', [for (final n in clients) notice(n), for (final i in jobs) _itemRow(i)],
          action: total > clients.length + jobs.length ? 'See all $total' : 'See all', onAction: widget.onSeeAll);
    }

    if (total == 0) {
      return _card('All caught up', const [
        Padding(
          padding: EdgeInsets.only(top: 2, right: 8, bottom: 10),
          child: Text('Birthdays, client reminders, dues and anything else that needs you will show here.',
              style: TextStyle(fontSize: 13, height: 1.4, color: AppTheme.slateLight)),
        ),
      ]);
    }
    final shown = _all ? notices : notices.take(_firstFew).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notices.isNotEmpty)
          RiseIn(
            index: 0,
            child: _card(
              'Clients to message',
              [for (final n in shown) notice(n)],
              action: shown.length < notices.length ? 'Show all ${notices.length}' : null,
              onAction: () => setState(() => _all = true),
            ),
          ),
        if (items.isNotEmpty)
          RiseIn(index: 1, child: _card('Around the salon', [for (final i in items) _itemRow(i)])),
      ],
    );
  }

  Widget _card(String title, List<Widget> rows, {String? action, VoidCallback? onAction}) => Padding(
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
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: DsSectionTitle(title, actionLabel: action, onAction: onAction),
                ),
                const SizedBox(height: 4),
                for (final (i, row) in rows.indexed) ...[
                  if (i > 0) const Divider(height: 1, indent: 50, color: AppTheme.bgMuted),
                  row,
                ],
              ],
            ),
          ),
        ),
      );

  Widget _itemRow(AttentionItem item) => InkWell(
        onTap: () {
          // The bell page closes first; Home has nothing to close.
          if (widget.onSeeAll == null) Navigator.of(context).pop();
          widget.onOpen(item.kind);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: item.tone.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(10)),
                child: Icon(item.icon, size: 18, color: item.tone),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(item.title, style: const TextStyle(fontSize: 14, color: AppTheme.slateDark)),
              ),
              const Icon(Icons.chevron_right_rounded, size: 20, color: AppTheme.textMuted),
            ],
          ),
        ),
      );
}

/// One client to message: tap for their page, WhatsApp with the text ready,
/// or tick it off (on this device only, with Undo).
class _NoticeRow extends ConsumerWidget {
  final ClientNotice notice;
  final String list;
  final String? salon;
  final ValueChanged<Customer>? onStartBill;

  const _NoticeRow(this.notice, {super.key, required this.list, this.salon, this.onStartBill});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = notice.client;
    // The same client can have a birthday and a reminder: one tag per row.
    final tag = '$list-${notice.id}';
    final (icon, tone) = switch (notice.kind) {
      NoticeKind.birthday => (PhosphorIconsFill.cake, AppTheme.accentRose),
      NoticeKind.reminder => (PhosphorIconsFill.bellRinging, AppTheme.accentBlue),
      NoticeKind.package => (PhosphorIconsFill.ticket, AppTheme.accentViolet),
    };
    final message = notice.message;
    return InkWell(
      onTap: () => pushAppRoute(
        context,
        OwnerCustomerDetailPage(customerId: client.id, onStartBill: onStartBill, avatarTag: tag),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            FlyingAvatar(tag, client.name),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(client.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 13, color: tone)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(notice.text, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, height: 1.3, color: AppTheme.slateMedium)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (message != null)
              WhatsAppButton(
                phone: client.phone,
                tooltip: 'Message ${client.name} on WhatsApp',
                text: () => message(salon),
              ),
            IconButton(
              tooltip: 'Mark done',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: const Icon(PhosphorIconsRegular.check, size: 19, color: AppTheme.textMuted),
              onPressed: () {
                // Read now: this row is gone by the time Undo is tapped.
                final done = ref.read(doneNoticesProvider.notifier)..done(notice.id);
                showUndo(ScaffoldMessenger.of(context), '${client.name} marked done', () async => done.undo(notice.id));
              },
            ),
          ],
        ),
      ),
    );
  }
}
