import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/app_data_provider.dart';
import '../data/client_search.dart';
import '../data/models.dart';
import '../data/payment_requests_provider.dart';
import '../data/text_case.dart';
import '../theme.dart';
import 'app_dialog.dart';
import 'async_state_views.dart';
import 'ds.dart';

String _rupees(double amount) {
  final whole = amount.round().toString();
  if (whole.length <= 3) return '₹$whole';
  final last3 = whole.substring(whole.length - 3);
  final rest = whole.substring(0, whole.length - 3);
  final grouped = rest.replaceAllMapped(RegExp(r'\B(?=(\d{2})+(?!\d))'), (m) => ',');
  return '₹$grouped,$last3';
}

const _kMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _shortDate(DateTime? d) => d == null ? '-' : '${d.day} ${_kMonths[d.month - 1]}';

int _daysOld(DateTime? d) => d == null ? 0 : DateTime.now().difference(d).inDays;

/// One client's unpaid bills, rolled up.
class _ClientDue {
  final Customer customer;
  final List<Bill> unpaidBills;
  final double total;
  final int oldestDays;

  _ClientDue({
    required this.customer,
    required this.unpaidBills,
    required this.total,
    required this.oldestDays,
  });
}

class DuesView extends ConsumerStatefulWidget {
  final String? initialQuery;
  final bool requestOnly;

  const DuesView({super.key, this.initialQuery, this.requestOnly = false});

  @override
  ConsumerState<DuesView> createState() => _DuesViewState();
}

class _DuesViewState extends ConsumerState<DuesView> {
  final _open = <String>{};
  final _closed = <String>{};

  late final TextEditingController _searchController = TextEditingController(text: widget.initialQuery ?? '');

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_ClientDue> _buildDues(AppData state) {
    final byCustomer = <String, List<Bill>>{};
    for (final bill in state.bills) {
      if (bill.isFullyPaid) continue;
      (byCustomer[bill.customerId] ??= []).add(bill);
    }

    final all = [...state.customers, ...state.archivedCustomers];
    final dues = <_ClientDue>[];
    byCustomer.forEach((customerId, bills) {
      final match = all.where((c) => c.id == customerId);
      final customer = match.isNotEmpty
          ? match.first
          : Customer(
              id: customerId,
              name: bills.first.customerName ?? 'Unknown client',
              phone: '-',
              isVip: false,
              branchId: '',
            );
      bills.sort((a, b) => (a.createdAt ?? DateTime(2000)).compareTo(b.createdAt ?? DateTime(2000)));
      dues.add(_ClientDue(
        customer: customer,
        unpaidBills: bills,
        total: bills.fold(0.0, (sum, b) => sum + b.amountDue),
        oldestDays: _daysOld(bills.first.createdAt),
      ));
    });

    dues.sort((a, b) => b.total.compareTo(a.total));
    return dues;
  }

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(appDataProvider);
    return asyncData.when(
      loading: () => const AppLoadingView(),
      error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
      data: (state) => _buildContent(context, ref, state),
    );
  }

  Widget _buildContent(BuildContext context, WidgetRef ref, AppData state) {
    final allDues = _buildDues(state);
    final grandTotal = allDues.fold(0.0, (sum, d) => sum + d.total);

    final q = _searchController.text.trim().toLowerCase();
    final dues = q.isEmpty ? allDues : allDues.where((d) => customerMatchesQuery(d.customer, q)).toList();
    final showSearch = allDues.length > 5 || q.isNotEmpty || widget.initialQuery != null;

    return RefreshIndicator(
      onRefresh: () => ref.read(appDataProvider.notifier).refresh(),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 12, 16, 32 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (grandTotal > 0) ...[
              Text(
                '${_rupees(grandTotal)} to collect from ${allDues.length} client${allDues.length == 1 ? '' : 's'}',
                style: const TextStyle(fontSize: 13.5, color: AppTheme.slateMedium),
              ),
              const SizedBox(height: 14),
            ],
            if (showSearch && allDues.isNotEmpty) ...[
              TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                decoration: InputDecoration(
                  hintText: 'Search name or mobile number',
                  hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                  prefixIcon: const Icon(PhosphorIconsRegular.magnifyingGlass, size: 18, color: AppTheme.slateLight),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(PhosphorIconsRegular.xCircle, size: 18, color: AppTheme.slateLight),
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchController.clear();
                            setState(() {});
                          },
                        ),
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: AppTheme.borderSubtle),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: AppTheme.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (allDues.isNotEmpty && dues.isEmpty)
              _buildNoMatchState()
            else if (dues.isEmpty)
              _buildEmptyState()
            else
              for (final (i, due) in dues.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildClientCard(context, ref, due, first: i == 0),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return DsCard(
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
      child: const Column(
        children: [
          Icon(PhosphorIconsRegular.checkCircle, size: 34, color: AppTheme.accentGreen),
          SizedBox(height: 10),
          Text('Nobody owes anything', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
          SizedBox(height: 4),
          Text('Bills paid with "Pay later" show up here.', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
        ],
      ),
    );
  }

  Widget _buildNoMatchState() {
    return DsCard(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      child: const Column(
        children: [
          Icon(PhosphorIconsRegular.magnifyingGlass, size: 30, color: AppTheme.borderStrong),
          SizedBox(height: 10),
          Text('No client matches that search', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
          SizedBox(height: 4),
          Text('Only clients with an unpaid balance appear here.', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
        ],
      ),
    );
  }

  Widget _buildClientCard(BuildContext context, WidgetRef ref, _ClientDue due, {bool first = false}) {
    final id = due.customer.id;
    final open = _open.contains(id) || (first && !_closed.contains(id));
    final isStale = due.oldestDays > 30;
    const dueAmber = Color(0xFFC26D1F);

    return DsCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() {
              if (open) {
                _open.remove(id);
                _closed.add(id);
              } else {
                _open.add(id);
                _closed.remove(id);
              }
            }),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          due.customer.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                        ),
                        const SizedBox(height: 2),
                        Text.rich(
                          TextSpan(children: [
                            TextSpan(text: '${due.customer.phone} · '),
                            TextSpan(
                              text: '${due.oldestDays} day${due.oldestDays == 1 ? '' : 's'}',
                              style: isStale ? const TextStyle(color: AppTheme.accentRed, fontWeight: FontWeight.w600) : null,
                            ),
                          ]),
                          style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _rupees(due.total),
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: dueAmber,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(open ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown, size: 15, color: AppTheme.slateLight),
                ],
              ),
            ),
          ),
          if (open) ...[
            const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
            for (var i = 0; i < due.unpaidBills.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: Color(0xFFF1F2F0)),
              _buildBillRow(context, ref, due.unpaidBills[i]),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildBillRow(BuildContext context, WidgetRef ref, Bill bill) {
    final partial = bill.paymentStatus == 'PARTIAL';
    const dueAmber = Color(0xFFC26D1F);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${bill.invoiceNumber} · ${_shortDate(bill.createdAt)}',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                ),
                const SizedBox(height: 2),
                Text(
                  partial
                      ? '${_rupees(bill.amountDue)} due · ${_rupees(bill.amountPaid)} of ${_rupees(bill.finalAmount)} paid'
                      : '${_rupees(bill.amountDue)} due',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: dueAmber),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton(
            onPressed: () => _showCollectSheet(context, ref, bill, requestOnly: widget.requestOnly),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            child: Text(widget.requestOnly ? 'Request' : 'Collect'),
          ),
        ],
      ),
    );
  }

  void _showCollectSheet(BuildContext context, WidgetRef ref, Bill bill, {required bool requestOnly}) {
    final amountController = TextEditingController(text: bill.amountDue.toStringAsFixed(0));
    final noteController = TextEditingController();
    String method = 'UPI';
    bool editingAmount = false;
    bool submitting = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final typed = double.tryParse(amountController.text.trim()) ?? bill.amountDue;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom + MediaQuery.paddingOf(ctx).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(color: const Color(0xFFE4E4E7), borderRadius: BorderRadius.circular(2)),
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
                          InkWell(
                            onTap: () => setSheet(() => editingAmount = !editingAmount),
                            borderRadius: BorderRadius.circular(8),
                            child: Text(
                              '${requestOnly ? 'Request' : 'Collect'} ${_rupees(typed)}',
                              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${bill.customerName ?? 'Client'} · ${bill.invoiceNumber}',
                            style: const TextStyle(fontSize: 13, color: AppTheme.slateLight),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: submitting ? null : () => Navigator.pop(ctx),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                      icon: const Icon(PhosphorIconsRegular.x, size: 18, color: AppTheme.slateLight),
                    ),
                  ],
                ),
                if (editingAmount) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setSheet(() {}),
                    decoration: appDialogFieldDecoration(
                      label: 'Amount',
                      icon: PhosphorIconsRegular.currencyInr,
                    ),
                  ),
                ],
                if (requestOnly) ...[
                  const SizedBox(height: 12),
                  TextField(
                    inputFormatters: kCapitalFirst,
                    textCapitalization: TextCapitalization.sentences,
                    controller: noteController,
                    decoration: appDialogFieldDecoration(
                      label: 'Note for the owner (optional)',
                      icon: PhosphorIconsRegular.note,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Container(
                  height: 44,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: const Color(0xFFF1F2F4), borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      for (final m in const ['CASH', 'UPI'])
                        Expanded(
                          child: Material(
                            color: method == m ? Colors.white : Colors.transparent,
                            elevation: method == m ? 0.5 : 0,
                            shadowColor: Colors.black26,
                            borderRadius: BorderRadius.circular(9),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(9),
                              onTap: () => setSheet(() => method = m),
                              child: Center(
                                child: Text(
                                  paymentMethodLabel(m),
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: method == m ? FontWeight.w600 : FontWeight.w500,
                                    color: method == m ? AppTheme.slateDark : AppTheme.slateLight,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: submitting
                        ? null
                        : () async {
                            final amount = double.tryParse(amountController.text.trim()) ?? 0;
                            if (amount <= 0) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Enter an amount greater than zero.'), backgroundColor: AppTheme.accentRed),
                              );
                              return;
                            }
                            setSheet(() => submitting = true);
                            try {
                              if (requestOnly) {
                                await ref.read(paymentRequestsProvider.notifier).request(
                                      billId: bill.id,
                                      customerId: bill.customerId,
                                      customerName: bill.customerName,
                                      invoiceNumber: bill.invoiceNumber,
                                      amount: amount,
                                      method: method,
                                      note: noteController.text.trim().isEmpty ? null : noteController.text.trim(),
                                    );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Sent to your owner: ${_rupees(amount)} against ${bill.invoiceNumber}.'),
                                      backgroundColor: AppTheme.accentGreen,
                                    ),
                                  );
                                }
                              } else {
                                await ref.read(appDataProvider.notifier).recordPayment(
                                      billId: bill.id,
                                      amount: amount,
                                      method: method,
                                    );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (context.mounted) {
                                  final remaining = bill.amountDue - amount;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(remaining > 0.009
                                          ? '${_rupees(amount)} recorded. ${_rupees(remaining)} still outstanding.'
                                          : '${_rupees(amount)} recorded. ${bill.invoiceNumber} is fully paid.'),
                                      backgroundColor: AppTheme.accentGreen,
                                    ),
                                  );
                                }
                              }
                            } catch (e) {
                              setSheet(() => submitting = false);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed),
                                );
                              }
                            }
                          },
                    child: submitting
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(requestOnly ? 'Send request' : 'Confirm'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
