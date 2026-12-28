import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/app_data_provider.dart';
import '../data/client_search.dart';
import '../data/fuzzy_search.dart';
import '../data/models.dart';
import '../data/payment_requests_provider.dart';
import '../data/plain_error.dart';
import '../data/text_case.dart';
import '../data/whatsapp_messages.dart';
import '../theme.dart';
import 'app_dialog.dart';
import 'async_state_views.dart';
import 'ds.dart';
import 'whatsapp_send.dart';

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

/// By the calendar, so last evening's bill isn't still "today" this morning.
int _daysOld(DateTime? d) => d == null ? 0 : DateUtils.dateOnly(DateTime.now()).difference(DateUtils.dateOnly(d)).inDays;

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
    for (final bill in state.unpaidBills) {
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
    final dues = forgivingSearch(allDues, q, (d) => [d.customer.name], exact: (d) => customerMatchesQuery(d.customer, q));

    return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 12, 16, 32 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (grandTotal > 0) ...[
              Text(
                '${_rupees(grandTotal)} due from ${allDues.length} client${allDues.length == 1 ? '' : 's'}',
                style: const TextStyle(fontSize: 14, color: AppTheme.slateMedium),
              ),
              const SizedBox(height: 14),
            ],
            if (allDues.isNotEmpty) ...[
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
      );
  }

  Widget _buildEmptyState() {
    return DsCard(
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
      child: const Column(
        children: [
          Icon(PhosphorIconsRegular.checkCircle, size: 34, color: AppTheme.accentGreen),
          SizedBox(height: 10),
          Text('No dues', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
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
        crossAxisAlignment: CrossAxisAlignment.stretch, // the full width, not a small card at the left
        children: [
          Icon(PhosphorIconsRegular.magnifyingGlass, size: 30, color: AppTheme.borderStrong),
          SizedBox(height: 10),
          Text('No client matches that search', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
          SizedBox(height: 4),
          Text('Only clients with dues appear here.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
        ],
      ),
    );
  }

  Widget _buildClientCard(BuildContext context, WidgetRef ref, _ClientDue due, {bool first = false}) {
    final id = due.customer.id;
    final open = _open.contains(id) || (first && !_closed.contains(id));
    final isStale = due.oldestDays > 30;
    const dueAmber = AppTheme.accentAmber;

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
                              text: due.oldestDays == 0 ? 'today' : '${due.oldestDays} day${due.oldestDays == 1 ? '' : 's'}',
                              style: isStale ? const TextStyle(color: AppTheme.accentRed, fontWeight: FontWeight.w600) : null,
                            ),
                          ]),
                          style: const TextStyle(fontSize: 13, color: AppTheme.slateLight),
                        ),
                      ],
                    ),
                  ),
                  if (!widget.requestOnly)
                    WhatsAppButton(
                      phone: due.customer.phone,
                      tooltip: 'Remind on WhatsApp',
                      text: () => dueReminderText(
                        name: due.customer.name,
                        amount: due.total,
                        salon: ref.read(appDataProvider).valueOrNull?.settings?.salonName,
                      ),
                    ),
                  const SizedBox(width: 4),
                  // One width, so the WhatsApp buttons line up down the list.
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 62),
                    child: Text(
                      _rupees(due.total),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: dueAmber,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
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
              if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.bgMuted),
              _buildBillRow(context, ref, due.unpaidBills[i]),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildBillRow(BuildContext context, WidgetRef ref, Bill bill) {
    final partial = bill.paymentStatus == 'PARTIAL';
    const dueAmber = AppTheme.accentAmber;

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
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                ),
                const SizedBox(height: 2),
                Text(
                  partial
                      ? '${_rupees(bill.amountDue)} due · ${_rupees(bill.amountPaid)} of ${_rupees(bill.finalAmount)} paid'
                      : '${_rupees(bill.amountDue)} due',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: dueAmber),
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
              textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            child: Text(widget.requestOnly ? 'Request' : 'Collect'),
          ),
        ],
      ),
    );
  }

  void _showCollectSheet(BuildContext context, WidgetRef ref, Bill bill, {required bool requestOnly}) {
    showAppDialog<void>(
      context: context,
      builder: (ctx) => _CollectDueSheet(
        bill: bill,
        requestOnly: requestOnly,
        parentContext: context,
      ),
    );
  }
}

class _CollectDueSheet extends ConsumerStatefulWidget {
  final Bill bill;
  final bool requestOnly;
  final BuildContext parentContext;

  const _CollectDueSheet({
    required this.bill,
    required this.requestOnly,
    required this.parentContext,
  });

  @override
  ConsumerState<_CollectDueSheet> createState() => _CollectDueSheetState();
}

class _CollectDueSheetState extends ConsumerState<_CollectDueSheet> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  String _method = 'UPI';
  String _amountMode = 'full';
  String? _submitError;
  bool _submitting = false;

  String _formatAmountInput(double amount) {
    final rounded = amount.roundToDouble();
    if ((amount - rounded).abs() < 0.005) {
      return rounded.toStringAsFixed(0);
    }
    return amount.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  double get _halfAmount => (widget.bill.amountDue / 2).roundToDouble();

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(text: _formatAmountInput(widget.bill.amountDue));
    _noteController = TextEditingController();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _selectMode(String mode) {
    setState(() {
      _amountMode = mode;
      _submitError = null;
      if (mode == 'full') {
        _amountController.text = _formatAmountInput(widget.bill.amountDue);
        FocusScope.of(context).unfocus();
      } else if (mode == 'half') {
        _amountController.text = _formatAmountInput(_halfAmount);
        FocusScope.of(context).unfocus();
      } else {
        _amountController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _amountController.text.length,
        );
      }
    });
  }

  Future<void> _submit() async {
    final bill = widget.bill;
    final amount = double.tryParse(_amountController.text.trim()) ?? 0;
    if (amount <= 0) {
      setState(() => _submitError = 'Enter an amount greater than zero.');
      return;
    }
    if (amount - bill.amountDue > 0.009) {
      setState(() => _submitError = 'Max ${_rupees(bill.amountDue)} due on this bill');
      return;
    }
    setState(() {
      _submitError = null;
      _submitting = true;
    });
    try {
      if (widget.requestOnly) {
        await ref.read(paymentRequestsProvider.notifier).request(
              billId: bill.id,
              customerId: bill.customerId,
              customerName: bill.customerName,
              invoiceNumber: bill.invoiceNumber,
              amount: amount,
              method: _method,
              note: _noteController.text.trim().isEmpty ? null : _noteController.text.trim(),
            );
        if (mounted) Navigator.pop(context);
        if (widget.parentContext.mounted) {
          ScaffoldMessenger.of(widget.parentContext).showSnackBar(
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
              method: _method,
            );
        if (mounted) Navigator.pop(context);
        if (widget.parentContext.mounted) {
          final remaining = bill.amountDue - amount;
          ScaffoldMessenger.of(widget.parentContext).showSnackBar(
            SnackBar(
              content: Text(remaining > 0.009
                  ? '${_rupees(amount)} recorded. ${_rupees(remaining)} still due.'
                  : '${_rupees(amount)} recorded. ${bill.invoiceNumber} is fully paid.'),
              backgroundColor: AppTheme.accentGreen,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _submitError = plainError(e.toString());
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bill = widget.bill;
    final canSplitHalf = bill.amountDue >= 2;
    final parsed = double.tryParse(_amountController.text.trim());
    final displayAmount = _amountMode == 'custom'
        ? (parsed != null && parsed > 0 ? parsed : 0.0)
        : (parsed ?? bill.amountDue);
    final remainingAfter = bill.amountDue - displayAmount;
    final overDueError = parsed != null && parsed - bill.amountDue > 0.009
        ? 'Max ${_rupees(bill.amountDue)} due on this bill'
        : null;
    final fieldError = overDueError ?? _submitError;

    return AppDialog(
      title: '${widget.requestOnly ? 'Request' : 'Collect'} ${_rupees(displayAmount)}',
      subtitle: '${bill.customerName ?? 'Client'} · ${bill.invoiceNumber}'
          '${displayAmount > 0 && remainingAfter > 0.009 ? ' · ${_rupees(remainingAfter)} left after' : ''}',
      actions: AppDialogActions(
        submitLabel: widget.requestOnly ? 'Send request' : 'Confirm',
        submitting: _submitting,
        onSubmit: overDueError != null ? null : _submit,
      ),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 52,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: AppTheme.bgMuted, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  _AmountModeSegment(
                    key: const ValueKey('collectAmountFull'),
                    label: 'Full',
                    sublabel: _rupees(bill.amountDue),
                    selected: _amountMode == 'full',
                    onTap: _submitting ? null : () => _selectMode('full'),
                  ),
                  if (canSplitHalf)
                    _AmountModeSegment(
                      key: const ValueKey('collectAmountHalf'),
                      label: 'Half',
                      sublabel: _rupees(_halfAmount),
                      selected: _amountMode == 'half',
                      onTap: _submitting ? null : () => _selectMode('half'),
                    ),
                  _AmountModeSegment(
                    key: const ValueKey('collectAmountCustom'),
                    label: 'Custom',
                    sublabel: 'Any amount',
                    selected: _amountMode == 'custom',
                    onTap: _submitting ? null : () => _selectMode('custom'),
                  ),
                ],
              ),
            ),
            if (_amountMode == 'custom') ...[
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('collectCustomAmountField'),
                controller: _amountController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() => _submitError = null),
                decoration: appDialogFieldDecoration(
                  label: 'Amount to ${widget.requestOnly ? 'request' : 'collect'}',
                ).copyWith(errorText: fieldError),
              ),
            ],
            if (widget.requestOnly) ...[
              const SizedBox(height: 12),
              TextField(
                inputFormatters: kCapitalFirst,
                textCapitalization: TextCapitalization.sentences,
                controller: _noteController,
                decoration: appDialogFieldDecoration(
                  label: 'Note for the owner (optional)',
                ),
              ),
            ],
            const SizedBox(height: 12),
            Container(
              height: 44,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: AppTheme.bgMuted, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  for (final m in const ['CASH', 'UPI'])
                    Expanded(
                      child: Material(
                        color: _method == m ? Colors.white : Colors.transparent,
                        elevation: _method == m ? 0.5 : 0,
                        shadowColor: Colors.black26,
                        borderRadius: BorderRadius.circular(8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: _submitting ? null : () => setState(() => _method = m),
                          child: Center(
                            child: Text(
                              paymentMethodLabel(m),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: _method == m ? FontWeight.w600 : FontWeight.w500,
                                color: _method == m ? AppTheme.slateDark : AppTheme.slateLight,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_submitError != null && _amountMode != 'custom') ...[
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _submitError!,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.accentRed),
                ),
              ),
            ],
          ],
        ),
    );
  }
}

class _AmountModeSegment extends StatelessWidget {
  final String label;
  final String sublabel;
  final bool selected;
  final VoidCallback? onTap;

  const _AmountModeSegment({
    super.key,
    required this.label,
    required this.sublabel,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        elevation: selected ? 0.5 : 0,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? AppTheme.slateDark : AppTheme.slateLight,
                    ),
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    sublabel,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? AppTheme.primaryBlue : AppTheme.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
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
}
