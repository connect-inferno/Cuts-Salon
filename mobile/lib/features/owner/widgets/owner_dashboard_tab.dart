import 'package:flutter/material.dart';
import '../../../widgets/app_select_field.dart';
import '../../../widgets/hiding_bars.dart';
import '../../../widgets/app_dialog.dart';

import '../../support/help_page.dart';
import '../../appointments/appointments_page.dart' show UpcomingAppointmentsCard;
import '../../../data/money.dart';
import '../../../data/insights.dart';
import '../../../data/appointment.dart' show Appointment;

import '../../../widgets/liquid_nav_bar.dart';
import '../../../widgets/motion.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../../data/notices.dart' show doneNoticesProvider;
import '../../../data/salon_plan.dart';
import '../../../data/attendance_labels.dart';
import '../../../data/staff_leave.dart';
import '../../../theme.dart';
import '../../../widgets/totals_lock.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/ds.dart';
import '../../auth/auth_provider.dart';
import 'your_plan_page.dart' show openYourPlan;
import 'needs_attention.dart';
import 'staff_work_page.dart' show staffWorkSince;
import 'owner_billing_inventory_expenses_tab.dart' show showAddExpenseDialog;
import 'owner_qr_codes.dart';
import '../../../firebase/salon_qr.dart' show QrKind;
import '../../../widgets/app_sub_page.dart';

/// When a bill was made, as Home's list says it: "3:49 PM" today,
/// "Yesterday, 3:49 PM", or "23 Nov, 3:49 PM" - a time alone read as today.
String billWhenLabel(DateTime? at, DateTime now) {
  if (at == null) return '';
  final t = at.toLocal();
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final time = '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (days == 0) return time;
  if (days == 1) return 'Yesterday, $time';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${t.day} ${months[t.month - 1]}, $time';
}

class OwnerDashboardTab extends ConsumerWidget {
  // Named for where they go rather than for a tab index. The old
  // `onTabSelected(int)` meant this widget had to know that 1 was Billing
  // and 4 was Attendance - numbering that lived in another file and broke
  // silently the moment the tab list was reordered.
  final VoidCallback onOpenBilling;
  final VoidCallback onOpenAttendance;
  // Where the four metric cards go when tapped. Each one answers half a
  // question ("4 bills today") and the page behind it answers the rest
  // ("which four"), so a card that does nothing is a dead end.
  final VoidCallback? onOpenDueBack;
  final VoidCallback? onOpenBills;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onOpenProfile;
  final VoidCallback? onOpenSettings;
  // Where the setup checklist's steps go (see _buildSetupChecklist).
  final VoidCallback? onOpenServices;
  final VoidCallback? onOpenProducts;
  final VoidCallback? onOpenTeam;
  final VoidCallback? onOpenDues;
  /// Set only while Staff work has a tab (a Basic salon).
  final VoidCallback? onOpenStaffWork;
  /// Given the pill, so the list can open under it.
  final ValueChanged<BuildContext>? onSelectBranch;
  final VoidCallback? onOpenAppointments;
  final void Function(Appointment)? onStartBill;

  /// New Bill for a client opened from Needs attention.
  final ValueChanged<Customer>? onStartBillFor;
  // Which branch the header pill is pointed at; null means the whole salon.
  final String? selectedBranchId;

  const OwnerDashboardTab({
    super.key,
    required this.onOpenBilling,
    required this.onOpenAttendance,
    this.onOpenDueBack,
    this.onOpenBills,
    this.onOpenReports,
    this.onOpenNotifications,
    this.onOpenProfile,
    this.onOpenSettings,
    this.onOpenServices,
    this.onOpenProducts,
    this.onOpenTeam,
    this.onOpenDues,
    this.onOpenStaffWork,
    this.onSelectBranch,
    this.onOpenAppointments,
    this.onStartBill,
    this.onStartBillFor,
    this.selectedBranchId,
  });

  // The salon-wide figures come from getDashboardSummary()'s own aggregate
  // queries. There's no per-branch equivalent of that (and no server to add
  // one), so narrowing to a single branch re-derives the same numbers from
  // the already-loaded bills instead - which is why the header pill says
  // which scope you're looking at. Only the bill-derived fields change;
  // attendance/low-stock/pending-approvals stay salon-wide either way.
  DashboardSummary _scopedSummary(AppData state) {
    final salonWide = state.dashboard ?? DashboardSummary.empty();
    final branchId = selectedBranchId;
    if (branchId == null) return salonWide;

    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = todayStart.subtract(const Duration(days: 6));
    final monthStart = DateTime(now.year, now.month, 1);

    final branchBills = state.bills.where((b) => b.branchId == branchId && b.createdAt != null);
    double sumSince(DateTime from) => branchBills
        .where((b) => !b.createdAt!.isBefore(from))
        .fold(0.0, (sum, b) => sum + b.finalAmount);
    final todayBills = branchBills.where((b) => !b.createdAt!.isBefore(todayStart)).toList();
    // Collected, not billed - matches getDashboardSummary's salon-wide
    // version, so a part-paid bill only contributes what was handed over,
    // and a later settlement counts under the method it was paid by.
    double byMethod(String method) => todayBills.fold(0.0, (sum, b) => sum + (b.collectedByMethod[method] ?? 0));

    return DashboardSummary(
      todaySales: sumSince(todayStart),
      weekSales: sumSince(weekStart),
      monthSales: sumSince(monthStart),
      todayCash: byMethod('CASH'),
      todayCard: byMethod('CARD'),
      todayUpi: byMethod('UPI'),
      todayOutstanding: todayBills.fold(0.0, (sum, b) => sum + b.amountDue),
      todayCustomersCount: todayBills.map((b) => b.customerId).where((id) => id.isNotEmpty).toSet().length,
      todayBillCount: todayBills.length,
      todayAttendanceCount: salonWide.todayAttendanceCount,
      lowStockItemCount: salonWide.lowStockItemCount,
      todayPackageUsed: todayBills.fold(0.0, (sum, b) => sum + b.packageAmount),
    );
  }

  // Currency formatting helper
  String _formatCurrency(double amount) {
    final whole = amount.round().toString();
    if (whole.length <= 3) return '₹$whole';
    final last3 = whole.substring(whole.length - 3);
    final rest = whole.substring(0, whole.length - 3);
    final grouped = rest.replaceAllMapped(
      RegExp(r'\B(?=(\d{2})+(?!\d))'),
      (match) => ',',
    );
    return '₹$grouped,$last3';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncData = ref.watch(appDataProvider);

    return asyncData.when(
      loading: () => const AppLoadingView(shape: SkeletonShape.home),
      error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
      data: (state) => Container(
        color: AppTheme.bgSurface,
        child: Column(
          children: [
            _buildHomeHeader(context, ref, state),
            Expanded(child: _buildContent(context, ref, state)),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeHeader(BuildContext context, WidgetRef ref, AppData state) {
    final bell = bellCount(state, ref.watch(doneNoticesProvider));
    Widget circleBtn({
      required IconData icon,
      required String tip,
      required ValueChanged<BuildContext> onTap,
      int badge = 0,
    }) =>
        Tooltip(
          message: tip,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                color: Colors.white,
                shape: const CircleBorder(side: BorderSide(color: AppTheme.borderSubtle)),
                clipBehavior: Clip.antiAlias,
                child: Builder(builder: (button) => InkWell(
                  onTap: () => onTap(button),
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: Icon(icon, size: 19, color: AppTheme.slateDark),
                  ),
                )),
              ),
              Positioned(
                  top: -4,
                  right: -2,
                  child: Blink(
                    count: badge,
                    builder: (alpha) => badge == 0 ? const SizedBox.shrink() : Opacity(
                      opacity: alpha,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                        decoration: const BoxDecoration(color: AppTheme.accentRed, shape: BoxShape.circle),
                        alignment: Alignment.center,
                        child: Text(
                          '$badge',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );

    return SafeArea(
      bottom: false,
      child: HidingHeader(child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 960;
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: _pageWidth(constraints.maxWidth, _threeWide(ref, constraints.maxWidth))),
              child: Padding(
                padding: EdgeInsets.fromLTRB(wide ? 24 : 16, 14, wide ? 24 : 16, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _greeting(ref),
                                  style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.slateDark,
                                    letterSpacing: -0.5,
                                    height: 1.15,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _headerSubtitle(state),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, color: AppTheme.slateLight),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        circleBtn(
                          icon: PhosphorIconsRegular.qrCode,
                          tip: 'Show a QR to a client',
                          onTap: (button) => _chooseQr(context, button),
                        ),
                        const SizedBox(width: 8),
                        circleBtn(
                          icon: PhosphorIconsRegular.bell,
                          tip: 'Notifications',
                          badge: bell,
                          onTap: (_) => onOpenNotifications?.call(),
                        ),
                      ],
                    ),
                    if (state.branches.length > 1) ...[
                      const SizedBox(height: 12),
                      _buildBranchSelector(state),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      )),
    );
  }

  Future<void> _chooseQr(BuildContext context, BuildContext button) async {
    final picked = await showAppChoices<QrKind>(
      anchor: button,
      title: 'Show a QR code',
      options: [
        for (final kind in QrKind.values)
          AppChoiceOption(
            value: kind,
            label: kind.title,
            subtitle: kind.caption,
            icon: kind.icon,
            iconColor: kind == QrKind.payment ? AppTheme.tintTeal : AppTheme.accentOrange,
            iconBackground: kind == QrKind.payment ? AppTheme.tintTealBg : AppTheme.accentOrangeBg,
          ),
      ],
    );
    if (picked == null || !context.mounted) return;
    final kind = picked.value;
    openAppSubPage(context, title: kind.title, subtitle: kind.caption, child: QrDisplayView(kind: kind));
  }

  /// "Glow Studio · Tue, 8 Dec".
  String _headerSubtitle(AppData state) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final now = DateTime.now();
    final date = '${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}';
    final salon = state.settings?.salonName ?? '';
    return salon.isEmpty ? date : '$salon · $date';
  }

  static const _threeColumns = 1240.0;

  static double _pageWidth(double room, bool three) => three ? 1680 : (room >= 960 ? 1160 : 720);

  /// The middle column holds today's work and people. Locked, Basic has none.
  static bool _threeWide(WidgetRef ref, double room) {
    final plan = ref.watch(appDataProvider).valueOrNull?.plan ?? SalonPlan.full;
    return room >= _threeColumns &&
        (!ref.watch(totalsHiddenProvider) || plan.has(SalonFeature.appointments) || plan.has(SalonFeature.attendance));
  }

  Widget _buildContent(BuildContext context, WidgetRef ref, AppData state) {
    final dashboard = _scopedSummary(state);
    final locked = ref.watch(totalsHiddenProvider);

    // The salon's day, in the order the owner asks about it: how today is
    // going (takings, money in, target), what is waiting on them, who is in,
    // and the latest bills. Every figure is said once - the old 2x2 grid of
    // mostly-zero tiles and the separate target and payments cards repeated
    // the takings card. A laptop gets two columns instead of a phone strip.
    final day = [
      locked ? const TotalsLockedCard() : _buildTodaySummary(context, ref, dashboard, state),
      const SizedBox(height: 12),
      _buildQuickActions(context, ref, state.plan),
      const SizedBox(height: 18),
    ];
    final setup = [
      InstallAppCard(salonName: state.settings?.salonName ?? '', role: 'Owner'),
      ..._buildSetupChecklist(state),
    ];
    final people = [
      if (state.plan.has(SalonFeature.appointments) && onOpenAppointments != null && onStartBill != null) ...[
        UpcomingAppointmentsCard(
          onOpenAll: onOpenAppointments!,
          onStartBill: onStartBill!,
          branchId: selectedBranchId,
        ),
        const SizedBox(height: 18),
      ],
      if (!state.plan.isFull && !locked) ..._buildWorkToday(state),
      if (state.plan.has(SalonFeature.attendance)) ..._buildStaffToday(state),
    ];
    // The first few things the bell says need doing; more fit on a laptop.
    NeedsAttentionCard attention(int limit) => NeedsAttentionCard(
      limit: limit,
      onSeeAll: onOpenNotifications,
      onStartBill: onStartBillFor,
      onOpen: (kind) => switch (kind) {
        AttentionKind.planEnding => () => openYourPlan(context),
        AttentionKind.payNotSet => onOpenTeam,
        AttentionKind.dues => onOpenDues,
        AttentionKind.lowStock => onOpenProducts,
        AttentionKind.dueForVisit => onOpenDueBack,
      }?.call(),
    );
    Widget column(List<Widget> children) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 960;
        final three = _threeWide(ref, constraints.maxWidth);
        // Locked, with nothing else for the right side: the bills go there.
        final billsOnly = !three && people.isEmpty;
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: 24.0 + LiquidNavBar.barInset),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: _pageWidth(constraints.maxWidth, three)),
              child: Padding(
                padding: EdgeInsets.fromLTRB(wide ? 24 : 16, 16, wide ? 24 : 16, 0),
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 5, child: column([...day, if (billsOnly) attention(5), ...setup, if (!locked) _buildWeek(state)])),
                          const SizedBox(width: 24),
                          // Lined up with the takings card, under the greeting.
                          Expanded(
                            flex: 4,
                            child: column([
                              if (!three && !billsOnly) attention(5),
                              ...people,
                              if (!three) ..._buildRecentBills(state, count: billsOnly ? 7 : 4).skip(billsOnly ? 1 : 0),
                            ]),
                          ),
                          if (three) ...[
                            const SizedBox(width: 24),
                            Expanded(
                              flex: 4,
                              // Its first row is the gap the other layouts need.
                              child: column([attention(5), ..._buildRecentBills(state, count: 7).skip(1)]),
                            ),
                          ],
                        ],
                      )
                    : column([...day, attention(3), ...setup, ...people, ..._buildRecentBills(state)]),
              ),
            ),
          ),
        );
      },
    );
  }

  // ─── Today ─────────────────────────────────────────────────────────────────

  /// "Good afternoon, Amit" - the page's title.
  String _greeting(WidgetRef ref) {
    final hour = DateTime.now().hour;
    final part = hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');
    final name = (ref.watch(authControllerProvider).name ?? '').trim().split(' ').first;
    return name.isEmpty ? part : '$part, $name';
  }

  /// The jobs this page is opened for, under the takings card.
  Widget _buildQuickActions(BuildContext context, WidgetRef ref, SalonPlan plan) {
    final expenses = plan.has(SalonFeature.expenses), attendance = plan.has(SalonFeature.attendance);
    Widget small(IconData icon, Color color, String label, VoidCallback onPressed) => Expanded(
          child: SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              onPressed: onPressed,
              style: OutlinedButton.styleFrom(backgroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 8)),
              icon: Icon(icon, size: 19, color: color),
              label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
            ),
          ),
        );
    final newBill = SizedBox(
      height: 48,
      child: ElevatedButton.icon(
        onPressed: onOpenBilling,
        icon: const Icon(PhosphorIconsBold.plus, size: 16),
        label: const Text('New bill'),
      ),
    );
    final others = [
      if (expenses)
        small(PhosphorIconsFill.wallet, AppTheme.accentOrange, 'Expense', () => showAddExpenseDialog(context, ref)),
      if (expenses && attendance) const SizedBox(width: 10),
      if (attendance) small(PhosphorIconsFill.userCheck, AppTheme.accentBlue, 'Attendance', onOpenAttendance),
    ];
    if (others.isEmpty) return newBill;
    return LayoutBuilder(
      // One row where there is room: a button the width of a tablet looks lost.
      builder: (context, c) => c.maxWidth >= 480
          ? Row(children: [Expanded(child: newBill), const SizedBox(width: 10), ...others])
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [newBill, const SizedBox(height: 10), Row(children: others)],
            ),
    );
  }

  /// Today's takings, on a solid navy card - the one strong block of
  /// colour on the page - and the
  /// two jobs this page is opened for right under the figure.
  Widget _buildTodaySummary(BuildContext context, WidgetRef ref, DashboardSummary dashboard, AppData state) {
    final bills = dashboard.todayBillCount;
    final clients = dashboard.todayCustomersCount;
    final trend = _lastSevenDays(state);
    return DsCard(
      color: AppTheme.primaryDarker,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text("Today's takings", style: TextStyle(fontSize: 13, color: AppTheme.onNavyMuted)),
              ),
              Text(
                [
                  '$bills bill${bills == 1 ? '' : 's'}',
                  if (state.plan.has(SalonFeature.clients)) '$clients client${clients == 1 ? '' : 's'}',
                ].join(' · '),
                style: const TextStyle(fontSize: 12, color: AppTheme.onNavyMuted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // The comparison drops under the figure when both don't fit.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                DsCountUp(
                  value: dashboard.todaySales,
                  format: _formatCurrency,
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -1.2,
                    height: 1.15,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                _buildDeltaPill(dashboard.todaySales, trend.length >= 2 ? trend[trend.length - 2] : 0),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // Last 7 days' takings, today last.
          _WeekBars(trend, [for (var ago = 6; ago >= 0; ago--) _weekdayShort(ago)]),
          const SizedBox(height: 14),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.16)),
          const SizedBox(height: 12),
          _buildMoneyIn(dashboard),
          const SizedBox(height: 12),
          // Reports says it otherwise.
          if (!state.plan.has(SalonFeature.reports)) ...[
            Row(
              children: [
                const Expanded(child: Text('This month', style: TextStyle(fontSize: 13, color: AppTheme.onNavyMuted))),
                Text(
                  _formatCurrency(dashboard.monthSales),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          _buildTargetLine(context, ref, dashboard.todaySales, state.settings?.dailyRevenueTarget ?? 0),
        ],
      ),
    );
  }

  /// Takings for each of the last 7 days (oldest first, today last), from
  /// the loaded bills, scoped to the selected branch like the rest of Home.
  List<double> _lastSevenDays(AppData state) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final totals = List<double>.filled(7, 0);
    for (final b in state.bills) {
      final at = b.createdAt;
      if (at == null) continue;
      if (selectedBranchId != null && b.branchId != selectedBranchId) continue;
      final day = DateTime(at.year, at.month, at.day);
      final ago = today.difference(day).inDays;
      if (ago >= 0 && ago < 7) totals[6 - ago] += b.finalAmount;
    }
    return totals;
  }

  String _weekdayShort(int daysAgo) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[DateTime.now().subtract(Duration(days: daysAgo)).weekday - 1];
  }

  /// "+₹150 vs yesterday" in green, or the fall in red - how today compares
  /// is the first question after "how much".
  Widget _buildDeltaPill(double today, double yesterday) {
    // Before the first bill, a red "-₹1,800" would be bad news about nothing.
    if (today == 0 && yesterday > 0) {
      return Text('Yesterday ${_formatCurrency(yesterday)}', style: const TextStyle(fontSize: 13, color: AppTheme.onNavyMuted));
    }
    final diff = today - yesterday;
    final up = diff >= 0;
    final color = diff == 0 ? AppTheme.onNavyMuted : (up ? AppTheme.onNavyGood : AppTheme.onNavyBad);
    final label = diff == 0
        ? 'Same as yesterday'
        : '${up ? '+' : '-'}${_formatCurrency(diff.abs())} vs yesterday';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(16)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (diff != 0) ...[
            Icon(up ? PhosphorIconsBold.trendUp : PhosphorIconsBold.trendDown, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }

  Widget _buildBranchSelector(AppData state) {
    final selected = state.branches.where((b) => b.id == selectedBranchId);
    final label = selected.isNotEmpty ? selected.first.name : 'All branches';
    return Material(
      color: Colors.white,
      shape: const StadiumBorder(side: BorderSide(color: AppTheme.borderSubtle)),
      clipBehavior: Clip.antiAlias,
      child: Builder(builder: (pill) => InkWell(
        onTap: onSelectBranch == null ? null : () => onSelectBranch!(pill),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(PhosphorIconsRegular.storefront, size: 15, color: AppTheme.slateMedium),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
              const SizedBox(width: 4),
              const Icon(PhosphorIconsRegular.caretDown, size: 12, color: AppTheme.slateLight),
            ],
          ),
        ),
      )),
    );
  }

  // ─── Setup checklist ──────────────────────────────────────────────────────

  /// "Get your salon ready": the four things a salon fresh from Add Salon
  /// needs before the app is useful. A brand-new owner used to land on a
  /// dashboard of zeros with nothing saying where to start. Each step ticks
  /// itself off from the salon's real data, and the card disappears for good
  /// once all four are done - there's nothing to dismiss or store.
  List<Widget> _buildSetupChecklist(AppData state) {
    final settings = state.settings;
    final steps = [
      (
        done: (settings?.phone?.trim().isNotEmpty ?? false) && (settings?.address?.trim().isNotEmpty ?? false),
        title: "Add your salon's phone and address",
        detail: 'They appear on bills',
        onTap: onOpenSettings,
      ),
      (
        done: state.services.isNotEmpty,
        title: 'Add your services and prices',
        detail: 'Haircut, colour, facial...',
        onTap: onOpenServices,
      ),
      (
        done: state.employees.length > 1,
        title: 'Add your staff',
        detail: 'So each bill says who did the work',
        onTap: onOpenTeam,
      ),
      (
        done: state.bills.isNotEmpty,
        title: 'Make your first bill',
        detail: 'Tick the services, say who did them, take payment',
        onTap: onOpenBilling,
      ),
    ];
    final doneCount = steps.where((s) => s.done).length;
    if (doneCount == steps.length) return const [];

    return [
      DsCard(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DsSectionTitle('Get your salon ready', actionLabel: '$doneCount of ${steps.length}'),
            const SizedBox(height: 10),
            DsProgressBar(value: doneCount / steps.length),
            const SizedBox(height: 6),
            for (final step in steps)
              InkWell(
                onTap: step.done ? null : step.onTap,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Icon(
                        step.done ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle,
                        size: 20,
                        color: step.done ? AppTheme.accentGreen : AppTheme.borderStrong,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              step.title,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: step.done ? AppTheme.textMuted : AppTheme.slateDark,
                              ),
                            ),
                            if (!step.done)
                              Text(step.detail, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                          ],
                        ),
                      ),
                      if (!step.done)
                        const Icon(PhosphorIconsRegular.caretRight, size: 14, color: AppTheme.textMuted),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  // ─── Numbers ──────────────────────────────────────────────────────────────

  /// Four figures in one card, split by hairlines - compact tiles with the
  /// icon beside the number, so the card is a glance, not a screenful.
  // ─── Recent bills ─────────────────────────────────────────────────────────

  Widget _homeSectionHeader(String title, String actionLabel, VoidCallback? onTap) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.slateDark,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            _seeAll(actionLabel, onTap),
          ],
        ),
      );

  Widget _statusBadge(String label, {required Color bg, required Color fg}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
      );

  /// Big screens: the last seven days - takings, what sold most, who earned.
  Widget _buildWeek(AppData state) {
    final bills = selectedBranchId == null ? state.bills : state.bills.where((b) => b.branchId == selectedBranchId).toList();
    final week = lastSevenDays(bills, DateTime.now());
    if (week.bills == 0) return const SizedBox.shrink();
    const heading = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark);
    List<Widget> ranked(List<SoldLine> lines) => [
          for (final line in lines.take(5)) ...[
            DsValueRow(label: '${line.name} × ${line.count}', value: _formatCurrency(line.sales)),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: lines.first.sales <= 0 ? 0 : (line.sales / lines.first.sales).clamp(0.0, 1.0),
                minHeight: 5,
                color: AppTheme.primaryBlue,
                backgroundColor: AppTheme.bgMuted,
              ),
            ),
            const SizedBox(height: 6),
          ],
        ];
    return DsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DsSectionTitle('Last ${week.days} days', actionLabel: state.plan.has(SalonFeature.reports) ? 'Reports' : null, onAction: onOpenReports),
          const SizedBox(height: 4),
          Text(
            '${_formatCurrency(week.takings)} from ${week.bills} bill${week.bills == 1 ? '' : 's'}'
            ' · ${_formatCurrency(week.takings / week.bills)} a bill',
            style: const TextStyle(fontSize: 14, color: AppTheme.slateLight),
          ),
          const SizedBox(height: 14),
          DsColumns(
            minColumnWidth: 220,
            gap: 24,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [const Text('Sold most', style: heading), ...ranked(week.sold)],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [const Text('Work done by', style: heading), ...ranked(week.team)],
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildRecentBills(AppData state, {int count = 4}) {
    final bills = [...state.bills]..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    final recent = bills.take(count).toList();
    if (recent.isEmpty) return const [];
    return [
      const SizedBox(height: 20),
      _homeSectionHeader('Recent bills', 'All bills', onOpenBills),
      DsCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (var i = 0; i < recent.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
              _billRow(recent[i]),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _billRow(Bill bill) {
    // A walk-in has no name to show, so who did it and what lead instead.
    final walkIn = bill.isWalkIn && bill.doneBy.isNotEmpty;
    final name = walkIn
        ? bill.doneBy
        : (bill.customerName?.isNotEmpty ?? false) ? bill.customerName! : kWalkInName;
    final services = bill.itemCount;
    final detail = [
      if (walkIn) bill.whatDone,
      bill.invoiceNumber,
      billWhenLabel(bill.createdAt, DateTime.now()),
      if (!walkIn && services > 0) '$services item${services == 1 ? '' : 's'}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      child: Row(
        children: [
          DsAvatar(name),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: AppTheme.slateLight, height: 1.3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _formatCurrency(bill.finalAmount),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.slateDark,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              bill.isFullyPaid
                  ? _statusBadge('Paid', bg: AppTheme.accentGreenBg, fg: AppTheme.accentGreen)
                  : _statusBadge('${_formatCurrency(bill.amountDue)} due', bg: AppTheme.accentAmberBg, fg: AppTheme.accentAmber),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Staff today ──────────────────────────────────────────────────────────

  /// Basic: who did how much today. Tapping it opens Staff work.
  List<Widget> _buildWorkToday(AppData state) {
    final now = DateTime.now();
    final work = staffWorkSince(
      state.bills.where((b) => selectedBranchId == null || b.branchId == selectedBranchId),
      DateTime(now.year, now.month, now.day),
    );
    final people = state.employees.where((e) => work.containsKey(e.id)).toList()
      ..sort((a, b) => work[b.id]!.amount.compareTo(work[a.id]!.amount));
    return [
      const SizedBox(height: 18),
      _homeSectionHeader('Work today', 'Staff work', onOpenStaffWork),
      DsCard(
        padding: EdgeInsets.zero,
        child: people.isEmpty
            ? const DsListRow(title: 'No bills yet today', subtitle: 'Who did what shows here as you bill')
            : Column(
                children: [
                  for (final (i, e) in people.indexed) ...[
                    if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
                    DsListRow(
                      leading: DsAvatar(e.name),
                      title: e.name,
                      subtitle: '${work[e.id]!.bills} bill${work[e.id]!.bills == 1 ? '' : 's'}',
                      trailing: Text(
                        _formatCurrency(work[e.id]!.amount),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                      ),
                      onTap: onOpenStaffWork,
                    ),
                  ],
                ],
              ),
      ),
    ];
  }

  List<Widget> _buildStaffToday(AppData state) {
    final staff = state.employees.where((e) => e.active).toList();
    if (staff.isEmpty) return const [];
    final now = DateTime.now();
    AttendanceRecord? todayFor(String id) {
      for (final a in state.attendance) {
        final d = a.date;
        if (a.employeeId == id && d != null && d.year == now.year && d.month == now.month && d.day == now.day) return a;
      }
      return null;
    }

    String shortTime(DateTime? t) {
      if (t == null) return '';
      final local = t.toLocal();
      final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
      final m = local.minute.toString().padLeft(2, '0');
      return '$h:$m';
    }

    return [
      const SizedBox(height: 18),
      _homeSectionHeader('Staff today', 'Attendance', onOpenAttendance),
      DsCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (var i = 0; i < staff.length && i < 6; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
              () {
                final emp = staff[i];
                final rec = todayFor(emp.id);
                final pill = rec?.clockOut != null
                    ? _statusBadge('Left ${_timeLabel(rec!.clockOut)}', bg: AppTheme.bgMuted, fg: AppTheme.slateMedium)
                    : switch (rec?.status) {
                        'PRESENT' => _statusBadge(
                            rec?.clockIn != null ? 'In since ${shortTime(rec!.clockIn)}' : 'Present',
                            bg: AppTheme.accentGreenBg,
                            fg: AppTheme.accentGreen,
                          ),
                        'LATE' => _statusBadge(
                            rec?.clockIn != null ? 'Late · ${shortTime(rec!.clockIn)}' : 'Late',
                            bg: AppTheme.accentAmberBg,
                            fg: AppTheme.accentAmber,
                          ),
                        'ABSENT' => _statusBadge('Absent', bg: AppTheme.accentRedBg, fg: AppTheme.accentRed),
                        final s? when isOffStatus(s) =>
                          _statusBadge(attendanceStatusLabel(s), bg: AppTheme.bgMuted, fg: AppTheme.slateMedium),
                        _ => _statusBadge(holidayOn(state.settings, now) != null ? 'Holiday' : 'Not in yet', bg: AppTheme.bgMuted, fg: AppTheme.slateMedium),
                      };
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                  child: Row(
                    children: [
                      DsAvatar(emp.name),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              emp.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                            ),
                            if (emp.roleTitle.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                emp.roleTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13, color: AppTheme.slateLight),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      pill,
                    ],
                  ),
                );
              }(),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _seeAll(String label, VoidCallback? onTap) {
    if (onTap == null) return const SizedBox.shrink();
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.primaryBlue)),
      ),
    );
  }

  String _timeLabel(DateTime? t) {
    if (t == null) return '';
    final local = t.toLocal();
    final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final m = local.minute.toString().padLeft(2, '0');
    return '$h:$m ${local.hour < 12 ? 'AM' : 'PM'}';
  }

  /// Sets (or clears) the salon's daily takings goal.
  ///
  /// This is one field on the `settings` document AppData already carries, so
  /// saving it costs a single write and the card re-renders off the patched
  /// snapshot - no reload, no extra read. Owner-only by firestore.rules,
  /// which is the same gate every other settings write goes through.
  void _showDailyTargetDialog(BuildContext context, WidgetRef ref, double current) {
    final controller = TextEditingController(text: current > 0 ? current.round().toString() : '');
    var saving = false;
    var bad = false;

    showAppDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          title: 'Daily revenue target',
          subtitle: 'What the salon aims to take in a day',
          actions: AppDialogActions(
            submitLabel: 'Save target',
            submitting: saving,
            onSubmit: () async {
                      final raw = controller.text.trim();
                      // Empty clears the target; anything else has to be a
                      // number, so a typo cannot silently write 0 and make
                      // the card claim the goal was met at the first rupee.
                      final value = raw.isEmpty ? 0.0 : double.tryParse(raw);
                      if (value == null || value < 0) {
                        setDialogState(() => bad = true);
                        return;
                      }
                      setDialogState(() => saving = true);
                      try {
                        await ref
                            .read(appDataProvider.notifier)
                            .updateSettings({'dailyRevenueTarget': value});
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setDialogState(() => saving = false);
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text(e.toString()),
                              backgroundColor: AppTheme.accentRed,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      }
                    },
          ),
          child: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            autofocus: true,
            onChanged: (_) => setDialogState(() => bad = false),
            decoration: InputDecoration(
              labelText: 'Target (₹)',
              errorText: bad ? 'Enter a number, or leave it empty to clear the target.' : null,
              errorMaxLines: 2,
              helperText: 'Leave it empty to show your daily average instead.',
              helperMaxLines: 2,
            ),
          ),
        ),
      ),
    );
  }

  /// The daily target as one line under the takings: a thin bar and what is
  /// left, or an offer to set one. Tapping either opens the same dialog.
  Widget _buildTargetLine(BuildContext context, WidgetRef ref, double actual, double target) {
    void edit() => _showDailyTargetDialog(context, ref, target);
    if (target <= 0) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: edit,
          style: TextButton.styleFrom(
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          ),
          icon: const Icon(PhosphorIconsRegular.target, size: 16),
          label: const Text('Set a daily target'),
        ),
      );
    }
    final reached = actual >= target;
    return InkWell(
      onTap: edit,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DsProgressBar(value: (actual / target).clamp(0.0, 1.0), onNavy: true),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    reached
                        ? 'Daily target of ${_formatCurrency(target)} reached'
                        : '${_formatCurrency(actual)} of ${_formatCurrency(target)} daily target',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: reached ? FontWeight.w600 : FontWeight.w400,
                      color: reached ? AppTheme.onNavyGood : AppTheme.onNavyMuted,
                    ),
                  ),
                ),
                const Text('Edit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Money handed over today, by method, and what is still owed on today's
  /// bills - one row inside the takings card rather than a second card.
  Widget _buildMoneyIn(DashboardSummary dashboard) {
    // Card isn't offered at checkout any more, but a pay-later balance can
    // still be settled by card, so it shows on a day that has some.
    final card = dashboard.todayCard;
    // Billed today but not handed over - owed, so not in the collected money.
    final pending = dashboard.todayOutstanding;
    Widget figure(String label, double v, {Color? color}) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.onNavyMuted)),
              const SizedBox(height: 2),
              Text(
                _formatCurrency(v),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: color ?? Colors.white,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
    // Neither package line is more money: credit spent was paid for when it
    // was sold, and a package sold today is already in Cash or UPI.
    final notes = [
      if (dashboard.todayPackageUsed > 0) '${_formatCurrency(dashboard.todayPackageUsed)} paid from packages',
      if (dashboard.todayPackageSold > 0) 'includes ${_formatCurrency(dashboard.todayPackageSold)} of packages sold',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            figure('Cash', dashboard.todayCash),
            figure('UPI', dashboard.todayUpi),
            if (card > 0) figure('Card', card),
            figure('Due', pending, color: pending > 0 ? AppTheme.onNavyDue : null),
          ],
        ),
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(notes.join('  ·  '), style: const TextStyle(fontSize: 12, color: AppTheme.onNavyMuted)),
        ],
      ],
    );
  }
}

/// A small area sparkline: light blue line and a soft fill on the navy card, a dot on
/// today's value. Draws a flat baseline when every day is zero.
/// The last 7 days as bars, each with its amount: what sold on which day,
/// without a tap. They grow in once, when Home opens.
class _WeekBars extends StatelessWidget {
  final List<double> values;
  final List<String> days;

  const _WeekBars(this.values, this.days);

  @override
  Widget build(BuildContext context) {
    final most = values.fold<double>(0, (a, b) => a > b ? a : b);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 500),
      curve: Curves.easeOutCubic,
      builder: (context, grown, _) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, value) in values.indexed)
            Expanded(
              child: Semantics(
                label: '${days[i]}, ${formatInr(value)}',
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value == 0 ? '' : formatInrCompact(value),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: i == values.length - 1 ? Colors.white : AppTheme.onNavyMuted),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        height: most == 0 ? 3 : 3 + 45 * (value / most) * grown,
                        constraints: const BoxConstraints(maxWidth: 34),
                        decoration: BoxDecoration(
                          color: i == values.length - 1 ? Colors.white : AppTheme.onNavyLine.withValues(alpha: value == 0 ? 0.3 : 0.6),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        days[i],
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: i == values.length - 1 ? FontWeight.w700 : FontWeight.w400,
                          color: i == values.length - 1 ? Colors.white : AppTheme.onNavyMuted,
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
}
