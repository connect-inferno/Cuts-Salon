import 'dart:math' as math;
import '../../../data/appointment.dart';
import '../../../data/appointments_provider.dart' show saveAppointment;

import 'needs_attention.dart' show bellCount;
import '../../../data/text_case.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../theme.dart';
import '../../../data/app_data_provider.dart';
import '../../../data/bill_math.dart';
import '../../../data/client_package.dart';
import '../../../data/expenses_provider.dart';
import '../../../data/models.dart';
import '../../../data/client_search.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/searchable_picker.dart';
import '../../../widgets/bill_whatsapp_note.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/app_page_header.dart';
import '../../../widgets/bill_history_view.dart';
import '../../../widgets/add_customer_page.dart';
import '../../../router.dart';
import '../../../widgets/app_sub_page.dart';
import '../../../widgets/branch_button.dart';
import 'owner_packages_page.dart' show packageDate;
import 'owner_reports_page.dart';
import 'service_picker_page.dart';
import '../../../data/money.dart';
import '../../../data/gstin.dart';
import '../../../data/service_menu.dart';
import '../../../data/branch_menu.dart';
import '../../../data/vip.dart';
import '../../auth/auth_provider.dart';

T? _firstOrNull<T>(Iterable<T> items) => items.isEmpty ? null : items.first;

const String _kAllBranches = 'All branches';


/// Day only. An expense is logged against a date (stored as midnight), not
/// a moment - formatting it with a time printed "12:00 AM" on every one.
String _formatDay(DateTime? d) {
  if (d == null) return '-';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

// --- BILLING TAB ---

enum _BillingSection { newBill, history }

class OwnerBillingTab extends StatefulWidget {
  final String? preselectedCustomerId;
  /// A booking's "Start bill": its client, stylist, branch and services
  /// fill New Bill, and the booking is marked done once the bill saves.
  final Appointment? appointment;
  final VoidCallback? onOpenNotifications;

  const OwnerBillingTab({super.key, this.preselectedCustomerId, this.appointment, this.onOpenNotifications});

  @override
  State<OwnerBillingTab> createState() => _OwnerBillingTabState();
}

class _OwnerBillingTabState extends State<OwnerBillingTab> {
  // Billing opens on New Bill: ringing up a client is what this tab is for
  // at the counter, and Home's "New bill" button lands here - it used to
  // open on History, so that button needed a second tap to do its job.
  _BillingSection _section = _BillingSection.newBill;
  String? _selectedCustomerId;
  String? _selectedEmployeeId;
  String? _selectedBranchId;
  // The branch History is showing; null = all of them. Separate from the
  // bill's branch so browsing the past can't change where a new bill goes.
  String? _historyBranchId;
  final Set<String> _selectedServiceIds = {};
  final Map<String, int> _selectedProductQuantities = {};
  // Which side of the menu the pick screen opens on: Gents, Ladies, or null
  // for all.
  String? _serviceAudience;
  // What each price-varies service on this bill is being charged.
  final Map<String, double> _servicePrices = {};
  // A rate set with the pencil for this bill only (client asked), by
  // service/product id, with why - createBill needs the reason.
  final Map<String, ({double price, String reason})> _customRates = {};
  /// Service or product id -> who did / sold it, when not the "Done by"
  /// stylist. Used only while the bill has two or more lines.
  final Map<String, String> _lineStaff = {};

  bool get _manyLines => _selectedServiceIds.length + _selectedProductQuantities.length > 1;

  String _staffFor(String id) => (_manyLines ? _lineStaff[id] : null) ?? _selectedEmployeeId!;
  // Spend the client's package credit on this bill, when they have some.
  bool _usePackage = true;
  double _discountPercent = 0.0;
  String _paymentMethod = 'UPI';
  // Set only for "Split / later" (_paymentMethod == 'PENDING'): what the
  // client hands over now in cash and by UPI; the rest is owed. Both blank
  // means the whole bill is paid later.
  final _partPaymentController = TextEditingController(); // cash now
  final _upiNowController = TextEditingController();
  // A discount in rupees; typing one replaces the percent.
  final _discountRupeesController = TextEditingController();
  bool _submitting = false;
  // The booking this bill came from, until the bill saves or the form clears.
  Appointment? _appointment;

  @override
  void initState() {
    super.initState();
    _selectedCustomerId = widget.preselectedCustomerId;
    // Landing on History is the default, but being handed a client means
    // someone tapped "bill this client" - that has to open the form.
    if (widget.preselectedCustomerId != null) {
      _section = _BillingSection.newBill;
    }
    if (widget.appointment != null) _fillFrom(widget.appointment!);
  }

  @override
  void didUpdateWidget(OwnerBillingTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.appointment != null && widget.appointment != oldWidget.appointment) {
      _fillFrom(widget.appointment!);
    } else if (widget.preselectedCustomerId != null &&
        widget.preselectedCustomerId != oldWidget.preselectedCustomerId) {
      _selectedCustomerId = widget.preselectedCustomerId;
      _appointment = null;
      _section = _BillingSection.newBill;
    }
  }

  /// Starts New Bill from a booking. Whatever was half-entered is replaced.
  void _fillFrom(Appointment a) {
    _appointment = a;
    _section = _BillingSection.newBill;
    _selectedCustomerId = a.customerId;
    _selectedEmployeeId = a.employeeId;
    // The front desk's branch is set from her own record on every build.
    if (a.branchId.isNotEmpty) _selectedBranchId = a.branchId;
    _selectedServiceIds
      ..clear()
      ..addAll(a.serviceIds);
    _selectedProductQuantities.clear();
    _servicePrices.clear();
    _customRates.clear();
    _lineStaff
      ..clear()
      ..addAll(a.serviceStaff);
  }

  @override
  void dispose() {
    _partPaymentController.dispose();
    _upiNowController.dispose();
    _discountRupeesController.dispose();
    super.dispose();
  }

  /// The branch in the header: which one this bill is for on New Bill, and
  /// which to show on History. Only a salon with several branches has a
  /// choice.
  Widget? _buildBranchButton(BuildContext context, AppData state) {
    if (state.branches.length < 2) return null;
    final history = _section == _BillingSection.history;
    final selected = state.branches.where((b) => b.id == (history ? _historyBranchId : _selectedBranchId));
    final label = selected.isNotEmpty
        ? selected.first.name
        : (history ? _kAllBranches : state.branches.first.name);
    return BranchButton(
      label: label,
      tooltip: history ? 'Show bills from' : 'Branch for this bill',
      onTap: () async {
        if (history) {
          final names = {for (final b in state.branches) b.id: b.name};
          final picked = await showSearchablePicker<String>(
            context: context,
            title: 'Show bills from',
            items: [_kAllBranches, ...names.keys],
            labelOf: (id) => names[id] ?? _kAllBranches,
            searchHint: 'Search branches',
          );
          if (picked != null) setState(() => _historyBranchId = names.containsKey(picked) ? picked : null);
          return;
        }
        final branch = await showSearchablePicker<Branch>(
          context: context,
          title: 'Bill from which branch?',
          items: state.branches,
          labelOf: (b) => b.name,
          subtitleOf: (b) => b.address ?? '',
          searchHint: 'Search branches',
        );
        if (branch != null) {
          setState(() {
            _selectedBranchId = branch.id;
            // A service or product that branch doesn't sell comes off the bill.
            final gone = {for (final s in [...state.services, ...state.inventory]) if (!offeredAt(s, branch.id)) s.id};
            _selectedServiceIds.removeWhere(gone.contains);
            _servicePrices.removeWhere((id, _) => gone.contains(id));
            _customRates.removeWhere((id, _) => gone.contains(id));
            _lineStaff.removeWhere((id, _) => gone.contains(id));
            _selectedProductQuantities.removeWhere((id, _) => gone.contains(id));
          });
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, child) {
        final asyncData = ref.watch(appDataProvider);
        return asyncData.when(
          loading: () => const AppLoadingView(),
          error:
              (err, st) => AppErrorView(
                error: err,
                onRetry: () => ref.read(appDataProvider.notifier).refresh(),
              ),
          data: (state) => _buildShell(context, ref, state),
        );
      },
    );
  }

  /// Billing is a section with two views, not a single form.
  ///
  /// It used to be the create-bill form and nothing else, which is why
  /// there was nowhere to look a bill up: a bill left the screen the moment
  /// it was saved and only reappeared, partially, on three other pages. The
  /// segmented control keeps both jobs in the one place people look.
  Widget _buildShell(BuildContext context, WidgetRef ref, AppData state) {
    // Set here, not in _buildBody: the header's branch button needs it too.
    // The front desk bills only their own branch (firestore.rules too).
    final auth = ref.watch(authControllerProvider);
    if (auth.isReceptionist) {
      _selectedBranchId = auth.branchId;
    } else {
      _selectedBranchId ??= state.branches.isNotEmpty ? state.branches.first.id : null;
    }

    final now = DateTime.now();
    final billedToday =
        state.bills.where((b) {
          final d = b.createdAt;
          return d != null &&
              d.year == now.year &&
              d.month == now.month &&
              d.day == now.day;
        }).length;

    return Container(
      color: AppTheme.bgSurface,
      child: Column(
        children: [
          AppPageHeader(
            title: 'Billing',
            subtitle:
                billedToday > 0
                    ? '$billedToday bill${billedToday == 1 ? '' : 's'} today'
                    : 'No bills yet today',
            showDivider: false,
            trailing: auth.isReceptionist && _section == _BillingSection.newBill
                ? null
                : _buildBranchButton(context, state),
            actions: [
              // The bell, like every tab: discount and payment requests
              // used to live behind a "Billing settings" gear here, next to
              // the GST switch, so daily approvals looked like settings.
              AppPageAction(
                icon: PhosphorIconsRegular.bell,
                tooltip: 'Notifications',
                badgeCount: bellCount(state),
                onTap: () => widget.onOpenNotifications?.call(),
              ),
            ],
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _buildSegmentedControl(),
          ),
          const Divider(height: 1, color: AppTheme.borderSubtle),
          Expanded(
            child:
                _section == _BillingSection.history
                    ? BillHistoryView(
                        state: state,
                        // A branch that has since gone falls back to all.
                        branchId: state.branches.any((b) => b.id == _historyBranchId) ? _historyBranchId : null,
                        // The front desk has no Reports (rules refuse the rollups).
                        onOpenReports: auth.isReceptionist ? null : () => openAppSubPage(
                          context,
                          title: 'Reports',
                          subtitle: 'Takings, profit, team, clients and stock - month by month',
                          // New bill from a client opened in the Clients
                          // report: their page has closed itself, so close
                          // Reports too and start the bill right here.
                          child: OwnerReportsTab(
                            onStartBill: (customer) {
                              Navigator.of(context).pop();
                              setState(() {
                                _selectedCustomerId = customer.id;
                                _section = _BillingSection.newBill;
                              });
                            },
                          ),
                        ),
                      )
                    : _buildBody(context, ref, state),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentedControl() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.bgMuted,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          // New Bill first: it's the default and the main job of this tab.
          for (final section in const [
            _BillingSection.newBill,
            _BillingSection.history,
          ])
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _section = section),
                borderRadius: BorderRadius.circular(11),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color:
                        _section == section ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    boxShadow:
                        _section == section
                            ? [
                              BoxShadow(
                                color: const Color(
                                  0xFF0F172A,
                                ).withValues(alpha: 0.06),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ]
                            : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        section == _BillingSection.newBill
                            ? PhosphorIconsBold.plusCircle
                            : PhosphorIconsBold.clockCounterClockwise,
                        size: 15,
                        color:
                            _section == section
                                ? AppTheme.primaryBlue
                                : AppTheme.slateLight,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        section == _BillingSection.newBill
                            ? 'New Bill'
                            : 'History',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color:
                              _section == section
                                  ? AppTheme.primaryBlue
                                  : AppTheme.slateLight,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, WidgetRef ref, AppData state) {
    final selectedCustomer =
        _selectedCustomerId == null
            ? null
            : _firstOrNull(
              state.customers.where((c) => c.id == _selectedCustomerId),
            );
    // Staff removed from the team (active: false) can't be billed against.
    // At the front desk, only the people of that branch. Receptionists
    // don't do services, so they are never "Done by".
    final deskBranch = ref.watch(authControllerProvider).isReceptionist ? _selectedBranchId : null;
    final billableStaff = _billableStaff = state.employees
        .where((e) => e.active && !e.isReceptionist && (deskBranch == null || e.branchId == deskBranch))
        .toList();
    final selectedEmployee =
        _selectedEmployeeId == null
            ? (billableStaff.isNotEmpty ? billableStaff.first : null)
            : _firstOrNull(
              billableStaff.where((e) => e.id == _selectedEmployeeId),
            );

    if (_selectedEmployeeId == null && selectedEmployee != null) {
      _selectedEmployeeId = selectedEmployee.id;
    }

    double subtotal = 0.0;
    for (final id in _selectedServiceIds) {
      final svc = _menu(state).where((s) => s.id == id);
      if (svc.isNotEmpty) subtotal += _customRates[id]?.price ?? _servicePrices[id] ?? svc.first.price;
    }
    for (final entry in _selectedProductQuantities.entries) {
      final prod = _shelf(state).where((p) => p.id == entry.key);
      if (prod.isNotEmpty) subtotal += (_customRates[entry.key]?.price ?? prod.first.price) * entry.value;
    }
    // Same whole-rupee maths createBill writes with, so the quote matches
    // the stored bill to the rupee.
    final gstRate = state.settings?.effectiveGstRate ?? 0;
    final totals = computeBillTotals(
      subTotal: subtotal,
      discount: _typed(_discountRupeesController) > 0
          ? _typed(_discountRupeesController)
          : subtotal * (_discountPercent / 100),
      gstRate: gstRate,
    );
    final discountAmount = totals.discount;
    final taxAmount = totals.tax;
    final totalAmount = totals.total;
    final availableCredit = usableCredit(state.clientPackages, _selectedCustomerId, DateTime.now());
    final packageCredit = _usePackage ? math.min(availableCredit, totalAmount) : 0.0;
    final toPayNow = totalAmount - packageCredit;
    // Pay later splits what's left: what's handed over today, and what's owed.
    final payLater = _paymentMethod == 'PENDING' && toPayNow > 0;
    final split = splitPaidNow(_typed(_partPaymentController), _typed(_upiNowController), toPayNow);
    final payingNow = payLater ? split.cash + split.upi : toPayNow;
    final owedLater = toPayNow - payingNow;
    final hasItems = _selectedServiceIds.isNotEmpty || _selectedProductQuantities.isNotEmpty;

    final order = [
      _buildWhoCard(context, state, selectedCustomer, selectedEmployee, billableStaff),
      if (availableCredit > 0) ...[
        const SizedBox(height: 12),
        _buildPackageCredit(state, availableCredit, packageCredit),
      ],
      const SizedBox(height: 12),
      _buildBillCard(context, state, selectedCustomer),
    ];
    final money = [
      _buildPaymentCard(toPayNow, discountAmount),
      const SizedBox(height: 12),
      _buildTotalsCard(
        subtotal: subtotal,
        discountAmount: discountAmount,
        gstRate: gstRate,
        taxAmount: taxAmount,
        totalAmount: totalAmount,
        packageCredit: packageCredit,
        payLater: payLater,
        payingNow: payingNow,
        owedLater: owedLater,
      ),
    ];
    Widget scroll(List<Widget> children, EdgeInsets padding) => SingleChildScrollView(
          padding: padding,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        );
    final dock = _buildDock(context, ref, state, discountAmount, packageCredit, payingNow, owedLater);

    return Container(
      color: AppTheme.bgSurface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // A laptop front desk: what is on the bill on the left, how it is
          // paid and the Create button on the right, all in view at once -
          // like a till, instead of one phone column with a bar under it.
          if (constraints.maxWidth >= 960) {
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: scroll(order, const EdgeInsets.fromLTRB(24, 16, 12, 24))),
                    SizedBox(
                      width: 400,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 16, 24, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Flexible(child: scroll(money, EdgeInsets.zero)),
                            const SizedBox(height: 12),
                            ClipRRect(borderRadius: BorderRadius.circular(14), child: dock),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return Column(
            children: [
              Expanded(
                // topCenter: this only caps the width on a tablet. A plain
                // Center would also float a short bill down the page.
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: constraints.maxWidth < 768 ? double.infinity : 680),
                    child: scroll([
                      ...order,
                      if (hasItems) ...[const SizedBox(height: 12), ...money],
                    ], const EdgeInsets.fromLTRB(16, 12, 16, 16)),
                  ),
                ),
              ),
              dock,
            ],
          );
        },
      ),
    );
  }

  /// Client and who did the work, side by side: the two things every bill
  /// needs, one tap each.
  Widget _buildWhoCard(
    BuildContext context,
    AppData state,
    Customer? selectedCustomer,
    EmployeeProfile? selectedEmployee,
    List<EmployeeProfile> billableStaff,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Even halves: the 5:4 split made the client side look oversized.
            Expanded(
              child: _whoCell(
                label: 'Client',
                value: selectedCustomer?.name ?? 'Choose a client',
                detail: selectedCustomer != null
                    ? '${selectedCustomer.phone}${isVipClient(selectedCustomer, state.settings) ? ' • VIP' : ''}'
                    : 'Search, or add someone new',
                missing: selectedCustomer == null,
                onTap: () async {
                  final customer = await showSearchablePicker<Customer>(
                    context: context,
                    title: 'Choose a client',
                    items: state.customers,
                    labelOf: (c) => c.name,
                    subtitleOf: (c) => '${c.phone}${isVipClient(c, state.settings) ? ' • VIP' : ''}',
                    // A walk-in who isn't on file yet shouldn't mean
                    // abandoning a half-built bill to go and add them.
                    createLabel: 'Add a new client',
                    searchHint: 'Name or mobile number',
                    matches: customerMatchesQuery,
                    onCreate: (ctx) => openAppSubPage<Customer>(
                      ctx,
                      title: 'Add client',
                      subtitle: 'Save their details to start tracking visits',
                      child: AddCustomerPage(branches: state.branches),
                    ),
                  );
                  if (customer != null) {
                    setState(() {
                      _selectedCustomerId = customer.id;
                      _serviceAudience = audienceForGender(customer.gender) ?? _serviceAudience;
                    });
                  }
                },
              ),
            ),
            const VerticalDivider(width: 1, thickness: 1, color: AppTheme.borderSubtle),
            Expanded(
              child: _whoCell(
                label: 'Done by',
                value: selectedEmployee?.name ?? 'Choose who did it',
                detail: selectedEmployee != null
                    ? (selectedEmployee.roleTitle.isNotEmpty ? selectedEmployee.roleTitle : 'Stylist')
                    : 'Tap to assign team member',
                missing: selectedEmployee == null,
                onTap: () async {
                  final employee = await showSearchablePicker<EmployeeProfile>(
                    context: context,
                    title: 'Who did the service?',
                    items: billableStaff,
                    labelOf: (e) => e.name,
                    subtitleOf: (e) => e.roleTitle.isNotEmpty ? e.roleTitle : 'Stylist',
                  );
                  if (employee != null) setState(() => _selectedEmployeeId = employee.id);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _whoCell({
    required String label,
    required String value,
    required String detail,
    required bool missing,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 10, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: missing ? AppTheme.primaryBlue : AppTheme.slateDark,
                    ),
                  ),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                  ),
                ],
              ),
            ),
            const Icon(PhosphorIconsBold.caretRight, size: 13, color: AppTheme.textMuted),
          ],
        ),
      ),
    );
  }

  /// The bill's branch's services, at its prices (data/branch_menu.dart).
  List<SalonService> _menu(AppData state) => servicesAt(state.services, _selectedBranchId);
  /// The bill's branch's products, at its prices.
  List<InventoryItem> _shelf(AppData state) => productsAt(state.inventory, _selectedBranchId);

  void _openServicePicker(BuildContext context, Customer? client, {bool products = false}) {
    pushAppRoute(
      context,
      ServicePickerPage(
        productsOnly: products,
        clientName: client?.name,
        audience: audienceForGender(client?.gender) ?? _serviceAudience,
        onAudienceChanged: (audience) => setState(() => _serviceAudience = audience),
        branchId: _selectedBranchId,
        services: _selectedServiceIds,
        prices: _servicePrices,
        products: _selectedProductQuantities,
        // A line taken off in the picker drops its custom rate too.
        onChanged: () => setState(() => _customRates.removeWhere(
              (id, _) => !_selectedServiceIds.contains(id) && !_selectedProductQuantities.containsKey(id),
            )),
      ),
    );
  }

  /// The "Done by" choices, kept from the last build for the line pickers.
  List<EmployeeProfile> _billableStaff = const [];

  /// "by amit" under a line, when the bill has two or more: tap to give
  /// that service or product to someone else (their commission, their sale).
  Widget _lineStaffButton(BuildContext context, AppData state, String id, String name) {
    final who = state.employeeById(_staffFor(id));
    final changed = _staffFor(id) != _selectedEmployeeId;
    return Transform.translate(
      // Lines the text up with the service name; the tap area stays 44px.
      offset: const Offset(-8, 0),
      child: TextButton.icon(
        key: Key('lineStaff_$id'),
        onPressed: () async {
          final e = await showSearchablePicker<EmployeeProfile>(
            context: context,
            title: 'Who did $name?',
            items: _billableStaff,
            labelOf: (e) => e.name,
            subtitleOf: (e) => e.roleTitle.isNotEmpty ? e.roleTitle : 'Stylist',
          );
          if (e == null) return;
          setState(() => e.id == _selectedEmployeeId ? _lineStaff.remove(id) : _lineStaff[id] = e.id);
        },
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: changed ? AppTheme.primaryBlue : AppTheme.slateMedium,
          textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        icon: const Icon(PhosphorIconsRegular.user, size: 14),
        label: Text('by ${who?.name ?? 'Choose'}'),
      ),
    );
  }

  /// What's on the bill. The whole menu lives on the pick screen, so this
  /// stays short enough to read at a glance.
  Widget _buildBillCard(BuildContext context, AppData state, Customer? client) {
    final services = _menu(state).where((s) => _selectedServiceIds.contains(s.id)).toList();
    final products = _shelf(state).where((p) => _selectedProductQuantities.containsKey(p.id)).toList();
    final hasItems = services.isNotEmpty || products.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Text(
              'Services',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
            ),
          ),
          ..._buildPopularBar(context, state),
          for (final svc in services)
            _billLine(
              title: svc.name,
              subtitle: _customRates[svc.id] == null
                  ? svc.categoryName
                  : 'Usually ${formatInr(svc.price)} - ${_customRates[svc.id]!.reason}',
              below: _manyLines && _selectedEmployeeId != null ? _lineStaffButton(context, state, svc.id, svc.name) : null,
              amount: _customRates[svc.id]?.price ?? _servicePrices[svc.id] ?? svc.price,
              onRemove: () => setState(() {
                _selectedServiceIds.remove(svc.id);
                _servicePrices.remove(svc.id);
                _customRates.remove(svc.id);
                _lineStaff.remove(svc.id);
              }),
              // A price settled on the bill can be settled again.
              onEditPrice: svc.priceVaries
                  ? () async {
                      final price = await askServicePrice(context, svc);
                      if (price != null) setState(() => _servicePrices[svc.id] = price);
                    }
                  : () => _editRate(context, svc.id, svc.name, svc.price),
            ),
          for (final prod in products)
            _billLine(
              title: prod.name,
              subtitle: _customRates[prod.id] == null
                  ? null
                  : 'Usually ${formatInr(prod.price)} - ${_customRates[prod.id]!.reason}',
              below: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _quantityStepper(prod, _selectedProductQuantities[prod.id]!, unitPrice: _customRates[prod.id]?.price),
                  if (_manyLines && _selectedEmployeeId != null) _lineStaffButton(context, state, prod.id, prod.name),
                ],
              ),
              amount: (_customRates[prod.id]?.price ?? prod.price) * _selectedProductQuantities[prod.id]!,
              onRemove: () => setState(() {
                _selectedProductQuantities.remove(prod.id);
                _customRates.remove(prod.id);
                _lineStaff.remove(prod.id);
              }),
              onEditPrice: () => _editRate(context, prod.id, prod.name, prod.price),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
            child: SizedBox(
              height: 48,
              child: hasItems
                  ? OutlinedButton.icon(
                      onPressed: () => _openServicePicker(context, client),
                      icon: const Icon(PhosphorIconsBold.plus, size: 16),
                      label: const Text('Add services'),
                    )
                  : ElevatedButton.icon(
                      onPressed: () => _openServicePicker(context, client),
                      icon: const Icon(PhosphorIconsBold.plus, size: 16),
                      label: const Text('Add services'),
                    ),
            ),
          ),
          // Retail products have their own picker - stock and a quantity
          // each - rather than hiding as a category among the services.
          if (_shelf(state).isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: SizedBox(
                height: 44,
                child: TextButton.icon(
                  key: const Key('addProducts'),
                  onPressed: () => _openServicePicker(context, client, products: true),
                  icon: const Icon(PhosphorIconsRegular.package, size: 17),
                  label: Text(products.isEmpty ? 'Add products' : 'Add or change products'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The salon's most-billed services as one-tap chips, so everyday work goes
  /// on the bill without opening the picker. Same list as the picker's
  /// Popular (from the loaded bills), on the client's side of the menu.
  /// A tap adds the service, or takes it off again; a service whose price
  /// varies asks for the price first, as the picker does. Hidden until the
  /// salon has bills to rank by.
  List<Widget> _buildPopularBar(BuildContext context, AppData state) {
    final client = state.customers.where((c) => c.id == _selectedCustomerId).firstOrNull;
    final popular = popularForSide(
      state.bills,
      _menu(state),
      state.customers,
      audienceForGender(client?.gender) ?? _serviceAudience,
    );
    if (popular.isEmpty) return const [];

    Future<void> toggle(SalonService svc) async {
      if (_selectedServiceIds.contains(svc.id)) {
        setState(() {
          _selectedServiceIds.remove(svc.id);
          _servicePrices.remove(svc.id);
          _customRates.remove(svc.id);
          _lineStaff.remove(svc.id);
        });
        return;
      }
      double? price;
      if (svc.priceVaries) {
        price = await askServicePrice(context, svc);
        if (price == null) return;
      }
      setState(() {
        _selectedServiceIds.add(svc.id);
        if (price != null) _servicePrices[svc.id] = price;
      });
    }

    return [
      const Padding(
        padding: EdgeInsets.fromLTRB(14, 0, 14, 8),
        child: Text('Popular', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.slateLight)),
      ),
      SizedBox(
        height: 44,
        child: ListView.separated(
          key: const Key('popularServices'),
          scrollDirection: Axis.horizontal,
          // Starts at the card's edge and runs off the far side, so a chip
          // cut in half says there are more to scroll to.
          padding: const EdgeInsets.symmetric(horizontal: 14),
          itemCount: popular.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final svc = popular[i];
            final picked = _selectedServiceIds.contains(svc.id);
            final name = billLineName(svc, state.services);
            return Semantics(
              button: true,
              selected: picked,
              label: picked ? '$name, on the bill. Tap to remove' : 'Add $name',
              child: Material(
                color: picked ? AppTheme.primaryLight : AppTheme.bgSubtle,
                shape: StadiumBorder(
                  side: BorderSide(color: picked ? AppTheme.primaryBlue : AppTheme.borderSubtle),
                ),
                child: InkWell(
                  key: Key('popular_${svc.id}'),
                  customBorder: const StadiumBorder(),
                  onTap: () => toggle(svc),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          picked ? PhosphorIconsBold.check : PhosphorIconsBold.plus,
                          size: 14,
                          color: picked ? AppTheme.primaryBlue : AppTheme.slateLight,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          name,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: picked ? AppTheme.primaryBlue : AppTheme.slateDark,
                          ),
                        ),
                        if (!svc.priceVaries) ...[
                          const SizedBox(width: 6),
                          Text(
                            formatInr(svc.price),
                            style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 10),
    ];
  }

  /// How the bill adds up, last on the page because everything above it
  /// changes these figures: the lines, the discount and the payment.
  Widget _buildTotalsCard({
    required double subtotal,
    required double discountAmount,
    required double gstRate,
    required double taxAmount,
    required double totalAmount,
    required double packageCredit,
    required bool payLater,
    required double payingNow,
    required double owedLater,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Column(
        children: [
          if (discountAmount > 0 || gstRate > 0)
            _totalLine('Subtotal', formatInr(subtotal)),
          if (discountAmount > 0)
            _totalLine(
                _discountPercent > 0 ? 'Discount (${_discountPercent.toStringAsFixed(0)}%)' : 'Discount',
                '-${formatInr(discountAmount)}'),
          // GST is opt-in - no row at all until the owner sets a rate in
          // Settings.
          // Split as a tax invoice shows it within one state: half CGST,
          // half SGST.
          if (gstRate > 0) ...[
            _totalLine('CGST (${halfRateLabel(gstRate)}%)', formatInr(splitGst(taxAmount).cgst)),
            _totalLine('SGST (${halfRateLabel(gstRate)}%)', formatInr(splitGst(taxAmount).sgst)),
          ],
          _totalLine('Total Amount', formatInr(totalAmount), strong: true),
          // Calling a total "inclusive of taxes" when GST is switched off (or
          // was never configured) is simply untrue.
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              gstRate > 0 ? 'Inclusive of all salon taxes' : 'No GST applied',
              style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
            ),
          ),
          if (packageCredit > 0 || payLater) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Divider(height: 1, color: AppTheme.borderSubtle),
            ),
            if (packageCredit > 0)
              _totalLine('Paid from package', '-${formatInr(packageCredit)}'),
            _totalLine('Paying now', formatInr(payingNow), strong: true),
            if (owedLater > 0)
              _totalLine('Still owed', formatInr(owedLater), strong: true, color: AppTheme.accentAmber),
          ],
        ],
      ),
    );
  }

  /// The pencil on a bill line: this client's rate for this bill only - the
  /// menu price stays as it is. The usual price again clears it.
  Future<void> _editRate(BuildContext context, String id, String name, double usual) async {
    final current = _customRates[id];
    final price = TextEditingController(text: (current?.price ?? usual).toStringAsFixed(0));
    final reason = TextEditingController(text: current?.reason ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$name - this bill only'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: price,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: 'Price (₹)', helperText: 'Usually ${formatInr(usual)}'),
            ),
            const SizedBox(height: 12),
            TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
              controller: reason,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Why (optional)', hintText: 'e.g. regular client'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final value = double.tryParse(price.text.trim());
    if (value == null || value <= 0) {
      ScaffoldMessenger.of(this.context).showSnackBar(
        const SnackBar(content: Text('Enter a price above ₹0'), backgroundColor: AppTheme.accentRed),
      );
      return;
    }
    setState(() {
      if (value == usual) {
        _customRates.remove(id);
      } else {
        final why = reason.text.trim();
        _customRates[id] = (price: value, reason: why.isEmpty ? "Client's rate" : why);
      }
    });
  }

  Widget _billLine({
    required String title,
    String? subtitle,
    Widget? below,
    required double amount,
    required VoidCallback onRemove,
    required VoidCallback onEditPrice,
  }) {
    final value = Text(
      formatInr(amount),
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: AppTheme.slateDark,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.borderSubtle))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                if (subtitle != null)
                  Text(subtitle, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                if (below != null) below,
              ],
            ),
          ),
          // Tapping the amount opens the pencil too.
          InkWell(
            onTap: onEditPrice,
            child: Padding(padding: const EdgeInsets.fromLTRB(4, 6, 0, 6), child: value),
          ),
          IconButton(
            tooltip: 'Change price of $title for this bill',
            onPressed: onEditPrice,
            // 44px, the tap-target floor, so pencil + x fit a 320px phone.
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 15, color: AppTheme.slateLight),
          ),
          IconButton(
            tooltip: 'Remove $title',
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: onRemove,
            icon: const Icon(PhosphorIconsRegular.x, size: 15, color: AppTheme.slateLight),
          ),
        ],
      ),
    );
  }

  /// − 2 + × ₹250 under a product on the bill. Minus stops at 1 (the line's
  /// × removes it) and plus at the stock on hand, as the picker does.
  Widget _quantityStepper(InventoryItem prod, int quantity, {double? unitPrice}) {
    Widget step(IconData icon, String label, VoidCallback? onTap) => IconButton(
          key: Key('qty${label}_${prod.id}'),
          tooltip: '$label ${prod.name}',
          onPressed: onTap,
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          icon: Icon(icon, size: 14, color: onTap == null ? AppTheme.borderStrong : AppTheme.primaryBlue),
        );
    void set(int q) => setState(() => _selectedProductQuantities[prod.id] = q);
    // Shifted left so the minus icon lines up with the name above; the
    // buttons keep their full 44px tap area.
    return Transform.translate(
      offset: const Offset(-12, 0),
      child: Row(
        children: [
          step(PhosphorIconsBold.minus, 'Less', quantity <= 1 ? null : () => set(quantity - 1)),
          Text('$quantity',
              key: Key('qty_${prod.id}'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
          step(PhosphorIconsBold.plus, 'More', quantity >= prod.stockCount ? null : () => set(quantity + 1)),
          Flexible(
            child: Text('× ${formatInr(unitPrice ?? prod.price)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
          ),
        ],
      ),
    );
  }

  Widget _totalLine(String label, String value, {bool strong = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: strong ? 14 : 13,
              fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
              color: color ?? (strong ? AppTheme.slateDark : AppTheme.slateLight),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: strong ? 15 : 13,
              fontWeight: FontWeight.w600,
              color: color ?? AppTheme.slateDark,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  /// How it's paid and any discount. Only shows once there's something to pay
  /// for, so a new bill starts as just a client and a button.
  Widget _buildPaymentCard(double toPayNow, double discountAmount) {
    final percent = _discountPercent.round();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (toPayNow > 0) ...[
            const Text(
              'Payment Method',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
            ),
            const SizedBox(height: 8),
            Row(
              // CARD is no longer offered - the salon does not take card
              // payments. Bills already stored with paymentMethod 'CARD' keep
              // working everywhere that reads them; this only stops new ones
              // being created.
              children: [
                for (final (i, method) in const ['UPI', 'CASH', 'PENDING'].indexed)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
                      child: _choiceChip(
                        label: method == 'PENDING' ? 'Split / later' : paymentMethodLabel(method),
                        selected: _paymentMethod == method,
                        onTap: () => setState(() => _paymentMethod = method),
                      ),
                    ),
                  ),
              ],
            ),
            // Part-payment box. Only meaningful for PENDING: the other
            // methods always collect the full amount.
            if (_paymentMethod == 'PENDING') ...[
              const SizedBox(height: 12),
              _buildPartPaymentBox(toPayNow),
            ],
            const SizedBox(height: 14),
          ],
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Discount',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                ),
              ),
              Text(
                discountAmount <= 0
                    ? 'None'
                    : percent > 0
                        ? '$percent% (${formatInr(discountAmount)} off)'
                        : '${formatInr(discountAmount)} off',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: discountAmount > 0 ? FontWeight.w600 : FontWeight.w400,
                  color: discountAmount > 0 ? AppTheme.accentGreen : AppTheme.slateLight,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Any whole percent up to 25: the stepper for the odd figure, the
          // presets for the usual ones.
          Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.borderSubtle),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _stepButton(PhosphorIconsBold.minus, 'Less discount',
                        percent <= 0 ? null : () => setState(() => _setDiscountPercent(percent - 1.0))),
                    SizedBox(
                      width: 38,
                      child: Text(
                        '$percent%',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                      ),
                    ),
                    _stepButton(PhosphorIconsBold.plus, 'More discount',
                        percent >= 25 ? null : () => setState(() => _setDiscountPercent(percent + 1.0))),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              for (final preset in const [5, 10, 15, 20])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: _choiceChip(
                      label: '$preset%',
                      selected: percent == preset,
                      onTap: () => setState(() => _setDiscountPercent(percent == preset ? 0 : preset.toDouble())),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('discountRupees'),
            controller: _discountRupeesController,
            keyboardType: TextInputType.number,
            // Typing an amount replaces the percent; the bill maths caps it
            // at the bill's value.
            onChanged: (_) => setState(() => _discountPercent = 0),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
            decoration: const InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              labelText: 'Or amount off',
              prefixText: '₹ ',
              hintText: '0',
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  void _setDiscountPercent(double value) {
    _discountPercent = value;
    _discountRupeesController.clear();
  }

  Widget _stepButton(IconData icon, String tooltip, VoidCallback? onTap) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, size: 14, color: onTap == null ? AppTheme.borderStrong : AppTheme.primaryBlue),
        ),
      ),
    );
  }

  Widget _choiceChip({required String label, required bool selected, required VoidCallback onTap}) {
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppTheme.primaryLight : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? AppTheme.primaryBlue : AppTheme.borderSubtle, width: selected ? 1.5 : 1),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? AppTheme.primaryBlue : AppTheme.slateLight,
            ),
          ),
        ),
      ),
    );
  }

  /// What's left to pay and Create bill, docked so they stay in view.
  Widget _buildDock(
    BuildContext context,
    WidgetRef ref,
    AppData state,
    double discountAmount,
    double packageCredit,
    double payingNow,
    double owedLater,
  ) {
    final hasItems = _selectedServiceIds.isNotEmpty || _selectedProductQuantities.isNotEmpty;
    final canSubmit = hasItems && _selectedCustomerId != null && _selectedEmployeeId != null && !_submitting;

    // A greyed-out button alone doesn't say why - name the first thing still
    // missing.
    final missing = _selectedCustomerId == null
        ? 'Choose a client'
        : !hasItems
            ? 'Add a service or product'
            : _selectedEmployeeId == null
                ? 'Choose who did the service'
                : null;
    final count = _selectedServiceIds.length + _selectedProductQuantities.length;
    final caption = !_submitting && missing != null
        ? missing
        : owedLater > 0
            ? 'Paying now, ${formatInr(owedLater)} owed'
            : packageCredit > 0
                ? 'To pay now'
                : '$count item${count == 1 ? '' : 's'}';

    return Container(
      color: AppTheme.primaryBlue,
      // Scaffold.extendBody puts the bottom bar's height here on a phone.
      padding: EdgeInsets.fromLTRB(16, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppTheme.primarySoft),
                ),
                Text(
                  formatInr(payingNow),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton(
            onPressed: canSubmit ? () => _submit(context, ref, state, discountAmount, packageCredit) : null,
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(128, 46)),
              padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              elevation: const WidgetStatePropertyAll(0),
              // Disabled reads as a button that is not ready yet (outline,
              // soft white text) - navy on navy looked like no button at all.
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.disabled) ? Colors.transparent : Colors.white,
              ),
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.disabled)
                    ? Colors.white.withValues(alpha: 0.75)
                    : AppTheme.primaryBlue,
              ),
              side: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.disabled)
                    ? BorderSide(color: Colors.white.withValues(alpha: 0.45))
                    : BorderSide.none,
              ),
            ),
            child: _submitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: AppTheme.primaryBlue),
                  )
                : const Text('Create bill'),
          ),
        ],
      ),
    );
  }

  /// The reason, or null if they backed out.
  Future<String?> _askDiscountReason(BuildContext context, double discount) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AppDialog(
          icon: PhosphorIconsRegular.percent,
          title: 'Why the discount?',
          subtitle: '${formatInr(discount)} off. The owner sees this on the bill.',
          actions: AppDialogActions(
            onCancel: () => Navigator.pop(ctx),
            submitLabel: 'Create bill',
            onSubmit: controller.text.trim().isEmpty ? null : () => Navigator.pop(ctx, controller.text.trim()),
          ),
          child: TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
            controller: controller,
            autofocus: true,
            maxLength: 200,
            onChanged: (_) => setLocal(() {}),
            decoration: appDialogFieldDecoration(label: 'Reason', hint: 'e.g. Regular client, owner said OK'),
          ),
        ),
      ),
    );
  }

  Future<void> _submit(
    BuildContext context,
    WidgetRef ref,
    AppData state,
    double discountAmount,
    double packageCredit,
  ) async {
    // Clear messages instead of a null-check crash ("Unexpected null value")
    // when a required pick is missing.
    final missing = _selectedBranchId == null
        ? 'This salon has no branch yet - add one in Profile > Branches.'
        : _selectedEmployeeId == null
            ? 'Choose the attending stylist first.'
            : _selectedCustomerId == null
                ? 'Choose a customer first.'
                : null;
    if (missing != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(missing), backgroundColor: AppTheme.accentRed),
      );
      return;
    }
    // The front desk says why a discount was given; the owner sees it on
    // the bill.
    String? discountReason;
    if (ref.read(authControllerProvider).isReceptionist && discountAmount > 0) {
      discountReason = await _askDiscountReason(context, discountAmount);
      if (discountReason == null || !context.mounted) return;
    }
    setState(() => _submitting = true);
    try {
      final items = [
        ..._selectedServiceIds.map(
          (id) => BillItemInput(
            type: 'SERVICE',
            serviceId: id,
            employeeId: _staffFor(id),
            quantity: 1,
            unitPrice: _customRates[id]?.price ?? _servicePrices[id],
            priceOverrideReason: _customRates[id]?.reason,
          ),
        ),
        ..._selectedProductQuantities.entries.map(
          (e) => BillItemInput(
            type: 'PRODUCT',
            inventoryItemId: e.key,
            employeeId: _staffFor(e.key),
            quantity: e.value,
            unitPrice: _customRates[e.key]?.price,
            priceOverrideReason: _customRates[e.key]?.reason,
          ),
        ),
      ];
      final isPending = _paymentMethod == 'PENDING';
      final notifier = ref.read(appDataProvider.notifier);
      // Split / later: the bigger part is the bill's own payment, the other
      // is recorded straight after as a payment (the path Dues uses), so
      // each lands under its own method in every total. Wholly unpaid stays
      // PENDING.
      final plan = isPending
          ? splitCounterPlan(_typed(_partPaymentController), _typed(_upiNowController))
          : null;
      final bill = await notifier.createBill(
        customerId: _selectedCustomerId!,
        branchId: _selectedBranchId!,
        paymentMethod: plan == null ? _paymentMethod : plan.method,
        discountAmount: discountAmount,
        items: items,
        // null keeps the ordinary "paid in full" path untouched.
        amountPaidNow: plan?.amount,
        packageCredit: packageCredit,
        discountReason: discountReason,
      );
      // shortcut: the second part is its own write after the bill, so the
      // automatic WhatsApp receipt (sent as the bill is created) counts only
      // the first part; move it into createBill's transaction if a WhatsApp
      // salon needs exact receipts for split bills.
      var splitNote = '';
      // Capped at what the bill still owes: typing more than the bill takes
      // only the bill (createBill caps the first part the same way).
      final second = plan == null ? 0.0 : math.min(plan.otherAmount, bill.amountDue);
      if (plan != null && second > 0) {
        try {
          await notifier.recordPayment(
            billId: bill.id,
            amount: second,
            method: plan.otherMethod!,
            note: 'Paid at billing (split)',
          );
        } catch (_) {
          splitNote = ' The ${paymentMethodLabel(plan.otherMethod!)} part '
              '(${formatInr(second)}) did not save - record it in Clients › Dues.';
        }
      }
      // The booking is done once its client's bill exists - not before, so
      // a bill abandoned half-way leaves the booking as it was.
      var bookingNote = '';
      final booking = _appointment;
      if (booking != null && booking.customerId == bill.customerId) {
        try {
          await saveAppointment(ref, booking.withStatus(kAppointmentDone));
        } catch (_) {
          bookingNote = ' The appointment could not be marked done - open it in Appointments.';
        }
        _appointment = null;
      }
      final doneMessage = _billDoneMessage(bill, plan, second) + splitNote + bookingNote;

      if (!context.mounted) return;
      showDialog(
        context: context,
        builder:
            (ctx) => AppDialog(
              icon: PhosphorIconsRegular.checkCircle,
              iconColor: AppTheme.accentGreen,
              iconBackground: AppTheme.accentGreenBg,
              title: 'Bill Generated',
              subtitle: bill.invoiceNumber,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(
                doneMessage,
                style: const TextStyle(
                  fontSize: 14,
                  color: AppTheme.slateMedium,
                ),
              ),
                  BillWhatsAppNote(customerId: bill.customerId),
                ],
              ),
              actions: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _selectedServiceIds.clear();
                      _selectedProductQuantities.clear();
                      _servicePrices.clear();
                      _customRates.clear();
                      _lineStaff.clear();
                      _usePackage = true;
                      _partPaymentController.clear();
                      _upiNowController.clear();
                      _discountPercent = 0.0;
                      _discountRupeesController.clear();
                      // Land on History rather than bouncing to the dashboard:
                      // the bill that was just written is the top row there, so
                      // the save visibly produced something instead of clearing
                      // the form and leaving the page.
                      _section = _BillingSection.history;
                    });
                  },
                  child: const Text('Done'),
                ),
              ),
            ),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: AppTheme.accentRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _billDoneMessage(Bill bill, SplitPlan? plan, double second) {
    final credit = bill.packageAmount;
    final till = bill.amountPaid - credit;
    final owed = (bill.amountDue - second).clamp(0, double.infinity);
    final parts = [
      'Total: ${formatInr(bill.finalAmount)}.',
      if (credit > 0) '${formatInr(credit)} from package credit.',
      if (plan != null && second > 0)
        'Collected ${formatInr(till)} by ${paymentMethodLabel(plan.method)} and '
            '${formatInr(second)} by ${paymentMethodLabel(plan.otherMethod!)}.'
      else if (till > 0)
        'Collected ${formatInr(till)} by ${paymentMethodLabel(bill.paymentMethod)}.',
      if (owed > 0) '${formatInr(owed.toDouble())} still owed - it is listed in Clients › Dues.',
    ];
    return parts.join(' ');
  }

  double _typed(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  /// The client's credit and the switch to spend it. On by default: someone
  /// who bought a package expects it to be used.
  Widget _buildPackageCredit(AppData state, double available, double used) {
    final soonest = usablePackages(state.clientPackages, _selectedCustomerId, DateTime.now()).first;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: AppTheme.primaryLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.primarySoft),
      ),
      child: Row(
        children: [
          const Icon(PhosphorIconsRegular.ticket, size: 20, color: AppTheme.primaryBlue),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${formatInr(available)} package credit',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                ),
                Text(
                  'Expires ${packageDate(soonest.expiresAt)}',
                  style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                ),
              ],
            ),
          ),
          Switch(
            value: _usePackage,
            onChanged: (value) => setState(() => _usePackage = value),
          ),
        ],
      ),
    );
  }

  /// Shown under the method chips once "PENDING" is picked: how much (if
  /// anything) is being collected now, and what that leaves outstanding.
  /// Leaving it blank means the whole bill is owed, which is the common case
  /// - so nothing has to be typed for a straightforward "pay next time".
  Widget _buildPartPaymentBox(double totalAmount) {
    final cash = _typed(_partPaymentController);
    final upi = _typed(_upiNowController);
    final split = splitPaidNow(cash, upi, totalAmount);
    final due = totalAmount - split.cash - split.upi;
    final overTyped = cash + upi - totalAmount > 0.009;

    Widget amountField(String label, TextEditingController c, Key key) => Expanded(
          child: TextField(
            key: key,
            controller: c,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              labelText: label,
              prefixText: '₹ ',
              hintText: '0',
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.bgSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Paid now - leave both blank to pay it all later',
            style: TextStyle(fontSize: 12, color: AppTheme.slateLight),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              amountField('Cash', _partPaymentController, const Key('splitCash')),
              const SizedBox(width: 10),
              amountField('UPI', _upiNowController, const Key('splitUpi')),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                due > 0.009 ? PhosphorIconsRegular.clockCountdown : PhosphorIconsRegular.checkCircle,
                size: 16,
                color: due > 0.009 ? AppTheme.accentAmber : AppTheme.accentGreen,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  overTyped
                      ? 'More than the bill (${formatInr(totalAmount)}) - only the bill is taken'
                      : due > 0.009
                          ? '${formatInr(due)} owed - collect it later from Dues'
                          : 'Paid in full',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: overTyped
                        ? AppTheme.accentRed
                        : due > 0.009
                            ? const Color(0xFFB45309)
                            : AppTheme.accentGreen,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What a "Split / later" bill takes now: cash first, then UPI, neither
/// past what is left to pay (typing more than the bill takes only the bill).
({double cash, double upi}) splitPaidNow(double cash, double upi, double toPay) {
  final c = cash.clamp(0, toPay).toDouble();
  final u = upi.clamp(0, toPay - c).toDouble();
  return (cash: c, upi: u);
}

/// How a "Split / later" bill is saved: the bigger part is the bill's own
/// payment (or PENDING with nothing paid), the other part a payment
/// recorded right after, under its own method.
typedef SplitPlan = ({String method, double amount, String? otherMethod, double otherAmount});

SplitPlan splitCounterPlan(double cash, double upi) {
  if (cash <= 0 && upi <= 0) return (method: 'PENDING', amount: 0, otherMethod: null, otherAmount: 0);
  final cashFirst = cash >= upi;
  final first = cashFirst ? cash : upi;
  final second = cashFirst ? upi : cash;
  return (
    method: cashFirst ? 'CASH' : 'UPI',
    amount: first,
    otherMethod: second > 0 ? (cashFirst ? 'UPI' : 'CASH') : null,
    otherAmount: second > 0 ? second : 0,
  );
}

// --- INVENTORY TAB ---

/// With [branch] (the Products page's branch view) the product is sold at
/// that branch only.
void showAddProductDialog(BuildContext context, WidgetRef ref, {Branch? branch}) {
  final skuController = TextEditingController();
  final nameController = TextEditingController();
  final categoryController = TextEditingController();
  final priceController = TextEditingController();
  final costController = TextEditingController();
  final stockController = TextEditingController(text: '0');
  final thresholdController = TextEditingController(text: '5');

  bool submitting = false;
  showDialog(
    context: context,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setDialogState) => AppDialog(
                icon: PhosphorIconsRegular.package,
                title: 'Add Product',
                subtitle: branch == null
                    ? 'Adds it to the retail catalog and stock ledger.'
                    : 'Sold at ${branch.name} only. The stock below is for ${branch.name}.',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Name first; the SKU is optional and comes after
                    // the essentials - it used to be the first, required
                    // field, and most salons have no SKU codes.
                    TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                      controller: nameController,
                      decoration: appDialogFieldDecoration(
                        label: 'Product Name *',
                        icon: PhosphorIconsRegular.tag,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                      controller: categoryController,
                      decoration: appDialogFieldDecoration(
                        label: 'Category *',
                        hint: 'e.g. Hair Care',
                        icon: PhosphorIconsRegular.squaresFour,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: priceController,
                      keyboardType: TextInputType.number,
                      decoration: appDialogFieldDecoration(
                        label: 'Selling Price (₹) *',
                        icon: PhosphorIconsRegular.currencyInr,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: costController,
                      keyboardType: TextInputType.number,
                      decoration: appDialogFieldDecoration(
                        label: 'Cost Price (₹) *',
                        icon: PhosphorIconsRegular.receipt,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: skuController,
                      decoration: appDialogFieldDecoration(
                        label: 'SKU / barcode',
                        hint: 'Optional - one is made up if left blank',
                        icon: PhosphorIconsRegular.barcode,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: stockController,
                            keyboardType: TextInputType.number,
                            decoration: appDialogFieldDecoration(
                              label: branch == null ? 'Initial Stock' : 'Stock at ${branch.name}',
                              icon: PhosphorIconsRegular.stack,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: thresholdController,
                            keyboardType: TextInputType.number,
                            decoration: appDialogFieldDecoration(
                              label: 'Low Stock Alert',
                              icon: PhosphorIconsRegular.warning,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                actions: AppDialogActions(
                  submitLabel: 'Add Product',
                  submitting: submitting,
                  onCancel: () => Navigator.pop(ctx),
                  onSubmit: () async {
                    final sku = skuController.text.trim();
                    final name = nameController.text.trim();
                    final category = categoryController.text.trim();
                    final price = double.tryParse(priceController.text);
                    final cost = double.tryParse(costController.text);
                    if (name.isEmpty ||
                        category.isEmpty ||
                        price == null ||
                        cost == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Fill in the name, category and both prices.',
                          ),
                          backgroundColor: AppTheme.accentRed,
                        ),
                      );
                      return;
                    }
                    setDialogState(() => submitting = true);
                    try {
                      await ref
                          .read(appDataProvider.notifier)
                          .addInventoryItem(
                            sku: sku,
                            name: name,
                            category: category,
                            price: price,
                            costPrice: cost,
                            stockCount:
                                int.tryParse(stockController.text) ?? 0,
                            minAlertThreshold:
                                int.tryParse(thresholdController.text) ?? 5,
                            branchIds: branch == null ? const [] : [branch.id],
                            stockBranchId: branch?.id,
                          );
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('$name added to inventory.'),
                            backgroundColor: AppTheme.accentGreen,
                          ),
                        );
                      }
                    } catch (e) {
                      setDialogState(() => submitting = false);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(e.toString()),
                            backgroundColor: AppTheme.accentRed,
                          ),
                        );
                      }
                    }
                  },
                ),
              ),
        ),
  );
}

/// A service's own WhatsApp come-back gap (SalonService.reminderDays),
/// optional: blank means the salon's general gap from the WhatsApp page.
Widget _serviceReminderField(TextEditingController controller, WidgetRef ref) {
  final general = ref.read(appDataProvider).valueOrNull?.settings?.whatsappReminderDays ?? 21;
  return TextField(
    key: const Key('serviceReminderDays'),
    controller: controller,
    keyboardType: TextInputType.number,
    decoration: appDialogFieldDecoration(
      label: 'Come-back reminder after (days)',
      hint: 'Blank = salon default, $general days',
      icon: PhosphorIconsRegular.clockCounterClockwise,
    ),
  );
}

/// Blank -> null (salon default); otherwise whole days. Range is checked by
/// AppDataNotifier so the message there is the one shown.
int? _parseReminderDays(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return null;
  final n = int.tryParse(t);
  if (n == null) throw Exception('Reminder days must be a whole number, or left blank');
  return n;
}

/// The service forms' "For" row and category field, shared by Add and Edit.
class _ServiceFiling extends StatelessWidget {
  final String? audience;
  final String? category;
  final ValueChanged<String?> onAudienceChanged;
  final ValueChanged<String> onCategoryChanged;
  final List<ServiceCategory> categories;

  const _ServiceFiling({
    required this.audience,
    required this.category,
    required this.onAudienceChanged,
    required this.onCategoryChanged,
    required this.categories,
  });

  Future<String?> _askCategoryName(BuildContext context) {
    final controller = TextEditingController();
    void done(BuildContext ctx) {
      final name = controller.text.trim();
      if (name.isNotEmpty) Navigator.pop(ctx, name);
    }

    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New category'),
        content: TextField(inputFormatters: kCapitalFirst, 
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => done(ctx),
          decoration: const InputDecoration(labelText: 'Category name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => done(ctx), child: const Text('Add')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'For',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateMedium),
        ),
        const SizedBox(height: 6),
        AudienceChoice(
          value: audience,
          options: const [(kAudienceGents, 'Gents'), (kAudienceLadies, 'Ladies'), (null, 'Both')],
          onChanged: onAudienceChanged,
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: () async {
            final picked = await showSearchablePicker<String>(
              context: context,
              title: 'Choose a category',
              items: serviceCategoryChoices(audience, categories.map((c) => c.name)),
              labelOf: (c) => c,
              createLabel: 'New category',
              searchHint: 'Search categories',
              onCreate: _askCategoryName,
            );
            if (picked != null) onCategoryChanged(picked);
          },
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            isEmpty: category == null,
            decoration: appDialogFieldDecoration(
              label: 'Category *',
              icon: PhosphorIconsRegular.squaresFour,
            ).copyWith(
              suffixIcon: const Icon(PhosphorIconsBold.caretDown, size: 13),
            ),
            child: Text(
              category ?? '',
              style: const TextStyle(fontSize: 14, color: AppTheme.slateDark),
            ),
          ),
        ),
      ],
    );
  }
}

/// The price, or - for a price settled on the bill - the usual prices if
/// there are any. Shared by Add and Edit Service.
class _ServicePriceFields extends StatelessWidget {
  final bool varies;
  final ValueChanged<bool> onVariesChanged;
  final TextEditingController priceController;
  final TextEditingController optionsController;
  final String priceLabel;

  const _ServicePriceFields({
    required this.varies,
    required this.onVariesChanged,
    required this.priceController,
    required this.optionsController,
    this.priceLabel = 'Price (₹) *',
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (varies)
          TextField(
            controller: optionsController,
            keyboardType: TextInputType.text,
            decoration: appDialogFieldDecoration(
              label: 'Usual prices',
              hint: 'e.g. 2900, 3400, 3900 - or leave blank',
              icon: PhosphorIconsRegular.currencyInr,
            ),
          )
        else
          TextField(
            controller: priceController,
            keyboardType: TextInputType.number,
            decoration: appDialogFieldDecoration(
              label: priceLabel,
              icon: PhosphorIconsRegular.currencyInr,
            ),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: varies,
          onChanged: onVariesChanged,
          title: const Text('Price varies', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          subtitle: const Text('Set the price on each bill', style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }
}

/// The category's id, creating it the first time a salon files something
/// under it. Read fresh: the list a form opened with can be out of date.
Future<String> _serviceCategoryId(WidgetRef ref, String name) async {
  final categories = ref.read(appDataProvider).valueOrNull?.categories ?? const <ServiceCategory>[];
  final existing = categories.where((c) => c.name.toLowerCase() == name.toLowerCase());
  if (existing.isNotEmpty) return existing.first.id;
  return (await ref.read(appDataProvider.notifier).addServiceCategory(name)).id;
}

void showAddServiceDialog(
  BuildContext context,
  WidgetRef ref,
  List<ServiceCategory> categories, {
  String? audience,
  // The Services page's selected branch: the new service is on its menu only.
  Branch? branch,
}) {
  final nameController = TextEditingController();
  final priceController = TextEditingController();
  final reminderController = TextEditingController();
  final optionsController = TextEditingController();
  String? categoryName;
  String? serviceAudience = audience;
  bool priceVaries = false;
  bool submitting = false;

  showDialog(
    context: context,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setDialogState) => AppDialog(
                icon: PhosphorIconsRegular.scissors,
                title: 'Add Service',
                subtitle: branch == null
                    ? 'Adds it to the service menu everyone can bill against.'
                    : 'Adds it to ${branch.name}\'s menu only.',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ServiceFiling(
                      audience: serviceAudience,
                      category: categoryName,
                      categories: categories,
                      onAudienceChanged: (value) => setDialogState(() => serviceAudience = value),
                      onCategoryChanged: (value) => setDialogState(() => categoryName = value),
                    ),
                    const SizedBox(height: 12),
                    TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                      controller: nameController,
                      decoration: appDialogFieldDecoration(
                        label: 'Service Name *',
                        hint: 'e.g. Haircut',
                        icon: PhosphorIconsRegular.tag,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _ServicePriceFields(
                      varies: priceVaries,
                      onVariesChanged: (value) => setDialogState(() => priceVaries = value),
                      priceController: priceController,
                      optionsController: optionsController,
                    ),
                    const SizedBox(height: 4),
                    _serviceReminderField(reminderController, ref),
                  ],
                ),
                actions: AppDialogActions(
                  submitLabel: 'Add Service',
                  submitting: submitting,
                  onCancel: () => Navigator.pop(ctx),
                  onSubmit: () async {
                    final name = nameController.text.trim();
                    final options = priceVaries ? parsePriceOptions(optionsController.text) : const <double>[];
                    final price = priceVaries
                        ? (options.isEmpty ? 0.0 : options.first)
                        : double.tryParse(priceController.text);
                    final category = categoryName;
                    if (name.isEmpty || price == null || category == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'All fields are required with a valid price.',
                          ),
                          backgroundColor: AppTheme.accentRed,
                        ),
                      );
                      return;
                    }
                    setDialogState(() => submitting = true);
                    try {
                      final reminderDays = _parseReminderDays(reminderController.text);
                      final categoryId = await _serviceCategoryId(ref, category);
                      await ref
                          .read(appDataProvider.notifier)
                          .addService(
                            name: name,
                            price: price,
                            categoryId: categoryId,
                            reminderDays: reminderDays,
                            audience: serviceAudience,
                            priceVaries: priceVaries,
                            priceOptions: options,
                            branchIds: branch == null ? const [] : [branch.id],
                          );
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('$name added to the service menu.'),
                            backgroundColor: AppTheme.accentGreen,
                          ),
                        );
                      }
                    } catch (e) {
                      setDialogState(() => submitting = false);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(e.toString().replaceFirst('Exception: ', '')),
                            backgroundColor: AppTheme.accentRed,
                          ),
                        );
                      }
                    }
                  },
                ),
              ),
        ),
  );
}


/// Menu > Services (the service menu) or, with [products], Menu > Products
/// (retail stock). They used to share one page, with Products and Low stock
/// as entries in the service categories - adding or restocking a product
/// meant finding it among the haircuts.
/// The Services page's rail entry for services another branch offers.
const String _notHereEntry = '__notHere';

class OwnerInventoryTab extends StatefulWidget {
  final VoidCallback? onOpenNotifications;
  final bool products;
  /// The branch whose menu is showing (null = all branches), shared with the
  /// page header's Add so a new service goes on that branch's menu.
  final ValueNotifier<String?>? branch;

  const OwnerInventoryTab({super.key, this.onOpenNotifications, this.products = false, this.branch});

  @override
  State<OwnerInventoryTab> createState() => _OwnerInventoryTabState();
}

class _OwnerInventoryTabState extends State<OwnerInventoryTab> {
  // Products page: 'all', 'low' or 'out'.
  String _stockFilter = 'all';
  final _searchController = TextEditingController();
  // Which side of the menu is showing: Gents, Ladies, or null for all.
  String? _audience;
  // The category open on the right; null opens the first.
  String? _entry;

  /// The branch whose menu is showing (the header's branch button), or null
  /// for all branches - also when the salon has one, or it's gone.
  Branch? _branch(AppData state) =>
      state.branches.length < 2 ? null : state.branches.where((b) => b.id == widget.branch?.value).firstOrNull;

  void _onBranchChanged() => setState(() {});

  @override
  void initState() {
    super.initState();
    widget.branch?.addListener(_onBranchChanged);
  }

  @override
  void dispose() {
    widget.branch?.removeListener(_onBranchChanged);
    _searchController.dispose();
    super.dispose();
  }

  Widget _removeButton({required String label, required VoidCallback? onPressed}) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: onPressed,
        icon: const Icon(PhosphorIconsRegular.trash, size: 15, color: AppTheme.accentRed),
        label: Text(
          label,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.accentRed),
        ),
      ),
    );
  }

  /// Asks before taking something out of the catalog, then does it. Returns
  /// whether it was removed, so the edit dialog underneath can close too.
  Future<bool> _confirmRemove(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required String body,
    required Future<void> Function() remove,
  }) async {
    bool submitting = false;
    final removed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.trash,
          iconColor: AppTheme.accentRed,
          iconBackground: AppTheme.accentRedBg,
          title: title,
          child: Text(
            body,
            style: const TextStyle(fontSize: 12.5, color: AppTheme.slateMedium, height: 1.4),
          ),
          actions: AppDialogActions(
            submitLabel: 'Remove',
            submitting: submitting,
            onCancel: () => Navigator.pop(ctx, false),
            onSubmit: () async {
              setDialogState(() => submitting = true);
              try {
                await remove();
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                setDialogState(() => submitting = false);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: AppTheme.accentRed),
                  );
                }
              }
            },
          ),
        ),
      ),
    );
    return removed ?? false;
  }

  /// With [branch] the selling price is that branch's own and Remove takes it
  /// off that branch only; [prod] is the stored product, not a branch copy.
  void _showEditProductDialog(BuildContext context, WidgetRef ref, InventoryItem prod, {Branch? branch}) {
    final nameController = TextEditingController(text: prod.name);
    final categoryController = TextEditingController(text: prod.category);
    final priceController = TextEditingController(text: priceAt(prod, branch?.id).toStringAsFixed(0));
    final costController = TextEditingController(text: prod.costPrice.toStringAsFixed(0));
    final alertController = TextEditingController(text: '${prod.minAlertThreshold}');
    bool submitting = false;

    showDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setDialogState) => AppDialog(
                  icon: PhosphorIconsRegular.pencilSimple,
                  title: 'Edit Product',
                  subtitle: branch == null
                      ? 'SKU ${prod.sku} - use Update Stock to change the quantity.'
                      : 'The selling price is ${branch.name}\'s own; the rest changes at every branch.',
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                        controller: nameController,
                        decoration: appDialogFieldDecoration(label: 'Product Name *', icon: PhosphorIconsRegular.tag),
                      ),
                      const SizedBox(height: 12),
                      TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                        controller: categoryController,
                        decoration: appDialogFieldDecoration(label: 'Category *', icon: PhosphorIconsRegular.squaresFour),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: priceController,
                              keyboardType: TextInputType.number,
                              decoration: appDialogFieldDecoration(
                                  label: branch == null ? 'Selling (₹) *' : 'At ${branch.name} (₹) *',
                                  icon: PhosphorIconsRegular.currencyInr),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: costController,
                              keyboardType: TextInputType.number,
                              decoration: appDialogFieldDecoration(label: 'Cost (₹) *', icon: PhosphorIconsRegular.receipt),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: alertController,
                        keyboardType: TextInputType.number,
                        decoration: appDialogFieldDecoration(
                          label: 'Low Stock Alert',
                          hint: 'Warn when stock falls to this',
                          icon: PhosphorIconsRegular.warning,
                        ),
                      ),
                      const SizedBox(height: 4),
                      _removeButton(
                        label: branch == null || onlyAt(prod, branch.id) ? 'Remove from catalog' : 'Remove from ${branch.name}',
                        onPressed: submitting
                            ? null
                            : () async {
                                final fromBranch = branch != null && !onlyAt(prod, branch.id);
                                final allIds = [for (final b in ref.read(appDataProvider).valueOrNull?.branches ?? const <Branch>[]) b.id];
                                final removed = await _confirmRemove(
                                  context,
                                  ref,
                                  title: fromBranch ? 'Remove ${prod.name} from ${branch.name}?' : 'Remove ${prod.name}?',
                                  body: fromBranch
                                      ? 'Other branches still sell it. You can add it back from "Not at ${branch.name}". '
                                          'Past bills still show it.'
                                      : 'It disappears from the catalog and from billing. '
                                          'Past bills and reports still show it.',
                                  remove: () => fromBranch
                                      ? ref.read(appDataProvider.notifier).setProductBranchMenu(
                                            prod.id,
                                            branchIds: branchIdsWith(prod, branch.id, allIds, offered: false),
                                            branchPrices: branchPricesWith(prod, branch.id, null),
                                          )
                                      : ref.read(appDataProvider.notifier).removeInventoryItem(prod.id),
                                );
                                if (removed && ctx.mounted) Navigator.pop(ctx);
                              },
                      ),
                    ],
                  ),
                  actions: AppDialogActions(
                    submitLabel: 'Save',
                    submitting: submitting,
                    onCancel: () => Navigator.pop(ctx),
                    onSubmit: () async {
                      final price = double.tryParse(priceController.text.trim());
                      final cost = double.tryParse(costController.text.trim());
                      final alert = int.tryParse(alertController.text.trim());
                      if (price == null || cost == null || alert == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Enter valid numbers for prices and the alert level'), backgroundColor: AppTheme.accentRed),
                        );
                        return;
                      }
                      setDialogState(() => submitting = true);
                      try {
                        await ref.read(appDataProvider.notifier).updateInventoryDetails(
                              prod.id,
                              name: nameController.text,
                              category: categoryController.text,
                              // Branch view: the typed price is that branch's own.
                              price: branch == null ? price : prod.price,
                              costPrice: cost,
                              minAlertThreshold: alert,
                              branchPrices: branch == null ? null : branchPricesWith(prod, branch.id, price),
                            );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('${nameController.text.trim()} updated.'), backgroundColor: AppTheme.accentGreen),
                          );
                        }
                      } catch (e) {
                        setDialogState(() => submitting = false);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: AppTheme.accentRed),
                          );
                        }
                      }
                    },
                  ),
                ),
          ),
    );
  }

  /// With [branch] (the Services page's branch view) the price is that
  /// branch's own and Remove takes it off that branch only; [svc] is the
  /// stored service, not the branch-priced copy.
  void _showEditServiceDialog(BuildContext context, WidgetRef ref, SalonService svc, {Branch? branch}) {
    final nameController = TextEditingController(text: svc.name);
    final priceController = TextEditingController(text: priceAt(svc, branch?.id).toStringAsFixed(0));
    final reminderController = TextEditingController(text: svc.reminderDays?.toString() ?? '');
    final categories = ref.read(appDataProvider).valueOrNull?.categories ?? const <ServiceCategory>[];
    final currentCategory = (svc.categoryName ?? '').trim();
    String? categoryName = currentCategory.isEmpty ? null : currentCategory;
    String? serviceAudience = svc.audience;
    final optionsController = TextEditingController(text: svc.priceOptions.map((p) => p.toStringAsFixed(0)).join(', '));
    bool priceVaries = svc.priceVaries;
    bool submitting = false;

    showDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setDialogState) => AppDialog(
                  icon: PhosphorIconsRegular.pencilSimple,
                  title: 'Edit Service',
                  subtitle: branch == null
                      ? 'A new price applies to new bills only - past bills keep the price they were charged.'
                      : 'The price is ${branch.name}\'s own; the rest changes at every branch. Past bills keep their price.',
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ServiceFiling(
                        audience: serviceAudience,
                        category: categoryName,
                        categories: categories,
                        onAudienceChanged: (value) => setDialogState(() => serviceAudience = value),
                        onCategoryChanged: (value) => setDialogState(() => categoryName = value),
                      ),
                      const SizedBox(height: 12),
                      TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                        controller: nameController,
                        decoration: appDialogFieldDecoration(
                          label: 'Service Name *',
                          icon: PhosphorIconsRegular.tag,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _ServicePriceFields(
                        varies: priceVaries,
                        onVariesChanged: (value) => setDialogState(() => priceVaries = value),
                        priceController: priceController,
                        optionsController: optionsController,
                        priceLabel: branch == null ? 'Price (₹) *' : 'Price at ${branch.name} (₹) *',
                      ),
                      const SizedBox(height: 4),
                      _serviceReminderField(reminderController, ref),
                      const SizedBox(height: 4),
                      _removeButton(
                        label: branch == null || onlyAt(svc, branch.id) ? 'Remove from menu' : 'Remove from ${branch.name}',
                        onPressed: submitting
                            ? null
                            : () async {
                                final fromBranch = branch != null && !onlyAt(svc, branch.id);
                                final allIds = [for (final b in ref.read(appDataProvider).valueOrNull?.branches ?? const <Branch>[]) b.id];
                                final removed = await _confirmRemove(
                                  context,
                                  ref,
                                  title: fromBranch ? 'Remove ${svc.name} from ${branch.name}?' : 'Remove ${svc.name}?',
                                  body: fromBranch
                                      ? 'It stays on the other branches\' menus. You can add it back from "Not at ${branch.name}". '
                                          'Past bills still show it.'
                                      : 'It disappears from the menu and from billing. '
                                          'Past bills and reports still show it.',
                                  remove: () => fromBranch
                                      ? ref.read(appDataProvider.notifier).setServiceBranchMenu(
                                            svc.id,
                                            branchIds: branchIdsWith(svc, branch.id, allIds, offered: false),
                                            branchPrices: branchPricesWith(svc, branch.id, null),
                                          )
                                      : ref.read(appDataProvider.notifier).removeService(svc.id),
                                );
                                if (removed && ctx.mounted) Navigator.pop(ctx);
                              },
                      ),
                    ],
                  ),
                  actions: AppDialogActions(
                    submitLabel: 'Save',
                    submitting: submitting,
                    onCancel: () => Navigator.pop(ctx),
                    onSubmit: () async {
                      final options = priceVaries ? parsePriceOptions(optionsController.text) : const <double>[];
                      final price = priceVaries
                          ? (options.isEmpty ? 0.0 : options.first)
                          : double.tryParse(priceController.text.trim());
                      if (price == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Enter a valid price'), backgroundColor: AppTheme.accentRed),
                        );
                        return;
                      }
                      setDialogState(() => submitting = true);
                      try {
                        final reminderDays = _parseReminderDays(reminderController.text);
                        final category = categoryName;
                        final categoryId = category == null || category == currentCategory
                            ? null
                            : await _serviceCategoryId(ref, category);
                        // Branch view: the typed price is that branch's own,
                        // unless the price varies (asked on every bill).
                        final ownPrice = branch != null && !priceVaries && !svc.priceVaries;
                        await ref.read(appDataProvider.notifier).updateService(
                              svc.id,
                              name: nameController.text,
                              price: ownPrice ? svc.price : price,
                              reminderDays: reminderDays,
                              categoryId: categoryId,
                              audience: serviceAudience,
                              priceVaries: priceVaries,
                              priceOptions: options,
                              branchIds: svc.branchIds,
                              branchPrices: branch == null
                                  ? svc.branchPrices
                                  : branchPricesWith(svc, branch.id, ownPrice ? price : null),
                            );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('${nameController.text.trim()} updated.'), backgroundColor: AppTheme.accentGreen),
                          );
                        }
                      } catch (e) {
                        setDialogState(() => submitting = false);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: AppTheme.accentRed),
                          );
                        }
                      }
                    },
                  ),
                ),
          ),
    );
  }

  /// Stock is counted per branch: this sets [branch]'s shelf (or, in a
  /// one-branch salon, its only one). [prod] is the stored product.
  void _showUpdateStockDialog(BuildContext context, WidgetRef ref, InventoryItem prod, {Branch? branch}) {
    final shelf = branch ?? ref.read(appDataProvider).valueOrNull?.branches.firstOrNull;
    if (shelf == null) return;
    final controller = TextEditingController(text: '${prod.branchStock[shelf.id] ?? (prod.branchStock.isEmpty ? prod.stockCount : 0)}');
    showDialog(
      context: context,
      builder: (ctx) => AppDialog(
        icon: PhosphorIconsRegular.stack,
        title: 'Update Stock Level',
        subtitle: branch == null ? prod.name : '${prod.name} at ${shelf.name}',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SKU: ${prod.sku} • Category: ${prod.category}',
              style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: appDialogFieldDecoration(
                label: 'Available Units *',
                icon: PhosphorIconsRegular.package,
              ),
            ),
          ],
        ),
        actions: AppDialogActions(
          submitLabel: 'Save Stock',
          onCancel: () => Navigator.pop(ctx),
          onSubmit: () async {
            final count = int.tryParse(controller.text.trim());
            if (count == null || count < 0) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Enter a whole number of units, 0 or more'), backgroundColor: AppTheme.accentRed),
              );
              return;
            }
            Navigator.pop(ctx);
            try {
              await ref.read(appDataProvider.notifier).updateInventoryStock(prod.id, {shelf.id: count});
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('${prod.name} at ${shelf.name}: $count units.'),
                    backgroundColor: AppTheme.accentGreen,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: AppTheme.accentRed),
                );
              }
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, child) {
        final asyncData = ref.watch(appDataProvider);
        return asyncData.when(
          loading: () => const AppLoadingView(),
          error:
              (err, st) => AppErrorView(
                error: err,
                onRetry: () => ref.read(appDataProvider.notifier).refresh(),
              ),
          data: (state) => widget.products ? _buildProductsPage(context, ref, state) : _buildContent(context, ref, state),
        );
      },
    );
  }

  // Same shape as the Add services screen: Gents or Ladies, categories down
  // the left, one category on the right. A menu this size can't be one list.
  //
  // No salon name / bell / avatar row here: this page is always embedded
  // under a header that already carries them.
  Widget _buildContent(BuildContext context, WidgetRef ref, AppData state) {
    final query = _searchController.text.trim().toLowerCase();
    final branch = _branch(state);
    // A branch's view: its own services at its own prices (data/branch_menu.dart).
    final menu = branch == null ? state.services : servicesAt(state.services, branch.id);
    final shown = menu.where((s) => audiencesOverlap(s.audience, _audience)).toList();
    final groups = groupServices(shown);
    final lowStock = state.inventory.where((p) => p.isLowStock).toList();
    final notHere = branch == null
        ? const <SalonService>[]
        : state.services.where((s) => !offeredAt(s, branch.id) && audiencesOverlap(s.audience, _audience)).toList();

    // Services only: products have their own page (Menu > Products).
    final entries = [
      for (final g in groups) MenuRailEntry(g.name, g.name),
      if (notHere.isNotEmpty) MenuRailEntry(_notHereEntry, 'Not at ${branch!.name}'),
    ];
    final opening = entries.firstOrNull?.id;
    final current = entries.any((e) => e.id == _entry) ? _entry : opening;

    // Same shape as the pick screen: capped on a laptop so a row's name
    // and price aren't a screen apart.
    return ColoredBox(
      color: Colors.white,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: _buildMenuColumn(context, ref, state, query, shown, groups, lowStock, entries, current),
        ),
      ),
    );
  }

  Widget _buildMenuColumn(BuildContext context, WidgetRef ref, AppData state, String query, List<SalonService> shown,
      List<ServiceGroup> groups, List<InventoryItem> lowStock, List<MenuRailEntry> entries, String? current) {
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AudienceChoice(
                  value: _audience,
                  options: const [(null, 'All'), (kAudienceGents, 'Gents'), (kAudienceLadies, 'Ladies')],
                  onChanged: (audience) => setState(() => _audience = audience),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Search services',
                    contentPadding: const EdgeInsets.symmetric(vertical: 11),
                    prefixIcon: const Icon(PhosphorIconsRegular.magnifyingGlass, size: 18),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(PhosphorIconsRegular.x, size: 16),
                            onPressed: () => setState(_searchController.clear),
                          ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppTheme.borderSubtle),
          Expanded(
            child: query.isNotEmpty
                ? _buildSearchResults(context, ref, state, shown, query)
                : entries.isEmpty
                    ? const _MenuNote('No services yet - tap Add to build your menu.')
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: MediaQuery.sizeOf(context).width >= 900 ? 180 : 116,
                            child: MenuRail(
                              entries: entries,
                              selected: current!,
                              onSelected: (id) => setState(() => _entry = id),
                            ),
                          ),
                          const VerticalDivider(width: 1, thickness: 1, color: AppTheme.borderSubtle),
                          Expanded(child: _buildPane(context, ref, state, current, groups, lowStock)),
                        ],
                      ),
          ),
        ],
    );
  }

  Widget _buildPane(
    BuildContext context,
    WidgetRef ref,
    AppData state,
    String current,
    List<ServiceGroup> groups,
    List<InventoryItem> lowStock,
  ) {
    final branch = _branch(state);
    if (current == _notHereEntry && branch != null) {
      final notHere = state.services
          .where((s) => !offeredAt(s, branch.id) && audiencesOverlap(s.audience, _audience))
          .toList();
      return ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          _paneTitle('Not at ${branch.name}', '${notHere.length}'),
          for (final svc in notHere) _notHereRow(context, ref, state, svc, branch),
        ],
      );
    }
    final services = groups.firstWhere((g) => g.name == current).services;
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        _paneTitle(current, '${services.length}'),
        for (final svc in services) _serviceRow(context, ref, svc),
      ],
    );
  }

  /// A service another branch offers: one tap puts it on [branch]'s menu at
  /// the usual price.
  Widget _notHereRow(BuildContext context, WidgetRef ref, AppData state, SalonService svc, Branch branch) =>
      _addHereRow(
        context,
        title: svc.name,
        detail: [svc.categoryName ?? '', servicePriceLabel(svc)].where((p) => p.isNotEmpty).join(' • '),
        added: '${svc.name} added to ${branch.name}.',
        add: () => ref.read(appDataProvider.notifier).setServiceBranchMenu(
              svc.id,
              branchIds: branchIdsWith(svc, branch.id, [for (final b in state.branches) b.id], offered: true),
              branchPrices: svc.branchPrices,
            ),
      );

  /// The same for a product another branch sells.
  Widget _notHereProductRow(BuildContext context, WidgetRef ref, AppData state, InventoryItem prod, Branch branch) =>
      _addHereRow(
        context,
        title: prod.name,
        detail: [formatInr(prod.price), if (prod.category.trim().isNotEmpty) prod.category].join(' • '),
        added: '${prod.name} added to ${branch.name}.',
        add: () => ref.read(appDataProvider.notifier).setProductBranchMenu(
              prod.id,
              branchIds: branchIdsWith(prod, branch.id, [for (final b in state.branches) b.id], offered: true),
              branchPrices: prod.branchPrices,
            ),
      );

  Widget _addHereRow(
    BuildContext context, {
    required String title,
    required String detail,
    required String added,
    required Future<void> Function() add,
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.borderSubtle))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                Text(detail, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () async {
              try {
                await add();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(added), backgroundColor: AppTheme.accentGreen),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: AppTheme.accentRed),
                  );
                }
              }
            },
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Add here', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResults(
    BuildContext context,
    WidgetRef ref,
    AppData state,
    List<SalonService> shown,
    String query,
  ) {
    final services = shown
        .where((s) => s.name.toLowerCase().contains(query) || (s.categoryName?.toLowerCase().contains(query) ?? false))
        .toList();
    if (services.isEmpty) {
      return _MenuNote('No service matches "${_searchController.text.trim()}"');
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        for (final svc in services) _serviceRow(context, ref, svc, showCategory: true),
      ],
    );
  }

  Widget _paneTitle(String title, String count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
            ),
          ),
          Text(count, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
        ],
      ),
    );
  }

  /// Tap to change the name, price or category.
  Widget _serviceRow(BuildContext context, WidgetRef ref, SalonService svc, {bool showCategory = false}) {
    final state = ref.read(appDataProvider).valueOrNull;
    final branch = state == null ? null : _branch(state);
    final detail = [
      if (showCategory && svc.categoryName != null) svc.categoryName!,
      if (_audience == null || showCategory) serviceAudienceLabel(svc.audience),
      // All branches: say which ones differ. A branch's view already is its own.
      if (branch == null) branchNote(svc, state?.branches ?? const []),
    ].where((part) => part.isNotEmpty).join(' • ');
    return InkWell(
      // The stored service, not the branch-priced copy shown here.
      onTap: () => _showEditServiceDialog(
        context,
        ref,
        state?.services.where((s) => s.id == svc.id).firstOrNull ?? svc,
        branch: branch,
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.borderSubtle))),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    svc.name,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                  ),
                  if (detail.isNotEmpty)
                    Text(detail, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              servicePriceLabel(svc),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.slateDark,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 4),
            const Icon(PhosphorIconsRegular.caretRight, size: 14, color: AppTheme.textMuted),
          ],
        ),
      ),
    );
  }

  /// One product: name, price and category, how much is on the shelf, and
  /// Update stock - the everyday job, so it's one tap. Tap the row to edit.
  Widget _productRow(BuildContext context, WidgetRef ref, InventoryItem prod, {Branch? branch, List<Branch> branches = const []}) {
    final out = prod.stockCount <= 0;
    final low = !out && prod.isLowStock;
    return InkWell(
      // The stored product, not the branch-priced copy shown here.
      onTap: () => _showEditProductDialog(
        context,
        ref,
        ref.read(appDataProvider).valueOrNull?.inventory.where((p) => p.id == prod.id).firstOrNull ?? prod,
        branch: branch,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.borderSubtle))),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    prod.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      formatInr(prod.price),
                      if (prod.category.trim().isNotEmpty) prod.category,
                      // All branches: say which ones differ.
                      if (branch == null) branchNote(prod, branches),
                    ].where((p) => p.isNotEmpty).join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                  ),
                  const SizedBox(height: 6),
                  out
                      ? const DsPill('Out of stock', color: AppTheme.accentRed)
                      : low
                          ? DsPill('${prod.stockCount} left - running low', color: AppTheme.accentAmber)
                          : DsPill('${prod.stockCount} in stock'),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => _showUpdateStockDialog(
                context,
                ref,
                ref.read(appDataProvider).valueOrNull?.inventory.where((p) => p.id == prod.id).firstOrNull ?? prod,
                branch: branch,
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Update stock', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  /// Menu > Products: what the salon sells and how much is on the shelf.
  /// Stock is the point of the page, so each row says it in words and the
  /// chips find what needs reordering.
  Widget _buildProductsPage(BuildContext context, WidgetRef ref, AppData state) {
    final query = _searchController.text.trim().toLowerCase();
    final branch = _branch(state);
    // A branch's view: what it sells, at its prices; the rest under "Not at".
    final all = [...productsAt(state.inventory, branch?.id)]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final notHere = branch == null ? const <InventoryItem>[] : state.inventory.where((p) => !offeredAt(p, branch.id)).toList();
    final outCount = all.where((p) => p.stockCount <= 0).length;
    final lowCount = all.where((p) => p.stockCount > 0 && p.isLowStock).length;
    final shown = all.where((p) {
      if (_stockFilter == 'low' && !(p.stockCount > 0 && p.isLowStock)) return false;
      if (_stockFilter == 'out' && p.stockCount > 0) return false;
      if (query.isEmpty) return true;
      return p.name.toLowerCase().contains(query) ||
          p.sku.toLowerCase().contains(query) ||
          p.category.toLowerCase().contains(query);
    }).toList();
    // A filter whose list just emptied (everything restocked) falls back to All.
    if (_stockFilter == 'low' && lowCount == 0 || _stockFilter == 'out' && outCount == 0) _stockFilter = 'all';

    Widget chip(String label, String value, int count) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            key: Key('productsFilter_$value'),
            label: Text('$label  $count'),
            selected: _stockFilter == value,
            onSelected: (_) => setState(() => _stockFilter = value),
            showCheckmark: false,
            selectedColor: AppTheme.primaryLight,
            labelStyle: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _stockFilter == value ? AppTheme.primaryBlue : AppTheme.slateMedium,
            ),
            side: BorderSide(color: _stockFilter == value ? AppTheme.primaryBlue : AppTheme.borderSubtle),
            backgroundColor: Colors.white,
          ),
        );

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: state.inventory.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(PhosphorIconsRegular.package, size: 36, color: AppTheme.slateLight),
                    const SizedBox(height: 12),
                    const Text('No products yet',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                    const SizedBox(height: 6),
                    const Text(
                      'Add what you sell at the counter - shampoos, serums, styling wax - to bill it and keep count of stock.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, height: 1.4, color: AppTheme.slateLight),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: () => showAddProductDialog(context, ref),
                      icon: const Icon(PhosphorIconsBold.plus, size: 16),
                      label: const Text('Add product'),
                    ),
                  ],
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                children: [
                  // Search once the list is too long to scan.
                  if (all.length > 8 || query.isNotEmpty) ...[
                    TextField(
                      controller: _searchController,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Search products, SKU or category',
                        contentPadding: const EdgeInsets.symmetric(vertical: 11),
                        prefixIcon: const Icon(PhosphorIconsRegular.magnifyingGlass, size: 18),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(PhosphorIconsRegular.x, size: 16),
                                onPressed: () => setState(_searchController.clear),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  // Only the filters that have something in them.
                  if (lowCount > 0 || outCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Wrap(
                        runSpacing: 8,
                        children: [
                          chip('All', 'all', all.length),
                          if (lowCount > 0) chip('Running low', 'low', lowCount),
                          if (outCount > 0) chip('Out of stock', 'out', outCount),
                        ],
                      ),
                    ),
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          all.isEmpty && branch != null ? '${branch.name} sells no products yet.' : 'No product matches.',
                          style: const TextStyle(color: AppTheme.slateLight),
                        ),
                      ),
                    )
                  else
                    DsCard(
                      padding: EdgeInsets.zero,
                      child: Column(children: [
                        for (final p in shown) _productRow(context, ref, p, branch: branch, branches: state.branches),
                      ]),
                    ),
                  if (notHere.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    DsSectionLabel('Not at ${branch!.name}'),
                    const SizedBox(height: 8),
                    DsCard(
                      padding: EdgeInsets.zero,
                      child: Column(children: [
                        for (final p in notHere) _notHereProductRow(context, ref, state, p, branch),
                      ]),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _MenuNote extends StatelessWidget {
  final String text;

  const _MenuNote(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
    );
  }
}

// --- EXPENSES TAB ---

const _expenseCategories = ['RENT', 'UTILITIES', 'SUPPLIES', 'WAGES', 'MISC'];

class OwnerExpensesTab extends StatefulWidget {
  const OwnerExpensesTab({super.key});

  @override
  State<OwnerExpensesTab> createState() => _OwnerExpensesTabState();
}

// Per-category accent, so scanning the list reads as categories rather than
// as a wall of identical red rows.
class _ExpenseStyle {
  final IconData icon;
  final Color fg;
  final Color bg;
  const _ExpenseStyle(this.icon, this.fg, this.bg);
}

const Map<String, _ExpenseStyle> _expenseCategoryStyles = {
  // One soft colour per category (the theme's accent pairs), so the
  // breakdown and history read at a glance - most of these were the same
  // grey-navy before.
  'RENT': _ExpenseStyle(
    PhosphorIconsRegular.buildings,
    AppTheme.accentBlue,
    AppTheme.accentBlueBg,
  ),
  'UTILITIES': _ExpenseStyle(
    PhosphorIconsRegular.lightning,
    AppTheme.accentOrange,
    AppTheme.accentOrangeBg,
  ),
  'SUPPLIES': _ExpenseStyle(
    PhosphorIconsRegular.package,
    AppTheme.accentViolet,
    AppTheme.accentVioletBg,
  ),
  'WAGES': _ExpenseStyle(
    PhosphorIconsRegular.usersThree,
    AppTheme.accentRose,
    AppTheme.accentRoseBg,
  ),
  'MISC': _ExpenseStyle(
    PhosphorIconsRegular.dotsThreeCircle,
    AppTheme.slateLight,
    AppTheme.bgMuted,
  ),
};

_ExpenseStyle _styleFor(String category) =>
    _expenseCategoryStyles[category] ?? _expenseCategoryStyles['MISC']!;

/// The Add expense dialog. Top-level so the Expenses page header's "Add"
/// button can open it (see the Expenses entry in owner_dashboard.dart).
void showAddExpenseDialog(BuildContext context, WidgetRef ref) {
  final titleController = TextEditingController();
  final amountController = TextEditingController();
  String category = 'MISC';
  bool submitting = false;

  showDialog(
    context: context,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setDialogState) => AppDialog(
                icon: PhosphorIconsRegular.receipt,
                iconColor: AppTheme.accentAmber,
                iconBackground: AppTheme.accentAmberBg,
                title: 'Record Expense',
                subtitle: 'Logged against today.',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      value: category,
                      decoration: appDialogFieldDecoration(
                        label: 'Category',
                        icon: PhosphorIconsRegular.tag,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      dropdownColor: Colors.white,
                      elevation: 3,
                      items: [
                        for (final cat in _expenseCategories)
                          DropdownMenuItem(
                            value: cat,
                            child: Row(
                              children: [
                                Icon(
                                  _styleFor(cat).icon,
                                  size: 15,
                                  color: _styleFor(cat).fg,
                                ),
                                const SizedBox(width: 8),
                                Text(expenseCategoryLabel(cat)),
                              ],
                            ),
                          ),
                      ],
                      onChanged: (val) {
                        if (val != null) setDialogState(() => category = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                      controller: titleController,
                      decoration: appDialogFieldDecoration(
                        label: 'Title *',
                        hint: 'e.g. Tea and snacks',
                        icon: PhosphorIconsRegular.textT,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: appDialogFieldDecoration(
                        label: 'Amount (₹) *',
                        hint: 'e.g. 150',
                        icon: PhosphorIconsRegular.currencyInr,
                      ),
                    ),
                  ],
                ),
                actions: AppDialogActions(
                  submitLabel: 'Log Expense',
                  submitting: submitting,
                  onCancel: () => Navigator.pop(ctx),
                  onSubmit: () async {
                    final title = titleController.text.trim();
                    final amount = double.tryParse(
                      amountController.text.trim(),
                    );
                    if (title.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Please add a title.'),
                          backgroundColor: AppTheme.accentRed,
                        ),
                      );
                      return;
                    }
                    if (amount == null || amount <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Enter a valid amount.'),
                          backgroundColor: AppTheme.accentRed,
                        ),
                      );
                      return;
                    }
                    setDialogState(() => submitting = true);
                    try {
                      await ref
                          .read(expensesProvider.notifier)
                          .add(
                            title: title,
                            amount: amount,
                            category: category,
                            date:
                                DateTime.now()
                                    .toIso8601String()
                                    .split('T')
                                    .first,
                          );
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Logged $title (${formatInr(amount)}).',
                            ),
                            backgroundColor: AppTheme.accentGreen,
                          ),
                        );
                      }
                    } catch (e) {
                      setDialogState(() => submitting = false);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(e.toString()),
                            backgroundColor: AppTheme.accentRed,
                          ),
                        );
                      }
                    }
                  },
                ),
              ),
        ),
  );
}

class _OwnerExpensesTabState extends State<OwnerExpensesTab> {
  String _filter = 'All';

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, child) {
        // Its own provider, not AppData: expenses are fetched when this
        // screen opens rather than on every sign-in - see
        // data/expenses_provider.dart.
        final asyncData = ref.watch(expensesProvider);
        return asyncData.when(
          loading: () => const AppLoadingView(),
          error:
              (err, st) => AppErrorView(
                error: err,
                onRetry: () => ref.read(expensesProvider.notifier).refresh(),
              ),
          data: (expenses) => _buildBody(context, ref, expenses),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    List<Expense> expenses,
  ) {
    final now = DateTime.now();
    final catSums = <String, double>{};
    double totalExpense = 0;
    double monthExpense = 0;
    for (final exp in expenses) {
      catSums[exp.category] = (catSums[exp.category] ?? 0) + exp.amount;
      totalExpense += exp.amount;
      final d = exp.date;
      if (d != null && d.month == now.month && d.year == now.year)
        monthExpense += exp.amount;
    }

    final visible =
        _filter == 'All'
            ? expenses
            : expenses.where((e) => e.category == _filter).toList();
    final topCategory =
        catSums.entries.isEmpty
            ? null
            : catSums.entries.reduce((a, b) => a.value >= b.value ? a : b);

    final isMobile = MediaQuery.of(context).size.width < 768;

    return Container(
      color: AppTheme.bgSubtle,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isMobile ? double.infinity : 680,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // (Add expense is in the page header now - it sat on a row of
                // its own here, pushing the summary down.)

                // Spend summary - a white card with the accent line, the same
                // shape as Home's revenue card. It was a solid dark-navy
                // block, the heaviest thing in the app, for a page you visit
                // a few times a month.
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.borderSubtle),
                    boxShadow: AppTheme.cardShadow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppTheme.accentOrangeBg,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              PhosphorIconsRegular.wallet,
                              color: AppTheme.accentOrange,
                              size: 17,
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'Total spend',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: AppTheme.slateLight,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryLight,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${expenses.length} ${expenses.length == 1 ? 'entry' : 'entries'}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryBlue,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        formatInr(totalExpense),
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.slateDark,
                          letterSpacing: -1,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _heroStat(
                            'This month',
                            formatInr(monthExpense),
                          ),
                          const SizedBox(width: 10),
                          _heroStat(
                            'Top category',
                            topCategory == null ? '-' : expenseCategoryLabel(topCategory.key),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // Breakdown and filters only once something is logged - before
                // that they were five rows of "₹0 0%" and chips that filtered
                // nothing.
                if (expenses.isNotEmpty) ...[
                const Text(
                  'By category',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.slateDark,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.borderSubtle),
                    boxShadow: AppTheme.cardShadow,
                  ),
                  child: Column(
                    children: [
                      // Only categories with spend - four "₹0 0%" rows said
                      // nothing.
                      for (final (i, cat) in _expenseCategories
                          .where((c) => (catSums[c] ?? 0) > 0)
                          .indexed) ...[
                        if (i > 0) const SizedBox(height: 12),
                        _categoryRow(cat, catSums[cat] ?? 0, totalExpense),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip('All', expenses.length),
                      // Only categories that have entries - "Rent (0)" chips
                      // filtered to nothing.
                      for (final cat in _expenseCategories.where(
                        (c) => expenses.any((e) => e.category == c),
                      )) ...[
                        const SizedBox(width: 8),
                        _filterChip(
                          cat,
                          expenses.where((e) => e.category == cat).length,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                ],

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'History',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.slateDark,
                      ),
                    ),
                    Text(
                      '${visible.length} entr${visible.length == 1 ? 'y' : 'ies'}'
                      '${_filter == 'All' ? '' : ' in $_filter'}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (visible.isEmpty)
                  Container(
                    // Full width - it used to shrink to its text and sit
                    // off to one side.
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 32,
                      horizontal: 20,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.borderSubtle),
                    ),
                    child: Column(
                      children: [
                        const Icon(
                          PhosphorIconsRegular.receipt,
                          size: 34,
                          color: AppTheme.borderStrong,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _filter == 'All'
                              ? 'No expenses logged yet.'
                              : 'Nothing logged under $_filter.',
                          style: const TextStyle(
                            color: AppTheme.slateLight,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'Tap Add at the top to record rent, bills or supplies.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  // Grouped by month with a subtotal on each header. A flat
                  // reverse-chronological list answers "what did we spend on"
                  // but not "what did we spend in August", which is the
                  // question an expense history exists for - and with a few
                  // hundred rows the month boundaries were invisible.
                  for (final group in _groupByMonth(visible)) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              group.label,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.3,
                                color: AppTheme.slateLight,
                              ),
                            ),
                          ),
                          Text(
                            '-${formatInr(group.total)}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.slateLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.borderSubtle),
                        boxShadow: AppTheme.cardShadow,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (int i = 0; i < group.items.length; i++) ...[
                            if (i > 0)
                              const Divider(
                                height: 1,
                                thickness: 1,
                                color: AppTheme.bgMuted,
                              ),
                            _expenseRow(context, ref, group.items[i]),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _heroStat(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: AppTheme.bgSurface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.slateLight,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppTheme.slateDark,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryRow(String cat, double sum, double total) {
    final style = _styleFor(cat);
    final ratio = total == 0 ? 0.0 : (sum / total).clamp(0.0, 1.0);

    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: style.bg,
            borderRadius: BorderRadius.circular(9),
          ),
          alignment: Alignment.center,
          child: Icon(style.icon, size: 15, color: style.fg),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      expenseCategoryLabel(cat),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.slateDark,
                      ),
                    ),
                  ),
                  Text(
                    formatInr(sum),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.slateMedium,
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 40, // "100%" at 12px
                    child: Text(
                      '${(ratio * 100).toStringAsFixed(0)}%',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 5,
                  backgroundColor: AppTheme.bgMuted,
                  color: style.fg,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String label, int count) {
    final isSelected = _filter == label;
    return InkWell(
      onTap: () => setState(() => _filter = label),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primaryLight : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color:
                isSelected ? AppTheme.primaryBlue : AppTheme.borderSubtle,
          ),
        ),
        child: Text(
          '${expenseCategoryLabel(label)} ($count)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color:
                isSelected ? AppTheme.primaryBlue : AppTheme.slateLight,
          ),
        ),
      ),
    );
  }

  Widget _expenseRow(BuildContext context, WidgetRef ref, Expense exp) {
    final style = _styleFor(exp.category);
    return InkWell(
      onTap: () => _showExpenseDetail(context, ref, exp),
      child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: style.bg,
              borderRadius: BorderRadius.circular(11),
            ),
            alignment: Alignment.center,
            child: Icon(style.icon, size: 17, color: style.fg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  exp.title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.slateDark,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${expenseCategoryLabel(exp.category)} - ${exp.date != null ? _formatDay(exp.date) : '-'}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                // The note was captured at entry and then never shown
                // anywhere, which made the field feel pointless to fill in.
                if (exp.notes != null && exp.notes!.trim().isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    exp.notes!.trim(),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.slateLight,
                      fontWeight: FontWeight.w500,
                      height: 1.3,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '-${formatInr(exp.amount)}',
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppTheme.slateDark,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(PhosphorIconsBold.caretRight, size: 12, color: AppTheme.borderStrong),
        ],
      ),
      ),
    );
  }

  /// One expense in full, with the one destructive action this collection
  /// allows. Deleting is deliberately behind a confirm and a second screen:
  /// the row it starts from is 60px tall in a long list, and an accidental
  /// swipe-delete on a month of petty cash has no undo.
  void _showExpenseDetail(BuildContext context, WidgetRef ref, Expense exp) {
    final style = _styleFor(exp.category);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: style.bg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(style.icon, size: 20, color: style.fg),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          exp.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.slateDark,
                          ),
                        ),
                        Text(
                          '${expenseCategoryLabel(exp.category)} · ${exp.date != null ? _formatDay(exp.date) : 'No date'}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '-${formatInr(exp.amount)}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.slateDark,
                    ),
                  ),
                ],
              ),
              if (exp.notes != null && exp.notes!.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.bgSubtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.bgMuted),
                  ),
                  child: Text(
                    exp.notes!.trim(),
                    style: const TextStyle(fontSize: 12.5, height: 1.45, color: AppTheme.slateMedium),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: OutlinedButton.icon(
                  onPressed: () => _confirmDeleteExpense(context, ctx, ref, exp),
                  icon: const Icon(PhosphorIconsRegular.trash, size: 18, color: AppTheme.accentRed),
                  label: const Text(
                    'Delete this expense',
                    style: TextStyle(color: AppTheme.accentRed, fontWeight: FontWeight.w700),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFFFECDCA)),
                    backgroundColor: AppTheme.accentRedBg,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _confirmDeleteExpense(
    BuildContext context,
    BuildContext sheetContext,
    WidgetRef ref,
    Expense exp,
  ) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Delete expense?',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
        ),
        content: Text(
          '"${exp.title}" (${formatInr(exp.amount)}) will be removed from '
          'the ledger. This cannot be undone.',
          style: const TextStyle(fontSize: 13, height: 1.4, color: AppTheme.slateLight),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.accentRed),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(dialogCtx);
              if (sheetContext.mounted) Navigator.pop(sheetContext);
              try {
                await ref.read(expensesProvider.notifier).remove(exp.id);
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Deleted "${exp.title}".'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              } catch (e) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(e.toString()),
                    backgroundColor: AppTheme.accentRed,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  /// Splits an already-newest-first list into month buckets, preserving that
  /// order. listExpenses() orders by date descending, so one pass is enough -
  /// no sort, and undated rows fall into their own bucket at the end rather
  /// than being dropped from the history entirely.
  List<_ExpenseMonth> _groupByMonth(List<Expense> expenses) {
    final groups = <String, _ExpenseMonth>{};
    final order = <String>[];
    for (final e in expenses) {
      final d = e.date;
      final key = d == null ? 'undated' : '${d.year}-${d.month}';
      final group = groups.putIfAbsent(key, () {
        order.add(key);
        return _ExpenseMonth(
          label: d == null ? 'No date' : '${_kExpenseMonths[d.month - 1]} ${d.year}',
        );
      });
      group.items.add(e);
      group.total += e.amount;
    }
    return [for (final k in order) groups[k]!];
  }
}

const _kExpenseMonths = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// One month of expenses, as the history renders it.
class _ExpenseMonth {
  final String label;
  final List<Expense> items = [];
  double total = 0;

  _ExpenseMonth({required this.label});
}
