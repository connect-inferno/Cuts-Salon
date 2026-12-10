import 'package:flutter/material.dart';
import 'widgets/needs_attention.dart';
import '../appointments/appointments_page.dart';
import '../../data/appointment.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../theme.dart';
import '../../data/branch_menu.dart';
import '../../data/app_data_provider.dart';
import '../auth/auth_provider.dart';
import 'widgets/owner_dashboard_tab.dart';
import 'widgets/owner_customers_employees_tab.dart';
import 'widgets/owner_billing_inventory_expenses_tab.dart';
import 'widgets/owner_packages_page.dart';
import 'widgets/owner_payment_requests_view.dart';
import 'widgets/owner_profile_view.dart';
import 'widgets/owner_whatsapp_page.dart';
import 'widgets/owner_reports_page.dart';
import '../../widgets/app_drawer.dart';
import '../../widgets/app_page_header.dart' show AppPageAction;
import '../../widgets/dues_view.dart';
import '../../widgets/app_page_switcher.dart';
import '../../widgets/app_sub_page.dart';
import '../../widgets/branch_button.dart';
import '../../widgets/searchable_picker.dart';
import '../../data/models.dart';
import '../../widgets/liquid_nav_bar.dart';
import '../../widgets/pull_to_refresh.dart';

const double kOwnerMobileBreakpoint = 900;

// The signed-in owner's own initials for their avatar badge - this used to
// be hardcoded to 'TO' (right for the "Test Owner" demo account, wrong for
// every real owner), so anyone other than that one test account would see
// someone else's initials on their own account.
String _ownerInitials(String? name) {
  final initials =
      (name ?? '')
          .split(' ')
          .where((n) => n.isNotEmpty)
          .map((n) => n[0].toUpperCase())
          .take(2)
          .join();
  return initials.isEmpty ? 'OW' : initials;
}

/// The four places the owner actually works out of.
///
/// This used to be a flat list of twelve equally-ranked pages, four of which
/// were on the bottom bar and the rest behind a "More" grid - so a salon
/// owner had to remember which of twelve screens owned a given task, and
/// the bar gave no hint which four mattered. Everything that isn't one of
/// these four is either a section of one of their settings screens (tax and
/// pricing under Billing, attendance under Team) or a destination in the
/// drawer, which is where the once-a-month work lives.
// Team is opened from the menu; its page stays last so the first four line
// up with the bottom bar's slots.
enum OwnerTab { dashboard, billing, clients, appointments, team }

class OwnerDashboard extends ConsumerStatefulWidget {
  const OwnerDashboard({super.key});

  @override
  ConsumerState<OwnerDashboard> createState() => _OwnerDashboardState();
}

class _OwnerDashboardState extends ConsumerState<OwnerDashboard> {
  OwnerTab _activeTab = OwnerTab.dashboard;
  String? _preselectedCustomerId;
  Appointment? _billAppointment;
  // null = the whole salon; set from _showBranchSelector.
  String? _selectedBranchId;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _activeTab.index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _switchToTab(OwnerTab tab) {
    if (_activeTab == tab) return;
    setState(() => _activeTab = tab);
    if (_pageController.hasClients) {
      final current = _pageController.page?.round() ?? _activeTab.index;
      if ((tab.index - current).abs() > 1) {
        _pageController.jumpToPage(tab.index);
      } else {
        _pageController.animateToPage(
          tab.index,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeInOutCubic,
        );
      }
    }
  }

  // ─── Drawer ───────────────────────────────────────────────────────────

  /// The work that isn't daily.
  ///
  /// These are real destinations rather than settings, so they push as
  /// full pages with a back arrow. Anything that *configures* a section
  /// (the GST rate, the price list, salary rules) belongs inside that
  /// section's own settings screen instead - which is why Inventory is
  /// here as a place to manage stock, while the same catalog appears as a
  /// pricing section under Billing.
  /// Services - the service menu - with "Add service" in its header.
  /// Opened from the drawer and from Home's setup checklist.
  void _openServices(BuildContext context) {
    // The branch the page shows, so Add puts a new service on its menu.
    final branch = ValueNotifier<String?>(null);
    openAppSubPage(
      context,
      title: 'Services',
      actions: [
        AppPageAction(
          icon: PhosphorIconsBold.plus,
          label: 'Add',
          tooltip: 'Add a service',
          onTap: () {
            final data = ref.read(appDataProvider).valueOrNull;
            showAddServiceDialog(
              context,
              ref,
              data?.categories ?? const <ServiceCategory>[],
              branch:
                  data?.branches.where((b) => b.id == branch.value).firstOrNull,
            );
          },
        ),
      ],
      // Which branch's menu: that branch's services and prices only.
      trailing: _branchPicker(branch, 'Show the menu of'),
      child: OwnerInventoryTab(branch: branch),
    );
  }

  /// The app-bar branch chooser for Services and Products (2+ branches only).
  /// Products have no "All branches": stock is counted per branch.
  Widget _branchPicker(
    ValueNotifier<String?> branch,
    String title, {
    bool allowAll = true,
  }) => Consumer(
    builder: (context, ref, _) {
      final branches =
          ref.watch(appDataProvider).valueOrNull?.branches ?? const <Branch>[];
      if (branches.length < 2) return const SizedBox.shrink();
      return ValueListenableBuilder<String?>(
        valueListenable: branch,
        builder:
            (context, id, _) => BranchButton(
              label:
                  branches.where((b) => b.id == id).firstOrNull?.name ??
                  'All branches',
              tooltip: title,
              onTap: () async {
                const all = '';
                final names = {for (final b in branches) b.id: b.name};
                final picked = await showSearchablePicker<String>(
                  context: context,
                  title: title,
                  items: [if (allowAll) all, ...names.keys],
                  labelOf: (id) => names[id] ?? 'All branches',
                  selected: id ?? (allowAll ? all : null),
                  searchHint: 'Search branches',
                );
                if (picked != null) {
                  branch.value = names.containsKey(picked) ? picked : null;
                }
              },
            ),
      );
    },
  );

  /// Products - retail stock - with "Add product" in its header. Opened from
  /// the drawer and from Home's low-stock row.
  void _openProducts(BuildContext context) {
    // The branch the page shows - always one, starting at the main branch -
    // so its stock is what you see and update, and Add puts a product there.
    final branches =
        ref.read(appDataProvider).valueOrNull?.branches ?? const <Branch>[];
    final branch = ValueNotifier<String?>(
      mainBranchId([for (final b in branches) (id: b.id, name: b.name)]),
    );
    openAppSubPage(
      context,
      title: 'Products',
      trailing: _branchPicker(branch, 'Show the products of', allowAll: false),
      child: OwnerInventoryTab(products: true, branch: branch),
    );
  }

  Widget _buildDrawer(BuildContext context, {required bool isModal}) {
    final appData = ref.watch(appDataProvider).valueOrNull;
    final salonName =
        appData?.settings?.salonName ??
        ref.watch(authControllerProvider).salonName ??
        'Salon';
    final auth = ref.watch(authControllerProvider);
    final ownerName =
        appData?.employeeById(auth.userId ?? '')?.name ?? auth.name;
    final lowStockCount =
        appData?.inventory.where((p) => p.isLowStock).length ?? 0;

    void go(
      String title,
      String subtitle,
      Widget page, {
      List<AppPageAction> actions = const [],
    }) {
      if (isModal) Navigator.pop(context);
      openAppSubPage(
        context,
        title: title,
        subtitle: subtitle,
        actions: actions,
        child: page,
      );
    }

    return AppDrawer(
      isModal: isModal,
      title: salonName,
      subtitle: switch (appData?.branches.length ?? 0) {
        0 => null,
        1 => appData!.branches.first.name,
        final n => '$n branches',
      },
      userName: ownerName ?? 'Owner',
      userRole: 'Owner',
      avatarInitials: _ownerInitials(ownerName),
      onProfileTap: () {
        if (isModal) Navigator.pop(context);
        _showProfileMenu(context, salonName);
      },
      // No log out here: it's at the bottom of My Profile.
      sections: [
        // The four tabs only in the desktop sidebar: on a phone the bottom
        // bar already shows them, and repeating them at the top of the menu
        // pushed what the menu is actually for below the fold.
        if (!isModal)
          AppDrawerSection(
            title: 'Go to',
            items: [
              AppDrawerItem(
                icon: PhosphorIconsRegular.squaresFour,
                label: 'Home',
                selected: _activeTab == OwnerTab.dashboard,
                onTap: () {
                  if (isModal) Navigator.pop(context);
                  _switchToTab(OwnerTab.dashboard);
                },
              ),
              AppDrawerItem(
                icon: PhosphorIconsRegular.receipt,
                label: 'Billing',
                selected: _activeTab == OwnerTab.billing,
                onTap: () {
                  if (isModal) Navigator.pop(context);
                  _switchToTab(OwnerTab.billing);
                },
              ),
              AppDrawerItem(
                icon: PhosphorIconsRegular.usersThree,
                label: 'Clients',
                selected: _activeTab == OwnerTab.clients,
                onTap: () {
                  if (isModal) Navigator.pop(context);
                  _switchToTab(OwnerTab.clients);
                },
              ),
              AppDrawerItem(
                icon: PhosphorIconsRegular.calendarDots,
                label: 'Appointments',
                selected: _activeTab == OwnerTab.appointments,
                onTap: () {
                  if (isModal) Navigator.pop(context);
                  _switchToTab(OwnerTab.appointments);
                },
              ),
            ],
          ),
        AppDrawerSection(
          // Attendance is on Home and in Team, so the menu holds the rest.
          title: 'Salon',
          items: [
            AppDrawerItem(
              icon: PhosphorIconsRegular.identificationBadge,
              label: 'Team',
              selected: _activeTab == OwnerTab.team,
              onTap: () {
                if (isModal) Navigator.pop(context);
                _switchToTab(OwnerTab.team);
              },
            ),
            // First in Operations because it is the first thing done each
            // day. It was reachable only from Home's quick action and from
            // Team -> gear -> Attendance, neither of which is where someone
            // looks for a daily job - and the owner's own shift lives at the
            // top of this screen, so they had no obvious route to their own
            // clock-in at all.
            AppDrawerItem(
              icon: PhosphorIconsRegular.chartLineUp,
              label: 'Reports',
              onTap:
                  () => go(
                    'Reports',
                    '',
                    OwnerReportsTab(
                      onStartBill: (c) => _startBillFromReports(context, c),
                    ),
                  ),
            ),
            AppDrawerItem(
              icon: PhosphorIconsRegular.scissors,
              label: 'Services',
              onTap: () {
                if (isModal) Navigator.pop(context);
                _openServices(context);
              },
            ),
            // Low stock is a products job, so its count sits here.
            AppDrawerItem(
              icon: PhosphorIconsRegular.package,
              label: 'Products',
              badgeCount: lowStockCount,
              onTap: () {
                if (isModal) Navigator.pop(context);
                _openProducts(context);
              },
            ),
            AppDrawerItem(
              icon: PhosphorIconsRegular.ticket,
              label: 'Packages',
              onTap: () {
                if (isModal) Navigator.pop(context);
                openAppSubPage(
                  context,
                  title: 'Packages',
                  child: const OwnerPackagesPage(),
                );
              },
            ),
            AppDrawerItem(
              icon: PhosphorIconsRegular.wallet,
              label: 'Expenses',
              onTap:
                  () => go(
                    'Expenses',
                    'Rent, bills and other costs',
                    const OwnerExpensesTab(),
                    actions: [
                      AppPageAction(
                        icon: PhosphorIconsBold.plus,
                        label: 'Add',
                        tooltip: 'Add expense',
                        onTap: () => showAddExpenseDialog(context, ref),
                      ),
                    ],
                  ),
            ),
            AppDrawerItem(
              icon: PhosphorIconsRegular.whatsappLogo,
              label: 'WhatsApp',
              onTap:
                  () => go(
                    'WhatsApp',
                    'Automatic messages to clients',
                    const OwnerWhatsAppPage(),
                  ),
            ),
          ],
        ),
      ],
    );
  }

  // ─── Bottom bar ───────────────────────────────────────────────────────

  /// Five slots, five real destinations.
  ///
  /// The protruding "+" used to occupy the middle slot and opened a "Quick
  /// Actions" sheet whose four tiles only jumped to pages the bar already
  /// reached - a second navigation system layered over the first. Dropping
  /// it frees the slot for Team and makes the bar mean one thing.
  Widget _buildNavBar(BuildContext context) {
    return LiquidNavBar(
      // Team has no slot of its own (it's in the menu), so nothing lights up.
      selectedIndex: _activeTab == OwnerTab.team ? null : _activeTab.index,
      items: [
        LiquidNavItem(
          icon: PhosphorIconsRegular.house,
          activeIcon: PhosphorIconsFill.house,
          label: 'Home',
          onTap: () => _switchToTab(OwnerTab.dashboard),
        ),
        LiquidNavItem(
          icon: PhosphorIconsRegular.receipt,
          activeIcon: PhosphorIconsFill.receipt,
          label: 'Billing',
          onTap: () => _switchToTab(OwnerTab.billing),
        ),
        LiquidNavItem(
          icon: PhosphorIconsRegular.usersThree,
          activeIcon: PhosphorIconsFill.usersThree,
          label: 'Clients',
          onTap: () => _switchToTab(OwnerTab.clients),
        ),
        LiquidNavItem(
          icon: PhosphorIconsRegular.calendarDots,
          activeIcon: PhosphorIconsFill.calendarDots,
          label: 'Book',
          onTap: () => _switchToTab(OwnerTab.appointments),
        ),
        LiquidNavItem(
          icon: PhosphorIconsRegular.list,
          activeIcon: PhosphorIconsFill.list,
          label: 'Menu',
          // No badge: the bell carries what's waiting on the owner.
          // Scaffold.of(context), not a GlobalKey - see the employee
          // dashboard's note: the key's currentState reads null if the
          // Scaffold remounts, and the button then silently does nothing.
          onTap: () => Scaffold.of(context).openEndDrawer(),
        ),
      ],
    );
  }

  // ─── Sheets ───────────────────────────────────────────────────────────

  // Which branch the dashboard header is pointed at; null means the whole
  // salon. This sheet used to draw a checkmark on *every* row and discard
  // the tap, so it looked like a branch picker while selecting nothing - the
  // header then always showed branches.first regardless of what you chose.
  void _showBranchSelector(BuildContext context, List<dynamic> branches) {
    Widget branchRow({
      required IconData icon,
      required String title,
      required String subtitle,
      required bool selected,
      required VoidCallback onTap,
    }) =>
        InkWell(
          onTap: onTap,
          child: Container(
            color: selected ? AppTheme.primaryLight.withValues(alpha: 0.45) : null,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: selected ? AppTheme.primaryLight : const Color(0xFFF1F2F4),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: 18,
                    color: selected ? AppTheme.primaryBlue : AppTheme.slateDark,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: AppTheme.slateDark,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                      ),
                    ],
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 10),
                  const Icon(PhosphorIconsBold.check, size: 17, color: AppTheme.primaryBlue),
                ],
              ],
            ),
          ),
        );

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final rows = <Widget>[
          if (branches.isEmpty)
            branchRow(
              icon: PhosphorIconsRegular.storefront,
              title: 'Main Branch',
              subtitle: 'No branches set up yet - add one from the menu',
              selected: true,
              onTap: () => Navigator.pop(ctx),
            )
          else ...[
            branchRow(
              icon: PhosphorIconsRegular.storefront,
              title: 'All branches',
              subtitle: 'Salon-wide totals',
              selected: _selectedBranchId == null,
              onTap: () {
                setState(() => _selectedBranchId = null);
                Navigator.pop(ctx);
              },
            ),
            for (final b in branches)
              branchRow(
                icon: PhosphorIconsRegular.mapPin,
                title: b.name,
                subtitle: b.address?.isNotEmpty == true
                    ? '${b.address}'.trim()
                    : (b.active ? 'Active branch' : 'Deactivated'),
                selected: _selectedBranchId == b.id,
                onTap: () {
                  setState(() => _selectedBranchId = b.id);
                  Navigator.pop(ctx);
                },
              ),
          ],
        ];

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.72),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 10),
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(color: AppTheme.borderStrong, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 16, 10),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Select branch',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                        ),
                      ),
                      Material(
                        color: const Color(0xFFF1F2F4),
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.pop(ctx),
                          child: const SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(PhosphorIconsRegular.x, size: 16, color: AppTheme.slateDark),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < rows.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: 20, endIndent: 20, color: AppTheme.borderSubtle),
                          rows[i],
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The owner's own profile.
  ///
  /// This used to be a bottom sheet holding an avatar, the salon name, the
  /// words "Owner Account" and a log-out button - none of it the owner's own
  /// details, so tapping the account row in the drawer looked like it had
  /// failed to open anything. It now opens the same sub-page shell every
  /// other destination uses, filled from the employees/{uid} record already
  /// in the loaded snapshot (no extra read) with the auth session as the
  /// fallback for a salon whose owner has no employee document yet.
  void _showProfileMenu(BuildContext context, String salonName) {
    openAppSubPage(
      context,
      title: 'Profile',
      subtitle: salonName,
      child: const OwnerProfileView(),
    );
  }

  /// Billing, with [customer] already picked as the client.
  void _startBillFor(Customer customer) {
    setState(() {
      _preselectedCustomerId = customer.id;
      _billAppointment = null;
    });
    _switchToTab(OwnerTab.billing);
  }

  /// New Bill filled in from a booking (its "Start bill").
  void _startBillFromAppointment(Appointment a) {
    setState(() => _billAppointment = a);
    _switchToTab(OwnerTab.billing);
  }

  /// New bill from a client opened in Reports. The client page has already
  /// closed itself; Reports is a page pushed over the tabs, so it closes
  /// too, or the bill would open underneath it.
  void _startBillFromReports(BuildContext context, Customer customer) {
    Navigator.of(context).pop();
    _startBillFor(customer);
  }

  /// The bell: what needs the owner (dues, low stock, clients due back -
  /// it used to be a card on Home), then payments staff collected from
  /// clients, waiting for the owner to confirm. (Discount requests used to share this inbox; they
  /// went with staff billing, since an approved discount only ever applied
  /// to a bill a stylist made.)
  void _openNotifications(BuildContext context) {
    final payments =
        ref.read(appDataProvider).valueOrNull?.pendingPaymentRequestCount ?? 0;
    openAppSubPage(
      context,
      title: 'Notifications',
      subtitle:
          payments > 0
              ? '$payments payment${payments == 1 ? '' : 's'} waiting for you to confirm'
              : 'No payments waiting to confirm',
      child: OwnerPaymentRequestsView(
        header: NeedsAttentionCard(
          onOpen:
              (kind) => switch (kind) {
                AttentionKind.payNotSet => _switchToTab(OwnerTab.team),
                AttentionKind.dues => _openDues(context),
                AttentionKind.lowStock => _openProducts(context),
                AttentionKind.dueForVisit => _switchToTab(OwnerTab.clients),
              },
        ),
      ),
    );
  }

  void _openDues(BuildContext context) => openAppSubPage(
    context,
    title: 'Dues',
    subtitle: 'What clients still owe, by client',
    child: const DuesView(),
  );

  // ─── Shell ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < kOwnerMobileBreakpoint;

    final appData = ref.watch(appDataProvider).valueOrNull;
    final salonName =
        appData?.settings?.salonName ??
        ref.watch(authControllerProvider).salonName ??
        'Salon';
    final branches = appData?.branches ?? [];

    return Scaffold(
      backgroundColor: AppTheme.bgSurface,
      extendBody: isMobile,
      // endDrawer: the Menu button is the last slot on the bottom bar, at the
      // right edge, so the panel slides in from that side - it used to come
      // from the left, the opposite side from where the thumb just tapped.
      endDrawer: isMobile ? _buildDrawer(context, isModal: true) : null,
      bottomNavigationBar: isMobile ? Builder(builder: _buildNavBar) : null,
      body: SafeArea(
        bottom: !isMobile,
        child:
            isMobile
                // No bottom padding here on purpose: the page is meant to run
                // under the glass bar and be visible through it. Each tab's own
                // scrollable carries LiquidNavBar.barInset instead, so content
                // passes beneath the capsule while scrolling but the last row
                // still comes to rest clear of it.
                ? PageView(
                  controller: _pageController,
                  // Tabs change from the bar only. Swiping the page sideways
                  // used to flip to the next tab, which fired by accident while
                  // scrolling the horizontal filter-chip rows on every list.
                  physics: const NeverScrollableScrollPhysics(),
                  onPageChanged: (index) {
                    setState(() => _activeTab = OwnerTab.values[index]);
                  },
                  // Each tab can be pulled down to reload (PullToRefresh).
                  children: [
                    for (final page in _buildPages(
                      context,
                      salonName,
                      branches,
                    ))
                      PullToRefresh(key: page.key, child: page),
                  ],
                )
                : Row(
                  children: [
                    _buildDrawer(context, isModal: false),
                    Expanded(
                      child: AppPageSwitcher(
                        child: Builder(
                          builder: (context) {
                            final page =
                                _buildPages(
                                  context,
                                  salonName,
                                  branches,
                                )[_activeTab.index];
                            return PullToRefresh(key: page.key, child: page);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
      ),
    );
  }

  List<Widget> _buildPages(
    BuildContext context,
    String salonName,
    List<dynamic> branches,
  ) {
    return [
      OwnerDashboardTab(
        key: const ValueKey('dashboard'),
        onOpenBilling: () => _switchToTab(OwnerTab.billing),
        // Attendance is a section of Team's settings, but it's also a daily
        // job, so Home keeps a one-tap route straight into it rather than
        // making the owner go Team -> gear -> Attendance every morning.
        onOpenAttendance:
            () => openAppSubPage(
              context,
              title: 'Attendance',
              subtitle: 'Today\'s clock-ins and shifts',
              child: const OwnerAttendanceTab(),
            ),
        onOpenClients: () => _switchToTab(OwnerTab.clients),
        onOpenServices: () => _openServices(context),
        onOpenProducts: () => _openProducts(context),
        onOpenTeam: () => _switchToTab(OwnerTab.team),
        onOpenDues: () => _openDues(context),
        onOpenReports:
            () => openAppSubPage(
              context,
              title: 'Reports',
              subtitle:
                  'Takings, profit, team, clients and stock - month by month',
              child: OwnerReportsTab(
                onStartBill: (c) => _startBillFromReports(context, c),
              ),
            ),
        onOpenNotifications: () => _openNotifications(context),
        onOpenProfile: () => _showProfileMenu(context, salonName),
        onOpenSettings: () => openOwnerBusinessSettings(context),
        onSelectBranch: () => _showBranchSelector(context, branches),
        onOpenAppointments: () => _switchToTab(OwnerTab.appointments),
        onStartBill: _startBillFromAppointment,
        // Drop the selection if that branch has since disappeared, so the
        // header can't keep pointing at a branch that no longer loads.
        selectedBranchId:
            branches.any((b) => b.id == _selectedBranchId)
                ? _selectedBranchId
                : null,
      ),
      OwnerBillingTab(
        key: const ValueKey('billing'),
        preselectedCustomerId: _preselectedCustomerId,
        appointment: _billAppointment,
        onOpenNotifications: () => _openNotifications(context),
      ),
      OwnerCustomersTab(
        key: const ValueKey('clients'),
        onStartBill: _startBillFor,
        onOpenNotifications: () => _openNotifications(context),
      ),
      AppointmentsPage(
        key: const ValueKey('appointments'),
        onStartBill: _startBillFromAppointment,
        onOpenNotifications: () => _openNotifications(context),
        notificationCount: switch (ref.watch(appDataProvider).valueOrNull) {
          final d? => bellCount(d),
          null => 0,
        },
      ),
      OwnerEmployeesTab(
        key: const ValueKey('team'),
        onOpenNotifications: () => _openNotifications(context),
      ),
    ];
  }
}
