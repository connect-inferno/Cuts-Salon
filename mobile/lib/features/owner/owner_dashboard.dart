import 'package:flutter/material.dart';
import 'widgets/needs_attention.dart';
import '../appointments/appointments_page.dart';
import '../../data/appointment.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../router.dart' show pushAppRoute;
import '../../theme.dart';
import '../../data/branch_menu.dart';
import '../../data/app_data_provider.dart';
import '../auth/auth_provider.dart';
import '../closing/daily_closing_page.dart';
import 'widgets/owner_dashboard_tab.dart';
import 'widgets/owner_customers_employees_tab.dart';
import 'widgets/owner_billing_inventory_expenses_tab.dart';
import 'widgets/owner_packages_page.dart';
import 'widgets/owner_payment_requests_view.dart';
import 'widgets/owner_profile_view.dart';
import 'widgets/owner_whatsapp_page.dart';
import 'widgets/owner_reports_page.dart';
import 'widgets/staff_work_page.dart';
import 'widgets/your_plan_page.dart';
import '../../widgets/hiding_bars.dart';
import '../../widgets/app_drawer.dart';
import '../../widgets/desktop_menu.dart';
import '../../widgets/app_page_header.dart' show AppPageAction;
import '../../widgets/dues_view.dart';
import '../../widgets/app_page_switcher.dart';
import '../../widgets/app_sub_page.dart';
import '../../widgets/branch_button.dart';
import '../../data/models.dart';
import '../../data/salon_plan.dart';
import '../../data/notices.dart' show doneNoticesProvider;
import '../../widgets/liquid_nav_bar.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/whatsapp_send.dart';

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
///
/// Which of them show follows the salon's plan ([_OwnerDashboardState._tabs]);
/// Staff work takes the slot a Basic salon's missing Clients or Appointments
/// leaves.
enum OwnerTab { dashboard, billing, staffWork, clients, appointments }

class OwnerDashboard extends ConsumerStatefulWidget {
  const OwnerDashboard({super.key});

  @override
  ConsumerState<OwnerDashboard> createState() => _OwnerDashboardState();
}

class _OwnerDashboardState extends ConsumerState<OwnerDashboard> {
  OwnerTab _activeTab = OwnerTab.dashboard;
  String? _preselectedCustomerId;
  Appointment? _billAppointment;
  // What a shortcut asked Billing and Clients to open on; forgotten on
  // leaving, so the bar's own buttons open them plain.
  bool? _showHistory;
  String _clientsFilter = 'All';
  int _clientsOpened = 0;
  // null = the whole salon; set from Home's branch pill.
  String? _selectedBranchId;

  final _menu = GlobalKey<SpatialDrawerShellState>();

  SalonPlan _plan = SalonPlan.full;

  /// The bar's tabs, in order. A page's index is its place in this list.
  List<OwnerTab> get _tabs {
    final clients = _plan.has(SalonFeature.clients), bookings = _plan.has(SalonFeature.appointments);
    return [
      OwnerTab.dashboard,
      OwnerTab.billing,
      // With both of the others there's no room: it's in the menu instead.
      if (!clients || !bookings) OwnerTab.staffWork,
      if (clients) OwnerTab.clients,
      if (bookings) OwnerTab.appointments,
    ];
  }

  static ({String label, String short, IconData icon, IconData filled}) _look(OwnerTab tab) => switch (tab) {
    OwnerTab.dashboard =>
      (label: 'Home', short: 'Home', icon: PhosphorIconsRegular.house, filled: PhosphorIconsFill.house),
    OwnerTab.billing =>
      (label: 'Billing', short: 'Billing', icon: PhosphorIconsRegular.receipt, filled: PhosphorIconsFill.receipt),
    OwnerTab.staffWork =>
      (label: 'Staff work', short: 'Staff', icon: PhosphorIconsRegular.listChecks, filled: PhosphorIconsFill.listChecks),
    OwnerTab.clients =>
      (label: 'Clients', short: 'Clients', icon: PhosphorIconsRegular.usersThree, filled: PhosphorIconsFill.usersThree),
    OwnerTab.appointments => (
      label: 'Appointments',
      short: 'Book',
      icon: PhosphorIconsRegular.calendarDots,
      filled: PhosphorIconsFill.calendarDots,
    ),
  };

  /// Keeps a half-made bill while another tab is open, and when a tablet is
  /// turned and the page swaps layouts. A new key is a clean New Bill.
  GlobalKey _billKey = GlobalKey();

  late final DesktopMenu _sideMenu = (
    minWidth: kOwnerMobileBreakpoint,
    build: (context, ref, label) => _buildDrawer(context, ref, isModal: false, openPage: label, overPage: true),
  );

  @override
  void initState() {
    super.initState();
    desktopMenu = _sideMenu;
  }

  @override
  void dispose() {
    if (desktopMenu == _sideMenu) desktopMenu = null;
    super.dispose();
  }

  void _switchToTab(OwnerTab tab) {
    // A page opened from the menu can end on a tab (Reports > New bill), and
    // the side menu's tabs can be tapped while one is open.
    Navigator.of(context).popUntil((route) => route.isFirst);
    _menu.currentState?.close();
    if (_activeTab == tab) return;
    FocusManager.instance.primaryFocus?.unfocus(); // a kept bill's box would hold the keyboard
    setState(() {
      _activeTab = tab;
      if (tab == OwnerTab.billing) {
        // Back to the bill that was being made, not the history.
        OwnerBillingTab.hasDraft(_billKey) ? _showHistory ??= false : _billKey = GlobalKey();
      } else {
        _billAppointment = null;
        _preselectedCustomerId = null;
        _showHistory = null;
      }
      if (tab != OwnerTab.clients && _clientsFilter != 'All') {
        _clientsFilter = 'All';
        _clientsOpened++;
      }
    });
  }

  /// Clients, showing just those the "due back" row counted.
  void _openDueBack() {
    setState(() {
      _clientsFilter = 'Overdue';
      _clientsOpened++;
    });
    _switchToTab(OwnerTab.clients);
  }

  void _openBilling({required bool history}) {
    setState(() => _showHistory = history);
    _switchToTab(OwnerTab.billing);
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
  }) => ValueListenableBuilder<String?>(
    valueListenable: branch,
    builder: (_, id, _) => BranchFilter(
      value: id,
      title: title,
      allowAll: allowAll,
      onChanged: (id) => branch.value = id,
    ),
  );

  /// Products - retail stock - with "Add product" in its header. Opened from
  /// the drawer and from Home's low-stock row.
  void _openProducts(BuildContext context, {bool lowFirst = false}) {
    // The branch the page shows - always one - so its stock is what you see
    // and update, and Add puts a product there. Starts at the main branch, or
    // at one that's running low when the main one isn't (the menu's badge).
    final data = ref.read(appDataProvider).valueOrNull;
    final branches = data?.branches ?? const <Branch>[];
    final main =
        mainBranchId([for (final b in branches) (id: b.id, name: b.name)]);
    bool low(String? id) =>
        productsAt(data!.inventory, id).any((p) => p.isLowStock);
    final branch = ValueNotifier<String?>(
      branches.length < 2 || low(main)
          ? main
          : branches.where((b) => low(b.id)).firstOrNull?.id ?? main,
    );
    openAppSubPage(
      context,
      title: 'Products',
      actions: [
        AppPageAction(
          icon: PhosphorIconsBold.plus,
          label: 'Add',
          tooltip: 'Add a product',
          onTap: () => showAddProductDialog(
            context,
            ref,
            branch: branches.length < 2
                ? null
                : branches.where((b) => b.id == branch.value).firstOrNull,
          ),
        ),
      ],
      trailing: _branchPicker(branch, 'Show the products of', allowAll: false),
      child: OwnerInventoryTab(products: true, branch: branch, lowFirst: lowFirst),
    );
  }

  /// [ref] belongs to whatever draws the menu: this page, or a page open over
  /// it ([overPage], with [openPage] the item to light up).
  Widget _buildDrawer(
    BuildContext context,
    WidgetRef ref, {
    required bool isModal,
    String? openPage,
    bool overPage = false,
    Animation<double>? entranceAnimation,
    VoidCallback? onClose,
  }) {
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

    void closeMenu() {
      if (isModal) onClose?.call();
    }

    void go(
      String title,
      String subtitle,
      Widget page, {
      List<AppPageAction> actions = const [],
    }) {
      openAppSubPage(
        context,
        title: title,
        subtitle: subtitle,
        actions: actions,
        child: page,
      );
    }

    return AppDrawer(
      plan: _plan,
      isModal: isModal,
      entranceAnimation: entranceAnimation,
      onClose: onClose,
      title: salonName,
      subtitle: switch (appData?.branches.length ?? 0) {
        0 || 1 => '${_plan.name} plan',
        final n => '${_plan.name} plan · $n branches',
      },
      userName: ownerName ?? 'Owner',
      userRole: 'Owner',
      avatarInitials: _ownerInitials(ownerName),
      onProfileTap: () {
        // The menu stays open behind every page opened from it.
        _showProfileMenu(context, salonName);
      },
      // No log out here: it's at the bottom of My Profile.
      openPage: openPage,
      sections: [
        // The four tabs only in the desktop sidebar: on a phone the bottom
        // bar already shows them, and repeating them at the top of the menu
        // pushed what the menu is actually for below the fold.
        if (!isModal)
          AppDrawerSection(
            title: 'Go to',
            items: [
              for (final tab in _tabs)
                AppDrawerItem(
                  icon: _look(tab).icon,
                  label: _look(tab).label,
                  selected: !overPage && _activeTab == tab,
                  onTap: () {
                    closeMenu();
                    _switchToTab(tab);
                  },
                ),
            ],
          ),
        AppDrawerSection(
          title: 'Salon',
          items: [
            if (!_plan.isFull && !_tabs.contains(OwnerTab.staffWork))
              AppDrawerItem(
                icon: _look(OwnerTab.staffWork).icon,
                label: 'Staff work',
                onTap: () => go(
                  'Staff work',
                  'Who did what, and how much',
                  StaffWorkPage(header: false, onOpenTeam: () => _openTeam(context)),
                ),
              ),
            // Dues are otherwise on the Clients page.
            if (!_plan.has(SalonFeature.clients))
              AppDrawerItem(
                icon: PhosphorIconsRegular.handCoins,
                label: 'Dues',
                onTap: () => _openDues(context),
              ),
            _plan.isFull
                ? AppDrawerItem(
                    icon: PhosphorIconsRegular.coins,
                    label: 'Daily closing',
                    onTap: () => openDailyClosing(context),
                  )
                : AppDrawerItem(
                    icon: PhosphorIconsRegular.coins,
                    label: 'End of day',
                    onTap: () => openDailyClosing(
                      context,
                      title: 'End of day',
                      onAddExpense: () => showAddExpenseDialog(context, ref),
                    ),
                  ),
            AppDrawerItem(
              icon: PhosphorIconsRegular.identificationBadge,
              label: 'Team',
              onTap: () => _openTeam(context),
            ),
            if (_plan.has(SalonFeature.reports))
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
              onTap: () => _openServices(context),
            ),
            // Low stock is a products job, so its count sits here.
            if (_plan.has(SalonFeature.products))
            AppDrawerItem(
              icon: PhosphorIconsRegular.package,
              label: 'Products',
              badgeCount: lowStockCount,
              onTap: () => _openProducts(context),
            ),
            if (_plan.has(SalonFeature.packages))
            AppDrawerItem(
              icon: PhosphorIconsRegular.ticket,
              label: 'Packages & offers',
              onTap: () {
                openAppSubPage(
                  context,
                  title: 'Packages & offers',
                  child: const OwnerPackagesPage(),
                );
              },
            ),
            if (_plan.has(SalonFeature.expenses))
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
            if (_plan.has(SalonFeature.whatsapp))
            AppDrawerItem(
              icon: kWhatsAppIcon,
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

  Widget _buildNavBar(
    BuildContext context, {
    required double drawerProgress,
    required VoidCallback onOpenMenu,
  }) {
    return LiquidNavBar(
      drawerProgress: drawerProgress,
      selectedIndex: _tabs.indexOf(_activeTab),
      items: [
        for (final tab in _tabs)
          LiquidNavItem(
            icon: _look(tab).icon,
            activeIcon: _look(tab).filled,
            label: _look(tab).short,
            onTap: () => _switchToTab(tab),
          ),
        LiquidNavItem(
          icon: PhosphorIconsRegular.list,
          activeIcon: PhosphorIconsFill.list,
          label: 'Menu',
          onTap: onOpenMenu,
        ),
      ],
    );
  }

  // ─── Sheets ───────────────────────────────────────────────────────────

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
      _billKey = GlobalKey(); // never on top of another client's bill
    });
    _switchToTab(OwnerTab.billing);
  }

  /// New Bill filled in from a booking (its "Start bill").
  void _startBillFromAppointment(Appointment a) {
    setState(() {
      _billAppointment = a;
      _billKey = GlobalKey();
    });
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
              : 'What needs you today',
      child: OwnerPaymentRequestsView(
        header: NeedsAttentionCard(
          onStartBill: _startBillFor,
          onOpen:
              (kind) => switch (kind) {
                AttentionKind.planEnding => openYourPlan(context),
                AttentionKind.payNotSet => _openTeam(context),
                AttentionKind.dues => _openDues(context),
                AttentionKind.lowStock => _openProducts(context, lowFirst: true),
                AttentionKind.dueForVisit => _openDueBack(),
              },
        ),
      ),
    );
  }

  /// Team slides in over the menu like every other menu page.
  void _openTeam(BuildContext context) => pushAppRoute(
    context,
    const Scaffold(
      backgroundColor: AppTheme.bgSurface,
      body: OwnerEmployeesTab(),
    ),
    menuLabel: 'Team',
  );

  void _openDues(BuildContext context) => openAppSubPage(
    context,
    title: 'Dues',
    subtitle: 'Money due from clients',
    child: const DuesView(),
  );

  // ─── Shell ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < kOwnerMobileBreakpoint;
    _plan = watchPlan(ref);
    // A tab the plan has just lost (the operator changed it).
    if (!_tabs.contains(_activeTab)) _activeTab = OwnerTab.dashboard;

    final appData = ref.watch(appDataProvider).valueOrNull;
    final salonName =
        appData?.settings?.salonName ??
        ref.watch(authControllerProvider).salonName ??
        'Salon';
    final branches = appData?.branches ?? const <Branch>[];

    return SpatialDrawerShell(
      key: _menu,
      enabled: isMobile,
      drawerBuilder: (ctx, anim, closeMenu) => _buildDrawer(
        ctx,
        ref,
        isModal: true,
        entranceAnimation: anim,
        onClose: closeMenu,
      ),
      bodyBuilder: (ctx, drawerT, openMenu) {
        final pages = _buildPages(ctx, salonName, branches);
        final active = _tabs.indexOf(_activeTab);
        return HidingBars(page: active, child: Scaffold(
          backgroundColor: AppTheme.bgSurface,
          extendBody: isMobile,
          bottomNavigationBar: isMobile
              ? HidingBottomBar(child: _buildNavBar(ctx, drawerProgress: drawerT, onOpenMenu: openMenu))
              : null,
          body: SafeArea(
            bottom: !isMobile,
            child: isMobile
                ? SpatialTabView(
                    index: active,
                    children: [
                      for (final page in pages) PullToRefresh(key: page.key, child: page),
                    ],
                  )
                : Row(
                    children: [
                      _buildDrawer(ctx, ref, isModal: false),
                      Expanded(
                        child: Stack(
                          fit: StackFit.passthrough,
                          children: [
                            if (_activeTab != OwnerTab.billing && OwnerBillingTab.hasDraft(_billKey))
                              Offstage(child: pages[_tabs.indexOf(OwnerTab.billing)]),
                            AppPageSwitcher(
                              key: const ValueKey('tabs'),
                              index: active,
                              child: PullToRefresh(
                                key: pages[active].key,
                                child: pages[active],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ));
      },
    );
  }

  List<Widget> _buildPages(
    BuildContext context,
    String salonName,
    List<Branch> branches,
  ) {
    Widget page(OwnerTab tab) => switch (tab) {
      OwnerTab.dashboard => OwnerDashboardTab(
        key: const ValueKey('dashboard'),
        onOpenBilling: () => _openBilling(history: false),
        onOpenBills: () => _openBilling(history: true),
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
        onOpenDueBack: _openDueBack,
        onOpenServices: () => _openServices(context),
        onOpenProducts: () => _openProducts(context, lowFirst: true),
        onOpenTeam: () => _openTeam(context),
        onOpenDues: () => _openDues(context),
        onOpenStaffWork: _tabs.contains(OwnerTab.staffWork) ? () => _switchToTab(OwnerTab.staffWork) : null,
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
        onSelectBranch: (pill) => pickBranch(
          anchor: pill,
          title: 'Select branch',
          branches: branches,
          value: _selectedBranchId,
          onChanged: (id) => setState(() => _selectedBranchId = id),
          detailOf: (id) =>
              id == null ? 'Salon-wide totals' : branches.firstWhere((b) => b.id == id).address ?? '',
        ),
        onOpenAppointments: () => _switchToTab(OwnerTab.appointments),
        onStartBill: _startBillFromAppointment,
        onStartBillFor: _startBillFor,
        // Drop the selection if that branch has since disappeared, so the
        // header can't keep pointing at a branch that no longer loads.
        selectedBranchId:
            branches.any((b) => b.id == _selectedBranchId)
                ? _selectedBranchId
                : null,
      ),
      OwnerTab.billing => KeyedSubtree(
        key: const ValueKey('billing'),
        child: OwnerBillingTab(
          key: _billKey,
          preselectedCustomerId: _preselectedCustomerId,
          appointment: _billAppointment,
          showHistory: _showHistory,
          onOpenNotifications: () => _openNotifications(context),
        ),
      ),
      OwnerTab.staffWork => StaffWorkPage(
        key: const ValueKey('staffWork'),
        onOpenTeam: () => _openTeam(context),
      ),
      OwnerTab.clients => OwnerCustomersTab(
        key: ValueKey('clients-$_clientsOpened'),
        initialFilter: _clientsFilter,
        onStartBill: _startBillFor,
        onOpenNotifications: () => _openNotifications(context),
      ),
      OwnerTab.appointments => AppointmentsPage(
        key: const ValueKey('appointments'),
        onStartBill: _startBillFromAppointment,
        onOpenNotifications: () => _openNotifications(context),
        notificationCount: switch (ref.watch(appDataProvider).valueOrNull) {
          final d? => bellCount(d, ref.watch(doneNoticesProvider)),
          null => 0,
        },
      ),
    };
    return [for (final tab in _tabs) page(tab)];
  }
}
