import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app_dialog.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/app_data.dart';
import '../data/app_data_provider.dart';
import '../data/models.dart';
import '../features/auth/auth_provider.dart';
import '../features/owner/widgets/owner_billing_inventory_expenses_tab.dart' show OwnerBillingTab;
import '../theme.dart';
import 'app_sub_page.dart';
import 'ds.dart';
import '../data/gstin.dart';
import 'dues_view.dart';
import 'open_link.dart';

/// Bill history for the Billing section.
///
/// Until now the app could *create* bills but had nowhere to look one up:
/// a bill was only visible from the customer it belonged to, from the
/// Pending Payments page (and only while it was unpaid), or aggregated
/// beyond recognition in Reports. So "what did we bill this morning" and
/// "pull up that invoice again" had no answer. This is that answer, and it
/// lives inside Billing rather than as yet another top-level page.
class BillHistoryView extends StatefulWidget {
  final AppData state;

  /// Opens a bill's customer, when the host page can navigate there.
  final void Function(Customer customer)? onOpenCustomer;

  /// Opens the reports page.
  final VoidCallback? onOpenReports;

  /// When set, only bills this employee worked on are listed, and the
  /// summary tiles count only those. Staff see their own counter, the owner
  /// sees the salon's - same widget, so the two can never drift into
  /// formatting a bill differently.
  final String? onlyEmployeeId;

  /// When set, only this branch's bills are listed and counted. Null is every
  /// branch.
  final String? branchId;

  const BillHistoryView({
    super.key,
    required this.state,
    this.onOpenCustomer,
    this.onOpenReports,
    this.onlyEmployeeId,
    this.branchId,
  });

  @override
  State<BillHistoryView> createState() => _BillHistoryViewState();
}

const _kMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _rupees(double amount) {
  final whole = amount.round().toString();
  if (whole.length <= 3) return '₹$whole';
  final last3 = whole.substring(whole.length - 3);
  final rest = whole.substring(0, whole.length - 3);
  final grouped = rest.replaceAllMapped(RegExp(r'\B(?=(\d{2})+(?!\d))'), (m) => ',');
  return '₹$grouped,$last3';
}

bool _isToday(DateTime? d) {
  if (d == null) return false;
  final now = DateTime.now();
  return d.year == now.year && d.month == now.month && d.day == now.day;
}

/// Pinned header for the bill history list.
///
/// The header used to sit outside the scroll view entirely, so the summary
/// tiles, search box and filters ate a fixed slice of the screen no matter
/// how far down the list you were. This scrolls it instead - but pinned, and
/// collapsing rather than leaving: the two tiles shrink into a single-line
/// strip and the search box and filter chips stay put, so the list gets most
/// of the viewport without the figures or the controls going away.
///
/// A pinned header has to declare its extents before laying anything out, so
/// the three heights below are fixed. Every widget measured by them is
/// single-line (maxLines: 1 / ellipsis), which is what makes that safe -
/// `bill_history_header_test.dart` pumps this at several widths and fails on
/// any overflow if one of these drifts out of date.
class _HistoryHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget controls;

  const _HistoryHeaderDelegate({required this.controls});

  static const double _controlsH = 100; // search field + 12 gap + chip row
  static const double _topPad = 14;
  static const double _bottomPad = 12;

  @override
  double get maxExtent => _topPad + _controlsH + _bottomPad;

  @override
  double get minExtent => _topPad + _controlsH + _bottomPad;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      color: AppTheme.bgSurface,
      padding: const EdgeInsets.fromLTRB(16, _topPad, 16, _bottomPad),
      child: controls,
    );
  }

  @override
  bool shouldRebuild(_HistoryHeaderDelegate old) => old.controls != controls;
}

class _BillHistoryViewState extends State<BillHistoryView> {
  final _searchController = TextEditingController();
  String _filter = 'All';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Every bill this view is allowed to show, before search and filters.
  List<Bill> get _scopedBills {
    final branch = widget.branchId;
    final all = [...widget.state.bills, ...widget.state.cancelledBills];
    final bills = branch == null ? all : all.where((b) => b.branchId == branch).toList();
    final id = widget.onlyEmployeeId;
    if (id == null) return bills;
    return bills
        .where((b) => b.items.any((i) => i.employeeId == id))
        .toList();
  }

  List<Bill> _visibleBills() {
    final q = _searchController.text.toLowerCase().trim();

    // Newest first - a history that opens on the oldest bill is a list you
    // have to scroll to the bottom of to use.
    final bills = [..._scopedBills]..sort((a, b) {
        final at = a.createdAt;
        final bt = b.createdAt;
        if (at == null && bt == null) return 0;
        if (at == null) return 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      });

    return bills.where((bill) {
      switch (_filter) {
        case 'Today':
          if (!_isToday(bill.createdAt)) return false;
          break;
        case 'Unpaid':
          if (bill.isCancelled || bill.isFullyPaid) return false;
          break;
        case 'Paid':
          if (bill.isCancelled || !bill.isFullyPaid) return false;
          break;
        case 'Cancelled':
          if (!bill.isCancelled) return false;
          break;
      }
      if (q.isEmpty) return true;
      final customerName = _customerNameFor(bill).toLowerCase();
      return bill.invoiceNumber.toLowerCase().contains(q) || customerName.contains(q);
    }).toList();
  }

  String _customerNameFor(Bill bill) {
    if (bill.customerName?.isNotEmpty == true) return bill.customerName!;
    final match = widget.state.customers.where((c) => c.id == bill.customerId);
    return match.isEmpty ? 'Walk-in' : match.first.name;
  }

  @override
  Widget build(BuildContext context) {
    final bills = _visibleBills();
    final isMobile = MediaQuery.of(context).size.width < 768;

    final scoped = _scopedBills;
    final todayBills = scoped.where((b) => !b.isCancelled && _isToday(b.createdAt)).toList();

    // Payment-method breakdown from today's bills only.
    // Collected amounts rather than billed totals, each under the method it
    // actually arrived by - a balance later cleared by card is card money,
    // not the bill's original method's.
    double todayCash = 0, todayUpi = 0, todayCard = 0;
    for (final b in todayBills) {
      b.collectedByMethod.forEach((method, amount) {
        switch (method) {
          case 'UPI':
            todayUpi += amount;
          case 'CARD':
            todayCard += amount;
          case kPackageMethod:
            // Credit bought earlier, not money in the till today.
            break;
          default:
            // CASH, and anything taken at the counter on a PENDING bill
            // (no method recorded for it), which was always shown as cash.
            todayCash += amount;
        }
      });
    }

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isMobile ? double.infinity : 680),
        child: CustomScrollView(
          slivers: [
            // Today's Collections table — scrolls away with the list so it
            // doesn't compete for space with the pinned search header.
            SliverToBoxAdapter(
              child: _todayCollectionsTable(
                cash: todayCash,
                upi: todayUpi,
                card: todayCard,
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _HistoryHeaderDelegate(
                controls: _searchAndFilters(),
              ),
            ),
            if (bills.isEmpty)
              SliverFillRemaining(hasScrollBody: false, child: _emptyState())
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 92),
                sliver: SliverList.list(children: _dayGroups(context, bills)),
              ),
          ],
        ),
      ),
    );
  }

  // ── Today's collections ──────────────────────────────────────────────────

  /// One compact line of today's money above the bill list. It used to be a
  /// full method/collected/share table - the same figures as Home's
  /// "Payments today" - that took the whole first screen, so the bills this
  /// page is for started below the fold.
  Widget _todayCollectionsTable({
    required double cash,
    required double upi,
    required double card,
  }) {
    final total = cash + upi + card;
    final parts = [
      'Cash ${_rupees(cash)}',
      'UPI ${_rupees(upi)}',
      if (card > 0) 'Card ${_rupees(card)}',
    ].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppTheme.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onOpenReports,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // On bills, not Home's whole-day figure: a package sale
                      // is money in but isn't a bill, so it isn't counted here.
                      const Text('Collected on bills today', style: TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
                      const SizedBox(height: 2),
                      Text(
                        _rupees(total),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppTheme.slateDark, letterSpacing: -0.4),
                      ),
                      const SizedBox(height: 2),
                      Text(parts, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                    ],
                  ),
                ),
                if (widget.onOpenReports != null) ...[
                  const Text('Reports', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.primaryBlue)),
                  const Icon(PhosphorIconsRegular.caretRight, size: 14, color: AppTheme.primaryBlue),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Search box and filter chips. These stay pinned at every scroll offset -
  /// they are how you drive the list, so losing them mid-scroll would mean
  /// scrolling back to the top to change a filter.
  Widget _searchAndFilters() {
    return Column(
      // stretch: the chip row used to centre itself whenever it was narrower
      // than the screen, unlike every other filter row in the app.
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _searchController,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search invoice number or client',
            hintStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppTheme.textMuted,
            ),
            prefixIcon: const Icon(
              PhosphorIconsRegular.magnifyingGlass,
              size: 18,
              color: AppTheme.slateLight,
            ),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(PhosphorIconsBold.x, size: 15),
                    color: AppTheme.slateLight,
                    onPressed: () {
                      _searchController.clear();
                      setState(() {});
                    },
                  ),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(vertical: 13),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppTheme.borderSubtle),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppTheme.borderSubtle),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.4),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in ['All', 'Today', 'Unpaid', 'Paid', if (_scopedBills.any((b) => b.isCancelled)) 'Cancelled'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: _filterChip(f),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String label) {
    final selected = _filter == label;
    final scoped = _scopedBills;
    var count = 0;
    switch (label) {
      case 'All':
        count = scoped.length;
        break;
      case 'Today':
        count = scoped.where((b) => _isToday(b.createdAt)).length;
        break;
      case 'Unpaid':
        count = scoped.where((b) => !b.isCancelled && !b.isFullyPaid).length;
        break;
      case 'Paid':
        count = scoped.where((b) => !b.isCancelled && b.isFullyPaid).length;
        break;
      case 'Cancelled':
        count = scoped.where((b) => b.isCancelled).length;
        break;
    }

    return InkWell(
      onTap: () => setState(() => _filter = label),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          // Light tint when selected - the same chip as Clients and Team.
          color: selected ? AppTheme.primaryLight : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? const Color(0xFFC3D0E2) : AppTheme.borderSubtle),
        ),
        child: Text(
          '$label ($count)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? AppTheme.primaryBlue : AppTheme.slateMedium,
          ),
        ),
      ),
    );
  }

  Widget _emptyState() {
    final searching = _searchController.text.trim().isNotEmpty || _filter != 'All';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: const BoxDecoration(color: AppTheme.primaryLight, shape: BoxShape.circle),
              child: const Icon(PhosphorIconsRegular.receipt, size: 30, color: AppTheme.primaryBlue),
            ),
            const SizedBox(height: 16),
            Text(
              searching ? 'No bills match this view' : 'No bills yet',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppTheme.slateDark,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              searching
                  ? 'Try a different filter or clear the search.'
                  : 'Bills you create appear here, newest first.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: AppTheme.slateLight,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Bills grouped by day, one card per day, as the design has it.
  List<Widget> _dayGroups(BuildContext context, List<Bill> bills) {
    final out = <Widget>[];
    DateTime? day;
    var rows = <Widget>[];
    void flush() {
      if (rows.isEmpty) return;
      out.add(Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.borderSubtle),
          boxShadow: AppTheme.cardShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: rows),
      ));
      rows = [];
    }

    for (final bill in bills) {
      final w = bill.createdAt;
      final d = w == null ? null : DateTime(w.year, w.month, w.day);
      if (rows.isEmpty || d != day) {
        flush();
        day = d;
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
          child: Text(_dayLabel(d), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateLight)),
        ));
      } else {
        rows.add(const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.bgMuted));
      }
      rows.add(_billRow(context, bill));
    }
    flush();
    return out;
  }

  static String _dayLabel(DateTime? d) {
    if (d == null) return 'Earlier';
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day).difference(d).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${wd[d.weekday - 1]}, ${d.day} ${_kMonths[d.month - 1]}';
  }

  Widget _billRow(BuildContext context, Bill bill) {
    final paid = bill.isFullyPaid;
    final w = bill.createdAt;
    final time = w == null
        ? ''
        : '${w.hour % 12 == 0 ? 12 : w.hour % 12}:${w.minute.toString().padLeft(2, '0')} ${w.hour < 12 ? 'AM' : 'PM'}';
    final items = bill.items.map((i) => i.serviceName ?? i.productName ?? '').where((n) => n.isNotEmpty).join(', ');
    // The pill says how it was paid; an unpaid balance reads amber.
    final pill = bill.isCancelled
        ? const DsPill('Cancelled')
        : paid
        ? DsPill(paymentMethodLabel(bill.paymentMethod))
        : DsPill(bill.amountPaid > 0 ? '${_rupees(bill.amountDue)} due' : 'Pay later', color: AppTheme.accentAmber);

    return InkWell(
      onTap: () => showBillDetailSheet(
        context,
        bill: bill,
        state: widget.state,
        requestOnly: widget.onlyEmployeeId != null,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_customerNameFor(bill),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                  const SizedBox(height: 1),
                  Text([bill.invoiceNumber, if (time.isNotEmpty) time, if (_branchOf(widget.state, bill) != null) _branchOf(widget.state, bill)!].join(' · '),
                      style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                  if (items.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(items,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_rupees(bill.finalAmount),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: bill.isCancelled ? AppTheme.textMuted : AppTheme.slateDark,
                        decoration: bill.isCancelled ? TextDecoration.lineThrough : null,
                        letterSpacing: -0.3)),
                const SizedBox(height: 4),
                pill,
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The itemised receipt for one bill.
///
/// A bill's figures never change once written (see the corresponding rule in
/// firestore.rules). The owner can cancel it, or correct it - which cancels
/// it and makes a new bill - and must say why; nobody else sees the buttons.
/// Collecting an outstanding balance is a *payment*: an unpaid bill gets a
/// "Collect" button that opens Dues, where it is recorded (or, for staff,
/// sent to the owner to confirm - [requestOnly]).
Future<void> showBillDetailSheet(
  BuildContext context, {
  required Bill bill,
  required AppData state,
  bool requestOnly = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final customerMatch = state.customers.where((c) => c.id == bill.customerId);
      final customerName = bill.customerName?.isNotEmpty == true
          ? bill.customerName!
          : (customerMatch.isEmpty ? 'Walk-in' : customerMatch.first.name);
      final when = bill.createdAt;
      final dateLabel = when == null
          ? 'Date unknown'
          : '${when.day} ${_kMonths[when.month - 1]} ${when.year}, '
              '${(when.hour % 12 == 0 ? 12 : when.hour % 12)}:'
              '${when.minute.toString().padLeft(2, '0')} '
              '${when.hour < 12 ? 'AM' : 'PM'}';
      // Erased clients have no number left, and walk-ins never had one.
      final whatsapp = customerMatch.isEmpty ? null : whatsappNumber(customerMatch.first.phone);

      return AppDialog(
        title: '${bill.taxAmount > 0 ? 'Tax Invoice' : 'Bill'} ${bill.invoiceNumber}',
        subtitle: [
                                if ((state.settings?.salonName ?? '').isNotEmpty) state.settings!.salonName,
                                if (_branchOf(state, bill) != null) _branchOf(state, bill)!,
                                if (bill.taxAmount > 0 && (state.settings?.gstin ?? '').isNotEmpty) 'GSTIN ${state.settings!.gstin}',
                                if (bill.taxAmount > 0) 'SAC $kSalonServiceSac',
                              ].join(' · '),
        fills: true,
        child: Padding(padding: const EdgeInsets.all(20), child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Client', style: TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                          Text(customerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text('Date', style: TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                        Text(dateLabel, style: const TextStyle(fontSize: 13, color: AppTheme.slateDark)),
                      ],
                    ),
                  ],
                ),
                const Divider(height: 24, color: AppTheme.bgMuted),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (bill.isCancelled || bill.replacesInvoice != null) _billNote(bill),
                        for (final item in bill.items) _billItemRow(item, state),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                          decoration: BoxDecoration(color: AppTheme.bgSubtle, borderRadius: BorderRadius.circular(12)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _totalRow('Subtotal', _rupees(bill.subTotal)),
                              if (bill.discountAmount > 0)
                                _totalRow(
                                  ['Discount', if (bill.discountReason != null) bill.discountReason!].join(' · '),
                                  '-${_rupees(bill.discountAmount)}',
                                ),
                              if (bill.taxAmount > 0) ...[
                                _totalRow('CGST', _rupees(splitGst(bill.taxAmount).cgst)),
                                _totalRow('SGST', _rupees(splitGst(bill.taxAmount).sgst)),
                              ],
                              const Divider(height: 16, color: AppTheme.borderSubtle),
                              _totalRow('Total', _rupees(bill.finalAmount), emphasise: true),
                              const SizedBox(height: 2),
                              Text(
                                bill.isCancelled
                                    ? 'Cancelled, so it counts towards nothing'
                                    : bill.isFullyPaid
                                    ? 'Paid by ${_paidBy(bill)}'
                                    : bill.amountPaid > 0
                                        ? '${_rupees(bill.amountPaid)} paid · ${_rupees(bill.amountDue)} still owed'
                                        : 'Nothing paid yet · ${_rupees(bill.amountDue)} owed',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: bill.isCancelled
                                      ? AppTheme.textMuted
                                      : bill.isFullyPaid ? AppTheme.accentGreen : AppTheme.accentAmber,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (whatsapp != null && !bill.isCancelled) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: OutlinedButton.icon(
                              key: const Key('billSendWhatsApp'),
                              onPressed: () {
                                final text = billShareText(
                                  bill,
                                  state.settings?.salonName ?? '',
                                  [for (final i in bill.items) _itemName(i, state)],
                                  dateLabel,
                                  gstin: state.settings?.gstin,
                                  address: state.settings?.address,
                                );
                                openLink('https://wa.me/$whatsapp?text=${Uri.encodeComponent(text)}');
                              },
                              icon: const Icon(PhosphorIconsRegular.whatsappLogo, size: 17),
                              label: const Text('Share on WhatsApp'),
                            ),
                          ),
                        ],
                        if (!bill.isCancelled && !bill.isFullyPaid) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            height: 46,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                openAppSubPage(
                                  context,
                                  title: 'Dues',
                                  subtitle: 'What clients still owe',
                                  child: DuesView(requestOnly: requestOnly),
                                );
                              },
                              icon: const Icon(PhosphorIconsRegular.handCoins, size: 17),
                              label: Text('Collect ${_rupees(bill.amountDue)}'),
                            ),
                          ),
                        ],
                        if (!bill.isCancelled && !requestOnly)
                          _OwnerBillActions(bill: bill, canEdit: customerMatch.isNotEmpty, page: context),
                      ],
                    ),
                  ),
                ),
              ],
            )),
      );
    },
  );
}

/// Why this bill was cancelled, or which cancelled bill it corrects.
Widget _billNote(Bill bill) {
  final on = bill.cancelledAt;
  final by = bill.cancelledByName ?? '';
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: AppTheme.bgMuted, borderRadius: BorderRadius.circular(12)),
    child: Text(
      [
        if (bill.isCancelled)
          'Cancelled${on == null ? '' : ' on ${on.day} ${_kMonths[on.month - 1]}'}${by.isEmpty ? '' : ' by $by'}: '
              '${bill.cancelReason ?? ''}',
        if (bill.replacesInvoice != null) 'Corrects ${bill.replacesInvoice}: ${bill.editReason ?? ''}',
      ].join('\n'),
      style: const TextStyle(fontSize: 13, height: 1.4, color: AppTheme.slateDark),
    ),
  );
}

/// Edit and Cancel, on the owner's app only (firestore.rules refuse anyone
/// else). Both ask for a reason first. [page] is the screen under the
/// pop-up, which is still there once this has closed.
class _OwnerBillActions extends ConsumerWidget {
  final Bill bill;
  final bool canEdit;
  final BuildContext page;

  const _OwnerBillActions({required this.bill, required this.canEdit, required this.page});

  Future<void> _edit(BuildContext context) async {
    final reason = await askReason(
      context,
      title: 'Edit ${bill.invoiceNumber}',
      subtitle: 'The bill opens for you to change. The old one is kept as cancelled.',
      hint: 'e.g. Wrong service added',
      submitLabel: 'Open the bill',
    );
    if (reason == null || !context.mounted) return;
    Navigator.pop(context);
    if (!page.mounted) return;
    openAppSubPage(
      page,
      title: 'Edit ${bill.invoiceNumber}',
      child: OwnerBillingTab(editing: bill, editReason: reason),
    );
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final back = {...bill.collectedByMethod}..remove(kPackageMethod);
    final reason = await askReason(
      context,
      title: 'Cancel ${bill.invoiceNumber}?',
      subtitle: [
        'This cannot be undone. Sales, stock, commission and dues go back to before this bill.',
        if (back.isNotEmpty)
          'Give the client back ${[for (final e in back.entries) '${_rupees(e.value)} (${paymentMethodLabel(e.key)})'].join(' + ')} yourself.',
      ].join(' '),
      hint: 'e.g. Billed twice by mistake',
      submitLabel: 'Cancel bill',
      submitColor: AppTheme.accentRed,
    );
    if (reason == null || !context.mounted) return;
    final notifier = ref.read(appDataProvider.notifier);
    final messenger = ScaffoldMessenger.of(page);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text('Cancelling ${bill.invoiceNumber}...')));
    String said;
    try {
      await notifier.cancelBill(bill.id, reason);
      said = '${bill.invoiceNumber} cancelled';
    } catch (e) {
      said = e.toString().replaceFirst('Exception: ', '');
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(authControllerProvider).isOwner) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          if (canEdit)
            Expanded(
              child: SizedBox(
                height: 46,
                child: TextButton.icon(
                  onPressed: () => _edit(context),
                  icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 16),
                  label: const Text('Edit bill'),
                ),
              ),
            ),
          Expanded(
            child: SizedBox(
              height: 46,
              child: TextButton.icon(
                onPressed: () => _cancel(context, ref),
                style: TextButton.styleFrom(foregroundColor: AppTheme.accentRed),
                icon: const Icon(PhosphorIconsRegular.prohibit, size: 16),
                label: const Text('Cancel bill'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _itemName(BillItem item, AppData state) =>
    item.serviceName ??
    item.productName ??
    _lookupItemName(item, state) ??
    (item.type == 'SERVICE' ? 'Service' : 'Product');

/// The bill as a WhatsApp message the owner sends from their own phone -
/// a copy for the client, or a resend. Lines, total, and paid or owed.
String billShareText(
  Bill bill,
  String salonName,
  List<String> lineNames,
  String dateLabel, {
  String? gstin,
  String? address,
}) {
  final taxed = bill.taxAmount > 0;
  final gst = splitGst(bill.taxAmount);
  final lines = [
    for (var i = 0; i < bill.items.length; i++)
      '${lineNames[i]}${bill.items[i].quantity > 1 ? ' x${bill.items[i].quantity}' : ''}  '
          '${_rupees(bill.items[i].unitPrice * bill.items[i].quantity - bill.items[i].discountAmount)}',
  ];
  return [
    if (salonName.isNotEmpty) 'Thank you for visiting $salonName!',
    // A bill with GST goes out as a tax invoice: who issued it, from where,
    // and the SAC code for the services on it.
    if (taxed) 'Tax Invoice',
    if (taxed && address != null && address.isNotEmpty) address,
    if (gstin != null && gstin.isNotEmpty) 'GSTIN $gstin',
    '${taxed ? 'Invoice' : 'Bill'} ${bill.invoiceNumber} - $dateLabel',
    if (taxed) 'SAC $kSalonServiceSac (salon services)',
    '',
    ...lines,
    if (bill.discountAmount > 0) 'Discount  -${_rupees(bill.discountAmount)}',
    if (taxed) 'CGST  ${_rupees(gst.cgst)}',
    if (taxed) 'SGST  ${_rupees(gst.sgst)}',
    'Total  ${_rupees(bill.finalAmount)}',
    bill.isFullyPaid
        ? 'Paid by ${paymentMethodLabel(bill.paymentMethod)}'
        : 'Paid ${_rupees(bill.amountPaid)} - still to pay ${_rupees(bill.amountDue)}',
  ].join('\n');
}

/// "Cash ₹200 + UPI ₹100" - every way this bill was paid, so a split bill
/// doesn't read as one method.
String _paidBy(Bill bill) {
  final by = bill.collectedByMethod;
  if (by.length <= 1) return paymentMethodLabel(by.keys.firstOrNull ?? bill.paymentMethod);
  return [for (final e in by.entries) '${paymentMethodLabel(e.key)} ${_rupees(e.value)}'].join(' + ');
}

Widget _billItemRow(BillItem item, AppData state) {
  final name = _itemName(item, state);

  var staffName = item.employeeName;
  if (staffName == null || staffName.isEmpty) {
    final match = state.employees.where((e) => e.id == item.employeeId);
    staffName = match.isEmpty ? null : match.first.name;
  }

  final lineTotal = item.unitPrice * item.quantity - item.discountAmount;

  return Padding(
    padding: const EdgeInsets.only(bottom: 11.0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.quantity > 1 ? '$name  ×${item.quantity}' : name,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.slateDark,
                ),
              ),
              if (staffName != null && staffName.isNotEmpty)
                Text(
                  'by $staffName',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.slateLight,
                  ),
                ),
            ],
          ),
        ),
        Text(
          _rupees(lineTotal),
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.slateDark,
          ),
        ),
      ],
    ),
  );
}

/// Bills store the name they were written with, but older rows may not have
/// one - fall back to the live catalog rather than printing a bare id.
String? _lookupItemName(BillItem item, AppData state) {
  if (item.serviceId != null) {
    final match = state.services.where((s) => s.id == item.serviceId);
    if (match.isNotEmpty) return match.first.name;
  }
  if (item.inventoryItemId != null) {
    final match = state.inventory.where((p) => p.id == item.inventoryItemId);
    if (match.isNotEmpty) return match.first.name;
  }
  return null;
}

Widget _totalRow(String label, String value, {bool emphasise = false, Color? valueColor}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3.0),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Text(
          label,
          style: TextStyle(
            fontSize: emphasise ? 14.5 : 12.5,
            fontWeight: emphasise ? FontWeight.w700 : FontWeight.w600,
            color: emphasise ? AppTheme.slateDark : AppTheme.slateLight,
          ),
        )),
        Text(
          value,
          style: TextStyle(
            fontSize: emphasise ? 17 : 12.5,
            fontWeight: emphasise ? FontWeight.w700 : FontWeight.w700,
            color: valueColor ?? AppTheme.slateDark,
            letterSpacing: emphasise ? -0.5 : 0,
          ),
        ),
      ],
    ),
  );
}

/// The branch a bill was made at - shown only when the salon has more than
/// one, so a single-branch salon's bills read as before.
String? _branchOf(AppData state, Bill bill) {
  if (state.branches.length < 2) return null;
  return state.branches.where((b) => b.id == bill.branchId).map((b) => b.name).firstOrNull;
}
