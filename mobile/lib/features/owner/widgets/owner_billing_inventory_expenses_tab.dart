import 'dart:async' show unawaited;
import 'dart:math' as math;
import '../../../data/insights.dart';
import '../../../data/appointment.dart';
import '../../../data/appointments_provider.dart' show saveAppointment;

import '../../../data/notices.dart' show doneNoticesProvider;
import 'needs_attention.dart' show bellCount;
import '../../../data/text_case.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../theme.dart';
import '../../../widgets/totals_lock.dart';
import '../../../data/app_data_provider.dart';
import '../../../data/bill_math.dart';
import '../../../data/client_package.dart';
import '../../../data/offer.dart';
import '../../../data/salon_plan.dart';
import '../../../data/expenses_provider.dart';
import '../../../data/models.dart';
import '../../../data/fuzzy_search.dart';
import '../../../data/client_search.dart';
import '../../../widgets/desktop_menu.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/searchable_picker.dart';
import '../../../widgets/bill_whatsapp_note.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/motion.dart';
import '../../../widgets/app_page_header.dart';
import '../../../widgets/app_select_field.dart';
import '../../../widgets/bill_history_view.dart';
import '../../../widgets/open_link.dart';
import '../../../widgets/whatsapp_send.dart';
import '../../../widgets/add_customer_page.dart';
import '../../../router.dart';
import '../../../widgets/app_sub_page.dart';
import '../../../widgets/branch_button.dart';
import 'owner_reports_page.dart';
import 'service_picker_page.dart';
import 'simple_till.dart';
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

  /// Correcting this bill (its own page, owner only): the form opens filled
  /// from it, and saving cancels it and makes the corrected one.
  final Bill? editing;
  final String? editReason;

  /// Adding missed bills (its own page, owner only): each one saved is dated
  /// this day, until another is picked there.
  final DateTime? oldDay;

  /// True opens the bill history, false New Bill; null leaves it as it was.
  final bool? showHistory;

  const OwnerBillingTab({
    this.showHistory,
    super.key,
    this.preselectedCustomerId,
    this.appointment,
    this.onOpenNotifications,
    this.editing,
    this.editReason,
    this.oldDay,
  });

  /// Whether the New Bill under [key] has anything on it yet, so a dashboard
  /// keeps it while another tab is open.
  static bool hasDraft(GlobalKey key) => (key.currentState as _OwnerBillingTabState?)?._hasDraft ?? false;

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
  /// How many times a service is on this bill (absent = once).
  final Map<String, int> _serviceQty = {};
  /// Service id -> the other stylists who did it with the line's own. The
  /// price is split evenly, one bill line each, so each gets commission on
  /// their share.
  final Map<String, List<String>> _sharedWith = {};

  bool get _hasDraft =>
      _selectedCustomerId != null || _selectedServiceIds.isNotEmpty || _selectedProductQuantities.isNotEmpty;

  bool get _manyLines => _selectedServiceIds.length + _selectedProductQuantities.length > 1;

  String _staffFor(String id) => _lineStaff[id] ?? _selectedEmployeeId!;

  /// A name tapped in a service's stylist list: on the line -> off it (never
  /// the last one), off it -> sharing it.
  void _toggleLineStaff(String id, String e) {
    final shared = _sharedWith[id] ?? [];
    if (e != _staffFor(id) && !shared.contains(e)) {
      _sharedWith[id] = [...shared, e];
      return;
    }
    if (shared.isEmpty) return;
    if (e == _staffFor(id)) {
      final next = shared.removeAt(0);
      next == _selectedEmployeeId ? _lineStaff.remove(id) : _lineStaff[id] = next;
    } else {
      shared.remove(e);
    }
    if (shared.isEmpty) _sharedWith.remove(id);
  }
  // Spend the client's package credit on this bill, when they have some.
  bool _usePackage = true;
  double _discountPercent = 0.0;
  // null = not chosen yet. Full starts on UPI; Basic asks (see build).
  String? _paymentMethod;
  // Set only for "Split / later" (_paymentMethod == 'PENDING'): what the
  // client hands over now in cash and by UPI; the rest is owed. Both blank
  // means the whole bill is paid later.
  final _partPaymentController = TextEditingController(); // cash now
  final _upiNowController = TextEditingController();
  // A discount in rupees; typing one replaces the percent.
  final _discountRupeesController = TextEditingController();
  final _discountPercentController = TextEditingController();
  bool _discountInPercent = false;
  // The offer picked for this bill. Its rupees are worked out again on every
  // build, so adding a line or changing the client keeps them right.
  String? _offerId;
  Offer? _offer;
  List<({Offer offer, double off, String? hint})> _offers = const [];
  bool _submitting = false;
  // The booking this bill came from, until the bill saves or the form clears.
  Appointment? _appointment;
  bool _filledFromBill = false;
  // Basic's till: the discount and client boxes, opened from their links.
  bool _discountOpen = false, _clientOpen = false;
  // Lines of the bill being corrected that this branch no longer sells.
  List<String> _editDropped = const [];
  // Old bills: the day they are for, how many so far, and the reload that
  // waits until they are all in.
  late DateTime? _oldDay = widget.oldDay;
  int _oldAdded = 0;
  Future<void> Function()? _reloadOnLeave;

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
    if (widget.showHistory == true) _section = _BillingSection.history;
  }

  @override
  void didUpdateWidget(OwnerBillingTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final history = widget.showHistory;
    if (history != null && history != oldWidget.showHistory) {
      _section = history ? _BillingSection.history : _BillingSection.newBill;
    }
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
    _offerId = null;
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
    _serviceQty.clear();
    _sharedWith.clear();
    _lineStaff
      ..clear()
      ..addAll(a.serviceStaff);
  }

  /// A bill can go without a client on Basic, even with the client list added,
  /// or when the bill being corrected had none.
  bool _clientOptional(AppData state) => !state.plan.isFull || (widget.editing?.isWalkIn ?? false);

  bool _simple(AppData state) => !state.plan.isFull && widget.editing == null;

  /// Fills the form from the bill being corrected, as it was charged.
  void _fillFromBill(Bill bill, AppData state) {
    _filledFromBill = true;
    _selectedCustomerId = bill.isWalkIn ? null : bill.customerId;
    _selectedBranchId = bill.branchId;
    final staff = {for (final e in state.employees) if (e.active && !e.isReceptionist) e.id};
    _selectedEmployeeId = bill.items.map((i) => i.employeeId).where(staff.contains).firstOrNull;
    final dropped = <String>[];
    for (final i in bill.items) {
      final String id;
      if (i.type == 'SERVICE') {
        final svc = _menu(state).where((s) => s.id == i.serviceId).firstOrNull;
        if (svc == null) {
          dropped.add(i.serviceName ?? 'A service');
          continue;
        }
        id = svc.id;
        // A second line of one service is a stylist sharing it (one
        // stylist's repeats are a single line with a quantity).
        if (!_selectedServiceIds.add(id)) {
          if (staff.contains(i.employeeId)) (_sharedWith[id] ??= []).add(i.employeeId);
          continue;
        }
        if (i.quantity > 1) _serviceQty[id] = i.quantity;
        // Shared lines each carry a share; the service's price is their sum.
        final price = bill.items
            .where((o) => o.type == 'SERVICE' && o.serviceId == i.serviceId)
            .fold(0.0, (sum, o) => sum + o.unitPrice);
        if (svc.priceVaries) {
          _servicePrices[id] = price;
        } else if (price != svc.price) {
          _customRates[id] = (price: price, reason: 'As on ${bill.invoiceNumber}');
        }
      } else {
        final prod = _shelf(state).where((p) => p.id == i.inventoryItemId).firstOrNull;
        if (prod == null) {
          dropped.add(i.productName ?? 'A product');
          continue;
        }
        id = prod.id;
        _selectedProductQuantities[id] = (_selectedProductQuantities[id] ?? 0) + i.quantity;
        if (i.unitPrice != prod.price) {
          _customRates[id] = (price: i.unitPrice, reason: 'As on ${bill.invoiceNumber}');
        }
      }
      if (i.employeeId != _selectedEmployeeId && staff.contains(i.employeeId)) _lineStaff[id] = i.employeeId;
    }
    _editDropped = dropped;
    String whole(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    if (bill.discountAmount > 0) _discountRupeesController.text = whole(bill.discountAmount);
    _usePackage = bill.packageAmount > 0;
    final paid = {...bill.collectedByMethod}..remove(kPackageMethod);
    if (bill.isFullyPaid && paid.length <= 1) {
      _paymentMethod = paid.keys.firstOrNull == 'CASH' ? 'CASH' : 'UPI';
    } else {
      _paymentMethod = 'PENDING';
      final cash = paid['CASH'] ?? 0;
      final other = paid.entries.where((e) => e.key != 'CASH').fold(0.0, (s, e) => s + e.value);
      if (cash > 0) _partPaymentController.text = whole(cash);
      if (other > 0) _upiNowController.text = whole(other);
    }
  }

  /// What correcting a bill does, above the filled form.
  Widget _editBanner(Bill bill) {
    final day = bill.createdAt!;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppTheme.primaryLight, borderRadius: BorderRadius.circular(12)),
      child: Text(
        [
          'Saving cancels ${bill.invoiceNumber} and makes a new bill dated ${packageDate(day)}.',
          'Reason: ${widget.editReason}',
          if (_editDropped.isNotEmpty) 'No longer sold here, so left out: ${_editDropped.join(', ')}.',
        ].join('\n'),
        style: const TextStyle(fontSize: 13, height: 1.4, color: AppTheme.slateDark),
      ),
    );
  }

  /// Asks for a day before today; null when closed without one.
  static Future<DateTime?> _pickOldDay(BuildContext context, [DateTime? from]) {
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    return showDatePicker(
      context: context,
      helpText: 'Bills from',
      initialDate: from ?? yesterday,
      firstDate: DateTime(now.year - 1, now.month, now.day),
      lastDate: yesterday,
    );
  }

  Future<void> _openOldBills(BuildContext context) async {
    final day = await _pickOldDay(context);
    if (day == null || !context.mounted) return;
    openAppSubPage(context, title: 'Old bills', child: OwnerBillingTab(oldDay: day));
  }

  /// The day the bills go on, above the form, always one tap from another.
  Widget _oldBanner(BuildContext context, AppData state, DateTime day) {
    final branch = _buildBranchButton(context, state);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(color: AppTheme.primaryLight, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: 'Bills for ${packageDate(day)}',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                    children: [
                      TextSpan(
                        text: _oldAdded == 0 ? '\nAdd them one by one' : '\n$_oldAdded added so far',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: AppTheme.slateMedium),
                      ),
                    ],
                  ),
                ),
              ),
              TextButton(
                onPressed: _submitting
                    ? null
                    : () async {
                        final picked = await _pickOldDay(context, day);
                        if (picked != null && mounted) setState(() => _oldDay = picked);
                      },
                child: const Text('Change date'),
              ),
            ],
          ),
          if (branch != null) Padding(padding: const EdgeInsets.only(top: 4, bottom: 4), child: branch),
        ],
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_reloadOnLeave?.call());
    _partPaymentController.dispose();
    _upiNowController.dispose();
    _discountRupeesController.dispose();
    _discountPercentController.dispose();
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
    return Builder(builder: (button) => BranchButton(
      label: label,
      tooltip: history ? 'Show bills from' : 'Branch for this bill',
      pill: true,
      onTap: () async {
        if (history) {
          final names = {for (final b in state.branches) b.id: b.name};
          final picked = await showSearchablePicker<String>(
            context: context,
            anchor: button,
            title: 'Show bills from',
            items: [_kAllBranches, ...names.keys],
            labelOf: (id) => names[id] ?? _kAllBranches,
            selected: _historyBranchId ?? _kAllBranches,
            searchHint: 'Search branches',
          );
          if (picked != null) setState(() => _historyBranchId = names.containsKey(picked) ? picked : null);
          return;
        }
        final branch = await showSearchablePicker<Branch>(
          context: context,
          anchor: button,
          title: 'Bill from which branch?',
          items: state.branches,
          labelOf: (b) => b.name,
          subtitleOf: (b) => b.address ?? '',
          selected: selected.firstOrNull,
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
            _selectedProductQuantities.removeWhere((id, _) => gone.contains(id));
            // Other people work there, so who did it is asked again.
            _selectedEmployeeId = null;
            _lineStaff.clear();
            _sharedWith.clear();
          });
        }
      },
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, child) {
        final asyncData = ref.watch(appDataProvider);
        return asyncData.when(
          loading: () => const AppLoadingView(shape: SkeletonShape.billing),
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

    final editing = widget.editing;
    if (editing != null) {
      if (!_filledFromBill) _fillFromBill(editing, state);
      return Column(children: [_editBanner(editing), Expanded(child: _buildBody(context, ref, state))]);
    }
    if (_oldDay case final day?) {
      return Column(children: [_oldBanner(context, state, day), Expanded(child: _buildBody(context, ref, state))]);
    }

    // Not on a locked shop device: this changes days already closed.
    final oldBills = _section == _BillingSection.history && auth.isOwner && !ref.watch(totalsHiddenProvider);
    final branchButton = auth.isReceptionist ? null : _buildBranchButton(context, state);
    // On a phone both don't fit beside the title.
    final branchBelow = oldBills && MediaQuery.sizeOf(context).width < 600;
    final now = DateTime.now();
    final billedToday =
        state.bills.where((b) {
          final d = b.createdAt;
          return d != null &&
              (!auth.isReceptionist || b.branchId == auth.branchId) &&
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
            // The front desk works one branch only: no branch picker anywhere.
            trailing: branchBelow ? null : branchButton,
            below: branchBelow ? branchButton : null,
            actions: [
              if (oldBills)
                AppPageAction(
                  icon: PhosphorIconsBold.calendarPlus,
                  label: 'Old bills',
                  tooltip: 'Add bills missed on an earlier day',
                  onTap: () => _openOldBills(context),
                ),
              // The bell, like every tab: discount and payment requests
              // used to live behind a "Billing settings" gear here, next to
              // the GST switch, so daily approvals looked like settings.
              AppPageAction(
                icon: PhosphorIconsRegular.bell,
                tooltip: 'Notifications',
                badgeCount: bellCount(state, ref.watch(doneNoticesProvider)),
                onTap: () => widget.onOpenNotifications?.call(),
              ),
            ],
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _buildSegmentedControl([
              _BillingSection.newBill,
              _BillingSection.history,
            ]),
          ),
          const Divider(height: 1, color: AppTheme.borderSubtle),
          Expanded(
            child:
                _section == _BillingSection.history
                    ? BillHistoryView(
                        state: state,
                        showToday: !ref.watch(totalsHiddenProvider),
                        // The front desk sees only her own branch's bills;
                        // for the owner, a branch that has since gone falls back to all.
                        // shortcut: hidden in the app only - the rules still let her read
                        // every bill; lock it there when her loading filters by branch.
                        branchId: auth.isReceptionist
                            ? (auth.branchId ?? '')
                            : state.branches.any((b) => b.id == _historyBranchId) ? _historyBranchId : null,
                        // The front desk has no Reports (rules refuse the rollups).
                        onOpenReports: auth.isReceptionist || !state.plan.has(SalonFeature.reports) ? null : () => openAppSubPage(
                          context,
                          title: 'Reports',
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

  Widget _buildSegmentedControl(List<_BillingSection> sections) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.bgMuted,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          // New Bill first: it's the default and the main job of this tab.
          for (final section in sections)
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _section = section),
                borderRadius: BorderRadius.circular(10),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color:
                        _section == section ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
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
                        switch (section) {
                          _BillingSection.newBill => PhosphorIconsBold.plusCircle,
                          _BillingSection.history => PhosphorIconsBold.clockCounterClockwise,
                        },
                        size: 15,
                        color:
                            _section == section
                                ? AppTheme.primaryBlue
                                : AppTheme.slateLight,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        switch (section) {
                          _BillingSection.newBill => 'New Bill',
                          _BillingSection.history => 'History',
                        },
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
    // Staff removed from the team (active: false) can't be billed against, and
    // receptionists don't do services. Only the people of the bill's branch -
    // and, for the owner, whoever has no branch or is on the bill already (one
    // being corrected, a booking). A branch with no stylist of its own shares
    // the others', so it offers everyone.
    final desk = ref.watch(authControllerProvider).isReceptionist;
    final ownTeam = state.employees.any((e) => e.active && !e.isReceptionist && e.role != 'OWNER' && e.branchId == _selectedBranchId);
    final onBill = {_selectedEmployeeId, ..._lineStaff.values, for (final s in _sharedWith.values) ...s};
    final billableStaff = _billableStaff = state.employees
        .where((e) => e.active && !e.isReceptionist)
        .where((e) =>
            e.worksAt(desk || ownTeam ? _selectedBranchId : null) ||
            (!desk && (e.branchId.isEmpty || onBill.contains(e.id))))
        .toList();
    // At the desk the owner comes last, so a new bill isn't theirs by default.
    if (desk) {
      billableStaff.sort((a, b) => (a.role == 'OWNER' ? 1 : 0) - (b.role == 'OWNER' ? 1 : 0));
    }
    final selectedEmployee =
        _selectedEmployeeId == null
            // Asked, not guessed, when there is more than one to choose from:
            // a guess gives the commission to the wrong person.
            ? (billableStaff.length == 1 ? billableStaff.first : null)
            : _firstOrNull(
              billableStaff.where((e) => e.id == _selectedEmployeeId),
            );

    if (_selectedEmployeeId == null && selectedEmployee != null) {
      _selectedEmployeeId = selectedEmployee.id;
    }
    // Basic asks how it was paid: picked for them, cash would be saved as UPI
    // and the end of the day would not match the drawer.
    if (state.plan.isFull) _paymentMethod ??= 'UPI';

    double subtotal = 0.0;
    for (final id in _selectedServiceIds) {
      final svc = _menu(state).where((s) => s.id == id);
      if (svc.isNotEmpty) subtotal += (_customRates[id]?.price ?? _servicePrices[id] ?? svc.first.price) * (_serviceQty[id] ?? 1);
    }
    for (final entry in _selectedProductQuantities.entries) {
      final prod = _shelf(state).where((p) => p.id == entry.key);
      if (prod.isNotEmpty) subtotal += (_customRates[entry.key]?.price ?? prod.first.price) * entry.value;
    }
    // Same whole-rupee maths createBill writes with, so the quote matches
    // the stored bill to the rupee.
    final gstRate = state.settings?.effectiveGstRate ?? 0;
    _offers = _offersFor(state, selectedCustomer);
    final picked = _offers.where((o) => o.offer.id == _offerId && o.off > 0).firstOrNull;
    _offer = picked?.offer;
    final totals = computeBillTotals(
      subTotal: subtotal,
      discount: picked != null
          ? picked.off
          : _typed(_discountRupeesController) > 0
          ? _typed(_discountRupeesController)
          : subtotal * (_discountPercent / 100),
      gstRate: gstRate,
    );
    final discountAmount = totals.discount;
    final taxAmount = totals.tax;
    final totalAmount = totals.total;
    // Credit the bill being corrected used comes back for this one.
    final returning = widget.editing?.customerId == _selectedCustomerId ? widget.editing?.packageAmount ?? 0 : 0.0;
    final availableCredit = usableCredit(state.clientPackages, _selectedCustomerId, DateTime.now()) + returning;
    final packageCredit = _usePackage ? math.min(availableCredit, totalAmount) : 0.0;
    final toPayNow = totalAmount - packageCredit;
    // Pay later splits what's left: what's handed over today, and what's owed.
    final payLater = _paymentMethod == 'PENDING' && toPayNow > 0;
    final split = splitPaidNow(_typed(_partPaymentController), _typed(_upiNowController), toPayNow);
    final payingNow = payLater ? split.cash + split.upi : toPayNow;
    final owedLater = toPayNow - payingNow;
    final hasItems = _selectedServiceIds.isNotEmpty || _selectedProductQuantities.isNotEmpty;
    final needsMethod = _paymentMethod == null && toPayNow > 0;
    final removeClient = [
      if (selectedCustomer != null && _clientOptional(state))
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('removeClient'),
            onPressed: () => setState(() => _selectedCustomerId = null),
            child: const Text('Remove client'),
          ),
        ),
    ];

    List<Widget> order({bool menuBeside = false}) => [
      _buildWhoCard(context, state, selectedCustomer, selectedEmployee, billableStaff),
      ...removeClient,
      if (availableCredit > 0) ...[
        const SizedBox(height: 14),
        _buildPackageCredit(state, availableCredit, packageCredit),
      ],
      const SizedBox(height: 14),
      _buildBillCard(context, state, selectedCustomer, menuBeside: menuBeside),
    ];
    final money = [_buildPaymentCard(toPayNow, discountAmount)];
    final summary = _buildTotalsCard(
        subtotal: subtotal,
        discountAmount: discountAmount,
        gstRate: gstRate,
        taxAmount: taxAmount,
        totalAmount: totalAmount,
        packageCredit: packageCredit,
        payLater: payLater,
        payingNow: payingNow,
        owedLater: owedLater,
        simple: _simple(state),
    );
    Widget scroll(List<Widget> children, EdgeInsets padding) => SingleChildScrollView(
          padding: padding,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        );
    Widget dock({bool menuBeside = false}) => _buildDock(
          context,
          ref,
          state,
          discountAmount,
          packageCredit,
          // Money still due has to be due from someone.
          needsClient: _selectedCustomerId == null && (!_clientOptional(state) || owedLater > 0),
          needsMethod: needsMethod,
          // Beside the menu, how it's paid stays with Create: scrolled out of
          // sight, a cash bill would go in as UPI.
          menuBeside && toPayNow > 0
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [summary, const SizedBox(height: 12), ..._paymentChoice(toPayNow)],
                )
              : summary,
        );

    return Container(
      color: AppTheme.bgSurface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // A laptop front desk, like a till: the whole menu on the left, one
          // tap per service; the bill, payment and Create on the right. A
          // tablet on its side gets it too, a bit narrower. Judged by the
          // screen, which a keyboard doesn't shrink, so typing can't flip it.
          final screen = MediaQuery.sizeOf(context);
          final tablet = constraints.maxWidth >= 740 && screen.width > screen.height && screen.height >= 560;
          if (_simple(state)) {
            return _buildSimpleTill(
              context,
              state,
              billableStaff,
              // An upright tablet too: these columns fit it, where the full form's don't.
              wide: constraints.maxWidth >= 960 || (constraints.maxWidth >= 740 && screen.height >= 560),
              roomy: constraints.maxWidth >= 960,
              // Without the client list, only when it's asked for or money is left due.
              client: selectedCustomer == null && !_clientOpen && !payLater && !state.plan.has(SalonFeature.clients)
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildWhoCard(context, state, selectedCustomer, selectedEmployee, billableStaff, clientOnly: true, owed: owedLater > 0),
                        ...removeClient,
                      ],
                    ),
              credit: availableCredit > 0 ? _buildPackageCredit(state, availableCredit, packageCredit) : null,
              extras: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_discountOpen || discountAmount > 0) ...[
                    if (_offers.isNotEmpty) ...[_buildOffers(), const SizedBox(height: 10)],
                    _buildDiscount(discountAmount),
                  ],
                  Wrap(
                    spacing: 18,
                    children: [
                      if (!_discountOpen && discountAmount <= 0)
                        _addLink('Discount', () => setState(() => _discountOpen = true), key: const Key('tillDiscount')),
                      if (!payLater && toPayNow > 0)
                        _addLink('Split or later', () => setState(() => _paymentMethod = 'PENDING'), key: const Key('tillLater')),
                      if (selectedCustomer == null && !_clientOpen && !payLater && !state.plan.has(SalonFeature.clients))
                        _addLink('Client', () => setState(() => _clientOpen = true), key: const Key('tillClient')),
                    ],
                  ),
                ],
              ),
              dock: _buildDock(
                context,
                ref,
                state,
                discountAmount,
                packageCredit,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    summary,
                    if (toPayNow > 0) ...[const SizedBox(height: 12), _tillPayment()],
                    if (payLater) ...[const SizedBox(height: 12), _buildPartPaymentBox(toPayNow)],
                  ],
                ),
                needsClient: _selectedCustomerId == null && owedLater > 0,
                needsMethod: needsMethod,
                simple: true,
              ),
              total: totalAmount,
              // Only a plain bill: money left due or paid by package needs saying.
              bar: payLater || toPayNow <= 0 || packageCredit > 0
                  ? null
                  : _buildDock(context, ref, state, discountAmount, packageCredit, _tillPayment(small: true),
                      needsClient: false, needsMethod: needsMethod, simple: true, bar: true),
            );
          }
          if (constraints.maxWidth >= 960 || tablet) {
            final roomy = constraints.maxWidth >= 960;
            // Discount stays put however many services are added. A very short
            // window, or a tablet, has no room for that beside payment and
            // Create. The keyboard's height is added back: moving the box
            // while someone types in it would close the keyboard.
            final view = View.of(context);
            final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
            // The offers card and the split boxes need room too, or a small
            // laptop shows one line of the bill.
            final pinDiscount = roomy && constraints.maxHeight + keyboard >= (_offers.isEmpty ? 560 : 720) + (_paymentMethod == 'PENDING' ? 140 : 0);
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: roomy ? const EdgeInsets.fromLTRB(24, 16, 12, 24) : const EdgeInsets.fromLTRB(16, 14, 8, 16),
                        child: DsCard(
                          padding: EdgeInsets.zero,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: _servicePicker(selectedCustomer, embedded: true),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: roomy ? 400 : 330,
                      child: Padding(
                        padding: roomy ? const EdgeInsets.fromLTRB(12, 16, 24, 24) : const EdgeInsets.fromLTRB(8, 14, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: scroll([
                                ...order(menuBeside: true),
                                if (_offers.isNotEmpty) ...[const SizedBox(height: 14), _buildOffers()],
                                if (!pinDiscount) ...[const SizedBox(height: 14), _buildDiscount(discountAmount)],
                              ], EdgeInsets.zero),
                            ),
                            const SizedBox(height: 14),
                            // Gives way to a keyboard, so the box being typed in stays in view.
                            ConstrainedBox(
                              constraints: BoxConstraints(maxHeight: constraints.maxHeight * (keyboard > 0 ? 0.4 : 0.75)),
                              child: scroll([
                                if (pinDiscount) ...[_buildDiscount(discountAmount), const SizedBox(height: 14)],
                                dock(menuBeside: true),
                              ], EdgeInsets.zero),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth < 768 ? double.infinity : 680),
              child: scroll(
                [
                  ...order(),
                  if (hasItems) ...[const SizedBox(height: 14), ...money],
                  const SizedBox(height: 14),
                  dock(),
                ],
                EdgeInsets.fromLTRB(16, 14, 16, 16 + MediaQuery.paddingOf(context).bottom),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Basic's New Bill (simple_till.dart), filled from this form's own state.
  Widget _buildSimpleTill(
    BuildContext context,
    AppData state,
    List<EmployeeProfile> staff, {
    required bool wide,
    required bool roomy,
    required Widget? client,
    required Widget? credit,
    required Widget extras,
    required Widget dock,
    required double total,
    required Widget? bar,
  }) {
    final menu = _menu(state);
    return SimpleTill(
      wide: wide,
      roomy: roomy,
      // The owner last, as at the desk.
      staff: [...staff.where((e) => e.role != 'OWNER'), ...staff.where((e) => e.role == 'OWNER')],
      staffId: _selectedEmployeeId,
      onStaff: (id) => setState(() => _selectedEmployeeId = id),
      menu: menu,
      // That side's own first, then the ones for both.
      popular: _serviceAudience == null
          ? popularServices(state.bills, menu)
          : [
              ...popularServices(state.bills, menu.where((s) => s.audience == _serviceAudience)),
              ...popularServices(state.bills, menu.where((s) => s.audience == null)),
            ],
      // Choosing a client sets the side, and a tap can change it.
      side: _serviceAudience,
      onSide: (side) => setState(() => _serviceAudience = side),
      nameOf: (s) => billLineName(s, state.services),
      picked: _selectedServiceIds,
      onService: (s) => _toggleService(context, s),
      client: client == null
          ? null
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [client, if (credit != null) credit]),
      lines: _billLines(context, state),
      products: _shelf(state).isEmpty
          ? null
          : _addLink('Add products', () => _openServicePicker(context, null, products: true), key: const Key('addProducts')),
      extras: extras,
      dock: dock,
      total: total,
      bar: bar,
      onClear: _askClear,
    );
  }

  Widget _tillPayment({bool small = false}) => Row(
        spacing: small ? 8 : 10,
        children: [
          for (final (method, icon) in const [('CASH', PhosphorIconsRegular.money), ('UPI', PhosphorIconsRegular.qrCode)])
            Expanded(
              child: TillTile(
                key: Key('tillPay_$method'),
                picked: _paymentMethod == method,
                onTap: () => setState(() => _paymentMethod = method),
                child: SizedBox(
                  height: 34,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Short of room, the tick takes the picture's place.
                      small && _paymentMethod == method
                          ? const TillTick()
                          : Icon(icon, size: 22, color: AppTheme.primaryBlue),
                      const SizedBox(width: 8),
                      Text(paymentMethodLabel(method),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                      if (!small && _paymentMethod == method) ...[const SizedBox(width: 8), const TillTick()],
                    ],
                  )),
                ),
              ),
            ),
        ],
      );

  /// Client and who did the work, side by side: the two things every bill
  /// needs, one tap each.
  Widget _buildWhoCard(
    BuildContext context,
    AppData state,
    Customer? selectedCustomer,
    EmployeeProfile? selectedEmployee,
    List<EmployeeProfile> billableStaff, {
    bool clientOnly = false,
    bool owed = false,
  }) {
    final optional = _clientOptional(state) && !owed;
    // Two cards side by side, as the design draws them.
    return Builder(builder: (cards) {
      late final Future<void> Function(BuildContext card) pickClient, pickStaff;
      late BuildContext clientCard, staffCard;
      // Each list opens under its own card. Cards too narrow for one (a phone,
      // the laptop's bill column) let it span the pair.
      BuildContext under(BuildContext card) => card.size!.width < 280 ? cards : card;
      // With one list open, a click on the other card opens that one.
      void switchTo(Offset at, {required bool fromClient}) {
        if (clientOnly) return;
        final box = cards.findRenderObject() as RenderBox;
        final local = box.globalToLocal(at);
        if (!box.size.contains(local)) return;
        final onClient = local.dx < box.size.width / 2;
        if (onClient != fromClient) onClient ? pickClient(clientCard) : pickStaff(staffCard);
      }

      pickClient = (card) async {
        final byId = {for (final c in state.customers) c.id: c};
        final dueByCustomer = <String, double>{};
        for (final b in state.unpaidBills) {
          dueByCustomer[b.customerId] = (dueByCustomer[b.customerId] ?? 0) + b.amountDue;
        }
        final recentBills = [...state.bills]
          ..sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
        final recentIds = <String>{};
        final recentClients = <Customer>[];
        for (final b in recentBills) {
          final c = byId[b.customerId];
          if (c != null && recentIds.add(c.id)) {
            recentClients.add(c);
            if (recentClients.length >= 4) break;
          }
        }
        final sortedClients = [...state.customers]
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final now = DateTime.now();
        final creditOf = <String, double>{};
        for (final p in state.clientPackages) {
          if (p.isUsableAt(now)) creditOf[p.customerId] = (creditOf[p.customerId] ?? 0) + p.balance;
        }

        final customer = await showSearchablePicker<Customer>(
          context: context,
          anchor: under(card),
          onTapOutside: (at) => switchTo(at, fromClient: true),
          title: 'Choose client',
          items: sortedClients,
          recentItems: recentClients,
          recentNoteOf: (c) => (dueByCustomer[c.id] ?? 0) > 0 ? '${formatInr(dueByCustomer[c.id]!)} due' : null,
          labelOf: (c) => c.name,
          subtitleOf: (c) => c.phone,
          createLabel: '+ New client',
          searchHint: 'Name or last 4 digits',
          matches: customerMatchesQuery,
          selected: selectedCustomer,
          trailingBuilder: (c, isSelected) {
            final dues = dueByCustomer[c.id] ?? 0;
            final vip = isVipClient(c, state.settings);
            Widget? badge;
            if (dues > 0) {
              badge = Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.accentAmberBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${formatInr(dues)} due',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.accentAmber),
                ),
              );
            } else if (vip) {
              badge = Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.bgMuted,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: const Text(
                  '★ VIP',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryBlue),
                ),
              );
            } else if (c.lastVisitAt != null) {
              final days = now.difference(c.lastVisitAt!).inDays;
              badge = Text(
                days <= 0 ? 'Last visit today' : 'Last visit $days day${days == 1 ? '' : 's'} ago',
                style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
              );
            }
            final credit = creditOf[c.id] ?? 0;
            if (credit > 0) {
              badge = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 4,
                children: [
                  DsPill('Package ${formatInr(credit)}', color: AppTheme.primaryBlue),
                  if (badge != null) badge,
                ],
              );
            }
            if (badge == null && !isSelected) return null;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (badge != null) badge,
                if (isSelected) ...[
                  if (badge != null) const SizedBox(width: 8),
                  const Icon(PhosphorIconsBold.check, color: AppTheme.primaryBlue, size: 16),
                ],
              ],
            );
          },
          onCreate: (ctx, typed) => openAppSubPage<Customer>(
            ctx,
            title: 'Add client',
            child: AddCustomerPage(branches: state.branches, typed: typed),
          ),
        );
        if (customer != null) {
          setState(() {
            _selectedCustomerId = customer.id;
            _serviceAudience = audienceForGender(customer.gender) ?? _serviceAudience;
          });
        }
      };
      pickStaff = (card) async {
        final employee = await showSearchablePicker<EmployeeProfile>(
          context: context,
          anchor: under(card),
          onTapOutside: (at) => switchTo(at, fromClient: false),
          title: 'Who did the service?',
          items: billableStaff,
          labelOf: (e) => e.name,
          subtitleOf: (e) => e.roleTitle.isNotEmpty ? e.roleTitle : 'Stylist',
          selected: selectedEmployee,
          grid: true,
        );
        if (employee != null) setState(() => _selectedEmployeeId = employee.id);
      };
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Builder(builder: (card) { clientCard = card; return _whoCell(
                label: 'Client',
                vip: selectedCustomer != null && isVipClient(selectedCustomer, state.settings),
                value: selectedCustomer?.name ?? (optional ? 'Add a client' : 'Choose a client'),
                detail: selectedCustomer?.phone ?? (optional ? 'Optional' : 'Search, or add someone new'),
                missing: selectedCustomer == null,
                onTap: () => pickClient(card),
              ); }),
            ),
            if (!clientOnly) const SizedBox(width: 12),
            if (!clientOnly) Expanded(
              child: Builder(builder: (card) { staffCard = card; return _whoCell(
                label: 'Done by',
                value: selectedEmployee?.name ?? 'Choose who did it',
                detail: selectedEmployee != null
                    ? (selectedEmployee.roleTitle.isNotEmpty ? selectedEmployee.roleTitle : 'Stylist')
                    : 'Tap to choose',
                missing: selectedEmployee == null,
                onTap: () => pickStaff(card),
              ); }),
            ),
          ],
        ),
    );
    });
  }

  Widget _whoCell({
    required String label,
    required String value,
    required String detail,
    required bool missing,
    required VoidCallback onTap,
    bool vip = false,
  }) {
    return DsCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Fixed height so the VIP pill doesn't make one card taller.
          SizedBox(
           height: 20,
           child: Row(
            children: [
              Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
              if (vip) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryLight,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Text(
                    'VIP',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue, height: 1.1),
                  ),
                ),
              ],
              const Spacer(),
              const Icon(PhosphorIconsBold.caretRight, size: 12, color: AppTheme.textMuted),
            ],
           ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (!missing) ...[
                DsAvatar(value, size: 34),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (missing)
                      // Our own words, so shrunk on a small phone, never cut. One line,
                      // or the row measures it as wrapped and grows.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(value, maxLines: 1,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue, height: 1.2)),
                      )
                    else
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark, height: 1.2),
                      ),
                    const SizedBox(height: 2),
                    Text(detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppTheme.slateLight, height: 1.2)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The bill's branch's services, at its prices (data/branch_menu.dart).
  List<SalonService> _menu(AppData state) => servicesAt(state.services, _selectedBranchId);
  /// The bill's branch's products, at its prices.
  List<InventoryItem> _shelf(AppData state) => productsAt(state.inventory, _selectedBranchId);

  /// Counts taps on "Add products" when the menu is beside the bill.
  int _productsAsked = 0;

  void _openServicePicker(BuildContext context, Customer? client, {bool products = false}) =>
      pushAppRoute(context, _servicePicker(client, products: products));

  Widget _servicePicker(Customer? client, {bool products = false, bool embedded = false}) => ServicePickerPage(
        embedded: embedded,
        productsAsked: _productsAsked,
        productsOnly: products,
        clientName: client?.name,
        audience: audienceForGender(client?.gender) ?? _serviceAudience,
        onAudienceChanged: (audience) => setState(() => _serviceAudience = audience),
        branchId: _selectedBranchId,
        services: _selectedServiceIds,
        prices: _servicePrices,
        products: _selectedProductQuantities,
        // A line taken off in the picker drops its custom rate and stylist too.
        onChanged: () => setState(() {
          bool gone(String id, _) => !_selectedServiceIds.contains(id) && !_selectedProductQuantities.containsKey(id);
          _customRates.removeWhere(gone);
          _lineStaff.removeWhere(gone);
          _serviceQty.removeWhere(gone);
          _sharedWith.removeWhere(gone);
        }),
      );

  /// The "Done by" choices, kept from the last build for the line pickers.
  List<EmployeeProfile> _billableStaff = const [];

  /// "by amit" under a line, when the bill has two or more: tap to give
  /// that service or product to someone else (their commission, their sale).
  /// Under a service line, one quiet row: who did it ("by Ravi & Meena" -
  /// tap a name in the list to add or take them off) and "Add again" for
  /// the rare repeat, which becomes a - 2 + counter.
  Widget _serviceStaffRow(BuildContext context, AppData state, SalonService svc) {
    final id = svc.id;
    final qty = _serviceQty[id] ?? 1;
    final people = _selectedEmployeeId == null ? const <String>[] : [_staffFor(id), ...?_sharedWith[id]];
    final lit = people.length > 1 || (people.isNotEmpty && people.first != _selectedEmployeeId);
    Widget chip(Key key, String label, Color bg, Color fg, IconData? icon, VoidCallback onTap) => InkWell(
          key: key,
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(9, 3, 7, 3),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: fg)),
              ),
              if (icon != null) ...[const SizedBox(width: 4), Icon(icon, size: 10, color: fg)],
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (people.isNotEmpty)
            Builder(
              builder: (anchor) => chip(
                Key('lineStaff_$id'),
                // Full name alone; first names once shared, so two fit.
                'by ${people.take(people.length > 2 ? 1 : 2).map((e) => state.employeeById(e)?.name ?? 'Stylist').map((n) => people.length > 1 ? n.split(' ').first : n).join(' & ')}'
                    '${people.length > 2 ? ' + ${people.length - 1} more' : ''}',
                lit ? AppTheme.primaryLight : AppTheme.bgMuted,
                lit ? AppTheme.primaryBlue : AppTheme.slateMedium,
                PhosphorIconsBold.caretDown,
                () {
                  // Read live, so the ticks follow each tap while it's open.
                  bool on(EmployeeProfile e) => e.id == _staffFor(id) || (_sharedWith[id]?.contains(e.id) ?? false);
                  showSearchablePicker<EmployeeProfile>(
                    context: context,
                    anchor: anchor,
                    title: 'Who did ${svc.name}?',
                    items: _billableStaff,
                    labelOf: (e) => e.name,
                    subtitleOf: (e) => on(e) ? 'On this service' : 'Tap to add',
                    trailingBuilder: (e, _) =>
                        on(e) ? const Icon(PhosphorIconsBold.check, size: 16, color: AppTheme.primaryBlue) : null,
                    onPick: (e) => setState(() => _toggleLineStaff(id, e.id)),
                  );
                },
              ),
            ),
          if (qty > 1)
            _quantityStepper(id, svc.name, qty, _customRates[id]?.price ?? _servicePrices[id] ?? svc.price,
                onSet: (q) => q == 1 ? _serviceQty.remove(id) : _serviceQty[id] = q)
          else
            chip(Key('addAgain_$id'), 'Add again', Colors.transparent, AppTheme.slateMedium, null,
                () => setState(() => _serviceQty[id] = 2)),
        ],
      ),
    );
  }

  Widget _lineStaffButton(BuildContext context, AppData state, String id, String name) {
    final who = state.employeeById(_staffFor(id));
    final changed = _staffFor(id) != _selectedEmployeeId;
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Builder(builder: (line) => InkWell(
        key: Key('lineStaff_$id'),
        borderRadius: BorderRadius.circular(8),
        onTap: () async {
          final e = await showSearchablePicker<EmployeeProfile>(
            context: context,
            anchor: line,
            title: 'Who did $name?',
            items: _billableStaff,
            labelOf: (e) => e.name,
            subtitleOf: (e) => e.roleTitle.isNotEmpty ? e.roleTitle : 'Stylist',
            selected: who,
            grid: true,
          );
          if (e == null) return;
          setState(() => e.id == _selectedEmployeeId ? _lineStaff.remove(id) : _lineStaff[id] = e.id);
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(9, 3, 7, 3),
          decoration: BoxDecoration(
            color: changed ? AppTheme.primaryLight : AppTheme.bgMuted,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text('by ${who?.name ?? 'Choose'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: changed ? AppTheme.primaryBlue : AppTheme.slateMedium)),
              ),
              const SizedBox(width: 4),
              Icon(PhosphorIconsBold.caretDown, size: 10, color: changed ? AppTheme.primaryBlue : AppTheme.slateMedium),
            ],
          ),
        ),
      )),
    );
  }

  /// Every line with who did it, how many, its price pencil and a remove.
  List<Widget> _billLines(BuildContext context, AppData state) {
    final services = _menu(state).where((s) => _selectedServiceIds.contains(s.id));
    final products = _shelf(state).where((p) => _selectedProductQuantities.containsKey(p.id));
    var i = 0;
    return [
      for (final svc in services)
        _billLine(
          showTopBorder: i++ > 0,
          title: _simple(state) ? billLineName(svc, state.services) : svc.name,
          subtitle: _customRates[svc.id] == null
              ? priceName(svc, _servicePrices[svc.id])
              : 'Usually ${formatInr(svc.price)} - ${_customRates[svc.id]!.reason}',
          below: _serviceStaffRow(context, state, svc),
          amount: (_customRates[svc.id]?.price ?? _servicePrices[svc.id] ?? svc.price) * (_serviceQty[svc.id] ?? 1),
          onRemove: () => setState(() => _removeService(svc.id)),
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
          showTopBorder: i++ > 0,
          title: prod.name,
          subtitle: _customRates[prod.id] == null
              ? null
              : 'Usually ${formatInr(prod.price)} - ${_customRates[prod.id]!.reason}',
          below: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _quantityStepper(prod.id, prod.name, _selectedProductQuantities[prod.id]!, _customRates[prod.id]?.price ?? prod.price,
                  max: prod.stockCount, onSet: (q) => _selectedProductQuantities[prod.id] = q),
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
    ];
  }

  /// What's on the bill. The whole menu lives on the pick screen, so this
  /// stays short enough to read at a glance.
  /// [menuBeside]: the laptop layout, where the menu is already on screen.
  Widget _buildBillCard(BuildContext context, AppData state, Customer? client, {bool menuBeside = false}) {
    final services = _menu(state).where((s) => _selectedServiceIds.contains(s.id)).toList();
    final products = _shelf(state).where((p) => _selectedProductQuantities.containsKey(p.id)).toList();
    final hasItems = services.isNotEmpty || products.isNotEmpty;

    final count = services.length + products.length;
    return DsCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      // Adding or removing a line grows the card smoothly instead of jumping.
      child: AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Services', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                ),
                if (count > 0)
                  Text('$count item${count == 1 ? '' : 's'}', style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                if (count > 0 && widget.editing == null)
                  TextButton(
                    key: const Key('clearBill'),
                    onPressed: _askClear,
                    child: const Text('Clear'),
                  ),
              ],
            ),
          ),
          if (!menuBeside) ..._buildPopularBar(context, state),
          ..._billLines(context, state),
          // Empty bill: one clear button. Once lines are on: two text links.
          if (!hasItems && menuBeside)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Tap a service to add it', style: TextStyle(fontSize: 14, color: AppTheme.textMuted)),
            )
          else if (!hasItems)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: () => _openServicePicker(context, client),
                  icon: const Icon(PhosphorIconsBold.plus, size: 16),
                  label: const Text('Add services'),
                ),
              ),
            ),
          Container(
            padding: EdgeInsets.only(top: hasItems ? 4 : 0),
            decoration: hasItems
                ? const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.borderSubtle)))
                : null,
            child: Wrap(
              spacing: 18,
              children: [
                if (hasItems && !menuBeside) _addLink('Add services', () => _openServicePicker(context, client)),
                // Retail products have their own picker - stock and a quantity
                // each - rather than hiding as a category among the services.
                if (_shelf(state).isNotEmpty)
                  _addLink(
                      'Add products',
                      () => menuBeside
                          ? setState(() => _productsAsked++)
                          : _openServicePicker(context, client, products: true),
                      key: const Key('addProducts')),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _addLink(String label, VoidCallback onTap, {Key? key}) => InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(PhosphorIconsBold.plus, size: 12, color: AppTheme.slateDark),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
              ),
            ],
          ),
        ),
      );

  List<SalonService> _popular(AppData state) {
    final client = state.customers.where((c) => c.id == _selectedCustomerId).firstOrNull;
    return popularForSide(
        state.bills, _menu(state), state.customers, audienceForGender(client?.gender) ?? _serviceAudience);
  }

  void _removeService(String id) {
    _selectedServiceIds.remove(id);
    _servicePrices.remove(id);
    _customRates.remove(id);
    _lineStaff.remove(id);
    _serviceQty.remove(id);
    _sharedWith.remove(id);
  }

  /// One tap: on the bill, or off it again.
  Future<void> _toggleService(BuildContext context, SalonService svc) async {
    if (_selectedServiceIds.contains(svc.id)) {
      setState(() => _removeService(svc.id));
      return;
    }
    double? price;
    if (svc.priceVaries) {
      price = await askServicePrice(context, svc);
      if (price == null || !mounted) return;
    }
    setState(() {
      _selectedServiceIds.add(svc.id);
      if (price != null) _servicePrices[svc.id] = price;
    });
  }

  /// The salon's most-billed services as one-tap chips, so everyday work goes
  /// on the bill without opening the picker. Same list as the picker's
  /// Popular (from the loaded bills), on the client's side of the menu.
  /// A tap adds the service, or takes it off again; a service whose price
  /// varies asks for the price first, as the picker does. Hidden until the
  /// salon has bills to rank by.
  List<Widget> _buildPopularBar(BuildContext context, AppData state) {
    // A service already on the bill isn't offered again; remove it from its line.
    final popular = _popular(state).where((svc) => !_selectedServiceIds.contains(svc.id)).toList();
    if (popular.isEmpty) return const [];

    return [
      SingleChildScrollView(
        key: const Key('popularServices'),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: [
            for (final (idx, svc) in popular.indexed) ...[
              if (idx > 0) const SizedBox(width: 8),
              Builder(builder: (context) {
                final picked = _selectedServiceIds.contains(svc.id);
                final name = billLineName(svc, state.services);
                return Semantics(
                  button: true,
                  selected: picked,
                  label: picked ? '$name, on the bill. Tap to remove' : 'Add $name',
                  child: Material(
                    color: picked ? AppTheme.primaryLight : const Color(0xFFF1F3F6),
                    shape: const StadiumBorder(),
                    child: InkWell(
                      key: Key('popular_${svc.id}'),
                      customBorder: const StadiumBorder(),
                      onTap: () => _toggleService(context, svc),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        child: Text(
                          name,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: picked ? FontWeight.w600 : FontWeight.w500,
                            color: picked ? AppTheme.primaryBlue : AppTheme.slateDark,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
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
    bool simple = false,
  }) {
    return Column(
      children: [
        if (subtotal > 0 && !(simple && subtotal == totalAmount)) _totalLine('Subtotal', formatInr(subtotal)),
        if (discountAmount > 0)
          _totalLine(
              _offer != null ? _offer!.name : _discountPercent > 0 ? 'Discount (${_discountPercent.toStringAsFixed(0)}%)' : 'Discount',
              '-${formatInr(discountAmount)}'),
        // GST is opt-in - no row at all until the owner sets a rate in
        // Settings. One line, naming the CGST + SGST halves of a tax invoice.
        if (gstRate > 0)
          _totalLine(
            'GST ${halfRateLabel(gstRate * 2)}% (CGST ${halfRateLabel(gstRate)}% + SGST ${halfRateLabel(gstRate)}%)',
            formatInr(taxAmount),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              const Expanded(
                child: Text('Total', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              ),
              Text(
                formatInr(totalAmount),
                style: TextStyle(
                  fontSize: simple ? 24 : 20,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.slateDark,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        if (packageCredit > 0 || payLater) ...[
          if (packageCredit > 0) _totalLine('Paid from package', '-${formatInr(packageCredit)}'),
          _totalLine('Paying now', formatInr(payingNow), strong: true),
          if (owedLater > 0) _totalLine('Due', formatInr(owedLater), strong: true, color: AppTheme.accentAmber),
        ],
      ],
    );
  }

  /// The pencil on a bill line: this client's rate for this bill only - the
  /// menu price stays as it is. The usual price again clears it.
  Future<void> _editRate(BuildContext context, String id, String name, double usual) async {
    final current = _customRates[id];
    final price = TextEditingController(text: (current?.price ?? usual).toStringAsFixed(0));
    final reason = TextEditingController(text: current?.reason ?? '');
    var tried = false;
    bool bad() => (double.tryParse(price.text.trim()) ?? 0) <= 0;
    final saved = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) => AppDialog(
        title: name,
        subtitle: 'This bill only. Usually ${formatInr(usual)}.',
        actions: AppDialogActions(submitLabel: 'Save price', onSubmit: () => bad() ? setDialogState(() => tried = true) : Navigator.pop(ctx, true)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: price,
              autofocus: true,
              keyboardType: TextInputType.number,
              onChanged: (_) => setDialogState(() {}),
              decoration: appDialogFieldDecoration(label: 'Price (₹)', error: tried && bad() ? 'Enter a price above ₹0' : null),
            ),
            const SizedBox(height: 12),
            TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
              controller: reason,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Why (optional)', hintText: 'e.g. regular client'),
            ),
          ],
        ),
      )),
    );
    if (saved != true || !mounted) return;
    final value = double.parse(price.text.trim());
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
    bool showTopBorder = true,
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
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: AppTheme.slateDark,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
    return Container(
      padding: EdgeInsets.only(top: showTopBorder ? 14 : 6, bottom: 14),
      decoration: showTopBorder
          ? const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.borderSubtle)))
          : null,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
                if (subtitle != null)
                  Text(subtitle, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                if (below != null) below,
              ],
            ),
          ),
          // Tapping the amount opens the pencil too.
          InkWell(
            onTap: onEditPrice,
            borderRadius: BorderRadius.circular(6),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), child: value),
          ),
          IconButton(
            tooltip: 'Change price of $title for this bill',
            onPressed: onEditPrice,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 15.5, color: AppTheme.slateLight),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Remove $title',
            onPressed: onRemove,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 30, height: 34),
            icon: const Icon(PhosphorIconsRegular.x, size: 15, color: AppTheme.slateLight),
          ),
        ],
      ),
    );
  }

  /// − 2 + × ₹250 under a product on the bill. Minus stops at 1 (the line's
  /// × removes it) and plus at the stock on hand, as the picker does.
  Widget _quantityStepper(String id, String name, int quantity, double unitPrice,
      {int? max, required void Function(int) onSet}) {
    Widget step(IconData icon, String label, VoidCallback? onTap) => IconButton(
          key: Key('qty${label}_$id'),
          tooltip: '$label $name',
          onPressed: onTap,
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          icon: Icon(icon, size: 14, color: onTap == null ? AppTheme.borderStrong : AppTheme.primaryBlue),
        );
    void set(int q) => setState(() => onSet(q));
    // Scales down a touch on a 320px phone rather than overflowing. (No
    // shift left to line up with the name: it pushed the minus outside its
    // tappable area once scaled.)
    return FittedBox(
       fit: BoxFit.scaleDown,
       alignment: Alignment.centerLeft,
       child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          step(PhosphorIconsBold.minus, 'Less', quantity <= 1 ? null : () => set(quantity - 1)),
          Text('$quantity',
              key: Key('qty_$id'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
          step(PhosphorIconsBold.plus, 'More', max != null && quantity >= max ? null : () => set(quantity + 1)),
          Text('× ${formatInr(unitPrice)}',
              maxLines: 1,
              style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
        ],
       ),
    );
  }

  Widget _totalLine(String label, String value, {bool strong = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
           child: Text(
            label,
            style: TextStyle(
              fontSize: strong ? 14 : 13,
              fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
              color: color ?? (strong ? AppTheme.slateDark : AppTheme.slateLight),
            ),
           ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: strong ? 15 : 13,
              fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
              color: color ?? (strong ? AppTheme.slateDark : AppTheme.slateLight),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  /// Discount, then how it's paid. Only shows once there's something to pay
  /// for, so a new bill starts as just a client and a button.
  Widget _buildDiscount(double discountAmount) {
    final percent = _discountPercent.round();
    const title = TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark);
    return DsCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Discount', style: title),
                const SizedBox(height: 2),
                Text(
                  discountAmount <= 0
                      ? 'No discount applied'
                      : _offer != null
                          ? '${_offer!.name} (${formatInr(discountAmount)} off)'
                          : (double.tryParse(_discountPercentController.text.trim()) ?? 0) > 25
                          ? '25% is the most (${formatInr(discountAmount)} off)'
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
          ),
          SizedBox(
            width: 68,
            height: 40,
            child: TextField(
              key: const Key('discountValue'),
              controller: _discountInPercent ? _discountPercentController : _discountRupeesController,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.right,
              // Percent stays capped at 25, as before; an amount is capped at
              // the bill's value by the bill maths.
              onChanged: (v) => setState(() {
                _offerId = null; // one discount at a time
                if (_discountInPercent) {
                  _discountPercent = (double.tryParse(v.trim()) ?? 0).clamp(0, 25).toDouble();
                } else {
                  _discountPercent = 0;
                }
              }),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: AppTheme.bgMuted,
                hintText: '0',
                hintStyle: const TextStyle(color: AppTheme.slateDark, fontWeight: FontWeight.w600),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 82,
            child: _segmented([
              for (final pc in const [false, true])
                (pc ? '%' : '₹', _discountInPercent == pc, () => setState(() {
                      _offerId = null;
                      _discountInPercent = pc;
                      _discountPercent = 0;
                      _discountRupeesController.clear();
                      _discountPercentController.clear();
                    })),
            ], height: 40),
          ),
        ],
      ),
    );
  }

  /// Offers, discount and how it's paid, on a phone.
  Widget _buildPaymentCard(double toPayNow, double discountAmount) {
    const title = TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_offers.isNotEmpty) ...[_buildOffers(), const SizedBox(height: 14)],
        _buildDiscount(discountAmount),
        if (toPayNow > 0) ...[
          const SizedBox(height: 14),
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Payment', style: title),
                const SizedBox(height: 12),
                ..._paymentChoice(toPayNow),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// The salon's offers for this client and bill, the biggest saving first.
  /// None while correcting a bill: that keeps the discount it was given.
  List<({Offer offer, double off, String? hint})> _offersFor(AppData state, Customer? client) {
    final lines = <OfferLine>[
      for (final s in _menu(state))
        // One line each time it's done, so "free service" stays one free.
        for (var n = _selectedServiceIds.contains(s.id) ? _serviceQty[s.id] ?? 1 : 0; n > 0; n--)
          (
            id: s.id,
            categoryId: s.categoryId,
            product: false,
            amount: _customRates[s.id]?.price ?? _servicePrices[s.id] ?? s.price,
          ),
      for (final p in _shelf(state))
        if (_selectedProductQuantities[p.id] case final quantity?)
          (id: p.id, categoryId: null, product: true, amount: (_customRates[p.id]?.price ?? p.price) * quantity),
    ];
    if (widget.editing != null || lines.isEmpty) return const [];
    final now = _oldDay ?? DateTime.now();
    return [
      for (final o in state.settings?.offers ?? const <Offer>[])
        if (offerFit(o, lines: lines, client: client, branchId: _selectedBranchId, now: now) case final fit?)
          (offer: o, off: fit.off, hint: fit.hint),
    ]..sort((a, b) => b.off.compareTo(a.off));
  }

  Widget _buildOffers() {
    return DsCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Offers', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
          const SizedBox(height: 4),
          for (final o in _offers)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(o.offer.name,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                      Text(o.hint ?? 'Saves ${formatInr(o.off)}',
                          style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                    ],
                  ),
                ),
                TextButton(
                  key: Key('offer_${o.offer.id}'),
                  onPressed: o.off <= 0
                      ? null
                      : () => setState(() {
                            _offerId = _offer?.id == o.offer.id ? null : o.offer.id;
                            _discountPercent = 0;
                            _discountRupeesController.clear();
                            _discountPercentController.clear();
                          }),
                  child: Text(_offer?.id == o.offer.id ? 'Remove' : 'Apply'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  List<Widget> _paymentChoice(double toPayNow) => [
        // CARD is no longer offered - the salon does not take card
        // payments. Bills already stored with paymentMethod 'CARD' keep
        // working everywhere that reads them; this only stops new ones
        // being created.
        _segmented([
          for (final method in const ['CASH', 'UPI', 'PENDING'])
            (
              method == 'PENDING' ? 'Split or later' : paymentMethodLabel(method),
              _paymentMethod == method,
              () => setState(() => _paymentMethod = method),
            ),
        ]),
        // Part-payment box. Only meaningful for PENDING: the other
        // methods always collect the full amount.
        if (_paymentMethod == 'PENDING') ...[
          const SizedBox(height: 12),
          _buildPartPaymentBox(toPayNow),
        ],
      ];

  /// A grey track with the picked option as a white raised segment.
  Widget _segmented(List<(String, bool, VoidCallback)> options, {double height = 44}) {
    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppTheme.bgMuted, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          for (final (label, selected, onTap) in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: selected,
                child: GestureDetector(
                  onTap: onTap,
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: selected ? AppTheme.cardShadow : null,
                    ),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? AppTheme.slateDark : AppTheme.slateMedium,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Totals and Create bill card at the bottom of the bill.
  Widget _buildDock(
    BuildContext context,
    WidgetRef ref,
    AppData state,
    double discountAmount,
    double packageCredit,
    Widget totals, {
    required bool needsClient,
    required bool needsMethod,
    bool simple = false,
    bool bar = false,
  }) {
    final hasItems = _selectedServiceIds.isNotEmpty || _selectedProductQuantities.isNotEmpty;
    final canSubmit = hasItems && !needsClient && !needsMethod && _selectedEmployeeId != null && !_submitting;

    // A greyed-out button alone doesn't say why - name the first thing still
    // missing.
    final optional = _clientOptional(state);
    final missing = needsClient && !optional
        ? 'Choose a client'
        : !hasItems
            ? state.plan.has(SalonFeature.products) ? 'Add a service or product' : 'Add a service'
            : _selectedEmployeeId == null
                ? 'Choose who did the service'
                : needsMethod
                    ? (simple ? 'Choose Cash or UPI' : 'Choose how it was paid')
                    : needsClient
                        ? "Add a client, so you know who the money is due from"
                        : null;
    final save = SizedBox(
            height: 50,
            child: DsPressable(child: ElevatedButton(
              style: bar ? ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)) : null,
              onPressed: canSubmit ? () => _submit(context, ref, state, discountAmount, packageCredit) : null,
              child: _submitting
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                    )
                  : Text(simple
                      ? 'Save bill'
                      : widget.editing == null
                          ? 'Create bill'
                          : 'Save corrected bill', maxLines: 1),
            )),
          );
    final body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!bar) ...[totals, const SizedBox(height: 14)],
          // A greyed-out button alone doesn't say why.
          if (!_submitting && missing != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(missing, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
            ),
          bar
              ? Row(spacing: 8, children: [Expanded(flex: 5, child: totals), Expanded(flex: 3, child: save)])
              : save,
        ],
      );
    return simple ? body : DsCard(padding: const EdgeInsets.fromLTRB(16, 14, 16, 16), child: body);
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
            : _selectedCustomerId == null && !_clientOptional(state)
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
    // A corrected bill with the same discount keeps its reason.
    final before = widget.editing;
    String? discountReason =
        _offer?.name ?? (before?.discountAmount == discountAmount ? before?.discountReason : null);
    if (ref.read(authControllerProvider).isReceptionist && discountAmount > 0 && discountReason == null) {
      discountReason = await askReason(
        context,
        title: 'Why the discount?',
        subtitle: '${formatInr(discountAmount)} off. The owner sees this on the bill.',
        hint: 'e.g. Regular client, owner said OK',
        submitLabel: 'Create bill',
      );
      if (discountReason == null || !context.mounted) return;
    }
    setState(() => _submitting = true);
    try {
      final items = [
        for (final id in _selectedServiceIds)
          ...servicesShared(
            [_staffFor(id), ...?_sharedWith[id]],
            _customRates[id]?.price ?? _servicePrices[id] ?? _menu(state).firstWhere((s) => s.id == id).price,
          ).map((share) => BillItemInput(
                type: 'SERVICE',
                serviceId: id,
                employeeId: share.employeeId,
                quantity: _serviceQty[id] ?? 1,
                // One stylist: unchanged (null = the menu price).
                unitPrice: _sharedWith[id] == null ? _customRates[id]?.price ?? _servicePrices[id] : share.price,
                priceOverrideReason: _sharedWith[id] == null
                    ? _customRates[id]?.reason
                    : [
                        if (_customRates[id] != null) _customRates[id]!.reason,
                        'Shared by ${[_staffFor(id), ..._sharedWith[id]!].map((e) => state.employeeById(e)?.name ?? 'Stylist').join(' & ')}',
                      ].join(' - '),
              )),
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
        customerId: _selectedCustomerId ?? '',
        branchId: _selectedBranchId!,
        // Still null only when there was nothing to pay.
        paymentMethod: plan == null ? _paymentMethod ?? 'UPI' : plan.method,
        discountAmount: discountAmount,
        items: items,
        // null keeps the ordinary "paid in full" path untouched.
        amountPaidNow: plan?.amount,
        packageCredit: packageCredit,
        discountReason: discountReason,
        replaces: widget.editing,
        editReason: widget.editReason,
        oldDay: _oldDay,
      );
      if (_oldDay != null) _reloadOnLeave = notifier.refreshBehind;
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
            receivedAt: _oldDay == null ? null : bill.createdAt,
          );
        } catch (_) {
          splitNote = ' The ${paymentMethodLabel(plan.otherMethod!)} part '
              '(${formatInr(second)}) did not save - record it in ${_duesPlace(state)}.';
        }
      }
      // Only now: the second part of a split would wait behind it.
      if (widget.editing != null) unawaited(notifier.refreshBehind());
      // The booking is done once its client's bill exists - not before, so
      // a bill abandoned half-way leaves the booking as it was.
      var bookingNote = '';
      final booking = _appointment;
      if (booking != null && booking.customerId == bill.customerId) {
        try {
          await saveAppointment(ref.read, booking.withStatus(kAppointmentDone));
        } catch (_) {
          bookingNote = ' The appointment could not be marked done - open it in Appointments.';
        }
        _appointment = null;
      }
      final doneMessage = _billDoneMessage(state, bill, plan, second) + splitNote + bookingNote;
      // With the second part of a split on it, so the share text and "View
      // bill" ask for what is really still due.
      final saved = ref.read(appDataProvider).valueOrNull?.bills.where((b) => b.id == bill.id).firstOrNull ?? bill;

      if (!context.mounted) return;
      if (_oldDay case final day?) {
        // Straight on to the next one: same day, empty form.
        setState(() {
          _clearForm();
          _oldAdded++;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${bill.invoiceNumber} saved for ${packageDate(day)}. $doneMessage'.trim()),
          backgroundColor: splitNote.isEmpty ? AppTheme.accentGreen : AppTheme.accentRed,
        ));
        return;
      }
      final client = state.customers.where((c) => c.id == bill.customerId).firstOrNull;
      // Done with the form before the next page shows, not after: the side menu
      // can swap that page for another, and then it never reports back.
      final nav = Navigator.of(context);
      final under = nav.context; // still there when this form isn't
      final label = menuLabelOf(context);
      final data = ProviderScope.containerOf(context);
      if (widget.editing != null) {
        if (nav.canPop()) nav.pop();
      } else {
        setState(() {
          _clearForm();
          _submitting = false;
        });
      }
      // A full page, as the design has it: what was made, and what next.
      final next = await pushAppRoute<String>(
        under,
        _BillDonePage(bill: saved, state: state, clientName: client?.name ?? bill.customerName ?? '', note: doneMessage),
        menuLabel: label,
      );
      // "View bill": the bill's own sheet, with send, dues and the rest.
      if (next == 'view' && under.mounted) {
        await showBillDetailSheet(under, bill: saved, state: data.read(appDataProvider).valueOrNull ?? state);
      }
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

  String _duesPlace(AppData state) => state.plan.has(SalonFeature.clients) ? 'Clients › Dues' : 'Menu › Dues';

  String _billDoneMessage(AppData state, Bill bill, SplitPlan? plan, double second) {
    final credit = bill.packageAmount;
    final till = bill.amountPaid - credit;
    final owed = (bill.amountDue - second).clamp(0, double.infinity);
    final parts = [
      if (credit > 0) '${formatInr(credit)} from package credit.',
      if (plan != null && second > 0)
        'Collected ${formatInr(till)} by ${paymentMethodLabel(plan.method)} and '
            '${formatInr(second)} by ${paymentMethodLabel(plan.otherMethod!)}.',
      if (owed > 0) '${formatInr(owed.toDouble())} due - it is listed in ${_duesPlace(state)}.',
    ];
    return parts.join(' ');
  }

  void _clearForm() {
    _selectedServiceIds.clear();
    _selectedProductQuantities.clear();
    _servicePrices.clear();
    _customRates.clear();
    _lineStaff.clear();
    _serviceQty.clear();
    _sharedWith.clear();
    _usePackage = true;
    _partPaymentController.clear();
    _upiNowController.clear();
    _offerId = null;
    _discountPercent = 0.0;
    _discountRupeesController.clear();
    _discountPercentController.clear();
    _discountInPercent = false;
    // Left on "Split or later", the next client's paid bill was saved as due.
    _paymentMethod = null;
    _selectedEmployeeId = null;
    _selectedCustomerId = null;
    _discountOpen = _clientOpen = false;
    _serviceAudience = null; // the last client's side of the menu
    _appointment = null;
  }

  /// Leaving the tab keeps a bill, so this is the way to start over.
  Future<void> _askClear() async {
    final sure = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Clear this bill?',
        actions: AppDialogActions(
          cancelLabel: 'Keep it',
          submitLabel: 'Clear',
          submitColor: AppTheme.accentRed,
          onSubmit: () => Navigator.pop(ctx, true),
        ),
        child: const Text(
          'The client, services and discount come off. Nothing has been saved yet.',
          style: TextStyle(fontSize: 14, color: AppTheme.slateMedium, height: 1.4),
        ),
      ),
    );
    if (sure != true || !mounted) return;
    setState(_clearForm);
  }

  double _typed(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  /// The client's credit and the switch to spend it. On by default: someone
  /// who bought a package expects it to be used.
  Widget _buildPackageCredit(AppData state, double available, double used) {
    final soonest = usablePackages(state.clientPackages, _selectedCustomerId, DateTime.now()).firstOrNull;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: AppTheme.primaryLight,
        borderRadius: BorderRadius.circular(12),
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
                  soonest == null ? 'From the bill you are changing' : 'Expires ${packageDate(soonest.expiresAt)}',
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
                overTyped
                    ? PhosphorIconsRegular.warningCircle
                    : due > 0.009
                        ? PhosphorIconsRegular.clockCountdown
                        : PhosphorIconsRegular.checkCircle,
                size: 16,
                color: overTyped
                    ? AppTheme.accentRed
                    : due > 0.009
                        ? AppTheme.accentAmber
                        : AppTheme.accentGreen,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  overTyped
                      ? 'More than the bill (${formatInr(totalAmount)}) - only the bill is taken'
                      : due > 0.009
                          ? '${formatInr(due)} due - collect it later from Dues'
                          : 'Paid in full',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: overTyped
                        ? AppTheme.accentRed
                        : due > 0.009
                            ? AppTheme.accentAmber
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
  bool tried = false;
  String? blank(TextEditingController c, String say) => tried && c.text.trim().isEmpty ? say : null;
  String? noNumber(TextEditingController c, String say) => tried && double.tryParse(c.text.trim()) == null ? say : null;
  showAppDialog(
    context: context,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setDialogState) => AppDialog(
                title: 'Add product',
                subtitle: branch == null
                    ? null
                    : 'Sold at ${branch.name} only. The stock below is for ${branch.name}.',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Name first; the SKU is optional and comes after
                    // the essentials - it used to be the first, required
                    // field, and most salons have no SKU codes.
                    TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                      controller: nameController,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: appDialogFieldDecoration(
                        label: 'Product name *',
                        error: blank(nameController, 'Enter the product name'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                      controller: categoryController,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: appDialogFieldDecoration(
                        label: 'Category *',
                        error: blank(categoryController, 'Enter a category, such as Hair Care'),
                        hint: 'e.g. Hair Care',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: priceController,
                      onChanged: (_) => setDialogState(() {}),
                      keyboardType: TextInputType.number,
                      decoration: appDialogFieldDecoration(
                        label: 'Selling price (₹) *',
                        error: noNumber(priceController, 'Enter a price, such as 350'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: costController,
                      onChanged: (_) => setDialogState(() {}),
                      keyboardType: TextInputType.number,
                      decoration: appDialogFieldDecoration(
                        label: 'Cost price (₹) *',
                        error: noNumber(costController, 'Enter what it cost you, or 0'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: skuController,
                      decoration: appDialogFieldDecoration(
                        label: 'SKU / barcode (optional)',
                        hint: 'One is made up if left blank',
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
                              label: 'Stock now',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: thresholdController,
                            keyboardType: TextInputType.number,
                            decoration: appDialogFieldDecoration(
                              label: 'Low stock alert',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                actions: AppDialogActions(
                  submitLabel: 'Add product',
                  submitting: submitting,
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
                      setDialogState(() => tried = true);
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

/// The service forms' category: type it, or tap one the salon already uses.
/// A name that's new becomes a new category on saving.
class _CategoryField extends ConsumerWidget {
  final TextEditingController controller;
  final String? error;

  const _CategoryField({required this.controller, this.error});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ref.watch(appDataProvider).valueOrNull?.services ?? const <SalonService>[];
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('serviceCategory'),
            controller: controller,
            inputFormatters: kCapitalFirst,
            textCapitalization: TextCapitalization.sentences,
            decoration: appDialogFieldDecoration(
              label: 'Category *',
              hint: 'e.g. Hair, Facial, Waxing',
            ).copyWith(errorText: error),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              for (final name in categorySuggestions(controller.text, services))
                ActionChip(
                  label: Text(name),
                  labelStyle: const TextStyle(fontSize: 13, color: AppTheme.slateDark),
                  backgroundColor: AppTheme.bgMuted,
                  side: BorderSide.none,
                  onPressed: () => controller.text = name,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Gents, Ladies or Both. Shared by Add and Edit Service.
class _ServiceFor extends StatelessWidget {
  final String? audience;
  final ValueChanged<String?> onChanged;

  const _ServiceFor({required this.audience, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('For', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateMedium)),
        const SizedBox(height: 6),
        AudienceChoice(
          value: audience,
          options: const [(kAudienceGents, 'Gents'), (kAudienceLadies, 'Ladies'), (null, 'Both')],
          onChanged: onChanged,
        ),
      ],
    );
  }
}

/// What most services don't need, folded away. Shared by Add and Edit.
class _MoreServiceOptions extends ConsumerWidget {
  final Widget reminderField;

  const _MoreServiceOptions({required this.reminderField});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Nobody to remind without a client list.
    if (!watchPlan(ref).has(SalonFeature.clients)) return const SizedBox.shrink();
    return ExpansionTile(
      key: const Key('moreServiceOptions'),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8, top: 4),
      // Closing it must not lose a typed reminder.
      maintainState: true,
      shape: const Border(),
      title: const Text('More options', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      children: [reminderField],
    );
  }
}

/// One of a service's prices as typed: what it's for, and how much.
typedef _PriceRow = ({TextEditingController name, TextEditingController price});

_PriceRow _priceRow([String name = '', String price = '']) =>
    (name: TextEditingController(text: name), price: TextEditingController(text: price));

({List<String> names, List<double> prices})? _readRows(List<_PriceRow> rows) =>
    parsePriceRows([for (final r in rows) (r.name.text, r.price.text)]);

/// One price - or, once there are [rows], several with a name each ("Shoulder
/// length"), picked on the bill. Shared by Add and Edit Service.
class _ServicePriceFields extends StatelessWidget {
  final List<_PriceRow> rows;

  /// After [rows] gained or lost one.
  final VoidCallback onRowsChanged;
  final TextEditingController priceController;
  final String priceLabel;
  final String? priceError;

  const _ServicePriceFields({
    required this.rows,
    required this.onRowsChanged,
    required this.priceController,
    this.priceLabel = 'Price (₹) *',
    this.priceError,
  });

  // Room for "Shoulder length" and its price side by side on a phone.
  static const _tight = EdgeInsets.symmetric(horizontal: 12, vertical: 14);
  static const _hints = ['Short', 'Shoulder length', 'Waist length'];

  Widget _addButton(String label, VoidCallback add) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () {
            add();
            onRowsChanged();
          },
          icon: const Icon(PhosphorIconsBold.plus, size: 14),
          label: Text(label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: priceController,
            keyboardType: TextInputType.number,
            decoration: appDialogFieldDecoration(
              label: priceLabel,
            ).copyWith(errorText: priceError),
          ),
          _addButton('Different prices, e.g. by hair length', () => rows.addAll([_priceRow('', priceController.text), _priceRow()])),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Prices', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateMedium)),
        const SizedBox(height: 6),
        for (final (i, row) in rows.indexed)
          Padding(
            key: ObjectKey(row.name),
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: row.name,
                    style: const TextStyle(fontSize: 14, letterSpacing: 0),
                    inputFormatters: kCapitalFirst,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(contentPadding: _tight, hintText: i < _hints.length ? _hints[i] : 'Name'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: row.price,
                    style: const TextStyle(fontSize: 14, letterSpacing: 0),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(contentPadding: _tight, hintText: '₹ Price'),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove this price',
                  icon: const Icon(PhosphorIconsRegular.x, size: 18, color: AppTheme.slateLight),
                  onPressed: () {
                    rows.remove(row);
                    onRowsChanged();
                  },
                ),
              ],
            ),
          ),
        if (priceError != null) Text(priceError!, style: const TextStyle(fontSize: 12, color: AppTheme.accentRed)),
        _addButton('Add another price', () => rows.add(_priceRow())),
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
  WidgetRef ref, {
  String? audience,
  // The Services page's selected branch: the new service is on its menu only.
  Branch? branch,
}) {
  final nameController = TextEditingController();
  final priceController = TextEditingController();
  final reminderController = TextEditingController();
  final priceRows = <_PriceRow>[];
  final categoryController = TextEditingController();
  String? serviceAudience = audience;
  // Saving was tried with something missing: say which, at the field.
  bool tried = false;
  bool submitting = false;

  showAppDialog(
    context: context,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setDialogState) => AppDialog(
                title: 'Add service',
                subtitle: branch == null
                    ? null
                    : 'Adds it to ${branch.name}\'s menu only.',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                      controller: nameController,
                      decoration: appDialogFieldDecoration(
                        label: 'Service name *',
                        hint: 'e.g. Haircut',
                      ).copyWith(
                        errorText: tried && nameController.text.trim().isEmpty ? 'Enter the service name' : null,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _ServicePriceFields(
                      rows: priceRows,
                      onRowsChanged: () => setDialogState(() {}),
                      priceController: priceController,
                      priceError: !tried
                          ? null
                          : priceRows.isEmpty
                              ? (double.tryParse(priceController.text.trim()) == null ? 'Enter the price' : null)
                              : (_readRows(priceRows)?.prices.isEmpty ?? true)
                                  ? 'Enter a price on every line'
                                  : null,
                    ),
                    const SizedBox(height: 12),
                    _ServiceFor(
                      audience: serviceAudience,
                      onChanged: (value) => setDialogState(() => serviceAudience = value),
                    ),
                    const SizedBox(height: 12),
                    _CategoryField(
                      controller: categoryController,
                      error: tried && categoryController.text.trim().isEmpty ? 'Type a category' : null,
                    ),
                    _MoreServiceOptions(
                      reminderField: _serviceReminderField(reminderController, ref),
                    ),
                  ],
                ),
                actions: AppDialogActions(
                  submitLabel: 'Add service',
                  submitting: submitting,
                  onSubmit: () async {
                    final name = nameController.text.trim();
                    final options = _readRows(priceRows);
                    final price = priceRows.isEmpty ? double.tryParse(priceController.text.trim()) : options?.prices.firstOrNull;
                    final category = categoryController.text.trim();
                    if (name.isEmpty || price == null || category.isEmpty) {
                      setDialogState(() => tried = true);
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
                            priceVaries: priceRows.isNotEmpty,
                            priceOptions: options!.prices,
                            priceNames: options.names,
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

  /// Products: opens on what needs restocking.
  final bool lowFirst;

  const OwnerInventoryTab(
      {super.key, this.onOpenNotifications, this.products = false, this.branch, this.lowFirst = false});

  @override
  State<OwnerInventoryTab> createState() => _OwnerInventoryTabState();
}

class _OwnerInventoryTabState extends State<OwnerInventoryTab> {
  // Products page: 'all', 'low' or 'out'.
  late String _stockFilter = widget.lowFirst ? 'low' : 'all';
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
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.accentRed),
        ),
      ),
    );
  }

  /// Takes something out of the catalog at once, with Undo: nothing is deleted.
  /// Returns whether it went, so the edit dialog underneath can close too.
  Future<bool> _removeWithUndo(
    BuildContext context, {
    required String done,
    required Future<void> Function() remove,
    required Future<void> Function() undo,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await remove();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppTheme.accentRed));
      return false;
    }
    showUndo(messenger, done, undo);
    return true;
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
    bool tried = false;
    String? noNumber(TextEditingController c) => tried && double.tryParse(c.text.trim()) == null ? 'Enter a number' : null;

    showAppDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setDialogState) => AppDialog(
                  title: 'Edit product',
                  subtitle: branch == null
                      ? 'SKU ${prod.sku} - use Update Stock to change the quantity.'
                      : 'The selling price is ${branch.name}\'s own; the rest changes at every branch.',
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                        controller: nameController,
                        decoration: appDialogFieldDecoration(label: 'Product name *',),
                      ),
                      const SizedBox(height: 12),
                      TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                        controller: categoryController,
                        decoration: appDialogFieldDecoration(label: 'Category *',),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: priceController,
                              onChanged: (_) => setDialogState(() {}),
                              keyboardType: TextInputType.number,
                              decoration: appDialogFieldDecoration(
                                  label: branch == null ? 'Selling (₹) *' : 'At ${branch.name} (₹) *', error: noNumber(priceController)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: costController,
                              onChanged: (_) => setDialogState(() {}),
                              keyboardType: TextInputType.number,
                              decoration: appDialogFieldDecoration(label: 'Cost (₹) *', error: noNumber(costController)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: alertController,
                        onChanged: (_) => setDialogState(() {}),
                        keyboardType: TextInputType.number,
                        decoration: appDialogFieldDecoration(
                          label: 'Low stock alert',
                          hint: 'Warn when stock falls to this',
                          error: tried && int.tryParse(alertController.text.trim()) == null ? 'Enter a whole number, such as 5' : null,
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
                                final notifier = ref.read(appDataProvider.notifier);
                                setDialogState(() => submitting = true);
                                final removed = await _removeWithUndo(
                                  context,
                                  done: fromBranch ? '${prod.name} removed from ${branch.name}.' : '${prod.name} removed. Past bills keep it.',
                                  remove: () => fromBranch
                                      ? notifier.setProductBranchMenu(
                                            prod.id,
                                            branchIds: branchIdsWith(prod, branch.id, allIds, offered: false),
                                            branchPrices: branchPricesWith(prod, branch.id, null),
                                          )
                                      : notifier.removeInventoryItem(prod.id),
                                  undo: () => fromBranch
                                      ? notifier.setProductBranchMenu(prod.id, branchIds: prod.branchIds, branchPrices: prod.branchPrices)
                                      : notifier.restoreInventoryItem(prod),
                                );
                                if (!removed && ctx.mounted) setDialogState(() => submitting = false);
                                if (removed && ctx.mounted) Navigator.pop(ctx);
                              },
                      ),
                    ],
                  ),
                  actions: AppDialogActions(
                    submitLabel: 'Save',
                    submitting: submitting,
                    onSubmit: () async {
                      final price = double.tryParse(priceController.text.trim());
                      final cost = double.tryParse(costController.text.trim());
                      final alert = int.tryParse(alertController.text.trim());
                      if (price == null || cost == null || alert == null) {
                        setDialogState(() => tried = true);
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
    final currentCategory = (svc.categoryName ?? '').trim();
    final categoryController = TextEditingController(text: currentCategory);
    String? serviceAudience = svc.audience;
    final priceRows = [
      for (final (i, price) in svc.priceOptions.indexed)
        _priceRow(i < svc.priceNames.length ? svc.priceNames[i] : '', price.toStringAsFixed(0)),
      // Asked on every bill, with no prices listed yet: a line to start one.
      if (svc.priceVaries && svc.priceOptions.isEmpty) _priceRow(),
    ];
    bool priceMissing = false;
    bool submitting = false;

    showAppDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setDialogState) => AppDialog(
                  title: 'Edit service',
                  subtitle: branch == null
                      ? 'A new price applies to new bills only - past bills keep the price they were charged.'
                      : 'The price is ${branch.name}\'s own; the rest changes at every branch. Past bills keep their price.',
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                        controller: nameController,
                        decoration: appDialogFieldDecoration(
                          label: 'Service name *',
                        ),
                      ),
                      const SizedBox(height: 12),
                      _ServicePriceFields(
                        rows: priceRows,
                        onRowsChanged: () => setDialogState(() {}),
                        priceController: priceController,
                        priceLabel: branch == null ? 'Price (₹) *' : 'Price at ${branch.name} (₹) *',
                        priceError: priceMissing
                            ? (priceRows.isEmpty ? 'Enter the price' : 'Enter a price on every line')
                            : svc.priceVaries && svc.priceOptions.isEmpty && priceRows.isNotEmpty
                                ? 'No prices listed: every bill asks for one'
                                : null,
                      ),
                      const SizedBox(height: 12),
                      _ServiceFor(
                        audience: serviceAudience,
                        onChanged: (value) => setDialogState(() => serviceAudience = value),
                      ),
                      const SizedBox(height: 12),
                      _CategoryField(controller: categoryController),
                      _MoreServiceOptions(
                        reminderField: _serviceReminderField(reminderController, ref),
                      ),
                      _removeButton(
                        label: branch == null || onlyAt(svc, branch.id) ? 'Remove from menu' : 'Remove from ${branch.name}',
                        onPressed: submitting
                            ? null
                            : () async {
                                final fromBranch = branch != null && !onlyAt(svc, branch.id);
                                final allIds = [for (final b in ref.read(appDataProvider).valueOrNull?.branches ?? const <Branch>[]) b.id];
                                final notifier = ref.read(appDataProvider.notifier);
                                setDialogState(() => submitting = true);
                                final removed = await _removeWithUndo(
                                  context,
                                  done: fromBranch ? '${svc.name} removed from ${branch.name}.' : '${svc.name} removed. Past bills keep it.',
                                  remove: () => fromBranch
                                      ? notifier.setServiceBranchMenu(
                                            svc.id,
                                            branchIds: branchIdsWith(svc, branch.id, allIds, offered: false),
                                            branchPrices: branchPricesWith(svc, branch.id, null),
                                          )
                                      : notifier.removeService(svc.id),
                                  undo: () => fromBranch
                                      ? notifier.setServiceBranchMenu(svc.id, branchIds: svc.branchIds, branchPrices: svc.branchPrices)
                                      : notifier.restoreService(svc),
                                );
                                if (!removed && ctx.mounted) setDialogState(() => submitting = false);
                                if (removed && ctx.mounted) Navigator.pop(ctx);
                              },
                      ),
                    ],
                  ),
                  actions: AppDialogActions(
                    submitLabel: 'Save',
                    submitting: submitting,
                    onSubmit: () async {
                      final priceVaries = priceRows.isNotEmpty;
                      final options = _readRows(priceRows);
                      final price = !priceVaries
                          ? double.tryParse(priceController.text.trim())
                          // Left with none listed, it keeps its "from" price.
                          : options?.prices.firstOrNull ??
                              (options != null && svc.priceVaries && svc.priceOptions.isEmpty ? svc.price : null);
                      if (price == null) {
                        setDialogState(() => priceMissing = true);
                        return;
                      }
                      setDialogState(() => submitting = true);
                      try {
                        final reminderDays = _parseReminderDays(reminderController.text);
                        // Left blank = keep the one it has.
                        final category = categoryController.text.trim();
                        final categoryId = category.isEmpty || category == currentCategory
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
                              priceOptions: options!.prices,
                              priceNames: options.names,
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

  /// Stock is counted per branch: bottom sheet stepper + Save.
  void _showUpdateStockDialog(BuildContext context, WidgetRef ref, InventoryItem prod, {Branch? branch}) {
    final shelf = branch ?? ref.read(appDataProvider).valueOrNull?.branches.firstOrNull;
    if (shelf == null) return;
    final before = prod.branchStock[shelf.id] ?? (prod.branchStock.isEmpty ? prod.stockCount : 0);
    var count = before;
    bool saving = false;
    final typed = TextEditingController(text: '$count');
    void step(int by) => typed.text = '${count += by}';

    showAppDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AppDialog(
          title: prod.name,
          subtitle: branch == null ? 'In stock now' : '${shelf.name} shelf',
          actions: AppDialogActions(
            submitLabel: 'Save stock',
            submitting: saving,
            onSubmit: () async {
                            setSheet(() => saving = true);
                            try {
                              await ref.read(appDataProvider.notifier).updateInventoryStock(prod.id, {shelf.id: count});
                              if (ctx.mounted) Navigator.pop(ctx);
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
                              setSheet(() => saving = false);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: AppTheme.accentRed),
                                );
                              }
                            }
                          },
          ),
          child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 12,
                  children: [
                    Material(
                      color: AppTheme.bgMuted,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: saving || count <= 0 ? null : () => setSheet(() => step(-1)),
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(
                            PhosphorIconsBold.minus,
                            size: 16,
                            color: count <= 0 ? AppTheme.textMuted : AppTheme.slateDark,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 104,
                      child: TextField(
                        key: const Key('stockCount'),
                        controller: typed,
                        enabled: !saving,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                        // Typed over, not added to: 50 must not become 350.
                        onTap: () => typed.selection = TextSelection(baseOffset: 0, extentOffset: typed.text.length),
                        // Emptied, it stays as it was: never saved as none left.
                        onChanged: (v) => setSheet(() => count = int.tryParse(v) ?? before),
                        textAlign: TextAlign.center,
                        decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.slateDark,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Material(
                      color: AppTheme.primaryBlue,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: saving ? null : () => setSheet(() => step(1)),
                        child: const SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(PhosphorIconsBold.plus, size: 16, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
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
          loading: () => const AppLoadingView(shape: SkeletonShape.list),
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
          constraints: const BoxConstraints(maxWidth: 1440),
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
          DsColumns(gap: 0, children: [for (final svc in notHere) _notHereRow(context, ref, state, svc, branch)]),
        ],
      );
    }
    final services = groups.firstWhere((g) => g.name == current).services;
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        _paneTitle(current, '${services.length}'),
        DsColumns(gap: 0, children: [for (final svc in services) _serviceRow(context, ref, svc)]),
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
    final services = forgivingSearch(shown, query, (s) => [s.name, s.categoryName ?? '']);
    if (services.isEmpty) {
      return _MenuNote('No service matches "${_searchController.text.trim()}"');
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        DsColumns(gap: 0, children: [for (final svc in services) _serviceRow(context, ref, svc, showCategory: true)]),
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

  /// One product: name, price + stock pill, and "Update stock" stadium button.
  Widget _productRow(BuildContext context, WidgetRef ref, InventoryItem prod, {Branch? branch, List<Branch> branches = const []}) {
    final out = prod.stockCount <= 0;
    final low = !out && prod.isLowStock;
    final badgeBg = out
        ? AppTheme.accentRedBg
        : low
            ? AppTheme.accentAmberBg
            : AppTheme.bgMuted;
    final badgeFg = out
        ? AppTheme.accentRed
        : low
            ? AppTheme.accentAmber
            : AppTheme.slateMedium;
    final badgeLabel = out
        ? 'Out of stock'
        : low
            ? '${prod.stockCount} left'
            : '${prod.stockCount} in stock';

    return InkWell(
      onTap: () => _showEditProductDialog(
        context,
        ref,
        ref.read(appDataProvider).valueOrNull?.inventory.where((p) => p.id == prod.id).firstOrNull ?? prod,
        branch: branch,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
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
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        formatInr(prod.price),
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppTheme.slateLight,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(99)),
                        child: Text(badgeLabel, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: badgeFg)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: () => _showUpdateStockDialog(
                context,
                ref,
                ref.read(appDataProvider).valueOrNull?.inventory.where((p) => p.id == prod.id).firstOrNull ?? prod,
                branch: branch,
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppTheme.slateDark,
                side: const BorderSide(color: AppTheme.borderStrong),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                minimumSize: const Size(0, 34),
                shape: const StadiumBorder(),
              ),
              child: const Text('Update stock', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            ),
          ],
        ),
      ),
    );
  }

  /// Menu > Products: what the salon sells and how much is on the shelf.
  Widget _buildProductsPage(BuildContext context, WidgetRef ref, AppData state) {
    final query = _searchController.text.trim().toLowerCase();
    final branch = _branch(state);
    final all = [...productsAt(state.inventory, branch?.id)]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final notHere = branch == null ? const <InventoryItem>[] : state.inventory.where((p) => !offeredAt(p, branch.id)).toList();
    final outCount = all.where((p) => p.stockCount <= 0).length;
    // Out of stock counts as low too, like the bell and the menu's badge.
    final lowCount = all.where((p) => p.isLowStock).length;
    // The badge counts every branch, but this page shows one: point to the rest.
    final lowElsewhere = [
      if (branch != null)
        for (final b in state.branches)
          if (b.id != branch.id)
            (branch: b, count: state.inventory.where((p) => lowAt(p, b.id)).length),
    ].where((e) => e.count > 0);
    if (_stockFilter == 'low' && lowCount == 0 || _stockFilter == 'out' && outCount == 0) _stockFilter = 'all';
    final shown = forgivingSearch(all.where((p) {
      if (_stockFilter == 'low' && !p.isLowStock) return false;
      if (_stockFilter == 'out' && p.stockCount > 0) return false;
      return true;
    }), query, (p) => [p.name, p.sku, p.category]);

    Widget chip(String label, String value) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          key: Key('productsFilter_$value'),
          label: Text(label),
          selected: _stockFilter == value,
          onSelected: (_) => setState(() => _stockFilter = value),
        ),
      );
    }

    return LayoutBuilder(builder: (context, c) {
    final wide = c.maxWidth >= 900;
    final notHereRows = [
      if (notHere.isNotEmpty) ...[
        DsSectionLabel('Not at ${branch!.name}'),
        const SizedBox(height: 8),
        DsCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final p in notHere) _notHereProductRow(context, ref, state, p, branch),
          ]),
        ),
      ],
    ];
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 1440 : 720),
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
            : Builder(builder: (context) {
                final list = [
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
                  if (lowCount > 0 || outCount > 0 || lowElsewhere.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Wrap(
                        runSpacing: 8,
                        children: [
                          if (lowCount > 0 || outCount > 0) chip('All', 'all'),
                          if (lowCount > 0) chip('Running low', 'low'),
                          if (outCount > 0) chip('Out of stock', 'out'),
                          for (final e in lowElsewhere)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ActionChip(
                                key: Key('lowAt_${e.branch.id}'),
                                label: Text('${e.count} low at ${e.branch.name}'),
                                onPressed: () {
                                  _stockFilter = 'low';
                                  widget.branch!.value = e.branch.id;
                                },
                                backgroundColor: AppTheme.accentAmberBg,
                                shape: const StadiumBorder(),
                                side: BorderSide.none,
                                labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.accentAmber),
                              ),
                            ),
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
                        for (var i = 0; i < shown.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
                          _productRow(context, ref, shown[i], branch: branch, branches: state.branches),
                        ],
                      ]),
                    ),
                ];
                if (!wide) {
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [...list, if (notHere.isNotEmpty) const SizedBox(height: 18), ...notHereRows],
                  );
                }
                final stock = computeStockInsights(
                  all,
                  branch == null ? state.bills : state.bills.where((b) => b.branchId == branch.id).toList(),
                  DateTime.now(),
                );
                return ListView(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                  children: [
                    Row(
                      spacing: 14,
                      children: [
                        for (final tile in [
                          DsStatTile(icon: PhosphorIconsRegular.package, label: 'Products', value: '${all.length}'),
                          DsStatTile(
                              icon: PhosphorIconsRegular.currencyInr, label: 'Stock at cost', value: formatInr(stock.valueAtCost)),
                          DsStatTile(
                              icon: PhosphorIconsRegular.trendUp, label: 'If all of it sells', value: formatInr(stock.valueAtPrice)),
                          DsStatTile(
                              icon: PhosphorIconsRegular.warning,
                              label: 'Low or out of stock',
                              value: '${lowCount + outCount}',
                              tone: lowCount + outCount > 0 ? AppTheme.accentAmber : null),
                        ])
                          Expanded(child: DsCard(padding: EdgeInsets.zero, child: tile)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: list)),
                        const SizedBox(width: 20),
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _sellingCard(stock),
                              if (notHere.isNotEmpty) const SizedBox(height: 18),
                              ...notHereRows,
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              }),
      ),
    );
    });
  }

  /// Big screens: what each product sold lately and how long the shelf lasts.
  Widget _sellingCard(StockInsights stock) {
    final products = [...stock.products]..sort((a, b) => b.unitsSold.compareTo(a.unitsSold));
    return DsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DsSectionTitle('Sold in the last ${stock.daysCovered} day${stock.daysCovered == 1 ? '' : 's'}'),
          const SizedBox(height: 6),
          if (products.isEmpty)
            const Text('Nothing to show yet.', style: TextStyle(fontSize: 13, color: AppTheme.slateLight))
          else
            for (final p in products.take(12))
              DsValueRow(
                label: p.item.name,
                value: p.unitsSold == 0
                    ? 'None sold'
                    : '${p.unitsSold} sold'
                        '${p.daysLeft == null || p.item.stockCount <= 0 ? '' : ' · ${p.daysLeft! < 1.5 ? 'about a day' : '${p.daysLeft!.round()} days'} left'}',
                valueColor: p.daysLeft != null && p.daysLeft! <= 14 ? AppTheme.accentAmber : null,
              ),
        ],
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
/// Takes one expense off, with Undo.
Future<void> deleteExpense(BuildContext context, WidgetRef ref, Expense exp) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context);
  try {
    await ref.read(expensesProvider.notifier).remove(exp.id);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppTheme.accentRed));
    return;
  }
  showUndo(messenger, 'Deleted "${exp.title}" (${formatInr(exp.amount)}).', () async {
    // The page, and its list, may be closed by now.
    final open = container.listen(expensesProvider, (_, _) {});
    try {
      await container.read(expensesProvider.future);
      await container.read(expensesProvider.notifier).putBack(exp);
    } finally {
      open.close();
    }
  });
}

void showAddExpenseDialog(BuildContext context, WidgetRef ref) {
  final titleController = TextEditingController();
  final amountController = TextEditingController();
  String category = 'MISC';
  String method = 'CASH';
  bool submitting = false;
  bool tried = false;

  showAppDialog(
    context: context,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setDialogState) => AppDialog(
                title: 'Log expense',
                subtitle: 'Goes on today\'s date',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSelectField<String>(
                      label: 'Category',
                      sheetTitle: 'Expense category',
                      value: category,
                      options: [
                        for (final cat in _expenseCategories)
                          AppChoiceOption<String>(
                            value: cat,
                            label: expenseCategoryLabel(cat),
                            icon: _styleFor(cat).icon,
                            iconColor: _styleFor(cat).fg,
                            iconBackground: _styleFor(cat).bg,
                          ),
                      ],
                      onChanged: (val) => setDialogState(() => category = val),
                    ),
                    const SizedBox(height: 12),
                    TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                      controller: titleController,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: appDialogFieldDecoration(
                        label: 'Title *',
                        hint: 'e.g. Tea and snacks',
                        error: tried && titleController.text.trim().isEmpty ? 'Say what it was for' : null,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountController,
                      onChanged: (_) => setDialogState(() {}),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: appDialogFieldDecoration(
                        label: 'Amount (₹) *',
                        hint: 'e.g. 150',
                        error: tried && (double.tryParse(amountController.text.trim()) ?? 0) <= 0 ? 'Enter an amount above 0' : null,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      const Text('Paid by', style: TextStyle(fontSize: 13, color: AppTheme.slateMedium)),
                      for (final m in const ['CASH', 'UPI']) ...[
                        const SizedBox(width: 8),
                        ChoiceChip(
                          key: Key('expense$m'),
                          label: Text(paymentMethodLabel(m)),
                          selected: method == m,
                          onSelected: (_) => setDialogState(() => method = m),
                        ),
                      ],
                    ]),
                  ],
                ),
                actions: AppDialogActions(
                  submitLabel: 'Save expense',
                  submitting: submitting,
                  onSubmit: () async {
                    final title = titleController.text.trim();
                    final amount = double.tryParse(
                      amountController.text.trim(),
                    );
                    if (title.isEmpty || amount == null || amount <= 0) {
                      setDialogState(() => tried = true);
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
                            method: method,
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

    final visible =
        _filter == 'All'
            ? expenses
            : expenses.where((e) => e.category == _filter).toList();

    return LayoutBuilder(builder: (context, c) {
    final wide = c.maxWidth >= 900;
    final summary = _monthSummary(expenses, now);

    return Container(
      color: AppTheme.bgSurface,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: wide ? 1280 : (c.maxWidth < 768 ? double.infinity : 680),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              if (wide) ...[SizedBox(width: 400, child: summary), const SizedBox(width: 24)],
              Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // (Add expense is in the page header now - it sat on a row of
                // its own here, pushing the summary down.)

                // The design's one summary card: this month's total, a bar
                // split by category (navy shades only), and a legend.
                if (!wide) ...[summary, const SizedBox(height: 18)],

                // Filters only once something is logged - before that they
                // were chips that filtered nothing.
                if (expenses.isNotEmpty) ...[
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
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.slateDark,
                      ),
                    ),
                    Text(
                      '${visible.length} entr${visible.length == 1 ? 'y' : 'ies'}'
                      '${_filter == 'All' ? '' : ' in ${expenseCategoryLabel(_filter)}'}',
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
                              : 'Nothing logged under ${expenseCategoryLabel(_filter)}.',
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
                            SwipeRow(
                              key: ValueKey(group.items[i].id),
                              left: (
                                icon: PhosphorIconsRegular.trash,
                                label: 'Delete',
                                color: AppTheme.accentRed,
                                run: () => deleteExpense(context, ref, group.items[i]),
                              ),
                              child: _expenseRow(context, ref, group.items[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
              ],
              )),
              ],
            ),
          ),
        ),
      ),
    );
    });
  }

  Widget _monthSummary(List<Expense> expenses, DateTime now) {
    final sums = <String, double>{};
    for (final e in expenses) {
      final d = e.date;
      if (d != null && d.year == now.year && d.month == now.month) {
        sums[e.category] = (sums[e.category] ?? 0) + e.amount;
      }
    }
    final total = sums.values.fold<double>(0, (t, v) => t + v);
    final parts = sums.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    const shades = [AppTheme.primaryBlue, AppTheme.tintTeal, AppTheme.accentOrange, AppTheme.primaryMid];
    Color shade(int i) => shades[i.clamp(0, shades.length - 1)];
    return DsCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Total this month · ${_kExpenseMonths[now.month - 1]}',
                  style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
              const Spacer(),
              DsCountUp(
                  value: total,
                  format: formatInr,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppTheme.slateDark, letterSpacing: -0.6)),
            ],
          ),
          if (total > 0) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: [
                    for (final (i, e) in parts.indexed)
                      Expanded(flex: (e.value / total * 1000).round().clamp(1, 1000), child: Container(color: shade(i))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                for (final (i, e) in parts.indexed)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: shade(i), shape: BoxShape.circle)),
                    const SizedBox(width: 5),
                    Text('${expenseCategoryLabel(e.key)} ${formatInr(e.value)}',
                        style: const TextStyle(fontSize: 12, color: AppTheme.slateMedium)),
                  ]),
              ],
            ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Nothing spent yet this month. Tap Add for rent, tea or supplies, so the profit in Reports is right.', style: TextStyle(fontSize: 13, color: AppTheme.slateLight)),
            ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, int count) => DsFilterChip(
        label: expenseCategoryLabel(label),
        count: count,
        selected: _filter == label,
        onTap: () => setState(() => _filter = label),
      );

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
              borderRadius: BorderRadius.circular(10),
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
                    fontSize: 14,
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
              fontSize: 14,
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

  /// One expense in full, and deleting it. A delete (here or by swiping the
  /// row) happens at once and can be undone.
  void _showExpenseDetail(BuildContext context, WidgetRef ref, Expense exp) {
    showAppDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: exp.title,
        subtitle: '${expenseCategoryLabel(exp.category)} · ${exp.date != null ? _formatDay(exp.date) : 'No date'}',
        actions: SizedBox(width: double.infinity, height: 50, child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    deleteExpense(context, ref, exp);
                  },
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
                )),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              formatInr(exp.amount),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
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
                    style: const TextStyle(fontSize: 13, height: 1.45, color: AppTheme.slateMedium),
                  ),
                ),
              ],
          ],
        ),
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


/// After Create bill: a tick, the invoice and amount, how it was paid, the
/// WhatsApp receipt line, then Share on WhatsApp, New bill and View bill.
/// Pops with 'view' for View bill, anything else means a fresh bill.
class _BillDonePage extends StatelessWidget {
  final Bill bill;
  final AppData state;
  final String clientName;
  final String note;

  const _BillDonePage({required this.bill, required this.state, required this.clientName, required this.note});

  @override
  Widget build(BuildContext context) {
    final client = state.customers.where((c) => c.id == bill.customerId).firstOrNull;
    final phone = client == null ? null : whatsappNumber(client.phone);
    final ways = bill.collectedByMethod.keys.map(paymentMethodLabel).join(' and ');
    final paid = ways.isEmpty ? '${formatInr(bill.amountDue)} due' : 'Paid by $ways';
    return Scaffold(
      backgroundColor: AppTheme.bgSurface,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // The tick draws itself with one pulse, then the total counts up.
                        Container(
                          width: 64,
                          height: 64,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(color: AppTheme.accentGreenBg, shape: BoxShape.circle),
                          child: const DrawnTick(size: 40, color: AppTheme.accentGreen, pulse: true),
                        ),
                        const SizedBox(height: 16),
                        Text('Bill ${bill.invoiceNumber} created',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                        const SizedBox(height: 4),
                        DsCountUp(
                          value: bill.finalAmount,
                          format: formatInr,
                          style: const TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.slateDark,
                            letterSpacing: -1,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(clientName.isEmpty ? paid : '$paid · $clientName',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                        if (note.trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(note.trim(),
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 12, color: AppTheme.slateMedium)),
                        ],
                        BillWhatsAppNote(customerId: bill.customerId),
                      ],
                    ),
                  ),
                  if (phone != null) ...[
                    SizedBox(
                      height: 48,
                      child: WhatsAppButton(
                        key: const Key('billDoneShare'),
                        phone: client!.phone,
                        label: 'Share on WhatsApp',
                        text: () => billShareText(
                          bill,
                          state.settings?.salonName ?? '',
                          [for (final i in bill.lines) i.serviceName ?? i.productName ?? 'Item'],
                          '${bill.createdAt?.day ?? DateTime.now().day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][(bill.createdAt ?? DateTime.now()).month - 1]} ${(bill.createdAt ?? DateTime.now()).year}',
                          gstin: state.settings?.gstin,
                          address: state.settings?.address,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      key: const Key('billDoneNew'),
                      onPressed: () => Navigator.pop(context, 'new'),
                      child: const Text('New bill'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    key: const Key('billDoneView'),
                    onPressed: () => Navigator.pop(context, 'view'),
                    child: const Text('View bill'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
