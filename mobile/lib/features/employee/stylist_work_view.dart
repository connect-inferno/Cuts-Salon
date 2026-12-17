import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../data/app_data.dart';
import '../../data/models.dart';
import '../../data/money.dart';
import '../../data/staff_advance.dart';
import '../../data/whatsapp_messages.dart';
import '../../firebase/salon_firestore.dart' show SalonFirestore;
import '../../theme.dart';
import '../../widgets/app_sub_page.dart';
import '../../widgets/ds.dart';
import '../../widgets/liquid_nav_bar.dart';
import '../../widgets/whatsapp_send.dart';

const List<String> _kMonthAbbrevs = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// What this person has done: services performed and products sold, with
/// counts, takings and commission, for today / this week / this month.
/// Built from the bills already loaded (their own lines only), so it costs
/// no extra reads.
class StylistWorkView extends ConsumerStatefulWidget {
  final EmployeeProfile profile;
  final AppData state;

  /// False when someone else looks at this person's work (owner, front desk):
  /// "Services done" instead of "Services you did".
  final bool self;

  /// False for the front desk: no commission (she never sees pay).
  final bool showCommission;

  /// The owner's "Send on WhatsApp" with this period's figures.
  final bool canSendEarnings;

  const StylistWorkView({
    super.key,
    required this.profile,
    required this.state,
    this.self = true,
    this.showCommission = true,
    this.canSendEarnings = false,
  });

  @override
  ConsumerState<StylistWorkView> createState() => _StylistWorkViewState();
}

class _WorkLine {
  final String name;
  int count = 0;
  double amount = 0;
  _WorkLine(this.name);
}

class _StylistWorkViewState extends ConsumerState<StylistWorkView> {
  // 0 = today, 1 = this week, 2 = this month
  int _period = 2;
  static const _periodLabels = ['Today', 'This week', 'This month'];

  DateTime _periodStart(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    switch (_period) {
      case 0:
        return today;
      case 1:
        return today.subtract(Duration(days: today.weekday - 1));
      default:
        return DateTime(now.year, now.month, 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final start = _periodStart(now);
    final me = widget.profile.id;

    final services = <String, _WorkLine>{};
    final products = <String, _WorkLine>{};
    final clients = <String, _WorkLine>{};
    var takings = 0.0;
    var commission = 0.0;
    var serviceCount = 0;
    var productCount = 0;

    for (final bill in widget.state.bills) {
      final at = bill.createdAt;
      if (at == null || at.isBefore(start)) continue;
      final mine = bill.items.where((i) => i.employeeId == me).toList();
      if (mine.isEmpty) continue;
      final client = clients.putIfAbsent(bill.customerId, () => _WorkLine(bill.customerName ?? 'Client'))..count += 1;
      for (final item in mine) {
        final amount = item.unitPrice * item.quantity - item.discountAmount;
        takings += amount;
        client.amount += amount;
        commission += item.calculatedCommission;
        if (item.type == 'SERVICE') {
          final key = item.serviceName ?? 'Service';
          final line = services.putIfAbsent(key, () => _WorkLine(key));
          line.count += item.quantity;
          line.amount += amount;
          serviceCount += item.quantity;
        } else {
          final key = item.productName ?? 'Product';
          final line = products.putIfAbsent(key, () => _WorkLine(key));
          line.count += item.quantity;
          line.amount += amount;
          productCount += item.quantity;
        }
      }
    }

    int byCount(_WorkLine a, _WorkLine b) =>
        b.count != a.count ? b.count.compareTo(a.count) : b.amount.compareTo(a.amount);
    final serviceRows = services.values.toList()..sort(byCount);
    final productRows = products.values.toList()..sort(byCount);
    final clientRows = clients.values.toList()..sort(byCount);

    // The app holds the salon's newest bills only (SalonFirestore
    // .billsPageSize). If the oldest one loaded is newer than the period
    // start, older bills in the period aren't counted - say so.
    final loaded = widget.state.bills.where((b) => b.createdAt != null).toList();
    DateTime? oldestLoaded;
    if (loaded.isNotEmpty && widget.state.loadedBillCount >= SalonFirestore.billsPageSize) {
      oldestLoaded = loaded.map((b) => b.createdAt!).reduce((a, b) => a.isBefore(b) ? a : b);
      if (!oldestLoaded.isAfter(start)) oldestLoaded = null;
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, LiquidNavBar.barInset + 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < _periodLabels.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _periodChip(i),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _tile(PhosphorIconsRegular.scissors, AppTheme.accentBlueBg, AppTheme.accentBlue, '$serviceCount', 'Services'),
              const SizedBox(width: 10),
              _tile(PhosphorIconsRegular.package, AppTheme.accentVioletBg, AppTheme.accentViolet, '$productCount', 'Products'),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _tile(PhosphorIconsRegular.receipt, AppTheme.accentOrangeBg, AppTheme.accentOrange, formatInr(takings),
                  widget.self ? 'Billed by you' : 'Billed'),
              const SizedBox(width: 10),
              if (widget.showCommission)
                _tile(PhosphorIconsRegular.money, AppTheme.accentGreenBg, AppTheme.accentGreen, formatInr(commission),
                    widget.self ? 'Your commission' : 'Commission')
              else
                _tile(PhosphorIconsRegular.users, AppTheme.accentGreenBg, AppTheme.accentGreen, '${clients.length}', 'Clients'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${clients.length} client${clients.length == 1 ? '' : 's'} served',
            style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
          ),
          if (oldestLoaded != null) ...[
            const SizedBox(height: 4),
            Text(
              'Counts cover bills from ${oldestLoaded.day} ${_kMonthAbbrevs[oldestLoaded.month - 1]} on.',
              style: const TextStyle(fontSize: 12, color: AppTheme.accentAmber),
            ),
          ],
          if (widget.canSendEarnings && whatsappNumberOk(widget.profile.phone)) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () => sendWhatsApp(
                ScaffoldMessenger.of(context),
                widget.profile.phone,
                earningsText(
                  name: widget.profile.name,
                  period: _periodLabels[_period].toLowerCase(),
                  services: serviceCount,
                  products: productCount,
                  billed: takings,
                  commission: commission,
                  advances: advancesSince(ref.read(staffAdvancesProvider).valueOrNull ?? const [], widget.profile.id, start),
                  salon: widget.state.settings?.salonName,
                ),
              ),
              icon: const Icon(PhosphorIconsRegular.whatsappLogo, size: 18),
              label: Text('Send ${_periodLabels[_period].toLowerCase()}\'s figures on WhatsApp'),
            ),
          ],
          const SizedBox(height: 18),
          _section(widget.self ? 'Services you did' : 'Services done', serviceRows,
              'No services yet ${_periodLabels[_period].toLowerCase()}.'),
          const SizedBox(height: 16),
          _section(widget.self ? 'Products you sold' : 'Products sold', productRows,
              'No products sold ${_periodLabels[_period].toLowerCase()}.'),
          const SizedBox(height: 16),
          _section(widget.self ? 'Your clients' : 'Clients', clientRows,
              'No clients yet ${_periodLabels[_period].toLowerCase()}.'),
        ],
      ),
    );
  }

  Widget _periodChip(int i) {
    final selected = _period == i;
    return InkWell(
      onTap: () => setState(() => _period = i),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primaryLight : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? const Color(0xFFC3D0E2) : AppTheme.borderSubtle),
        ),
        child: Text(
          _periodLabels[i],
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? AppTheme.primaryBlue : AppTheme.slateMedium,
          ),
        ),
      ),
    );
  }

  Widget _tile(IconData icon, Color bg, Color fg, String value, String label) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.borderSubtle),
          boxShadow: AppTheme.cardShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 17, color: fg),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                  ),
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, List<_WorkLine> rows, String empty) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSubtle),
        boxShadow: AppTheme.cardShadow,
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
          const SizedBox(height: 6),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(empty, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
            )
          else
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: AppTheme.borderSubtle),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        rows[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: AppTheme.primaryLight, borderRadius: BorderRadius.circular(10)),
                      child: Text('× ${rows[i].count}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue)),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 72,
                      child: Text(
                        formatInr(rows[i].amount),
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                      ),
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }
}

/// "Work" on a stylist's page (owner and front desk): opens [StylistWorkView]
/// for them. The owner also gets commission and "Send on WhatsApp".
class StylistWorkRow extends StatelessWidget {
  final EmployeeProfile employee;
  final AppData state;
  final bool owner;

  const StylistWorkRow({super.key, required this.employee, required this.state, required this.owner});

  @override
  Widget build(BuildContext context) {
    return DsCard(
      padding: EdgeInsets.zero,
      child: DsListRow(
        leading: const Icon(PhosphorIconsRegular.scissors, size: 20, color: AppTheme.primaryBlue),
        title: owner ? 'Work and earnings' : 'Work',
        subtitle: owner ? 'Services, clients, commission - send on WhatsApp' : 'Services, products and clients',
        onTap: () => openAppSubPage(
          context,
          title: employee.name,
          subtitle: owner ? 'Work and earnings' : 'Work',
          child: StylistWorkView(
            profile: employee,
            state: state,
            self: false,
            showCommission: owner,
            canSendEarnings: owner,
          ),
        ),
      ),
    );
  }
}
