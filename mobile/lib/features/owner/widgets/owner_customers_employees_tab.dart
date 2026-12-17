import 'package:flutter/material.dart';
import '../../../data/appointments_provider.dart' show loadAppointmentsFor;
import 'needs_attention.dart' show bellCount;
import '../../../data/text_case.dart';
import '../../../router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../theme.dart';
import '../../../data/app_data_provider.dart';
import '../../../widgets/liquid_nav_bar.dart';
import '../../../data/models.dart';
import '../../../data/attendance_labels.dart';
import '../../../data/attendance_shift.dart';
import '../../../widgets/load_older_attendance.dart';
import '../../../data/client_search.dart';
import '../../../data/vip.dart';
import '../../../widgets/app_page_header.dart';
import '../../../widgets/add_customer_page.dart';
import '../../../widgets/app_sub_page.dart';
import '../../../widgets/dues_view.dart';
import '../../../widgets/bill_history_view.dart' show showBillDetailSheet;
import '../../../widgets/async_state_views.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/app_select_field.dart';
import '../../../widgets/birthday_picker.dart';
import '../../../widgets/open_link.dart';
import '../../../data/birthday.dart';
import '../../auth/auth_provider.dart';
import 'add_employee_page.dart';
import 'owner_shift_card.dart';
import 'attendance_qr_page.dart';
import 'owner_birthdays_page.dart';
import 'owner_archived_clients.dart' show RetentionCard;
import '../../../data/client_retention.dart' show clientsPastRetention;
import 'owner_packages_page.dart';
import '../../../widgets/ds.dart';
import 'owner_payroll_view.dart';
import 'staff_advances_page.dart' show StaffAdvancesCard;
import '../../employee/stylist_work_view.dart' show StylistWorkRow;
import 'client_retention_report.dart' show RecencyBand, RecencyBandInfo, recencyBandFor;
import '../../../data/money.dart';
import '../../../data/client_data_export.dart';
import '../../../widgets/csv_export.dart';

/// How overdue a client is for their next appointment.
///
/// Public, unlike the widgets around it, so the boundary days can be unit
/// tested without pumping the whole directory - see
/// `test/client_follow_up_test.dart`.
///
/// The salon's working assumption is that a haircut lasts about three weeks,
/// so a client who has not come back 21 days after their last visit is one
/// worth chasing, and the two days before that are the window to call them in
/// before they drift. Both are counted in whole calendar days from
/// `lastVisitAt`, which billing already maintains on the customer document -
/// so the markers cost no extra Firestore read, they are derived from the
/// AppData snapshot the directory has already loaded.
enum FollowUp { none, dueSoon, overdue }

const _kShortMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Added by Anjali on 12 Sep 2026", degrading to whichever half is known.
/// Clients created before the creator stamp existed carry neither field, and
/// the caller leaves the line out entirely rather than printing "Added by
/// Unknown" over a record nobody did anything wrong with.
/// Who a client usually sees, from their own bills: the person on the most
/// visits, with how many - "Amit, 4 of 5 visits". Null until someone has
/// done at least two of them, when it would just repeat the last bill.
({String name, int visits, int total})? usualStylist(List<Bill> bills, Map<String, String> names) {
  final counts = <String, int>{};
  for (final b in bills) {
    for (final id in {for (final i in b.items) i.employeeId}) {
      if (id.isNotEmpty) counts[id] = (counts[id] ?? 0) + 1;
    }
  }
  if (counts.isEmpty) return null;
  final top = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
  final name = names[top.key];
  if (name == null || top.value < 2) return null;
  return (name: name, visits: top.value, total: bills.length);
}

String _addedByLine(Customer cust) {
  final who = cust.createdByName;
  final when = cust.createdAt;
  final date = when == null ? null : '${when.day} ${_kShortMonths[when.month - 1]} ${when.year}';
  if (who != null && date != null) return 'Added by $who on $date';
  if (who != null) return 'Added by $who';
  return 'Added on $date';
}

const int kFollowUpDays = 21;
const int kFollowUpWarningDays = 2;

/// (colour, background) of a client's follow-up marker. One scale with
/// Reports > Clients (RecencyBandInfo): grey = due soon, navy = due for a
/// visit, amber = slipping away (45+), red = at risk (60+) - so the same
/// client never reads red here and green there.
(Color, Color) _followUpColors(Customer cust, DateTime now) {
  if (followUpFor(cust, now) == FollowUp.dueSoon) return (AppTheme.slateLight, AppTheme.bgSurface);
  final band = recencyBandFor(cust, now);
  if (band == RecencyBand.yellow || band == RecencyBand.red) {
    final info = RecencyBandInfo.of(band!);
    return (info.color, info.bg);
  }
  return (AppTheme.primaryBlue, AppTheme.primaryLight);
}

FollowUp followUpFor(Customer cust, DateTime now) {
  final last = cust.lastVisitAt;
  // Never been in: there is no visit to be overdue from. A client added but
  // not yet billed must not show up as if they had lapsed.
  if (last == null) return FollowUp.none;
  final days = daysSinceVisit(last, now);
  if (days >= kFollowUpDays) return FollowUp.overdue;
  if (days >= kFollowUpDays - kFollowUpWarningDays) return FollowUp.dueSoon;
  return FollowUp.none;
}

/// Whole calendar days, not elapsed 24-hour periods: a visit late yesterday
/// evening is "1 day ago" the next morning, which is how anyone reading the
/// screen counts it.
int daysSinceVisit(DateTime last, DateTime now) {
  final lastDay = DateTime(last.year, last.month, last.day);
  final today = DateTime(now.year, now.month, now.day);
  return today.difference(lastDay).inDays;
}

/// The avatar flies from a list row into the pushed detail page. Off where
/// list and detail share one screen (laptop), or two equal tags would clash.
Widget _heroAvatar(String tag, bool on, Widget child) =>
    on ? Hero(tag: tag, child: Material(type: MaterialType.transparency, child: child)) : child;

String _initials(String name) => name.split(' ').where((n) => n.isNotEmpty).map((n) => n[0]).take(2).join();


String _formatDate(DateTime? d) {
  if (d == null) return '-';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String _formatShortDate(DateTime? d) {
  if (d == null) return '-';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

bool _isSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

// --- CUSTOMERS TAB ---

class OwnerCustomersTab extends StatefulWidget {
  final ValueChanged<Customer>? onStartBill;
  final VoidCallback? onOpenNotifications;

  const OwnerCustomersTab({
    super.key,
    this.onStartBill,
    this.onOpenNotifications,
  });

  @override
  State<OwnerCustomersTab> createState() => _OwnerCustomersTabState();
}

class _OwnerCustomersTabState extends State<OwnerCustomersTab> with _CustomerDetailSections {
  @override
  List<Bill>? get customerBills => _customerBills;
  @override
  bool get loadingBills => _loadingBills;
  @override
  ValueChanged<Customer>? get startBill => widget.onStartBill;

  final _searchController = TextEditingController();
  Customer? _selectedCustomer;
  String _activeFilter = 'All'; // 'All', 'VIP', 'Recent'
  List<Bill>? _customerBills;
  bool _loadingBills = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _selectCustomer(WidgetRef ref, Customer cust) async {
    setState(() {
      _selectedCustomer = cust;
      _customerBills = null;
      _loadingBills = true;
    });
    try {
      final bills = await ref.read(appDataProvider.notifier).loadBillsForCustomer(cust.id);
      if (mounted && _selectedCustomer?.id == cust.id) {
        setState(() {
          _customerBills = bills;
          _loadingBills = false;
        });
      }
    } catch (_) {
      if (mounted && _selectedCustomer?.id == cust.id) {
        setState(() {
          _customerBills = [];
          _loadingBills = false;
        });
      }
    }
  }

  // No branch picker here on purpose: the client directory is salon-wide, so
  // a customer added at one branch is immediately visible and billable at
  // every other one. (This dialog used to ask for a branch, which implied a
  // per-branch client list the app never actually enforced.) The branch they
  // happened to be registered at is still recorded for reference.
  void _openAddCustomer(BuildContext context, List<Branch> branches) {
    // A full page rather than a dialog: the form is the whole task, and on a
    // phone a dialog this tall fights the keyboard for room (see the old
    // AppDialog version, which had no scroll of its own).
    openAppSubPage(
      context,
      title: 'Add client',
      subtitle: 'Save their details to start tracking visits',
      child: AddCustomerPage(branches: branches),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, child) {
        final asyncData = ref.watch(appDataProvider);
        return asyncData.when(
          loading: () => const AppLoadingView(shape: SkeletonShape.list),
          error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
          data: (state) => Container(
            color: AppTheme.bgSurface,
            child: Column(
              children: [
                AppPageHeader(
                  title: 'Clients',
                  subtitle: '${state.customers.length} on the books',
                  actions: [
                    // Add, then the bell. (The gear here opened "Client
                    // Settings", which held nothing but the archived list -
                    // already the Archived filter chip on this page.)
                    AppPageAction(
                      icon: PhosphorIconsBold.plus,
                      label: 'Add',
                      tooltip: 'Add client',
                      onTap: () => _openAddCustomer(context, state.branches),
                    ),
                    AppPageAction(
                      icon: PhosphorIconsRegular.bell,
                      tooltip: 'Notifications',
                      badgeCount: bellCount(state),
                      onTap: () => widget.onOpenNotifications?.call(),
                    ),
                  ],
                ),
                Expanded(child: _buildBody(context, ref, state)),
              ],
            ),
          ),
        );
      },
    );
  }

  // Directory rows carry only the name (plus the VIP star, which is the one
  // thing staff scan the list for) - everything else lives on the detail page.
  Widget _buildCustomerNameRow(
    BuildContext context,
    WidgetRef ref,
    Customer cust,
    bool archived,
    DateTime now,
  ) {
    // Follow-up is said once, by the worded pill at the row's end (its
    // colour matches Reports); the line under the name gives the exact
    // days. The row used to also carry a tint, a 3px left rule and a
    // coloured avatar - five signals for one fact.
    // On a laptop, the client open beside the list is highlighted.
    final open = _twoPane && _selectedCustomer?.id == cust.id;

    final vip = isVipClient(cust, ref.watch(appDataProvider).valueOrNull?.settings);
    final owes = _owed[cust.id] ?? 0;
    return InkWell(
      onTap: archived ? null : () => _openCustomerDetail(context, ref, cust),
      child: Container(
        color: open ? AppTheme.primaryLight : null,
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heroAvatar('client-${cust.id}', true, CircleAvatar(
              radius: 17,
              backgroundColor: AppTheme.bgMuted,
              child: Text(
                _initials(cust.name),
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: AppTheme.slateMedium),
              ),
            )),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                cust.name,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (vip) ...[
                              const SizedBox(width: 4),
                              const Icon(PhosphorIconsFill.star, size: 12, color: AppTheme.primaryBlue),
                            ],
                          ],
                        ),
                      ),
                      // Owes / Due back on the name line, so the lines below
                      // keep the full width.
                      if (!archived) ...[
                        const SizedBox(width: 8),
                        if (owes > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: AppTheme.accentAmberBg, borderRadius: BorderRadius.circular(8)),
                            child: Text('Owes ${formatInr(owes)}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.accentAmber)),
                          )
                        else if (followUpFor(cust, now) == FollowUp.overdue)
                          _followUpMarker(cust, now)
                        else
                          const Icon(PhosphorIconsBold.caretRight, size: 14, color: AppTheme.borderStrong),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    cust.erased ? 'Details erased' : cust.phone,
                    style: const TextStyle(fontSize: 12.5, color: AppTheme.slateMedium),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '${_lastVisitLabel(cust, now)} · ${formatInr(cust.totalSpent)} spent',
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (archived) const SizedBox(width: 8),
            // An erased client is gone for good - nothing to restore. One
            // whose erase stopped partway offers to finish it.
            if (archived && cust.erasureDone)
              const SizedBox.shrink()
            else if (archived && cust.erased)
              TextButton(
                onPressed: () => _confirmEraseCustomer(context, ref, cust),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.accentRed,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: const Text('Finish erasing', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              )
            else if (archived) ...[
              TextButton(
                onPressed: () => _confirmUnarchiveCustomer(context, ref, cust),
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10)),
                child: const Text('Unarchive', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              IconButton(
                icon: const Icon(PhosphorIconsRegular.trash, size: 17, color: AppTheme.slateLight),
                tooltip: 'Erase details',
                onPressed: () => _confirmEraseCustomer(context, ref, cust),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// What each client still owes, from the loaded bills - the same set the
  /// Dues page lists. Set at the top of _buildList.
  Map<String, double> _owed = const {};

  String _lastVisitLabel(Customer cust, DateTime now) {
    final last = cust.lastVisitAt;
    if (last == null) return 'No visits yet';
    final days = daysSinceVisit(last, now);
    if (days <= 0) return 'Last visit today';
    if (days == 1) return 'Last visit yesterday';
    return 'Last visit $days days ago';
  }

  String _followUpWord(Customer cust, DateTime now) {
    if (followUpFor(cust, now) == FollowUp.dueSoon) return 'Due soon';
    return switch (recencyBandFor(cust, now)) {
      RecencyBand.red => 'At risk',
      RecencyBand.yellow => 'Slipping away',
      _ => 'Due back',
    };
  }

  /// The worded pill at the end of a client's row - "Due", "Slipping
  /// away"... - in the same colours as Reports. Nothing for everyone else,
  /// so the column only carries weight for the clients who need chasing.
  Widget _followUpMarker(Customer cust, DateTime now) {
    final status = followUpFor(cust, now);
    if (status == FollowUp.none) return const SizedBox.shrink();

    final overdue = status == FollowUp.overdue;
    final days = daysSinceVisit(cust.lastVisitAt!, now);
    final (color, bg) = _followUpColors(cust, now);

    return Tooltip(
      message: overdue
          ? 'Due for a visit - last visit $days days ago, past the $kFollowUpDays-day mark'
          : 'Due in ${kFollowUpDays - days} day${kFollowUpDays - days == 1 ? '' : 's'} - last visit $days days ago',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(
            _followUpWord(cust, now),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }

  void _confirmUnarchiveCustomer(BuildContext context, WidgetRef ref, Customer cust) {
    bool submitting = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.arrowCounterClockwise,
          title: 'Restore ${cust.name}?',
          subtitle: 'They will appear in the directory and billing again.',
          child: const Text(
            'Their visit history and totals are unchanged - nothing was lost while they were archived.',
            style: TextStyle(fontSize: 12.5, color: AppTheme.slateMedium, height: 1.4),
          ),
          actions: AppDialogActions(
            submitLabel: 'Restore',
            submitting: submitting,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () async {
              setDialogState(() => submitting = true);
              try {
                await ref.read(appDataProvider.notifier).unarchiveCustomer(cust.id);
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('${cust.name} restored.'), backgroundColor: AppTheme.accentGreen),
                  );
                }
              } catch (e) {
                setDialogState(() => submitting = false);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed),
                  );
                }
              }
            },
          ),
        ),
      ),
    );
  }

  /// A client asked to be forgotten (DPDP Act) - see
  /// AppDataNotifier.eraseCustomer. Irreversible, so the dialog spells out
  /// what goes and what the salon keeps.
  void _confirmEraseCustomer(BuildContext context, WidgetRef ref, Customer cust) {
    final finishing = cust.erased;
    bool submitting = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.trash,
          iconColor: AppTheme.accentRed,
          iconBackground: const Color(0xFFFEE2E2),
          title: finishing ? 'Finish erasing?' : 'Erase ${cust.name}\'s details?',
          subtitle: finishing ? null : 'Use this when a client asks you to delete their information.',
          child: Text(
            finishing
                ? 'Erasing stopped partway last time. This removes the client\'s name from the rest of their bills and messages.'
                : 'Their name, phone number, email, gender, birthday, notes and WhatsApp consent are removed for good, '
                    'and their bills and messages will say "$kErasedClientName".\n\n'
                    'Bill amounts and dates are kept for your accounts and GST. This cannot be undone.',
            style: const TextStyle(fontSize: 12.5, color: AppTheme.slateMedium, height: 1.4),
          ),
          actions: AppDialogActions(
            submitLabel: finishing ? 'Finish' : 'Erase',
            submitColor: AppTheme.accentRed,
            submitting: submitting,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () async {
              setDialogState(() => submitting = true);
              try {
                await ref.read(appDataProvider.notifier).eraseCustomer(cust.id);
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Client details erased.'), backgroundColor: AppTheme.accentGreen),
                  );
                }
              } catch (e) {
                setDialogState(() => submitting = false);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed),
                  );
                }
              }
            },
          ),
        ),
      ),
    );
  }

  void _openCustomerDetail(BuildContext context, WidgetRef ref, Customer cust) {
    // Keep the tab's own selection in step so the options sheet opened from
    // the list still has this client's bills loaded behind it.
    _selectCustomer(ref, cust);
    if (_twoPane) return;
    pushAppRoute(
      context,
      OwnerCustomerDetailPage(
        customerId: cust.id,
        onStartBill: widget.onStartBill,
      ),
    );
  }

  // Set by _buildBody: on a laptop the client opens beside the list.
  bool _twoPane = false;

  Widget _buildBody(BuildContext context, WidgetRef ref, AppData state) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _twoPane = constraints.maxWidth >= 960;
        final list = _buildList(context, ref, state);
        if (!_twoPane) return list;
        final open = _selectedCustomer == null
            ? null
            : state.customers.where((c) => c.id == _selectedCustomer!.id).firstOrNull;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 440, child: list),
            const VerticalDivider(width: 1, thickness: 1, color: AppTheme.borderSubtle),
            Expanded(
              child: open == null
                  ? const Center(
                      child: Text('Choose a client to see their visits, spend and notes',
                          style: TextStyle(fontSize: 14, color: AppTheme.slateLight)),
                    )
                  : OwnerCustomerDetailPage(
                      key: ValueKey('client-${open.id}'),
                      customerId: open.id,
                      onStartBill: widget.onStartBill,
                      embedded: true,
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildQuickActions(
    BuildContext context,
    AppData state,
    Map<String, double> owed,
    DateTime now,
  ) {
    final totalOwed = owed.values.fold<double>(0, (s, v) => s + v);
    var todayBirthdays = 0;
    var upcomingBirthdays = 0;
    for (final c in state.customers) {
      final d = OwnerBirthdaysPage.daysUntil(c, now);
      if (d == null) continue;
      if (d == 0) {
        todayBirthdays++;
      } else if (d <= 30) {
        upcomingBirthdays++;
      }
    }

    const dueAmber = Color(0xFFC26D1F);
    final hasDue = totalOwed > 0.009;
    final birthdaySub = todayBirthdays > 0
        ? '$todayBirthdays today'
        : upcomingBirthdays > 0
            ? '$upcomingBirthdays soon'
            : 'None soon';

    return Row(
      children: [
        Expanded(
          child: _ClientQuickActionButton(
            key: const ValueKey('clientsDuesButton'),
            icon: PhosphorIconsRegular.handCoins,
            iconBg: hasDue ? AppTheme.accentAmberBg : AppTheme.primaryLight,
            iconColor: hasDue ? dueAmber : AppTheme.primaryBlue,
            label: 'Dues',
            subtitle: hasDue ? '${formatInr(totalOwed)} due' : 'All settled',
            subtitleColor: hasDue ? dueAmber : AppTheme.slateLight,
            subtitleWeight: hasDue ? FontWeight.w600 : FontWeight.w500,
            onTap: () => openAppSubPage(
              context,
              title: 'Dues',
              subtitle: 'What clients still owe, by client',
              child: const DuesView(),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _ClientQuickActionButton(
            key: const ValueKey('clientsBirthdaysButton'),
            icon: PhosphorIconsRegular.cake,
            iconBg: AppTheme.primaryLight,
            iconColor: AppTheme.primaryBlue,
            label: 'Birthdays',
            subtitle: birthdaySub,
            subtitleColor: todayBirthdays > 0 ? AppTheme.primaryBlue : AppTheme.slateLight,
            subtitleWeight: todayBirthdays > 0 ? FontWeight.w600 : FontWeight.w500,
            onTap: () => openAppSubPage(
              context,
              title: 'Birthdays',
              child: const OwnerBirthdaysPage(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildList(BuildContext context, WidgetRef ref, AppData state) {
    final query = _searchController.text.toLowerCase().trim();
    final showingArchived = _activeFilter == 'Archived';
    // One clock reading for the whole build, so a customer can't land in two
    // different buckets because midnight passed between two calls.
    final now = DateTime.now();
    // Archived clients live in their own list precisely so they can't show up
    // anywhere else, so this is the one screen that reads it - and only when
    // the Archived chip is active.
    final source = showingArchived ? state.archivedCustomers : state.customers;
    final owed = <String, double>{};
    for (final b in state.unpaidBills) {
      owed[b.customerId] = (owed[b.customerId] ?? 0) + b.amountDue;
    }
    _owed = owed;
    final filteredCustomers = source.where((cust) {
      final matchesSearch = customerMatchesQuery(cust, query);

      if (!matchesSearch) return false;
      if (_activeFilter == 'Overdue') return followUpFor(cust, now) == FollowUp.overdue;
      if (_activeFilter == 'Owes') return (_owed[cust.id] ?? 0) > 0;
      if (_activeFilter == 'VIP') return isVipClient(cust, state.settings);
      return true;
    }).toList();

    final isMobile = MediaQuery.of(context).size.width < 768;

    return Container(
      color: AppTheme.bgSubtle,
      // topCenter, not Center: this only exists to cap the content width on
      // desktop. A plain Center also centres vertically, which left a big gap
      // above the header whenever the page was shorter than the viewport.
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isMobile ? double.infinity : 680),
          child: SingleChildScrollView(
            // Bottom padding ensures list is not cut off by floating bottom navbar
            padding: const EdgeInsets.fromLTRB(16, 12, 16, LiquidNavBar.barInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildQuickActions(context, state, owed, now),
                const SizedBox(height: 12),

                // 3. Search Bar
                // Full-width search; Add is in the page header.
                TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search name or mobile number',
                    hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                    prefixIcon: const Icon(PhosphorIconsRegular.magnifyingGlass, color: AppTheme.slateLight, size: 18),
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                      borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // 4. Filter Chips Row. Scrolls horizontally - five chips do
                // not fit across a phone, and wrapping them onto a second
                // line pushes the directory itself below the fold.
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (key, label) in const [
                        ('All', 'All'),
                        ('Overdue', 'Due back'),
                        ('Owes', 'Owes'),
                        ('VIP', 'VIP'),
                      ]) ...[
                        _buildFilterChip(
                          label: label,
                          isSelected: _activeFilter == key,
                          onTap: () => setState(() => _activeFilter = key),
                        ),
                        const SizedBox(width: 8),
                      ],
                      // Archived clients are the owner's (unarchive, erase).
                      if (ref.watch(authControllerProvider).isOwner) ...[
                        _buildFilterChip(
                          label: 'Archived',
                          isSelected: showingArchived,
                          onTap: () => setState(() => _activeFilter = 'Archived'),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // DPDP clean-up of clients gone 3 years, at the top of
                // Archived, as the design has it (its own page had no way in).
                if (showingArchived && ref.watch(authControllerProvider).isOwner)
                  Builder(builder: (context) {
                    final due = clientsPastRetention(
                      [...state.customers, ...state.archivedCustomers],
                      state.clientPackages,
                      now,
                    ).length;
                    return due == 0
                        ? const SizedBox.shrink()
                        : Padding(padding: const EdgeInsets.only(bottom: 14), child: RetentionCard(count: due));
                  }),

                if (filteredCustomers.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.borderSubtle),
                    ),
                    child: Center(
                      child: Text(
                        showingArchived
                            ? 'No archived customers.'
                            : 'No customers match your search.',
                        style: const TextStyle(color: AppTheme.slateLight, fontSize: 13),
                      ),
                    ),
                  )
                else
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
                        for (int i = 0; i < filteredCustomers.length; i++) ...[
                          if (i > 0) const Divider(height: 1, thickness: 1, color: AppTheme.bgMuted),
                          _buildCustomerNameRow(
                            context,
                            ref,
                            filteredCustomers[i],
                            showingArchived,
                            now,
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [accent] recolours the chip - used by the two follow-up markers so the
  /// red and amber dots read the same on the chip as they do in the list.
  /// Their icon keeps its colour whether the chip is selected or not; that
  /// dot *is* the marker, so greying it out when unselected would hide the
  /// very thing the chip is named after.
  Widget _buildFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    IconData? icon,
    Color? accent,
    Color? accentBg,
  }) {
    final fg = accent ?? AppTheme.primaryBlue;
    final selectedBg = accentBg ?? AppTheme.primaryLight;
    final selectedBorder = accent ?? const Color(0xFFC3D0E2);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? selectedBg : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? selectedBorder : AppTheme.borderSubtle,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: accent != null ? 9 : 12,
                color: accent ?? (isSelected ? fg : AppTheme.slateLight),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                color: isSelected ? fg : AppTheme.slateLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Full-screen detail view for one client, pushed from the directory list.
// Keyed by id so an edit (or an archive) re-resolves against live AppData.
// It loads that client's full bill history itself - AppData's `bills` list is
// capped, so older visits would be missing if we read from there.
class OwnerCustomerDetailPage extends ConsumerStatefulWidget {
  final String customerId;
  final ValueChanged<Customer>? onStartBill;
  // Shown beside the client list on a laptop rather than pushed: no back
  // arrow, and nothing it does closes the screen underneath.
  final bool embedded;

  const OwnerCustomerDetailPage({super.key, required this.customerId, this.onStartBill, this.embedded = false});

  @override
  ConsumerState<OwnerCustomerDetailPage> createState() => _OwnerCustomerDetailPageState();
}

class _OwnerCustomerDetailPageState extends ConsumerState<OwnerCustomerDetailPage>
    with _CustomerDetailSections {
  List<Bill>? _bills;
  bool _loading = true;

  @override
  List<Bill>? get customerBills => _bills;
  @override
  bool get loadingBills => _loading;
  // The dashboard's handler switches the tab underneath to Billing - this
  // page is pushed on top of it, so it has to close itself first or New
  // Bill looks like it did nothing.
  @override
  bool get closesOnRemove => !widget.embedded;
  @override
  ValueChanged<Customer>? get startBill => widget.onStartBill == null
      ? null
      : (customer) {
          if (!widget.embedded) Navigator.of(context).pop();
          widget.onStartBill!(customer);
        };

  @override
  void initState() {
    super.initState();
    _loadBills();
  }

  Future<void> _loadBills() async {
    try {
      final bills = await ref.read(appDataProvider.notifier).loadBillsForCustomer(widget.customerId);
      if (mounted) setState(() { _bills = bills; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _bills = []; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(appDataProvider);
    return Scaffold(
      backgroundColor: AppTheme.bgSubtle,
      body: asyncData.when(
        loading: () => const AppLoadingView(shape: SkeletonShape.detail),
        error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
        data: (state) {
          final matches = state.customers.where((c) => c.id == widget.customerId);
          if (matches.isEmpty) {
            // Archiving from this page removes the client from the snapshot,
            // so this is also the frame right before the pop lands.
            return _buildShell(context, null, const Center(
              child: Text(
                'This client is no longer in the directory.',
                style: TextStyle(color: AppTheme.slateLight, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ));
          }
          final cust = matches.first;
          return _buildShell(
            context,
            cust,
            SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: _buildCustomerHeroCard(context, ref, cust, state),
            ),
          );
        },
      ),
    );
  }

  Future<void> _exportClientData(Customer cust) async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(appDataProvider.notifier);
    final state = ref.read(appDataProvider).valueOrNull;
    try {
      // Every bill, not just the ones loaded on this device.
      final bills = await notifier.loadBillsForCustomer(cust.id);
      final appointments = await loadAppointmentsFor(ref, cust.id);
      final rows = clientDataRows(
        cust,
        bills,
        [...?state?.clientPackages.where((p) => p.customerId == cust.id)],
        salonName: state?.settings?.salonName ?? 'the salon',
        now: DateTime.now(),
        appointments: appointments,
      );
      final name = cust.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
      final filename = 'client-data-$name.csv';
      final result = await exportCsv(filename, toCsv(rows));
      messenger.showSnackBar(SnackBar(
        content: Text(switch (result) {
          CsvExportResult.downloaded => 'Downloaded $filename - send it to the client',
          CsvExportResult.copiedToClipboard => 'Copied as CSV - paste it into a message to the client',
          CsvExportResult.shared => '$filename ready - send it to the client from the share menu',
        }),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text("Couldn't export: $e"), backgroundColor: AppTheme.accentRed));
    }
  }

  Widget _buildShell(BuildContext context, Customer? cust, Widget body) {
    return SafeArea(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
            child: Row(
              children: [
                if (widget.embedded)
                  const SizedBox(width: 12)
                else
                  IconButton(
                    icon: const Icon(PhosphorIconsRegular.arrowLeft, size: 20, color: AppTheme.slateDark),
                    tooltip: 'Back to directory',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                const Spacer(),
                if (cust != null) ...[
                  // Owner only - staff don't edit clients (firestore.rules).
                  // A client may ask for a copy of what the salon holds on
                  // them (DPDP right to access).
                  if (ref.watch(authControllerProvider).isOwner && cust.erasedAt == null)
                    IconButton(
                      key: const Key('exportClientData'),
                      tooltip: "Download this client's data",
                      onPressed: () => _exportClientData(cust),
                      icon: const Icon(PhosphorIconsRegular.downloadSimple, size: 20, color: AppTheme.slateDark),
                    ),
                  IconButton(
                    icon: const Icon(PhosphorIconsBold.dotsThree, size: 20, color: AppTheme.slateDark),
                    tooltip: 'Options for ${cust.name}',
                    onPressed: () => _showCustomerOptions(context, ref, cust),
                  ),
                ],
              ],
            ),
          ),
          Expanded(child: body),
          if (cust != null && !cust.erased && startBill != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                height: 50,
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => startBill!(cust),
                  child: Text('New bill for ${cust.name.split(' ').first}'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// One customer's detail UI - the hero card, its metric tiles, the options
// sheet and the full visit-history sheet. Shared by OwnerCustomersTab (which
// still uses the options sheet from its list) and by the pushed
// OwnerCustomerDetailPage, so both render identical cards.
/// The "Birthday & WhatsApp" dialog for one client - shared by the client
/// page and the Birthdays page (owner_birthdays_page.dart).
void showClientBirthdayDialog(BuildContext context, WidgetRef ref, Customer cust) {
  String? birthday = parseBirthday(cust.birthday) == null ? null : cust.birthday;
  bool optIn = cust.whatsappOptIn;
  bool submitting = false;
  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AppDialog(
        icon: PhosphorIconsRegular.cake,
        iconColor: const Color(0xFF16A34A),
        iconBackground: const Color(0xFFDCFCE7),
        title: cust.name,
        subtitle: 'Birthday and WhatsApp consent',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BirthdayPicker(initial: birthday, onChanged: (b) => birthday = b),
            const SizedBox(height: 8),
            WhatsAppOptInTile(
              value: optIn,
              onChanged: (v) => setDialogState(() => optIn = v),
              recordedAt: cust.whatsappConsentAt,
              recordedBy: cust.whatsappConsentByName,
            ),
          ],
        ),
        actions: AppDialogActions(
          submitLabel: 'Save',
          submitting: submitting,
          onCancel: () => Navigator.pop(ctx),
          onSubmit: () async {
            setDialogState(() => submitting = true);
            try {
              await ref.read(appDataProvider.notifier).updateCustomerWhatsApp(
                    cust.id,
                    birthday: birthday,
                    whatsappOptIn: optIn,
                  );
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${cust.name} updated.'), backgroundColor: AppTheme.accentGreen),
                );
              }
            } catch (e) {
              setDialogState(() => submitting = false);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed),
                );
              }
            }
          },
        ),
      ),
    ),
  );
}

mixin _CustomerDetailSections<T extends StatefulWidget> on State<T> {
  /// Whether removing the client closes the page it was done from.
  bool get closesOnRemove => true;

  List<Bill>? get customerBills;
  bool get loadingBills;
  ValueChanged<Customer>? get startBill;

  void _showCustomerOptions(BuildContext context, WidgetRef ref, Customer cust) {
    showModalBottomSheet(
      context: context,
      // Scroll-controlled and scrollable: with Birthday & WhatsApp added
      // the list outgrew the default half-height sheet and overflowed.
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _heroAvatar(
                      'client-${cust.id}',
                      widget is OwnerCustomerDetailPage && !(widget as OwnerCustomerDetailPage).embedded,
                      CircleAvatar(
                        backgroundColor: AppTheme.avatarColorsFor(cust.name).$1,
                        child: Text(_initials(cust.name), style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.avatarColorsFor(cust.name).$2)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(cust.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                          Text(cust.phone, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                ListTile(
                  leading: const Icon(PhosphorIconsRegular.receipt, color: AppTheme.primaryBlue),
                  title: const Text('New bill', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  onTap: () {
                    Navigator.pop(ctx);
                    startBill?.call(cust);
                  },
                ),
                ListTile(
                  leading: const Icon(PhosphorIconsRegular.phone, color: Color(0xFF2F4E79)),
                  title: const Text('Call', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _callClient(context, cust);
                  },
                ),
                ListTile(
                  leading: const Icon(PhosphorIconsRegular.whatsappLogo, color: Color(0xFF16A34A)),
                  title: const Text('WhatsApp', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _whatsappClient(context, cust);
                  },
                ),
                ListTile(
                  leading: const Icon(PhosphorIconsRegular.clockCounterClockwise, color: AppTheme.primaryBlue),
                  title: const Text('All visits', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showAllBillsDialog(context, cust, customerBills ?? []);
                  },
                ),
                ListTile(
                  leading: const Icon(PhosphorIconsRegular.pencilSimple, color: AppTheme.primaryBlue),
                  title: const Text('Edit details', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: const Text(
                    'Name, phone, email, gender, birthday, WhatsApp',
                    style: TextStyle(fontSize: 12),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openEditClient(context, ref, cust);
                  },
                ),
                // Removing (and later erasing) a client is the owner's call.
                if (ref.read(authControllerProvider).isOwner) ...[
                ListTile(
                  leading: Icon(cust.isVip ? PhosphorIconsRegular.star : PhosphorIconsFill.star,
                      color: const Color(0xFFD97706)),
                  title: Text(cust.isVip ? 'Remove VIP' : 'Mark as VIP',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: !cust.isVip && isVipClient(cust, ref.read(appDataProvider).valueOrNull?.settings)
                      ? const Text('Already VIP by spend - this keeps it if they spend less', style: TextStyle(fontSize: 12))
                      : null,
                  onTap: () async {
                    Navigator.pop(ctx);
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      await ref.read(appDataProvider.notifier).setCustomerVip(cust.id, !cust.isVip);
                    } catch (e) {
                      messenger.showSnackBar(SnackBar(
                        content: Text('Could not save: ${e.toString().replaceFirst('Exception: ', '')}'),
                        backgroundColor: AppTheme.accentRed,
                        behavior: SnackBarBehavior.floating,
                      ));
                    }
                  },
                ),
                const Divider(height: 18, color: AppTheme.bgMuted),
                ListTile(
                  leading: const Icon(PhosphorIconsRegular.archive, color: AppTheme.accentRed),
                  title: const Text('Remove client', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppTheme.accentRed)),
                  subtitle: const Text('Hides them from the app - billing history is kept', style: TextStyle(fontSize: 12)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _confirmArchiveCustomer(context, ref, cust);
                  },
                ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  // These two used to only show a "Calling..." / "Opening messaging..."
  // snackbar and do nothing else, which read as a broken button.
  void _callClient(BuildContext context, Customer cust) {
    final number = cust.phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (number.isEmpty || !openLink('tel:$number')) {
      _linkFailed(context, 'Could not start a call to ${cust.phone}.');
    }
  }

  /// Opens a WhatsApp chat with the client from the staff member's own
  /// WhatsApp - unrelated to the salon's automatic messages, and so not
  /// gated on the client's WhatsApp consent.
  void _whatsappClient(BuildContext context, Customer cust) {
    final number = whatsappNumber(cust.phone);
    if (number == null || !openLink('https://wa.me/$number')) {
      _linkFailed(context, '${cust.phone} does not look like a WhatsApp number.');
    }
  }

  void _linkFailed(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppTheme.accentRed, behavior: SnackBarBehavior.floating),
    );
  }

  /// Edit client: the Add client form, filled in (AddCustomerPage with
  /// existing). Name, phone, email, gender, birthday and WhatsApp consent.
  void _openEditClient(BuildContext context, WidgetRef ref, Customer cust) {
    openAppSubPage(
      context,
      title: 'Edit client',
      subtitle: cust.name,
      child: AddCustomerPage(
        branches: ref.read(appDataProvider).valueOrNull?.branches ?? const [],
        existing: cust,
      ),
    );
  }

  // Firestore blocks real customer deletes (see archiveCustomer) - this hides
  // the client everywhere without touching a single bill.
  void _confirmArchiveCustomer(BuildContext context, WidgetRef ref, Customer cust) {
    bool submitting = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.archive,
          iconColor: AppTheme.accentRed,
          iconBackground: AppTheme.accentRedBg,
          title: 'Remove ${cust.name}?',
          subtitle: 'They will no longer appear in the directory, search, or billing.',
          child: const Text(
            'Their past bills and visit history stay exactly as they are - nothing is deleted. '
            'To bring them back, set archived to false on their record in the Firebase Console.',
            style: TextStyle(fontSize: 12.5, color: AppTheme.slateMedium, height: 1.4),
          ),
          actions: AppDialogActions(
            submitLabel: 'Remove',
            submitting: submitting,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () async {
              setDialogState(() => submitting = true);
              try {
                await ref.read(appDataProvider.notifier).archiveCustomer(cust.id);
                if (ctx.mounted) Navigator.pop(ctx);
                // Close the detail page too when the removal happened there.
                if (closesOnRemove && context.mounted && Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('${cust.name} removed from the directory.'), backgroundColor: AppTheme.accentGreen),
                  );
                }
              } catch (e) {
                setDialogState(() => submitting = false);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed),
                  );
                }
              }
            },
          ),
        ),
      ),
    );
  }

  void _showAllBillsDialog(BuildContext context, Customer cust, List<Bill> bills) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          builder: (context, scrollCtrl) {
            return Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${cust.name} — Visit History', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: AppTheme.slateDark)),
                            Text('${bills.length} total visits', style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                          ],
                        ),
                      ),
                      IconButton(icon: const Icon(PhosphorIconsBold.x), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const Divider(height: 24),
                  Expanded(
                    child: bills.isEmpty
                        ? const Center(child: Text('No visits recorded yet.', style: TextStyle(color: AppTheme.slateLight)))
                        : ListView.separated(
                            controller: scrollCtrl,
                            itemCount: bills.length,
                            separatorBuilder: (context, index) => const Divider(color: AppTheme.borderSubtle),
                            itemBuilder: (context, idx) {
                              final bill = bills[idx];
                              final itemNames = bill.items.map((i) => i.serviceName ?? i.productName ?? 'Service').where((s) => s.isNotEmpty).join(' + ');
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(color: AppTheme.primaryLight, borderRadius: BorderRadius.circular(10)),
                                  child: const Icon(PhosphorIconsBold.receipt, color: AppTheme.primaryBlue, size: 18),
                                ),
                                title: Text(_formatShortDate(bill.createdAt), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: AppTheme.slateDark)),
                                subtitle: Text('${bill.invoiceNumber}  ·  ${itemNames.isNotEmpty ? itemNames : 'No services listed'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                                trailing: Text(formatInr(bill.finalAmount), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppTheme.slateDark)),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildCustomerHeroCard(BuildContext context, WidgetRef ref, Customer cust, AppData state) {
    // customerBills is fetched once when the profile opens. A balance
    // collected afterwards (Clear Balance > Collect) patches the bill in
    // `state`, not that copy - so the strip below kept showing the old
    // amount owed until a reload. Prefer the live version of any bill the
    // snapshot also holds.
    final live = {for (final b in [...state.bills, ...state.olderUnpaidBills]) b.id: b};
    final bills = customerBills?.map((b) => live[b.id] ?? b).toList();

    // Calculate dynamic stats
    final unpaid = (bills ?? const <Bill>[]).where((b) => !b.isFullyPaid).toList();
    final outstanding = unpaid.fold<double>(0.0, (acc, b) => acc + b.amountDue);
    final unpaidCount = unpaid.length;
    double totalSpent = cust.totalSpent;
    if (totalSpent <= 0 && bills != null && bills.isNotEmpty) {
      totalSpent = bills.fold<double>(0.0, (acc, b) => acc + b.finalAmount);
    }

    int visits = cust.visitCount;
    if (visits <= 0 && bills != null) {
      visits = bills.length;
    }

    final usual = bills == null ? null : usualStylist(bills, {for (final e in state.employees) e.id: e.name});
    final notes = (cust.notes ?? '').trim();
    final canEdit = ref.watch(authControllerProvider).canBill;
    Widget round(IconData icon, String tip, VoidCallback onTap) => Material(
          color: Colors.white,
          shape: const CircleBorder(side: BorderSide(color: AppTheme.borderSubtle)),
          child: IconButton(
            icon: Icon(icon, size: 17, color: AppTheme.slateDark),
            tooltip: tip,
            onPressed: onTap,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Who: avatar, name, VIP, phone - with Call and WhatsApp beside.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: AppTheme.bgMuted,
              child: Text(
                _initials(cust.name),
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16, color: AppTheme.slateMedium),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cust.name,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppTheme.slateDark, letterSpacing: -0.4),
                  ),
                  if (isVipClient(cust, state.settings)) ...[
                    const SizedBox(height: 4),
                    const DsPill('★ VIP', color: AppTheme.primaryBlue),
                  ],
                  const SizedBox(height: 4),
                  Text(cust.phone, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            round(PhosphorIconsRegular.phone, 'Call', () => _callClient(context, cust)),
            const SizedBox(width: 8),
            round(PhosphorIconsRegular.chatText, 'WhatsApp', () => _whatsappClient(context, cust)),
          ],
        ),
        const SizedBox(height: 16),

        // Visits, spent, owes. Owes opens Clear balance (DuesView for this
        // client) - the one place that records a settlement.
        Row(
          children: [
            Expanded(child: _buildMetricTile(label: 'Visits', value: '$visits')),
            const SizedBox(width: 8),
            Expanded(child: _buildMetricTile(label: 'Spent', value: formatInr(totalSpent))),
            const SizedBox(width: 8),
            Expanded(
              child: _buildMetricTile(
                label: unpaidCount > 1 ? 'Owes · $unpaidCount bills' : 'Owes',
                value: formatInr(outstanding),
                warn: outstanding > 0,
                onTap: outstanding <= 0
                    ? null
                    : () => openAppSubPage(
                          context,
                          title: 'Clear Balance',
                          subtitle: cust.name,
                          child: DuesView(initialQuery: cust.name),
                        ),
              ),
            ),
          ],
        ),

        if (usual != null) ...[
          const SizedBox(height: 12),
          DsCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(color: AppTheme.bgMuted, shape: BoxShape.circle),
                  child: const Icon(PhosphorIconsRegular.scissors, size: 15, color: AppTheme.slateMedium),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('Usually with ${usual.name}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                ),
                Text('${usual.visits} of ${usual.total} visits',
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
              ],
            ),
          ),
        ],

        const SizedBox(height: 12),
        DsCard(
          padding: const EdgeInsets.fromLTRB(16, 6, 6, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Notes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                  ),
                  if (canEdit)
                    TextButton(
                      key: const Key('editClient'),
                      onPressed: () => _openEditClient(context, ref, cust),
                      child: Text(notes.isEmpty ? 'Add' : 'Edit'),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Text(
                  notes.isEmpty ? 'Allergies, colour formula, preferences' : notes,
                  style: TextStyle(fontSize: 13.5, height: 1.4, color: notes.isEmpty ? AppTheme.textMuted : AppTheme.slateDark),
                ),
              ),
              const SizedBox(height: 10),
              // Birthday and WhatsApp consent: what the automatic messages
              // run on, so staff see at a glance whether this client gets them.
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    _detailBit(PhosphorIconsRegular.cake, formatBirthday(cust.birthday) ?? 'No birthday'),
                    _detailBit(PhosphorIconsRegular.whatsappLogo, cust.whatsappOptIn ? 'WhatsApp OK' : 'No WhatsApp consent'),
                    if (cust.createdByName != null || cust.createdAt != null)
                      _detailBit(PhosphorIconsRegular.userPlus, _addedByLine(cust)),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),
        ClientPackageStrip(customer: cust),
        const SizedBox(height: 12),

        DsCard(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Visits', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                  ),
                  TextButton(
                    onPressed: () => _showAllBillsDialog(context, cust, bills ?? []),
                    child: Text(bills == null ? 'All' : '${bills.length} bill${bills.length == 1 ? '' : 's'}'),
                  ),
                ],
              ),
              if (loadingBills)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryBlue)),
                  ),
                )
              else if (bills == null || bills.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(0, 4, 8, 10),
                  child: Text('No visits yet', style: TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                )
              else
                for (final (i, bill) in bills.take(5).indexed) ...[
                  if (i > 0) const Divider(height: 1, color: AppTheme.bgMuted),
                  InkWell(
                    onTap: () => showBillDetailSheet(context, bill: bill, state: state),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 10, 4, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_formatShortDate(bill.createdAt),
                                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                                const SizedBox(height: 2),
                                // Real items only - this used to fall back to a made-up "Haircut & Styling".
                                Text(
                                  _billItems(bill),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 14, color: AppTheme.slateDark),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(formatInr(bill.finalAmount),
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                          const SizedBox(width: 6),
                          const Icon(PhosphorIconsBold.caretRight, size: 13, color: AppTheme.borderStrong),
                        ],
                      ),
                    ),
                  ),
                ],
            ],
          ),
        ),
      ],
    );
  }

  /// "Global colour, Haircut" - real items only, else the invoice number.
  String _billItems(Bill bill) {
    final names = bill.items.map((i) => i.serviceName ?? i.productName ?? '').where((s) => s.isNotEmpty).join(', ');
    return names.isEmpty ? bill.invoiceNumber : names;
  }

  Widget _detailBit(IconData icon, String text) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppTheme.slateLight),
          const SizedBox(width: 5),
          Text(text, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
        ],
      );

  Widget _buildMetricTile({required String label, required String value, bool warn = false, VoidCallback? onTap}) {
    return DsCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: warn ? AppTheme.accentAmber : AppTheme.slateDark,
                  fontFeatures: const [FontFeature.tabularFigures()],
                )),
          ),
        ],
      ),
    );
  }
}

// --- EMPLOYEES TAB ---

class OwnerEmployeesTab extends StatefulWidget {
  final VoidCallback? onOpenNotifications;

  const OwnerEmployeesTab({super.key, this.onOpenNotifications});

  @override
  State<OwnerEmployeesTab> createState() => _OwnerEmployeesTabState();
}

class _OwnerEmployeesTabState extends State<OwnerEmployeesTab> with _EmployeeDetailSections {
  EmployeeProfile? _selectedEmployee;
  final TextEditingController _searchController = TextEditingController();
  String _activeFilter = 'All';
  // null = every branch. Staff are branch-scoped, so the roster needs a way
  // to answer "who works at this branch" - the branch name on each row was
  // the only hint before, with no way to narrow the list down to one.
  String? _branchFilterId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // Staff *are* branch-scoped (unlike customers), so this always asks which
  // branch the new hire works at - it used to hide the picker whenever the
  // salon had a single branch, and with *zero* branches it hid the picker
  // and then rejected the form for having no branch, with no way out of the
  // dialog. Only open branches are assignable.
  void _openAddEmployee(BuildContext context, List<Branch> branches) {
    final assignable = branches.where((b) => b.active).toList();
    // Checked before pushing: with no branch to assign to, the form cannot be
    // completed, so it is better to say why than to open a dead page.
    if (assignable.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(branches.isEmpty
              ? 'Add a branch first - every staff member works at one. See More > Branch Management.'
              : 'Every branch is deactivated. Reactivate one in More > Branch Management before adding staff.'),
          backgroundColor: AppTheme.accentRed,
        ),
      );
      return;
    }

    openAppSubPage(
      context,
      title: 'Add Staff',
      subtitle: 'Create their login and pay terms',
      child: AddEmployeePage(assignableBranches: assignable),
    );
  }

  // Roster rows deliberately carry only the name (plus a presence dot) -
  // everything else about the employee lives on the detail page this pushes.
  Widget _buildRosterNameRow(BuildContext context, AppData state, EmployeeProfile emp, int idx) {
    final now = DateTime.now();
    final today = state.attendance
        .where((a) => a.employeeId == emp.id && a.date != null && _isSameDay(a.date!, now))
        .firstOrNull;
    final status = today?.status ?? '';
    // On a laptop, the person open beside the list is highlighted.
    final open = _twoPane && _selectedEmployee?.id == emp.id;
    final branch = emp.branchName ?? state.branches.where((b) => b.id == emp.branchId).map((b) => b.name).firstOrNull;

    // This month's sales by them, from the loaded bills - only when those
    // reach back to the 1st, or a busy salon's figure would come up short.
    final monthStart = DateTime(now.year, now.month);
    final coversMonth = state.bills.length < 300 ||
        state.bills.any((b) => b.createdAt != null && b.createdAt!.isBefore(monthStart));
    final monthSales = coversMonth
        ? state.bills
            .where((b) => b.createdAt != null && !b.createdAt!.isBefore(monthStart))
            .expand((b) => b.items)
            .where((i) => i.employeeId == emp.id)
            .fold<double>(0, (t, i) => t + i.unitPrice * i.quantity - i.discountAmount)
        : null;

    Widget statusPill(String label, Color bg, Color fg) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
          child: Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg)),
        );

    final pill = !emp.active
        ? statusPill('Removed', const Color(0xFFF1F2F4), AppTheme.slateLight)
        : today?.clockIn != null && today?.clockOut == null
            ? statusPill('In since ${formatClockTime(today!.clockIn!)}', const Color(0xFFE8F7EE), AppTheme.accentGreen)
            : today?.clockOut != null
                ? statusPill('Left ${formatClockTime(today!.clockOut!)}', const Color(0xFFF1F2F4), AppTheme.slateLight)
                : status == 'LATE'
                    ? statusPill('Late', const Color(0xFFFEF3C7), const Color(0xFFB45309))
                    : status == 'ABSENT'
                        ? statusPill('On leave', const Color(0xFFFEF3C7), const Color(0xFFB45309))
                        : status == 'PRESENT'
                            ? statusPill('In today', const Color(0xFFE8F7EE), AppTheme.accentGreen)
                            : statusPill('Not in yet', const Color(0xFFF1F2F4), AppTheme.slateLight);

    final initials = emp.name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();

    return InkWell(
      onTap: () => _openEmployeeDetail(context, emp),
      child: Container(
        color: open ? AppTheme.primaryLight : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heroAvatar('staff-${emp.id}', !_twoPane, Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Color(0xFFF1F2F4), shape: BoxShape.circle),
              child: Text(
                initials.isEmpty ? '?' : initials,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
              ),
            )),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(emp.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                  const SizedBox(height: 2),
                  Text(
                    [if (emp.payMissing) 'Pay not set', emp.roleTitle.isEmpty ? 'Staff' : emp.roleTitle, if (branch != null) branch].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                  ),
                  const SizedBox(height: 7),
                  pill,
                ],
              ),
            ),
            if (monthSales != null) ...[
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatInr(monthSales),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.slateDark,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text('This month', style: TextStyle(fontSize: 11.5, color: AppTheme.slateLight)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _openEmployeeDetail(BuildContext context, EmployeeProfile emp) {
    // Remembered either way, so widening the window lands on the same person.
    setState(() => _selectedEmployee = emp);
    if (_twoPane) return;
    pushAppRoute(
      context,
      OwnerEmployeeDetailPage(employeeId: emp.id),
    );
  }

  // Set by _buildBody: on a laptop a tap shows the person beside the list
  // instead of pushing a page.
  bool _twoPane = false;

  Widget _buildBody(BuildContext context, WidgetRef ref, AppData state, bool isMobile) {
    _twoPane = !isMobile;
    if (isMobile) return _buildMobileStaffView(context, ref, state);
    final selected = _selectedEmployee == null
        ? null
        : state.employees.where((e) => e.id == _selectedEmployee!.id).firstOrNull;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 400, child: _buildMobileStaffView(context, ref, state)),
        const VerticalDivider(width: 1, thickness: 1, color: AppTheme.borderSubtle),
        Expanded(
          child: selected == null
              ? const Center(
                  child: Text('Choose someone to see their work, target and pay',
                      style: TextStyle(fontSize: 14, color: AppTheme.slateLight)),
                )
              : Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: SingleChildScrollView(
                      key: ValueKey('staff-${selected.id}'),
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: _detailSections(context, ref, state, selected),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // LayoutBuilder, not MediaQuery - see the comment in OwnerCustomersTab's
    // build() for why (the sidebar means MediaQuery's width overstates the
    // space this tab actually has).
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 768;
        return Consumer(
          builder: (context, ref, child) {
            final asyncData = ref.watch(appDataProvider);
            return asyncData.when(
              loading: () => const AppLoadingView(shape: SkeletonShape.list),
              error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
              data: (state) {
                final team = state.employees.where((e) => e.active).toList();
                // Late arrivals are in too - same count as the "In today" chip.
                final present = team
                    .where((e) => const {'PRESENT', 'LATE'}.contains(_todayStatus(state, e.id)))
                    .length;
                return Container(
                  color: AppTheme.bgSurface,
                  child: Column(
                    children: [
                      AppPageHeader(
                        title: 'Team',
                        subtitle:
                            '${team.length} staff · $present in today',
                        actions: [
                          // Add, then the bell - Attendance and Payroll were
                          // behind a "Team settings" gear; they're buttons on
                          // the page now (see _buildBody), and discount
                          // requests are in the bell's inbox.
                          AppPageAction(
                            icon: PhosphorIconsBold.plus,
                            label: 'Add',
                            tooltip: 'Add staff',
                            onTap: () => _openAddEmployee(context, state.branches),
                          ),
                          AppPageAction(
                            icon: PhosphorIconsRegular.bell,
                            tooltip: 'Notifications',
                            badgeCount: bellCount(state),
                            onTap: () => widget.onOpenNotifications?.call(),
                          ),
                        ],
                      ),
                      Expanded(child: _buildBody(context, ref, state, isMobile)),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  /// One filter chip. The count rides in a pill inside the chip rather than
  /// in brackets after the label: "All (4)" and "Present (0)" set at the same
  /// weight made the number look like part of the name, and a bare zero read
  /// as if the filter itself were broken.
  Widget _buildFilterChip(String label, String filterKey, {int? count}) {
    final isSelected = _activeFilter == filterKey;
    return InkWell(
      onTap: () => setState(() => _activeFilter = filterKey),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primaryLight : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? const Color(0xFFC3D0E2) : AppTheme.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                color: isSelected ? AppTheme.primaryBlue : AppTheme.slateLight,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 5),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: isSelected ? AppTheme.primaryBlue : AppTheme.textMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Branch scope, as a pill that opens a picker - the same control Home
  /// uses, so "which branch" means and looks the same on both screens.
  Widget _buildBranchSelectorPill(AppData state) {
    final selected = state.branches.where((b) => b.id == _branchFilterId);
    final label = selected.isNotEmpty ? selected.first.name : 'All branches';
    final shown = _branchFilterId == null
        ? state.employees.where((e) => e.active).length
        : state.employees.where((e) => e.active && e.branchId == _branchFilterId).length;

    return InkWell(
      onTap: () => _showBranchPicker(state),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(PhosphorIconsFill.mapPin, size: 14, color: AppTheme.primaryBlue),
            const SizedBox(width: 7),
            // Flexible, because this pill now shares its line with the Add
            // Staff button: a long branch name has to give way rather than
            // overflow the row.
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.slateDark,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$shown staff',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.textMuted,
              ),
            ),
            const SizedBox(width: 5),
            const Icon(PhosphorIconsBold.caretDown, size: 11, color: AppTheme.slateLight),
          ],
        ),
      ),
    );
  }

  void _showBranchPicker(AppData state) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        Widget option(String label, String? branchId, int count) {
          final isSelected = _branchFilterId == branchId;
          return ListTile(
            leading: Icon(
              branchId == null ? PhosphorIconsRegular.buildings : PhosphorIconsRegular.storefront,
              size: 19,
              color: isSelected ? AppTheme.primaryBlue : AppTheme.slateLight,
            ),
            title: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                color: AppTheme.slateDark,
              ),
            ),
            subtitle: Text(
              '$count staff',
              style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
            ),
            trailing: isSelected
                ? const Icon(PhosphorIconsBold.check, size: 17, color: AppTheme.primaryBlue)
                : null,
            onTap: () {
              setState(() => _branchFilterId = branchId);
              Navigator.pop(ctx);
            },
          );
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 20, 20, 4),
                child: Text(
                  'Show staff from',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                ),
              ),
              option('All branches', null, state.employees.where((e) => e.active).length),
              for (final b in state.branches)
                option(b.name, b.id, state.employees.where((e) => e.active && e.branchId == b.id).length),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMobileStaffView(BuildContext context, WidgetRef ref, AppData state) {
    // One pass for all four chip counts - the roster rebuilds on every
    // keystroke in the search box, so a separate .where().length per chip
    // walks the staff list four extra times per character.
    var presentCount = 0;
    var stylistCount = 0;
    var receptionCount = 0;
    // Removed staff (active: false - rules don't allow deleting an
    // employee) only show under the Removed chip, so they can be brought
    // back; every other count and chip is the current team.
    final team = <EmployeeProfile>[];
    final removed = <EmployeeProfile>[];
    for (final e in state.employees) {
      if (!e.active) {
        removed.add(e);
        continue;
      }
      team.add(e);
      if (const {'PRESENT', 'LATE'}.contains(_todayStatus(state, e.id))) presentCount++;
      final role = e.roleTitle.toLowerCase();
      if (role.contains('stylist')) stylistCount++;
      if (role.contains('reception')) receptionCount++;
    }
    // The last removed person was just brought back - don't strand the
    // list on an empty, chip-less filter.
    if (_activeFilter == 'Removed' && removed.isEmpty) _activeFilter = 'All';
    final showingRemoved = _activeFilter == 'Removed';

    final q = _searchController.text.toLowerCase().trim();
    final filteredEmployees = (showingRemoved ? removed : team).where((emp) {
      if (_branchFilterId != null && emp.branchId != _branchFilterId) {
        return false;
      }
      if (q.isNotEmpty && !emp.name.toLowerCase().contains(q) && !emp.roleTitle.toLowerCase().contains(q)) {
        return false;
      }
      if (showingRemoved) return true;
      if (_activeFilter == 'Present') {
        return const {'PRESENT', 'LATE'}.contains(_todayStatus(state, emp.id));
      }
      if (_activeFilter != 'All' && !emp.roleTitle.toLowerCase().contains(_activeFilter.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12 + LiquidNavBar.barInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Branch scope only when there is more than one branch.
          if (state.branches.length > 1) ...[
            _buildBranchSelectorPill(state),
            const SizedBox(height: 12),
          ],
          // Search only earns its row once the team is too long to scan;
          // kept while a search is typed so it can be cleared.
          if (team.length > 6 || q.isNotEmpty) ...[
          TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  decoration: InputDecoration(
                    hintText: 'Search name or role',
                    hintStyle: const TextStyle(fontSize: 13, color: AppTheme.textMuted),
                    prefixIcon: const Icon(PhosphorIconsRegular.magnifyingGlass, size: 18, color: AppTheme.slateLight),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(PhosphorIconsRegular.xCircle, size: 18, color: AppTheme.slateLight),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                      borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5),
                    ),
                  ),
                ),
          const SizedBox(height: 12),
          ],

          // Attendance and Payroll are daily/monthly team jobs, so they're
          // on the page - they used to hide behind a "Team settings" gear.
          Row(
            children: [
              Expanded(
                child: DsCard(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                  onTap: () => openAppSubPage(
                    context,
                    title: 'Attendance',
                    subtitle: "Your shift, and today's roster",
                    child: const OwnerAttendanceTab(),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(PhosphorIconsRegular.qrCode, size: 17, color: AppTheme.slateDark),
                        SizedBox(width: 6),
                        Text('Attendance', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DsCard(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                  onTap: () => openAppSubPage(
                    context,
                    title: 'Payroll',
                    subtitle: 'Salary slips and commission payouts',
                    child: const OwnerPayrollView(),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(PhosphorIconsRegular.money, size: 17, color: AppTheme.slateDark),
                        SizedBox(width: 6),
                        Text('Payroll', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 4. Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                // A chip that would say 0 is left out (unless it's the one
                // selected): "Reception 0" told the owner nothing.
                _buildFilterChip('All', 'All', count: team.length),
                if (presentCount > 0 || _activeFilter == 'Present') ...[
                  const SizedBox(width: 8),
                  _buildFilterChip('In today', 'Present', count: presentCount),
                ],
                if (stylistCount > 0 || _activeFilter == 'Stylist') ...[
                  const SizedBox(width: 8),
                  _buildFilterChip('Stylists', 'Stylist', count: stylistCount),
                ],
                if (receptionCount > 0 || _activeFilter == 'Reception') ...[
                  const SizedBox(width: 8),
                  _buildFilterChip('Reception', 'Reception', count: receptionCount),
                ],
                if (removed.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  _buildFilterChip('Removed', 'Removed', count: removed.length),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Staff list - tapping a row opens the full detail page. (An
          // "All staff · 2 shown" line sat here, repeating the chips.)
          if (showingRemoved)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text('Removed staff - open one to bring them back',
                  style: TextStyle(fontSize: 13, color: AppTheme.slateLight)),
            ),

          if (filteredEmployees.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 24),
              alignment: Alignment.center,
              child: const Text('No one matches this.', style: TextStyle(color: AppTheme.slateLight, fontSize: 13)),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.borderSubtle),
                boxShadow: AppTheme.cardShadow,
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (int idx = 0; idx < filteredEmployees.length; idx++) ...[
                    if (idx > 0)
                      const Divider(height: 1, thickness: 1, color: AppTheme.borderSubtle, indent: 16, endIndent: 16),
                    _buildRosterNameRow(context, state, filteredEmployees[idx], idx),
                  ],
                ],
              ),
            ),

          const SizedBox(height: 88), // clearance for floating navbar

        ],
      ),
    );
  }

}

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

// Full-screen detail view for one staff member, pushed from the roster list.
// Keyed by id rather than by the EmployeeProfile object so an edit made from
// this page (or by anyone else) re-resolves against the live AppData snapshot
// instead of rendering a stale copy.
class OwnerEmployeeDetailPage extends StatefulWidget {
  final String employeeId;

  const OwnerEmployeeDetailPage({super.key, required this.employeeId});

  @override
  State<OwnerEmployeeDetailPage> createState() => _OwnerEmployeeDetailPageState();
}

class _OwnerEmployeeDetailPageState extends State<OwnerEmployeeDetailPage> with _EmployeeDetailSections {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bgSurface,
      body: Consumer(
        builder: (context, ref, child) {
          final asyncData = ref.watch(appDataProvider);
          return asyncData.when(
            loading: () => const AppLoadingView(shape: SkeletonShape.detail),
            error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
            data: (state) {
              final matches = state.employees.where((e) => e.id == widget.employeeId);
              if (matches.isEmpty) {
                return _buildMissing(context);
              }
              final emp = matches.first;

              return SafeArea(
                child: Column(
                  children: [
                    _buildHeader(context, ref, state, emp),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: _detailSections(context, ref, state, emp),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  // The employee can disappear while this page is open (another owner
  // deletes them, or the snapshot reloads without them) - show that plainly
  // rather than popping the user out from under their own scroll position.
  Widget _buildMissing(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: IconButton(
                icon: const Icon(PhosphorIconsRegular.arrowLeft, size: 20, color: AppTheme.slateDark),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
          const Expanded(
            child: Center(
              child: Text(
                'This staff member is no longer on the roster.',
                style: TextStyle(color: AppTheme.slateLight, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, WidgetRef ref, AppData state, EmployeeProfile emp) {
    Widget circleBtn(IconData icon, String tip, VoidCallback onTap) => Tooltip(
          message: tip,
          child: Material(
            color: Colors.white,
            shape: const CircleBorder(side: BorderSide(color: AppTheme.borderSubtle)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(icon, size: 18, color: AppTheme.slateDark),
              ),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          circleBtn(PhosphorIconsRegular.arrowLeft, 'Back to team', () => Navigator.of(context).pop()),
          const Spacer(),
          if (emp.phone.isNotEmpty) ...[
          circleBtn(PhosphorIconsRegular.phone, 'Call', () {
            final number = emp.phone.replaceAll(RegExp(r'[^\d+]'), '');
            if (number.isEmpty || !openLink('tel:$number')) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Could not start a call to ${emp.phone}.'), backgroundColor: AppTheme.accentRed),
              );
            }
          }),
          const SizedBox(width: 8),
          circleBtn(PhosphorIconsRegular.chatText, 'Message on WhatsApp', () {
            final number = whatsappNumber(emp.phone);
            if (number == null || !openLink('https://wa.me/$number')) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Could not open WhatsApp for ${emp.name}.'), backgroundColor: AppTheme.accentRed),
              );
            }
          }),
          ],
        ],
      ),
    );
  }
}

// Every section of an employee's detail view. Shared by the desktop
// master-detail layout in OwnerEmployeesTab and by the pushed
// OwnerEmployeeDetailPage the mobile roster navigates to, so both render
// the same cards from the same code.
mixin _EmployeeDetailSections<T extends StatefulWidget> on State<T> {
  /// Everything about one person, in order - matches Staff Detail design.
  List<Widget> _detailSections(BuildContext context, WidgetRef ref, AppData state, EmployeeProfile emp) {
    final monthName = _monthNames[DateTime.now().month - 1];
    return [
      _buildSelectedStaffCard(context, ref, state, emp),
      const SizedBox(height: 16),
      _buildMetricsGrid(context, ref, state, emp),
      const SizedBox(height: 14),
      _buildPayCard(context, ref, state, emp),
      const SizedBox(height: 14),
      if (emp.role == 'EMPLOYEE') ...[
        StylistWorkRow(employee: emp, state: state, owner: true),
        const SizedBox(height: 14),
        StaffAdvancesCard(employee: emp),
        const SizedBox(height: 14),
      ],
      _buildAttendanceDots(context, state, emp),
      const SizedBox(height: 14),
      _buildSalesTargetCard(context, ref, state, emp, monthName),
      const SizedBox(height: 14),
      _buildRoleCard(emp),
      const SizedBox(height: 18),
      _buildRemoveFromTeamButton(context, ref, emp),
    ];
  }

  String _todayStatus(AppData state, String employeeId) {
    final today = DateTime.now();
    final match = state.attendance.where((a) => a.employeeId == employeeId && a.date != null && _isSameDay(a.date!, today));
    // '' = no record today: not in yet, which is not the same as marked ABSENT.
    return match.isEmpty ? '' : match.first.status;
  }


  void _showResetPasswordDialog(BuildContext context, WidgetRef ref, EmployeeProfile emp) {
    // Firebase's client SDK can't set another user's password directly (no
    // Admin SDK, no server) - the owner can only trigger Firebase's own
    // reset-link email. See salon_auth.dart's sendPasswordResetEmail and
    // app_data_provider.dart's resetEmployeePassword.
    bool submitting = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.lockKey,
          title: 'Reset Password',
          child: Text(
            "This sends a password reset link to ${emp.email}. ${emp.name} will follow it to choose a new password themselves.",
            style: const TextStyle(fontSize: 14, color: AppTheme.slateMedium, height: 1.4),
          ),
          actions: AppDialogActions(
            submitLabel: 'Send Reset Email',
            submitting: submitting,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () async {
              setDialogState(() => submitting = true);
              try {
                await ref.read(appDataProvider.notifier).resetEmployeePassword(emp.id);
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Password reset email sent to ${emp.email}.'), backgroundColor: AppTheme.accentGreen),
                  );
                }
              } catch (e) {
                setDialogState(() => submitting = false);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed));
                }
              }
            },
          ),
        ),
      ),
    );
  }

  void _showEditEmployeeDialog(BuildContext context, WidgetRef ref, EmployeeProfile emp, List<Branch> branches) {
    final nameController = TextEditingController(text: emp.name);
    final phoneController = TextEditingController(text: emp.phone);
    final roleController = TextEditingController(text: emp.roleTitle);
    final salaryController = TextEditingController(text: emp.payMissing ? '' : emp.baseSalary.toStringAsFixed(0));
    final serviceCommController = TextEditingController(text: emp.payMissing ? '' : emp.serviceCommissionPct.toStringAsFixed(0));
    final productCommController = TextEditingController(text: emp.payMissing ? '' : emp.productCommissionPct.toStringAsFixed(0));
    // Email isn't editable here - it's also the Firebase Auth login
    // identity, and there's no Admin SDK to rename that account to match
    // (same no-server constraint as resetEmployeePassword above).
    String? branchId = emp.branchId.isEmpty ? null : emp.branchId;
    // Only open branches are assignable, but the branch they're already on
    // stays listed even if it was deactivated - otherwise the dropdown would
    // show a blank value and any save would silently move them elsewhere.
    final assignable = [
      ...branches.where((b) => b.active),
      ...branches.where((b) => !b.active && b.id == emp.branchId),
    ];
    bool active = emp.active;
    // Firestore rules gate almost every write/read on isActiveEmployee()
    // (via myProfile().active) - if the owner flipped this off on their own
    // record, isOwner() would also go false on their next request, and only
    // an owner can flip it back. There's no server to catch that mistake
    // for them, so the toggle is disabled entirely on your own profile.
    final isSelf = ref.read(authControllerProvider).userId == emp.id;

    bool submitting = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.pencilSimple,
          title: 'Edit ${emp.name}',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, controller: nameController, decoration: appDialogFieldDecoration(label: 'Full Name *', icon: PhosphorIconsRegular.user)),
              const SizedBox(height: 12),
              TextField(controller: phoneController, keyboardType: TextInputType.phone, decoration: appDialogFieldDecoration(label: 'Phone Number', icon: PhosphorIconsRegular.phone)),
              const SizedBox(height: 12),
              TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, controller: roleController, decoration: appDialogFieldDecoration(label: 'Stylist Role', icon: PhosphorIconsRegular.scissors)),
              const SizedBox(height: 12),
              if (assignable.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppSelectField<String>(
                    label: 'Branch *',
                    sheetTitle: 'Select branch',
                    sheetSubtitle: 'Primary branch for ${emp.name}',
                    icon: PhosphorIconsRegular.storefront,
                    value: branchId,
                    options: [
                      for (final b in assignable)
                        AppChoiceOption<String>(
                          value: b.id,
                          label: b.name,
                          subtitle: b.active ? b.address : 'Deactivated',
                          icon: PhosphorIconsRegular.storefront,
                        ),
                    ],
                    onChanged: (val) => setDialogState(() => branchId = val),
                  ),
                ),
              TextField(controller: salaryController, keyboardType: TextInputType.number, decoration: appDialogFieldDecoration(label: 'Base salary (₹ per month)', icon: PhosphorIconsRegular.wallet)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: TextField(controller: serviceCommController, keyboardType: TextInputType.number, decoration: appDialogFieldDecoration(label: 'Service Comm. (%)', icon: PhosphorIconsRegular.percent))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: productCommController, keyboardType: TextInputType.number, decoration: appDialogFieldDecoration(label: 'Product Comm. (%)', icon: PhosphorIconsRegular.percent))),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                decoration: BoxDecoration(color: AppTheme.bgSubtle, borderRadius: BorderRadius.circular(12)),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    isSelf ? "You can't deactivate your own account here - ask another owner, or use the Firebase Console." : 'Deactivated staff can no longer sign in or be billed against.',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: active,
                  onChanged: isSelf ? null : (val) => setDialogState(() => active = val),
                ),
              ),
              if (emp.email.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showResetPasswordDialog(context, ref, emp);
                    },
                    child: const Text('Send password reset email'),
                  ),
                ),
              ],
            ],
          ),
          actions: AppDialogActions(
            submitLabel: 'Save Changes',
            submitting: submitting,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () async {
              final name = nameController.text.trim();
              final phone = phoneController.text.trim();
              if (name.isEmpty || branchId == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Name and branch are required.'), backgroundColor: AppTheme.accentRed),
                );
                return;
              }
              if (emp.payMissing &&
                  [salaryController, serviceCommController, productCommController].any((c) => double.tryParse(c.text) == null)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enter their salary and both commissions (0 is fine).'), backgroundColor: AppTheme.accentRed),
                );
                return;
              }
              final salary = double.tryParse(salaryController.text) ?? emp.baseSalary;
              final serviceComm = double.tryParse(serviceCommController.text) ?? emp.serviceCommissionPct;
              final productComm = double.tryParse(productCommController.text) ?? emp.productCommissionPct;

              setDialogState(() => submitting = true);
              try {
                await ref.read(appDataProvider.notifier).updateEmployee(emp.id, {
                  'name': name,
                  'phone': phone,
                  'roleTitle': roleController.text.trim(),
                  'baseSalary': salary,
                  'serviceCommissionPct': serviceComm,
                  'productCommissionPct': productComm,
                  'branchId': branchId,
                  'active': active,
                });
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('$name updated.'), backgroundColor: AppTheme.accentGreen),
                  );
                }
              } catch (e) {
                setDialogState(() => submitting = false);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed));
                }
              }
            },
          ),
        ),
      ),
    );
  }

  /// "Remove from team", or "Bring back" for someone already removed.
  /// Nothing on the owner's own profile - updateEmployee and the rules both
  /// refuse deactivating yourself (it would lock the salon out).
  Widget _buildRemoveFromTeamButton(BuildContext context, WidgetRef ref, EmployeeProfile emp) {
    if (ref.read(authControllerProvider).userId == emp.id) return const SizedBox.shrink();
    final removing = emp.active;
    return Center(
      child: TextButton(
        key: const Key('removeFromTeam'),
        onPressed: () => _confirmRemoveFromTeam(context, ref, emp),
        style: TextButton.styleFrom(
          foregroundColor: removing ? AppTheme.accentRed : AppTheme.primaryBlue,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        ),
        child: Text(
          removing ? 'Remove from team' : 'Bring back to team',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }

  // Firestore blocks deleting an employee (firestore.rules) - their bills,
  // commissions, attendance and slips all point at employees/{uid}. Removing
  // sets active: false instead: they can't sign in (auth_provider.dart) and
  // drop out of the Team list and billing, and everything they did stays.
  void _confirmRemoveFromTeam(BuildContext context, WidgetRef ref, EmployeeProfile emp) {
    final removing = emp.active;
    bool submitting = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: removing ? PhosphorIconsRegular.userMinus : PhosphorIconsRegular.arrowCounterClockwise,
          iconColor: removing ? AppTheme.accentRed : null,
          iconBackground: removing ? AppTheme.accentRedBg : null,
          title: removing ? 'Remove ${emp.name}?' : 'Bring back ${emp.name}?',
          subtitle: removing
              ? 'They will no longer be able to sign in, and won\'t appear in the team or billing.'
              : 'They can sign in again with their old email and password.',
          child: Text(
            removing
                ? 'Their past bills, commissions, attendance and salary slips stay exactly as they are. '
                    'You can bring them back any time from Team > Removed.'
                : 'They go back on the team list and can be picked in billing again.',
            style: const TextStyle(fontSize: 12.5, color: AppTheme.slateMedium, height: 1.4),
          ),
          actions: AppDialogActions(
            submitLabel: removing ? 'Remove' : 'Bring back',
            submitting: submitting,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () async {
              setDialogState(() => submitting = true);
              try {
                await ref.read(appDataProvider.notifier).updateEmployee(emp.id, {'active': !removing});
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(removing ? '${emp.name} removed from the team.' : '${emp.name} is back on the team.'),
                      backgroundColor: AppTheme.accentGreen,
                    ),
                  );
                }
              } catch (e) {
                setDialogState(() => submitting = false);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed),
                  );
                }
              }
            },
          ),
        ),
      ),
    );
  }

  /// A date as a tappable field rather than a button: the label sits above
  /// the value instead of sharing a line with it, so neither is ever the one
  /// that gets truncated on a narrow screen.
  Widget _dateField({
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.borderStrong),
        ),
        child: Row(
          children: [
            const Icon(PhosphorIconsRegular.calendarBlank, size: 16, color: AppTheme.slateLight),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    value,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSetSalesTargetDialog(BuildContext context, WidgetRef ref, EmployeeProfile emp) {
    String type = 'SERVICE_VOLUME';
    final targetValueController = TextEditingController();
    DateTime startDate = DateTime.now();
    DateTime endDate = DateTime.now().add(const Duration(days: 30));

    bool submitting = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.target,
          title: 'Set Sales Target',
          subtitle: 'For ${emp.name}',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 44,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F2F4),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    for (final (val, label) in const [
                      ('SERVICE_VOLUME', 'Service Revenue (₹)'),
                      ('PRODUCT_SALES_COUNT', 'Product Units'),
                    ])
                      Expanded(
                        child: Material(
                          color: type == val ? Colors.white : Colors.transparent,
                          elevation: type == val ? 0.5 : 0,
                          shadowColor: Colors.black26,
                          borderRadius: BorderRadius.circular(9),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(9),
                            onTap: () => setDialogState(() => type = val),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: type == val ? FontWeight.w600 : FontWeight.w500,
                                      color: type == val ? AppTheme.slateDark : AppTheme.slateLight,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: targetValueController,
                keyboardType: TextInputType.number,
                decoration: appDialogFieldDecoration(label: type == 'SERVICE_VOLUME' ? 'Target Revenue (₹) *' : 'Target Units *', icon: PhosphorIconsRegular.trendUp),
              ),
              const SizedBox(height: 12),
              // Two date fields, laid out by how much room there actually is.
              // Side-by-side OutlinedButtons reading "Start: 30 Sep 2026"
              // wrapped onto two lines inside the button on a phone, which is
              // what made this dialog look broken; below 320 logical pixels
              // of dialog width they stack instead.
              LayoutBuilder(
                builder: (context, constraints) {
                  final startField = _dateField(
                    label: 'Start',
                    value: _formatDate(startDate),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: startDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (picked == null) return;
                      setDialogState(() {
                        startDate = picked;
                        // Keeps the range valid without a second error
                        // message: moving the start past the end drags the
                        // end along rather than leaving an impossible window.
                        if (!endDate.isAfter(startDate)) {
                          endDate = startDate.add(const Duration(days: 30));
                        }
                      });
                    },
                  );
                  final endField = _dateField(
                    label: 'End',
                    value: _formatDate(endDate),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: endDate.isAfter(startDate) ? endDate : startDate,
                        firstDate: startDate,
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) setDialogState(() => endDate = picked);
                    },
                  );

                  if (constraints.maxWidth < 320) {
                    return Column(
                      children: [
                        startField,
                        const SizedBox(height: 10),
                        endField,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: startField),
                      const SizedBox(width: 10),
                      Expanded(child: endField),
                    ],
                  );
                },
              ),
            ],
          ),
          actions: AppDialogActions(
            submitLabel: 'Set Target',
            submitting: submitting,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () async {
              final targetValue = double.tryParse(targetValueController.text);
              if (targetValue == null || targetValue <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enter a valid target value.'), backgroundColor: AppTheme.accentRed),
                );
                return;
              }
              setDialogState(() => submitting = true);
              try {
                await ref.read(appDataProvider.notifier).addSalesTarget(
                      employeeId: emp.id,
                      type: type,
                      targetValue: targetValue,
                      startDate: startDate.toIso8601String(),
                      endDate: endDate.toIso8601String(),
                    );
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Target set for ${emp.name}.'), backgroundColor: AppTheme.accentGreen),
                  );
                }
              } catch (e) {
                setDialogState(() => submitting = false);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed));
                }
              }
            },
          ),
        ),
      ),
    );
  }


  Widget _buildSelectedStaffCard(BuildContext context, WidgetRef ref, AppData state, EmployeeProfile emp) {
    final branch = emp.branchName ?? (emp.roleTitle == 'Owner' ? 'All branches' : null);
    final parts = emp.name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.isEmpty ? '?' : parts.take(2).map((p) => p[0].toUpperCase()).join();
    return Row(
      children: [
        _heroAvatar('staff-${emp.id}', this is _OwnerEmployeeDetailPageState, CircleAvatar(
          radius: 27,
          backgroundColor: const Color(0xFFF1F2F4),
          child: Text(
            initials,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
          ),
        )),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                emp.name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppTheme.slateDark, letterSpacing: -0.4),
              ),
              const SizedBox(height: 2),
              Text(
                [emp.roleTitle.isEmpty ? 'Stylist' : emp.roleTitle, if (branch != null) branch].join(' · '),
                style: const TextStyle(fontSize: 13.5, color: AppTheme.slateLight),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cardTitle(String title, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark))),
            if (trailing != null) trailing,
          ],
        ),
      );

  Widget _valueRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13.5, color: AppTheme.slateLight))),
            Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.slateDark,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );

  Widget _buildPayCard(BuildContext context, WidgetRef ref, AppData state, EmployeeProfile emp) {
    return DsCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle(
            'Pay',
            trailing: GestureDetector(
              onTap: () => _showEditEmployeeDialog(context, ref, emp, state.branches),
              child: Text(emp.payMissing ? 'Set pay' : 'Edit', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.slateMedium)),
            ),
          ),
          if (emp.payMissing)
            const Padding(
              padding: EdgeInsets.only(bottom: 4),
              child: Text('Added by the front desk. Their front-desk bills count in your figures once you set this.',
                  style: TextStyle(fontSize: 13, color: AppTheme.accentAmber)),
            ),
          _valueRow('Base salary', emp.payMissing ? 'Not set' : formatInr(emp.baseSalary)),
          const Divider(height: 1, color: AppTheme.borderSubtle),
          _valueRow('Service commission', emp.payMissing ? 'Not set' : '${emp.serviceCommissionPct.toInt()}%'),
          const Divider(height: 1, color: AppTheme.borderSubtle),
          _valueRow('Product commission', emp.payMissing ? 'Not set' : '${emp.productCommissionPct.toInt()}%'),
        ],
      ),
    );
  }

  /// 7-column attendance dot grid for this month: On time, Late, Off / leave.
  Widget _buildAttendanceDots(BuildContext context, AppData state, EmployeeProfile emp) {
    final now = DateTime.now();
    final totalDays = DateTime(now.year, now.month + 1, 0).day;
    final rows = (totalDays / 7).ceil();
    final byDay = {
      for (final a in state.attendance)
        if (a.employeeId == emp.id && a.date != null && a.date!.year == now.year && a.date!.month == now.month)
          a.date!.day: a.status,
    };
    const green = Color(0xFF16794B);
    const orange = Color(0xFFC2590C);
    const grey = Color(0xFFE5E7EB);
    Color colorFor(String? s) => switch (s) {
          'PRESENT' => green,
          'LATE' => orange,
          _ => grey,
        };
    Widget legend(Color c, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
        ]);

    return DsCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _showScheduleSheet(context, emp, state),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _cardTitle('Attendance this month'),
              const SizedBox(height: 2),
              for (var r = 0; r < rows; r++) ...[
                if (r > 0) const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var c = 0; c < 7; c++)
                      Builder(builder: (_) {
                        final day = r * 7 + c + 1;
                        if (day > totalDays) return const SizedBox(width: 11, height: 11);
                        return Tooltip(
                          message: '$day ${_monthNames[now.month - 1]}',
                          child: Container(
                            width: 11,
                            height: 11,
                            decoration: BoxDecoration(color: colorFor(byDay[day]), shape: BoxShape.circle),
                          ),
                        );
                      }),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Wrap(spacing: 14, runSpacing: 6, children: [
                legend(green, 'On time'),
                legend(orange, 'Late'),
                legend(grey, 'Off / leave'),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoleCard(EmployeeProfile emp) {
    return DsCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle('Role & branch'),
          _valueRow('Role', emp.roleTitle.isEmpty ? 'Stylist' : emp.roleTitle),
          const Divider(height: 1, color: AppTheme.borderSubtle),
          _valueRow('Branch', emp.branchName ?? (emp.roleTitle == 'Owner' ? 'All branches' : 'None')),
        ],
      ),
    );
  }

  Widget _buildSalesTargetCard(BuildContext context, WidgetRef ref, AppData state, EmployeeProfile emp, String monthName) {
    final activeTargets = state.salesTargets.where((t) => t.employeeId == emp.id && t.status == 'ACTIVE').toList();
    final target = activeTargets.isNotEmpty ? activeTargets.first : null;

    if (target == null) {
      return DsCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Sales target', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                  const SizedBox(height: 3),
                  Text('No active sales target for $monthName', style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
                ],
              ),
            ),
            TextButton(
              onPressed: () => _showSetSalesTargetDialog(context, ref, emp),
              child: const Text('Set target'),
            ),
          ],
        ),
      );
    }

    final targetAchieved = target.progressValue;
    final targetGoal = target.targetValue > 0 ? target.targetValue : 1.0;
    final targetPct = target.progressFraction;

    return DsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Sales target', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              ),
              Text(
                '${(targetPct * 100).round()}%',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primaryBlue,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: targetPct.clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: const Color(0xFFE5E7EB),
              valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primaryBlue),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${formatInr(targetAchieved)} of ${formatInr(targetGoal)} this month',
            style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricsGrid(BuildContext context, WidgetRef ref, AppData state, EmployeeProfile emp) {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month);
    final daysIn = state.attendance
        .where((a) =>
            a.employeeId == emp.id &&
            a.date != null &&
            !a.date!.isBefore(monthStart) &&
            (a.status == 'PRESENT' || a.status == 'LATE'))
        .length;
    final covers = state.bills.length < 300 || state.bills.any((b) => b.createdAt != null && b.createdAt!.isBefore(monthStart));
    final lines = state.bills
        .where((b) => b.createdAt != null && !b.createdAt!.isBefore(monthStart))
        .expand((b) => b.items)
        .where((i) => i.employeeId == emp.id);
    final sales = lines.fold<double>(0, (t, i) => t + i.unitPrice * i.quantity - i.discountAmount);
    final commission = lines.fold<double>(0, (t, i) => t + i.calculatedCommission);

    Widget tile(String label, String value) => Expanded(
          child: DsCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.slateDark,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
    return Row(
      children: [
        tile('Sales', covers ? formatInr(sales) : '-'),
        const SizedBox(width: 8),
        tile('Commission', covers ? formatInr(commission) : '-'),
        const SizedBox(width: 8),
        tile('Days in', '$daysIn/${now.day}'),
      ],
    );
  }

  void _showScheduleSheet(BuildContext context, EmployeeProfile emp, AppData state) {
    final recentAttendance = state.attendance.where((a) => a.employeeId == emp.id && a.date != null).toList()
      ..sort(compareAttendanceNewestFirst);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppTheme.borderSubtle,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '${emp.name}\'s Schedule & Attendance',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.slateDark,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Most recent days, newest first',
                  style: TextStyle(fontSize: 12, color: AppTheme.slateLight),
                ),
                const SizedBox(height: 14),
                if (recentAttendance.isEmpty)
                  const Center(child: NoRecentAttendance())
                else
                  SizedBox(
                    height: 240,
                    child: ListView.separated(
                      itemCount: recentAttendance.length > 8 ? 8 : recentAttendance.length,
                      separatorBuilder: (_, __) => const Divider(height: 1, color: AppTheme.bgMuted),
                      itemBuilder: (context, idx) {
                        final rec = recentAttendance[idx];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(_formatDate(rec.date), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                          // The day's real clock times. This used to read
                          // "Shift: Morning & Evening" on every row whatever
                          // had happened.
                          subtitle: Text(
                            punchTimesLabel(rec) ?? 'Marked on the roster',
                            style: TextStyle(
                              fontSize: 12,
                              color: (punchTimesLabel(rec) ?? '').endsWith('no clock-out')
                                  ? const Color(0xFFD97706)
                                  : AppTheme.slateLight,
                            ),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: rec.status == 'PRESENT'
                                  ? const Color(0xFFECFDF5)
                                  : rec.status == 'LATE'
                                      ? const Color(0xFFFEF3C7)
                                      : AppTheme.bgMuted,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              attendanceStatusLabel(rec.status),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: rec.status == 'PRESENT'
                                    ? const Color(0xFF059669)
                                    : rec.status == 'LATE'
                                        ? const Color(0xFFD97706)
                                        : AppTheme.slateLight,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

}

// --- ATTENDANCE TAB ---



/// The day from [d] and the time from [clockIn]. A record's `date` is always
/// stored as local midnight, so formatting its time - as this used to - put
/// "12:00 AM In" on every row. A day marked on the roster with no punch has
/// no clock-in time at all, and shows none.
String _formatRosterDate(DateTime? d, DateTime? clockIn) {
  if (d == null) return '-';
  final now = DateTime.now();
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String timeStr = '';
  if (clockIn != null) {
    final hour = clockIn.hour > 12 ? clockIn.hour - 12 : (clockIn.hour == 0 ? 12 : clockIn.hour);
    final minute = clockIn.minute.toString().padLeft(2, '0');
    final period = clockIn.hour >= 12 ? 'PM' : 'AM';
    timeStr = ' • $hour:$minute $period In';
  }

  if (now.year == d.year && now.month == d.month && now.day == d.day) {
    return 'Today, ${d.day} ${months[d.month - 1]}$timeStr';
  }
  final yesterday = now.subtract(const Duration(days: 1));
  if (yesterday.year == d.year && yesterday.month == d.month && yesterday.day == d.day) {
    return 'Yesterday, ${d.day} ${months[d.month - 1]}$timeStr';
  }
  return '${d.day} ${months[d.month - 1]} ${d.year}$timeStr';
}

class OwnerAttendanceTab extends StatefulWidget {
  final VoidCallback? onOpenNotifications;

  const OwnerAttendanceTab({super.key, this.onOpenNotifications});

  @override
  State<OwnerAttendanceTab> createState() => _OwnerAttendanceTabState();
}

class _OwnerAttendanceTabState extends State<OwnerAttendanceTab> {
  // Unsaved edits only - the letters the owner has tapped but not yet
  // confirmed. Cleared per employee the moment that row is written, so
  // AppData goes back to being the only thing this screen reads from.
  //
  // It used to be a plain local mirror that was never cleared, which made it
  // win over the provider forever: once a row had been tapped, a later
  // clock-in (or a refresh, or the same staff member being marked from
  // another device) patched AppData.attendance correctly and this screen
  // carried on showing the stale letter. A failed save was worse - the
  // roster kept rendering every edit as though it had been written.
  final Map<String, String> _pendingRosterEdits = {};
  bool _submittingRoster = false;
  // Separate from _submittingRoster: punching your own shift and confirming
  // everyone's roster are different writes, and one being in flight should
  // not grey out the other.
  bool _submittingOwnPunch = false;

  /// The owner's own current shift - still open (even since yesterday
  /// evening), else today's record - or null if they have not punched.
  ///
  /// An owner is an employees/{uid} document like anyone else, so this is the
  /// same lookup a stylist's clock card does (attendance_shift.dart).
  AttendanceRecord? _ownRecordToday(AppData state, String? userId, DateTime now) {
    if (userId == null) return null;
    return currentShiftRecord(state.attendance, userId, now);
  }

  Future<void> _punch(WidgetRef ref, {required bool out}) async {
    setState(() => _submittingOwnPunch = true);
    try {
      final notifier = ref.read(appDataProvider.notifier);
      if (out) {
        await notifier.clockOut();
      } else {
        await notifier.clockIn();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(out ? 'Clocked out.' : 'Clocked in.'),
          backgroundColor: AppTheme.accentGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed),
      );
    } finally {
      if (mounted) setState(() => _submittingOwnPunch = false);
    }
  }

  String _statusFor(AppData state, String employeeId) {
    // An unsaved edit shows through, because that's what the owner is
    // looking at while they work; anything already saved reads from AppData.
    final pending = _pendingRosterEdits[employeeId];
    if (pending != null) return pending;
    final today = DateTime.now();
    final match = state.attendance.where((a) => a.employeeId == employeeId && a.date != null && _isSameDay(a.date!, today));
    // '' = not marked yet. This used to read as ABSENT, so every unmarked
    // row showed a red "Absent" and confirming the roster wrote it - the
    // owner could mark the whole team absent at 9am with one tap.
    return match.isEmpty ? '' : match.first.status;
  }

  /// Writes today's roster, then drops the draft for every row that landed.
  ///
  /// Each row is its own doc ("{employeeId}_{date}"), so they're independent:
  /// one failing shouldn't abandon the rest, and the ones that succeeded
  /// shouldn't stay queued as unsaved edits. Issued together rather than in
  /// sequence - this used to await one write per employee back to back, so a
  /// 15-person salon paid 15 serial round trips (and 15 full rebuilds, one
  /// per _patchAttendance) before the button released.
  Future<void> _confirmRoster(WidgetRef ref, AppData state) async {
    final dateStr = DateTime.now().toIso8601String().split('T').first;
    // Read the statuses before any await, so what gets written is what was
    // on screen when the button was tapped.
    // Only the rows the owner actually set on this screen - nobody is marked
    // anything they weren't explicitly given.
    final roster = Map<String, String>.of(_pendingRosterEdits);
    if (roster.isEmpty) return;
    final notifier = ref.read(appDataProvider.notifier);

    setState(() => _submittingRoster = true);

    final failures = <String, Object>{};
    await Future.wait(roster.entries.map((entry) async {
      try {
        await notifier.markAttendance(employeeId: entry.key, date: dateStr, status: entry.value);
      } catch (e) {
        failures[entry.key] = e;
      }
    }));

    if (!mounted) return;
    setState(() {
      _submittingRoster = false;
      // Everything that saved is in AppData now, so its draft goes away and
      // _statusFor reads the real record again. Rows that failed stay queued
      // so the owner still sees what they entered and can retry it.
      _pendingRosterEdits.removeWhere(
        (empId, _) => roster.containsKey(empId) && !failures.containsKey(empId),
      );
    });

    final messenger = ScaffoldMessenger.of(context);
    if (failures.isEmpty) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Attendance saved'),
        backgroundColor: Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }
    // Named, not counted: "3 rows failed" with no idea which three is not
    // something the owner can act on.
    final names = failures.keys.map((id) => state.employeeById(id)?.name ?? 'Unknown').join(', ');
    messenger.showSnackBar(SnackBar(
      content: Text('Could not save $names: ${failures.values.first}'),
      backgroundColor: const Color(0xFFEF4444),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 5),
    ));
  }

  void _showAllHistoryModal(BuildContext context, List<AttendanceRecord> records, AppData state) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.75,
          maxChildSize: 0.95,
          minChildSize: 0.5,
          expand: false,
          builder: (context, scrollCtrl) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppTheme.borderSubtle, borderRadius: BorderRadius.circular(2))),
                  ),
                  const SizedBox(height: 16),
                  const Text('Attendance History Log', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                  const SizedBox(height: 12),
                  Expanded(
                    // Read live rather than from the list handed in, so
                    // "Load older days" at the bottom grows this sheet.
                    child: Consumer(
                      builder: (context, ref, _) {
                        final live = ref.watch(appDataProvider).valueOrNull ?? state;
                        final all = [...live.attendance]..sort(compareAttendanceNewestFirst);
                        if (all.isEmpty) {
                          return const Center(child: NoRecentAttendance());
                        }
                        return ListView.separated(
                          controller: scrollCtrl,
                          itemCount: all.length + 1,
                          separatorBuilder: (context, index) => const Divider(color: AppTheme.bgMuted),
                          itemBuilder: (context, idx) {
                            if (idx == all.length) return const LoadOlderAttendance();
                            final rec = all[idx];
                            final emp = live.employeeById(rec.employeeId);
                            return _buildLogTile(rec, emp, branches: live.branches);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildLogTile(AttendanceRecord rec, EmployeeProfile? emp, {List<Branch> branches = const []}) {
    Color dotColor = const Color(0xFF10B981);
    Color badgeBg = const Color(0xFFECFDF5);
    Color badgeFg = const Color(0xFF059669);

    if (rec.status == 'LATE') {
      dotColor = const Color(0xFFF59E0B);
      badgeBg = const Color(0xFFFFFBEB);
      badgeFg = const Color(0xFFD97706);
    } else if (rec.status == 'ABSENT') {
      dotColor = const Color(0xFFEF4444);
      badgeBg = const Color(0xFFFEF2F2);
      badgeFg = const Color(0xFFDC2626);
    } else if (rec.status == 'LEAVE') {
      dotColor = const Color(0xFFF97316);
      badgeBg = const Color(0xFFFFFBEB);
      badgeFg = const Color(0xFFEA580C);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: dotColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  emp?.name ?? 'Staff Member',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: AppTheme.slateDark),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    // Flexible, not a bare Text: "Yesterday, 26 Sep - 10:05
                    // AM In" plus the chip overruns the row on a phone.
                    Flexible(
                      child: Text(
                        _formatRosterDate(rec.date, null),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                      ),
                    ),
                    // A day nobody has vouched for. Staff punch for
                    // themselves, so an unconfirmed row is a claim, not a
                    // fact - and payroll will not deduct for an unconfirmed
                    // LATE. Saying so here is the whole point: confirmation
                    // that is invisible never gets done.
                    if (!rec.confirmed) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppTheme.bgMuted,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'Unconfirmed',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.slateLight,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                // In, out and hours - or "on shift" / "no clock-out". A
                // forgotten clock-out is amber so it stands out in the log.
                if (punchTimesLabel(rec) case final times?) ...[
                  const SizedBox(height: 2),
                  Text(
                    times,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: times.endsWith('no clock-out') ? const Color(0xFFD97706) : AppTheme.slateLight,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(12)),
            child: Text(
              attendanceStatusLabel(rec.status),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: badgeFg, letterSpacing: 0.3),
            ),
          ),
        ],
      ),
    );
  }

  // Name on top, the three status buttons full-width underneath: side by
  // side, the buttons squeezed the name down to "A..." on a phone, so the
  // owner couldn't see whom they were marking.
  /// One line per person, as the design has it: name, status, the day's
  /// punches, and a small Mark menu (it was a three-way switch per row).
  Widget _buildStaffRosterRow(EmployeeProfile emp, int index, String currentStatus, AppData state) {
    final now = DateTime.now();
    final rec = state.attendance
        .where((a) => a.employeeId == emp.id && a.date != null && _isSameDay(a.date!, now))
        .firstOrNull;
    final times = rec == null ? null : punchTimesLabel(rec);
    final pill = switch (currentStatus) {
      'PRESENT' => DsPill(rec?.clockIn != null && rec?.clockOut == null ? 'On shift' : 'Present', color: AppTheme.accentGreen),
      'LATE' => const DsPill('Late', color: AppTheme.accentAmber),
      'ABSENT' => const DsPill('Absent', color: AppTheme.accentRed),
      _ => const DsPill('Not in yet'),
    };
    return Column(
      children: [
        if (index > 0) const Divider(height: 1, color: AppTheme.bgMuted),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(emp.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: AppTheme.slateDark)),
                        ),
                        const SizedBox(width: 8),
                        pill,
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(times ?? 'In — · Out —', style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
                  ],
                ),
              ),
              Tooltip(
                message: 'Mark ${emp.name}',
                child: Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: AppTheme.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () async {
                      final picked = await showAppChoiceSheet<String>(
                        context: context,
                        title: 'Mark attendance',
                        subtitle: emp.name,
                        selected: currentStatus,
                        options: const [
                          AppChoiceOption(
                            value: 'PRESENT',
                            label: 'Present',
                            subtitle: 'On shift today',
                            icon: PhosphorIconsBold.checkCircle,
                            iconColor: AppTheme.accentGreen,
                            iconBackground: AppTheme.accentGreenBg,
                          ),
                          AppChoiceOption(
                            value: 'LATE',
                            label: 'Late',
                            subtitle: 'Arrived after shift start',
                            icon: PhosphorIconsBold.clock,
                            iconColor: AppTheme.accentAmber,
                            iconBackground: AppTheme.accentAmberBg,
                          ),
                          AppChoiceOption(
                            value: 'ABSENT',
                            label: 'Absent',
                            subtitle: 'Not in today',
                            icon: PhosphorIconsBold.xCircle,
                            iconColor: AppTheme.accentRed,
                            iconBackground: AppTheme.accentRedBg,
                          ),
                        ],
                      );
                      if (picked != null) {
                        setState(() => _pendingRosterEdits[emp.id] = picked.value);
                      }
                    },
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Mark', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                          SizedBox(width: 4),
                          Icon(PhosphorIconsRegular.caretDown, size: 14, color: AppTheme.slateLight),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, child) {
        final asyncData = ref.watch(appDataProvider);
        return asyncData.when(
          loading: () => const AppLoadingView(shape: SkeletonShape.list),
          error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
          data: (state) => _buildContent(context, ref, state),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, WidgetRef ref, AppData state) {
    // Removed staff (active: false) are off the roster - see
    // _confirmRemoveFromTeam.
    final staff = state.employees.where((e) => e.active).toList();
    final isMobile = MediaQuery.of(context).size.width < 768;

    int presentCount = 0;
    for (final emp in staff) {
      final s = _statusFor(state, emp.id);
      if (s == 'PRESENT' || s == 'LATE') presentCount++;
    }

    final today = DateTime.now();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final todayFormatted = 'Today, ${today.day} ${months[today.month - 1]}';

    final recentAttendance = [...state.attendance]..sort(compareAttendanceNewestFirst);

    return Container(
      color: AppTheme.bgSubtle,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isMobile ? double.infinity : 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // (A calendar button sat here. It only showed a "Date set
                // to today" snackbar - there's no picking another day - so
                // it's gone; the roster card below says which day it is.)
                // The owner's own shift, above the roster they mark for
                // everyone else. They already appear in that roster and can
                // be given a status letter there, but a letter records no
                // hours - so an owner who worked a full day had no clock-in
                // time anywhere in the app while every stylist did.
                OwnerShiftCard(
                  today: _ownRecordToday(
                    state,
                    ref.read(authControllerProvider).userId,
                    today,
                  ),
                  submitting: _submittingOwnPunch,
                  now: today,
                  onClockIn: () => _punch(ref, out: false),
                  onClockOut: () => _punch(ref, out: true),
                ),
                const SizedBox(height: 12),
                // Staff punch only by scanning this (firestore.rules), so
                // it sits right here rather than behind a menu.
                SizedBox(
                  width: double.infinity,
                  // Outlined: the owner's own Clock in above is the one solid
                  // button here - two stacked navy buttons competed.
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const AttendanceQrPage()),
                    ),
                    icon: const Icon(PhosphorIconsRegular.qrCode, size: 18),
                    label: const Text('Show attendance QR for staff'),
                  ),
                ),
                const SizedBox(height: 16),

                // 3. Date & Quick Action Status Pills Row
                Row(
                  children: [
                    // Status Pill
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppTheme.borderSubtle),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFF10B981), shape: BoxShape.circle)),
                            const SizedBox(width: 6),
                            // Just the count - the date was squeezed to
                            // "Today, ..." beside it on a phone.
                            Flexible(
                              child: Text(
                                '$presentCount of ${staff.length} in today',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.slateMedium),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Mark All Present Pill
                    InkWell(
                      onTap: () {
                        setState(() {
                          for (final emp in staff) {
                            _pendingRosterEdits[emp.id] = 'PRESENT';
                          }
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Everyone marked Present - tap Save attendance to keep it.'), behavior: SnackBarBehavior.floating, duration: Duration(seconds: 2)),
                        );
                      },
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryLight,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppTheme.primarySoft),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: const [
                            Icon(PhosphorIconsBold.check, size: 13, color: AppTheme.primaryBlue),
                            SizedBox(width: 5),
                            Text(
                              'All present',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // 4. Card 1: Mark Roster Today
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
                      // Header Row
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Today's date under the title - the old subtitle
                          // was a hardcoded "Shift: Morning & Evening" and a
                          // "Live" pill that meant nothing.
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                "Today's roster",
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.slateDark,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                todayFormatted,
                                style: const TextStyle(fontSize: 12, color: AppTheme.slateLight, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Staff Roster Items
                      if (staff.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24.0),
                          child: Center(child: Text('No employees found in system.', style: TextStyle(color: AppTheme.slateLight))),
                        )
                      else
                        ...staff.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final emp = entry.value;
                          final status = _statusFor(state, emp.id);
                          return _buildStaffRosterRow(emp, idx, status, state);
                        }),

                      const SizedBox(height: 8),

                      // Confirm Daily Roster Button
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: _pendingRosterEdits.isEmpty ? AppTheme.borderSubtle : AppTheme.primaryBlue,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ElevatedButton(
                            onPressed: _submittingRoster || _pendingRosterEdits.isEmpty
                                ? null
                                : () => _confirmRoster(ref, state),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            child: _submittingRoster
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(PhosphorIconsBold.checkCircle, color: Colors.white, size: 18),
                                      const SizedBox(width: 8),
                                      Text(
                                        _pendingRosterEdits.isEmpty
                                            ? 'Mark staff above to save'
                                            : 'Save attendance (${_pendingRosterEdits.length})',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // 5. Card 2: Recent Attendance Log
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
                      // Header Row
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Expanded + ellipsis: the title and "View History"
                          // overflowed the card on a phone-width screen.
                          Expanded(
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryLight,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  PhosphorIconsBold.clockCounterClockwise,
                                  color: AppTheme.primaryBlue,
                                  size: 16,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Flexible(
                                child: Text(
                                'Recent attendance',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.slateDark,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              ),
                            ],
                          ),
                          ),
                          InkWell(
                            onTap: () => _showAllHistoryModal(context, recentAttendance, state),
                            borderRadius: BorderRadius.circular(8),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                              child: Text(
                                'View all',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.primaryBlue,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // List of Logs
                      if (recentAttendance.isEmpty)
                        const Center(child: NoRecentAttendance())
                      else
                        ...recentAttendance.take(5).map((rec) {
                          final emp = state.employeeById(rec.employeeId);
                          return _buildLogTile(rec, emp, branches: state.branches);
                        }),
                    ],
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

class _ClientQuickActionButton extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String label;
  final String subtitle;
  final Color subtitleColor;
  final FontWeight subtitleWeight;
  final VoidCallback onTap;

  const _ClientQuickActionButton({
    super.key,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.label,
    required this.subtitle,
    required this.subtitleColor,
    this.subtitleWeight = FontWeight.w500,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: AppTheme.cardShadow,
      ),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppTheme.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 17, color: iconColor),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.slateDark,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: subtitleWeight,
                          color: subtitleColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(PhosphorIconsBold.caretRight, size: 12, color: AppTheme.borderStrong),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

