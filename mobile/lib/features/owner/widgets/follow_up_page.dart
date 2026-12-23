import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/client_reminders.dart';
import '../../../data/fuzzy_search.dart';
import '../../../data/models.dart';
import '../../../data/money.dart';
import '../../../router.dart';
import '../../../theme.dart';
import '../../../widgets/app_sub_page.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/whatsapp_send.dart';
import 'client_retention_report.dart';
import 'owner_customers_employees_tab.dart' show OwnerCustomerDetailPage;

/// The groups worth calling back, gentlest first.
const followUpBands = [RecencyBand.green, RecencyBand.yellow, RecencyBand.red];

/// Every client to call back, by group, biggest spenders first.
Map<RecencyBand, List<Customer>> clientsToCallBack(Iterable<Customer> customers, DateTime now) {
  final groups = {for (final b in followUpBands) b: <Customer>[]};
  for (final c in customers) {
    groups[recencyBandFor(c, now)]?.add(c);
  }
  for (final list in groups.values) {
    list.sort((a, b) => b.totalSpent.compareTo(a.totalSpent));
  }
  return groups;
}

void openFollowUp(BuildContext context, RecencyBand band, {ValueChanged<Customer>? onStartBill}) => openAppSubPage(
      context,
      title: 'Clients to call back',
      child: FollowUpPage(band: band, onStartBill: onStartBill),
    );

/// One client to call back: tap for their page, or Call / WhatsApp.
class FollowUpRow extends StatelessWidget {
  final Customer client;
  final String? salonName;
  final ValueChanged<Customer>? onStartBill;

  /// Which list this is, so only its own circle flies (see [FlyingAvatar]).
  final String list;

  const FollowUpRow(this.client, {super.key, required this.list, this.salonName, this.onStartBill});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final due = dueReminders(client, now);
    final tag = '$list-${client.id}';
    return DsListRow(
      leading: FlyingAvatar(tag, client.name),
      title: client.name,
      subtitle: '${due.isNotEmpty ? dueReminderLabel(due, now) : '${daysSinceVisit(client.lastVisitAt!, now)} days'} · ${formatInr(client.totalSpent)}',
      showChevron: false,
      onTap: () => pushAppRoute(
        context,
        OwnerCustomerDetailPage(customerId: client.id, onStartBill: onStartBill, avatarTag: tag),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CallButton(phone: client.phone, tooltip: 'Call ${client.name}'),
          WhatsAppButton(
            phone: client.phone,
            tooltip: 'Message ${client.name} on WhatsApp',
            text: () => winBackMessage(recencyBandFor(client, now)!, client, salonName),
          ),
        ],
      ),
    );
  }
}

class FollowUpPage extends ConsumerStatefulWidget {
  final RecencyBand band;
  final ValueChanged<Customer>? onStartBill;

  const FollowUpPage({super.key, required this.band, this.onStartBill});

  @override
  ConsumerState<FollowUpPage> createState() => _FollowUpPageState();
}

class _FollowUpPageState extends ConsumerState<FollowUpPage> {
  late RecencyBand _band = widget.band;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appDataProvider).valueOrNull;
    if (state == null) return const AppLoadingView();
    final groups = clientsToCallBack(state.customers, DateTime.now());
    final group = groups[_band]!;
    final query = _search.text.trim();
    final shown = forgivingSearch(group, query, (c) => [c.name, c.phone]);
    // Only once some group is too long to scan, whichever one is open.
    final searchable = query.isNotEmpty || groups.values.any((g) => g.length > 8);

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [for (final b in followUpBands) _chip(b, groups[b]!.length)],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      RecencyBandInfo.of(_band).advice,
                      style: const TextStyle(fontSize: 13, color: AppTheme.slateLight, height: 1.4),
                    ),
                    if (searchable) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          hintText: 'Search name or mobile number',
                          prefixIcon: Icon(PhosphorIconsRegular.magnifyingGlass, color: AppTheme.slateLight, size: 18),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              sliver: shown.isEmpty
                  ? SliverToBoxAdapter(
                      child: DsCard(
                        child: Text(
                          query.isEmpty ? 'No one in this group right now.' : 'No client here matches "$query".',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 13, color: AppTheme.slateLight),
                        ),
                      ),
                    )
                  // Built as they scroll into view: hundreds stay smooth.
                  : DecoratedSliver(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.borderSubtle),
                        boxShadow: AppTheme.cardShadow,
                      ),
                      sliver: SliverList.separated(
                        itemCount: shown.length,
                        separatorBuilder: (_, _) => const Divider(height: 1, color: AppTheme.borderSubtle),
                        itemBuilder: (_, i) => Material(
                          type: MaterialType.transparency,
                          child: FollowUpRow(
                            shown[i],
                            key: ValueKey(shown[i].id),
                            list: 'follow-up',
                            salonName: state.settings?.salonName,
                            onStartBill: widget.onStartBill,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(RecencyBand band, int count) {
    final selected = band == _band;
    return ChoiceChip(
      key: Key('followUp_${band.name}'),
      label: Text('${RecencyBandInfo.of(band).name} $count'),
      // Tight enough for all three on one line of an ordinary phone.
      labelPadding: const EdgeInsets.symmetric(horizontal: 3),
      selected: selected,
      onSelected: (_) => setState(() => _band = band),
      showCheckmark: false,
      selectedColor: AppTheme.primaryLight,
      backgroundColor: Colors.white,
      shape: const StadiumBorder(),
      side: const BorderSide(color: AppTheme.borderSubtle),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        color: selected ? AppTheme.primaryBlue : AppTheme.slateMedium,
      ),
    );
  }
}
