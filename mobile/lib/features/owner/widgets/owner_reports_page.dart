import 'dart:math' as math;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../firebase/salon_firestore.dart' show SalonFirestore;
import '../../../data/expenses_provider.dart';
import '../../../data/insights.dart';
import '../../../data/insights_provider.dart';
import '../../../data/models.dart';
import '../../../data/money.dart';
import '../../../data/service_menu.dart';
import '../../../data/report_insights.dart';
import '../../../data/report_summary.dart';
import '../../../data/salary_provider.dart';
import '../../../router.dart';
import '../../../theme.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/csv_export.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/open_link.dart';
import 'client_retention_report.dart';
import 'insight_charts.dart';
import 'owner_billing_inventory_expenses_tab.dart' show showAddExpenseDialog;
import 'owner_customers_employees_tab.dart' show OwnerCustomerDetailPage, daysSinceVisit;
import 'owner_insights.dart';

/// Reports: one month at a time, in seven sections - Overview, Takings,
/// Profit, Expenses, Team & services, Clients, Stock. Overview is the scorecard and
/// the "what to work on" list; each other section opens with its answer in
/// one sentence, then the charts and lists behind it.
///
/// Every figure for a month comes from that month's monthlyStats rollup
/// (data/insights.dart), never from the loaded bills, which are capped at
/// the newest 300 - that is what made the old page's numbers disagree.
/// Things that only exist "as of now" (who to call back, money owed, stock)
/// say so.
class OwnerReportsTab extends ConsumerStatefulWidget {
  final VoidCallback? onOpenNotifications;

  /// New bill for a client opened from the Clients section.
  final ValueChanged<Customer>? onStartBill;

  const OwnerReportsTab({super.key, this.onOpenNotifications, this.onStartBill});

  @override
  ConsumerState<OwnerReportsTab> createState() => _OwnerReportsTabState();
}

enum ReportSection {
  overview('Overview', PhosphorIconsRegular.squaresFour),
  takings('Takings', PhosphorIconsRegular.currencyInr),
  profit('Profit', PhosphorIconsRegular.scales),
  expenses('Expenses', PhosphorIconsRegular.wallet),
  team('Team & services', PhosphorIconsRegular.usersThree),
  clients('Clients', PhosphorIconsRegular.addressBook),
  stock('Stock', PhosphorIconsRegular.package);

  const ReportSection(this.title, this.icon);
  final String title;
  final IconData icon;
}

/// How far back the month stepper goes: the twelve months insightsProvider
/// loads (plus the one before the oldest, for its comparison).
const _kMonthsBack = 11;

class _OwnerReportsTabState extends ConsumerState<OwnerReportsTab> {
  late DateTime _month;
  ReportSection _section = ReportSection.overview;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
  }

  DateTime get _thisMonth {
    final now = DateTime.now();
    return DateTime(now.year, now.month, 1);
  }

  DateTime get _oldestMonth => DateTime(_thisMonth.year, _thisMonth.month - _kMonthsBack, 1);
  DateTime get _prevMonth => DateTime(_month.year, _month.month - 1, 1);

  void _stepMonth(int by) {
    setState(() => _month = DateTime(_month.year, _month.month + by, 1));
    // Sign-in loads attendance only from the 1st of last month; an older
    // month needs its own records for Team's hours.
    if (_month.isBefore(SalonFirestore.attendanceWindowStart(DateTime.now()))) {
      ref.read(appDataProvider.notifier).loadAttendanceSince(_month);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(appDataProvider);
    return asyncData.when(
      loading: () => const AppLoadingView(shape: SkeletonShape.report),
      error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
      data: (state) {
        final insightsAsync = ref.watch(insightsProvider);
        return LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 900;
          final insights = insightsAsync.valueOrNull;
          final summary = insights == null ? null : _Summary.of(state, insights, _month, _prevMonth, ref);

          Widget sectionBody() {
            if (insightsAsync.hasError && insights == null) {
              return _NotAvailable(error: insightsAsync.error!, onRetry: () => ref.invalidate(insightsProvider));
            }
            if (insights == null || summary == null) return const _SectionSkeleton();
            return _sectionContent(context, state, insights, summary);
          }

          final banner = insights != null && insights.needsBackfill(oldestLoadedBill(state))
              ? const Padding(padding: EdgeInsets.only(bottom: 14), child: InsightsBackfillBanner())
              : const SizedBox.shrink();

          if (wide) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 280,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _monthStepper(),
                        const SizedBox(height: 14),
                        _SectionIndex(
                          selected: _section,
                          answers: summary?.indexAnswers,
                          onSelect: (s) => setState(() => _section = s),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 40),
                      children: [
                        banner,
                        sectionBody(),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            children: [
              _monthStepper(),
              const SizedBox(height: 12),
              _SectionChips(selected: _section, onSelect: (s) => setState(() => _section = s)),
              const SizedBox(height: 16),
              banner,
              sectionBody(),
            ],
          );
        });
      },
    );
  }

  Widget _monthStepper() {
    final canBack = _month.isAfter(_oldestMonth);
    final canForward = _month.isBefore(_thisMonth);
    return DsCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        children: [
          IconButton(
            key: const Key('reportsPrevMonth'),
            tooltip: 'Previous month',
            onPressed: canBack ? () => _stepMonth(-1) : null,
            icon: const Icon(PhosphorIconsBold.caretLeft, size: 15),
          ),
          Expanded(
            child: Text(
              '${reportMonthName(_month)} ${_month.year}',
              key: const Key('reportsMonth'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
            ),
          ),
          IconButton(
            key: const Key('reportsNextMonth'),
            tooltip: 'Next month',
            onPressed: canForward ? () => _stepMonth(1) : null,
            icon: const Icon(PhosphorIconsBold.caretRight, size: 15),
          ),
        ],
      ),
    );
  }

  Widget _sectionContent(BuildContext context, AppData state, InsightsData insights, _Summary s) {
    void openClient(Customer c) => pushAppRoute(
          context,
          OwnerCustomerDetailPage(customerId: c.id, onStartBill: widget.onStartBill),
        );
    return switch (_section) {
      ReportSection.overview => _OverviewSection(s: s, month: _month,
          onOpen: (section) => setState(() => _section = section)),
      ReportSection.takings => _TakingsSection(s: s, state: state, insights: insights, month: _month,
          onExport: () => _exportMonth(context, state)),
      ReportSection.profit => _ProfitSection(s: s, insights: insights, month: _month),
      ReportSection.expenses => _ExpensesSection(s: s, month: _month),
      ReportSection.team => _TeamSection(s: s, state: state, month: _month),
      ReportSection.clients => _ClientsSection(s: s, state: state, insights: insights, month: _month, onOpenClient: openClient),
      ReportSection.stock => _StockSection(s: s, state: state),
    };
  }

  /// The month's bills as a spreadsheet, one row per line. From the bills
  /// on this device (the newest 300), so an older month can be partial - the
  /// message says so.
  Future<void> _exportMonth(BuildContext context, AppData state) async {
    final messenger = ScaffoldMessenger.of(context);
    final next = DateTime(_month.year, _month.month + 1, 1);
    final bills = state.bills
        .where((b) => b.createdAt != null && !b.createdAt!.isBefore(_month) && b.createdAt!.isBefore(next))
        .toList()
      ..sort((a, b) => b.createdAt!.compareTo(a.createdAt!));
    if (bills.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('No bills on this device for that month.')));
      return;
    }
    final branchNames = {for (final b in state.branches) b.id: b.name};
    final rows = <List<Object?>>[
      ['Invoice', 'Date', 'Branch', 'Client', 'Type', 'Item', 'Qty', 'Unit price', 'Line discount', 'Line total',
        'Performed by', 'Commission', 'Bill total', 'Paid', 'Balance', 'Payment method'],
    ];
    for (final bill in bills) {
      final d = bill.createdAt!;
      final date = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final head = [bill.invoiceNumber, date, branchNames[bill.branchId] ?? bill.branchId, bill.customerName ?? ''];
      final tail = [bill.finalAmount.toStringAsFixed(2), bill.amountPaid.toStringAsFixed(2),
        bill.amountDue.toStringAsFixed(2), paymentMethodLabel(bill.paymentMethod)];
      if (bill.items.isEmpty) {
        rows.add([...head, '', '', '', '', '', '', '', '', ...tail]);
      }
      for (final item in bill.items) {
        rows.add([
          ...head,
          item.type == 'SERVICE' ? 'Service' : 'Product',
          item.serviceName ?? item.productName ?? '',
          item.quantity,
          item.unitPrice.toStringAsFixed(2),
          item.discountAmount.toStringAsFixed(2),
          (item.unitPrice * item.quantity - item.discountAmount).toStringAsFixed(2),
          item.employeeName ?? state.employeeById(item.employeeId)?.name ?? '',
          item.calculatedCommission.toStringAsFixed(2),
          ...tail,
        ]);
      }
    }
    final oldest = oldestLoadedBill(state);
    final partial = oldest != null && oldest.isAfter(_month);
    final filename = 'bills-${_month.year}-${_month.month.toString().padLeft(2, '0')}.csv';
    try {
      final result = await exportCsv(filename, toCsv(rows));
      if (!mounted) return;
      final what = switch (result) {
        CsvExportResult.downloaded => 'Downloaded $filename',
        CsvExportResult.copiedToClipboard => 'Copied as CSV - paste into a spreadsheet',
        CsvExportResult.shared => '$filename ready - save it or send it from the share menu',
      };
      messenger.showSnackBar(SnackBar(
        content: Text(partial ? '$what. Only the bills on this device - older ones from that month are not included.' : what),
      ));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $e'), backgroundColor: AppTheme.accentRed));
    }
  }
}

// ---------------------------------------------------------------------------
// The month's figures, worked out once so the index and the sections agree
// ---------------------------------------------------------------------------

class _Summary {
  final RollupStats cur;
  final RollupStats prev;
  final DateTime month;
  final DateTime prevMonth;
  final List<StaffMonth> staff;
  final List<ServiceMonth> services;
  final ClientRetentionStats retention;
  final double owed;
  final StockInsights stock;
  final MonthPnl? pnl;
  final MonthPnl? prevPnl;
  final bool pnlLoading;
  final List<ReportKpi> scorecard;
  final List<ReportAdvice> advice;
  final DuesAging dues;

  _Summary({
    required this.cur,
    required this.prev,
    required this.month,
    required this.prevMonth,
    required this.staff,
    required this.services,
    required this.retention,
    required this.owed,
    required this.stock,
    required this.pnl,
    required this.prevPnl,
    required this.pnlLoading,
    required this.scorecard,
    required this.advice,
    required this.dues,
  });

  static _Summary of(AppData state, InsightsData insights, DateTime month, DateTime prevMonth, WidgetRef ref) {
    final now = DateTime.now();
    final cur = insights.month(month);
    final expenses = ref.watch(expensesProvider);
    final salaries = ref.watch(salaryRecordsProvider);
    final pnlLoading = expenses.isLoading || salaries.isLoading;
    List<MonthPnl>? pnl;
    if (!pnlLoading) {
      pnl = computePnl(
        months: [prevMonth, month],
        rollups: insights.months,
        expenses: expenses.valueOrNull ?? const [],
        salaries: salaries.valueOrNull ?? const [],
      );
    }
    final prev = insights.month(prevMonth);
    final staff = computeStaffMonth(
      employees: state.employees,
      attendance: state.attendance,
      month: cur,
      monthStartDate: month,
    );
    final services = topServices(cur, {for (final s in state.services) s.id: billLineName(s, state.services)});
    final retention = computeRetention(state.customers, now);
    final owed = state.customers.fold<double>(0, (s, c) => s + c.outstandingBalance);
    final stock = computeStockInsights(state.inventory, state.bills, now);
    final dues = computeDuesAging(state.unpaidBills, state.customers, now);
    final details = computeClientDetails(state.customers);
    final idle = stock.notSelling;
    return _Summary(
      cur: cur,
      prev: prev,
      month: month,
      prevMonth: prevMonth,
      staff: staff,
      services: services,
      retention: retention,
      owed: owed,
      stock: stock,
      pnl: pnl?.last,
      prevPnl: pnl?.first,
      pnlLoading: pnlLoading,
      dues: dues,
      scorecard: monthScorecard(
        cur: cur, prev: prev, month: month, prevMonth: prevMonth, now: now, pnl: pnl?.last, prevPnl: pnl?.first),
      advice: monthAdvice(AdviceInput(
        cur: cur,
        prev: prev,
        month: month,
        prevMonth: prevMonth,
        now: now,
        pnl: pnl?.last,
        visitedClients: retention.visited,
        oneTimeClients: retention.oneTime,
        atRiskClients: retention.count(RecencyBand.red),
        totalClients: details.total,
        whatsappOptIn: details.whatsappOptIn,
        whatsappReady: state.settings?.whatsappReady ?? false,
        owed: owed,
        owedOver30Days: dues.days31to60 + dues.over60,
        productsRunningOut: stock.runningOut.length,
        idleStockValue: idle.fold<double>(0, (s, p) => s + p.valueAtCost),
        idleStockCount: idle.length,
        staff: [for (final x in staff) (x.employee.name, x.sales)],
        services: [for (final x in services) (x.name, x.takings)],
      )),
    );
  }

  int get runningOut => stock.runningOut.length;

  int get toFix => advice.where((a) => a.tone != AdviceTone.good).length;

  Map<ReportSection, String> get indexAnswers => {
        ReportSection.overview: !cur.hasData
            ? 'No bills yet'
            : toFix == 0
                ? 'Nothing needs fixing'
                : '${toFix == 1 ? '1 thing' : '$toFix things'} to work on',
        ReportSection.takings: cur.sales > 0 ? '${formatInr(cur.sales)} taken' : 'No takings yet',
        ReportSection.profit: pnlLoading || pnl == null
            ? 'Working it out...'
            : pnl!.profit < 0
                ? 'Loss of ${formatInr(-pnl!.profit)}'
                : '${formatInr(pnl!.profit)} left after costs${pnl!.payrollEstimated ? ', before salaries' : ''}',
        ReportSection.expenses: pnlLoading || pnl == null
            ? 'Adding it up...'
            : pnl!.expenses > 0
                ? '${formatInr(pnl!.expenses)} spent'
                : 'Nothing logged yet',
        ReportSection.team: staff.isNotEmpty && staff.first.sales > 0
            ? '${staff.first.employee.name} earned most'
            : 'No staff takings yet',
        ReportSection.clients: '${retention.toContact} to call back',
        ReportSection.stock: runningOut > 0 ? '$runningOut running out' : 'Nothing running out',
      };
}

// ---------------------------------------------------------------------------
// Navigation: index (wide) and chips (phone)
// ---------------------------------------------------------------------------

class _SectionIndex extends StatelessWidget {
  final ReportSection selected;
  final Map<ReportSection, String>? answers;
  final ValueChanged<ReportSection> onSelect;
  const _SectionIndex({required this.selected, required this.answers, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return DsCard(
      padding: const EdgeInsets.all(6),
      child: Column(
        children: [
          for (final s in ReportSection.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Material(
                color: s == selected ? AppTheme.primaryLight : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  key: Key('reportsIndex_${s.name}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onSelect(s),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                    child: Row(
                      children: [
                        Icon(s.icon, size: 18, color: s == selected ? AppTheme.primaryBlue : AppTheme.slateLight),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.title,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: s == selected ? AppTheme.primaryBlue : AppTheme.slateDark,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                answers?[s] ?? ' ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionChips extends StatelessWidget {
  final ReportSection selected;
  final ValueChanged<ReportSection> onSelect;
  const _SectionChips({required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (var i = 0; i < ReportSection.values.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Builder(builder: (context) {
              final s = ReportSection.values[i];
              final isSelected = s == selected;
              return Material(
                color: isSelected ? AppTheme.primaryBlue : Colors.white,
                shape: StadiumBorder(
                  side: BorderSide(color: isSelected ? AppTheme.primaryBlue : AppTheme.borderSubtle),
                ),
                elevation: isSelected ? 0 : 0.5,
                shadowColor: const Color(0xFF101828).withValues(alpha: 0.06),
                child: InkWell(
                  key: Key('reportsChip_${s.name}'),
                  customBorder: const StadiumBorder(),
                  onTap: () => onSelect(s),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Text(
                      s.title,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                        color: isSelected ? Colors.white : AppTheme.slateMedium,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared section pieces
// ---------------------------------------------------------------------------

List<DateTime> _sixMonthsTo(DateTime m) => [for (var i = 5; i >= 0; i--) DateTime(m.year, m.month - i, 1)];

class _TrendPill extends StatelessWidget {
  final int trend;
  final String? text;
  const _TrendPill({required this.trend, this.text});

  static String? formatPct(String? change) {
    if (change == null) return null;
    final m = RegExp(r'[+-]?\d+%').firstMatch(change);
    if (m == null) return null;
    return m.group(0)!.replaceFirst('+', '').replaceFirst('-', '');
  }

  @override
  Widget build(BuildContext context) {
    final pct = formatPct(text);
    if (trend == 0 || pct == null) return const SizedBox.shrink();
    final up = trend > 0;
    final bg = up ? const Color(0xFFE8F7EE) : const Color(0xFFFEECEC);
    final fg = up ? AppTheme.accentGreen : AppTheme.accentRed;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(
        '${up ? '▲' : '▼'} $pct',
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}

class _SlimBar extends StatelessWidget {
  final double fraction;
  final Color color;
  const _SlimBar(this.fraction, {this.color = AppTheme.primaryBlue});

  @override
  Widget build(BuildContext context) {
    const height = 5.0;
    final f = fraction.clamp(0.0, 1.0);
    return LayoutBuilder(builder: (context, c) {
      return Stack(
        children: [
          Container(
            height: height,
            width: c.maxWidth,
            decoration: BoxDecoration(color: const Color(0xFFF1F2F4), borderRadius: BorderRadius.circular(height / 2)),
          ),
          if (f > 0)
            Container(
              height: height,
              width: math.max(height, c.maxWidth * f),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height / 2)),
            ),
        ],
      );
    });
  }
}

class _StackedRatioBar extends StatelessWidget {
  final List<(Color color, double value)> segments;
  const _StackedRatioBar(this.segments);

  @override
  Widget build(BuildContext context) {
    const height = 10.0;
    final nonZero = [for (final s in segments) if (s.$2 > 0) s];
    final total = nonZero.fold<double>(0, (sum, s) => sum + s.$2);
    if (total <= 0) {
      return Container(
        height: height,
        decoration: BoxDecoration(color: const Color(0xFFF1F2F4), borderRadius: BorderRadius.circular(height / 2)),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            for (var i = 0; i < nonZero.length; i++) ...[
              if (i > 0) const SizedBox(width: 2),
              Expanded(
                flex: math.max(1, (nonZero[i].$2 / total * 1000).round()),
                child: Container(color: nonZero[i].$1),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _KVRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool showTopBorder;
  const _KVRow(
    this.label,
    this.value, {
    this.valueColor,
    this.showTopBorder = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: showTopBorder
          ? const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.borderSubtle)))
          : null,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w400,
                color: AppTheme.slateMedium,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: valueColor ?? AppTheme.slateDark,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _CleanMonthBarChart extends StatefulWidget {
  final List<String> labels;
  final List<double> values;
  final ValueChanged<int>? onSelect;
  const _CleanMonthBarChart({
    super.key,
    required this.labels,
    required this.values,
    this.onSelect,
  });

  @override
  State<_CleanMonthBarChart> createState() => _CleanMonthBarChartState();
}

class _CleanMonthBarChartState extends State<_CleanMonthBarChart> {
  static const _height = 128.0;
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final n = widget.labels.length;
    if (n == 0) return const SizedBox.shrink();
    final selected = (_selected ?? n - 1).clamp(0, n - 1);
    final maxPos = widget.values.fold<double>(0, (m, v) => math.max(m, v));
    final minNeg = widget.values.fold<double>(0, (m, v) => math.min(m, v));
    final hasNeg = minNeg < 0;
    final posHeight = hasNeg ? _height * 0.78 : _height;
    final negHeight = hasNeg ? _height * 0.22 : 0.0;
    final maxAbsPos = maxPos <= 0 ? 1.0 : maxPos;
    final maxAbsNeg = minNeg >= 0 ? 1.0 : -minNeg;

    return Column(
      children: [
        SizedBox(
          height: _height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < n; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() => _selected = i);
                      widget.onSelect?.call(i);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Column(
                        children: [
                          SizedBox(
                            height: posHeight,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: widget.values[i] > 0
                                  ? Container(
                                      height: math.max(8.0, (widget.values[i] / maxAbsPos) * posHeight),
                                      decoration: BoxDecoration(
                                        color: i == selected ? AppTheme.primaryBlue : const Color(0xFFE5E6E8),
                                        borderRadius: const BorderRadius.vertical(
                                          top: Radius.circular(8),
                                          bottom: Radius.circular(2),
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                          if (hasNeg)
                            SizedBox(
                              height: negHeight,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: widget.values[i] < 0
                                    ? Container(
                                        margin: const EdgeInsets.only(top: 2),
                                        height: math.max(8.0, (-widget.values[i] / maxAbsNeg) * (negHeight - 2)),
                                        decoration: BoxDecoration(
                                          color: AppTheme.accentRed,
                                          borderRadius: const BorderRadius.vertical(
                                            bottom: Radius.circular(6),
                                            top: Radius.circular(2),
                                          ),
                                        ),
                                      )
                                    : const SizedBox.shrink(),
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
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < n; i++)
              Expanded(
                child: Text(
                  widget.labels[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: i == selected || widget.values[i] < 0 ? FontWeight.w700 : FontWeight.w500,
                    color: widget.values[i] < 0
                        ? AppTheme.accentRed
                        : i == selected
                            ? AppTheme.slateDark
                            : AppTheme.slateLight,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _CircleHeatmap extends StatefulWidget {
  final Map<String, double> slots;
  const _CircleHeatmap({required this.slots});

  @override
  State<_CircleHeatmap> createState() => _CircleHeatmapState();
}

class _CircleHeatmapState extends State<_CircleHeatmap> {
  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  String? _picked;

  @override
  Widget build(BuildContext context) {
    final counts = <(int, int), double>{};
    var lo = 24, hi = -1;
    widget.slots.forEach((k, v) {
      final parts = k.split('_');
      if (parts.length != 2) return;
      final d = int.tryParse(parts[0]), h = int.tryParse(parts[1]);
      if (d == null || h == null || v <= 0) return;
      counts[(d, h)] = v;
      lo = math.min(lo, h);
      hi = math.max(hi, h);
    });
    if (counts.isEmpty) {
      return const InsightEmpty('Busy hours appear here once bills are raised.');
    }
    lo = math.min(lo, 10);
    hi = math.max(hi, 20);
    final hours = [for (var h = lo; h <= hi; h++) h];
    final maxC = counts.values.fold<double>(0, math.max);

    Color dotColor(double v) {
      if (v <= 0) return const Color(0xFFF1F2F4);
      final t = (v / maxC).clamp(0.0, 1.0);
      return Color.lerp(const Color(0xFFD5DFEB), AppTheme.primaryBlue, t)!;
    }

    String shortHr(int h) {
      final h12 = h % 12 == 0 ? 12 : h % 12;
      return '$h12${h < 12 ? 'a' : 'p'}';
    }

    String slotText((int, int) key) {
      final v = counts[key] ?? 0;
      return '${_days[key.$1 - 1]} ${hourLabel(key.$2)}-${hourLabel(key.$2 + 1)} · ${v.round()} bill${v.round() == 1 ? '' : 's'}';
    }

    final pickedKey = _picked == null
        ? null
        : () {
            final p = _picked!.split('_');
            return (int.parse(p[0]), int.parse(p[1]));
          }();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              const SizedBox(width: 34),
              for (var i = 0; i < hours.length; i++)
                Expanded(
                  child: Text(
                    i == 0 || i == hours.length - 1 || i % 3 == 0 ? shortHr(hours[i]) : '',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.visible,
                    softWrap: false,
                    style: const TextStyle(fontSize: 11, color: AppTheme.slateLight),
                  ),
                ),
            ],
          ),
        ),
        for (var d = 1; d <= 7; d++)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 34,
                  child: Text(_days[d - 1], style: const TextStyle(fontSize: 11.5, color: AppTheme.slateLight)),
                ),
                for (final h in hours)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _picked = '${d}_$h'),
                      child: MouseRegion(
                        onEnter: (_) => setState(() => _picked = '${d}_$h'),
                        child: Center(
                          child: Container(
                            width: 15,
                            height: 15,
                            decoration: BoxDecoration(
                              color: dotColor(counts[(d, h)] ?? 0),
                              shape: BoxShape.circle,
                              border: _picked == '${d}_$h' ? Border.all(color: AppTheme.accentAmber, width: 1.5) : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (pickedKey != null) ...[
          const SizedBox(height: 6),
          Text(slotText(pickedKey), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.slateMedium)),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Overview
// ---------------------------------------------------------------------------

class _OverviewSection extends StatefulWidget {
  final _Summary s;
  final DateTime month;
  final ValueChanged<ReportSection> onOpen;
  const _OverviewSection({required this.s, required this.month, required this.onOpen});

  @override
  State<_OverviewSection> createState() => _OverviewSectionState();
}

class _OverviewSectionState extends State<_OverviewSection> {
  // Null until tapped: open on a big screen, folded on a phone.
  bool? _showMoreTapped;

  static ReportSection _sectionFor(AdviceTarget t) => switch (t) {
        AdviceTarget.takings => ReportSection.takings,
        AdviceTarget.profit => ReportSection.profit,
        AdviceTarget.team => ReportSection.team,
        AdviceTarget.clients => ReportSection.clients,
        AdviceTarget.stock => ReportSection.stock,
      };

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final cur = s.cur;
    final compared = s.scorecard.where((k) => k.previous != null).toList();
    final better = compared.where((k) => k.trend > 0).length;
    final toFix = s.advice.where((a) => a.tone != AdviceTone.good).toList();
    final good = s.advice.where((a) => a.tone == AdviceTone.good).toList();

    final takingsKpi = s.scorecard.where((k) => k.label == 'Takings').firstOrNull;
    final profitKpi = s.scorecard.where((k) => k.label.startsWith('Profit') || k.label.startsWith('Loss')).firstOrNull;
    final billsKpi = s.scorecard.where((k) => k.label == 'Bills').firstOrNull;
    final moreKpis = s.scorecard
        .where((k) => k != takingsKpi && k != profitKpi)
        .toList();

    Widget adviceList(List<ReportAdvice> items) => Column(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: Color(0xFFF1F2F0)),
              _AdviceRow(items[i], onTap: () => widget.onOpen(_sectionFor(items[i].target))),
            ],
          ],
        );

    final wide = MediaQuery.sizeOf(context).width >= 1200;
    final showMore = _showMoreTapped ?? wide;
    final takings = DsCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Takings', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
                    const SizedBox(height: 4),
                    Text(
                      formatInr(cur.sales),
                      key: const Key('reportsAnswer'),
                      style: const TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.7,
                        color: AppTheme.slateDark,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (takingsKpi != null) _TrendPill(trend: takingsKpi.trend, text: takingsKpi.change),
            ],
          ),
        );
    final profitAndClients = [
            Expanded(
              child: DsCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text('Profit', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
                        ),
                        if (profitKpi != null) _TrendPill(trend: profitKpi.trend, text: profitKpi.change),
                      ],
                    ),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        s.pnl == null ? '-' : formatInr(s.pnl!.profit),
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: (s.pnl?.profit ?? 0) < 0 ? AppTheme.accentRed : AppTheme.slateDark,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DsCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text('Clients', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
                        ),
                        if (billsKpi != null) _TrendPill(trend: billsKpi.trend, text: billsKpi.change),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${cur.billCount}',
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.slateDark,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [Expanded(flex: 2, child: takings), const SizedBox(width: 12), ...profitAndClients],
            ),
          )
        else ...[takings, const SizedBox(height: 12), Row(children: profitAndClients)],
        const SizedBox(height: 8),
        Row(
          children: [
            if (compared.isNotEmpty)
              Expanded(
                child: Text(
                  '$better of ${compared.length} figures better',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                ),
              )
            else
              const Spacer(),
            const SizedBox(width: 8),
            InkWell(
              key: const Key('reportsMoreFigures'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _showMoreTapped = !showMore),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'More figures',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.slateMedium),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      showMore ? PhosphorIconsBold.caretUp : PhosphorIconsBold.caretDown,
                      size: 11,
                      color: AppTheme.slateMedium,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (showMore) ...[
          const SizedBox(height: 8),
          DsCard(
            padding: const EdgeInsets.all(12),
            child: _KpiGrid(moreKpis),
          ),
        ],
        const SizedBox(height: 10),
        DsColumns(children: [
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('What to work on', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 8),
              if (toFix.isEmpty)
                InsightEmpty(cur.hasData
                    ? 'Nothing stands out as a problem this month.'
                    : 'Shows once bills are raised in this month.')
              else
                adviceList(toFix),
            ],
          ),
        ),
        if (good.isNotEmpty || cur.hasData)
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 14, children: [
        if (good.isNotEmpty) ...[
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Going well', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                const SizedBox(height: 8),
                adviceList(good),
              ],
            ),
          ),
        ],
        if (cur.hasData) ...[
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Expanded(
                      child: Text('Busiest times', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                    ),
                    Text('Darker means busier', style: TextStyle(fontSize: 11.5, color: AppTheme.slateLight)),
                  ],
                ),
                const SizedBox(height: 12),
                _CircleHeatmap(slots: cur.group('slots')),
              ],
            ),
          ),
        ],
        ]),
        ]),
      ],
    );
  }
}

class _KpiGrid extends StatelessWidget {
  final List<ReportKpi> kpis;
  const _KpiGrid(this.kpis);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 620 ? 4 : 2;
      const gap = 8.0;
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final k in kpis) SizedBox(width: w.floorToDouble(), child: _KpiTile(k))],
      );
    });
  }
}

class _KpiTile extends StatelessWidget {
  final ReportKpi k;
  const _KpiTile(this.k);

  @override
  Widget build(BuildContext context) {
    final color = k.trend > 0 ? AppTheme.accentGreen : (k.trend < 0 ? AppTheme.accentRed : AppTheme.slateLight);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: AppTheme.bgSurface, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              k.value,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: AppTheme.slateDark,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (k.change != null || k.previous != null) ...[
            const SizedBox(height: 3),
            Text(
              k.change ?? k.previous ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        ],
      ),
    );
  }
}

class _AdviceRow extends StatelessWidget {
  final ReportAdvice a;
  final VoidCallback onTap;
  const _AdviceRow(this.a, {required this.onTap});

  @override
  Widget build(BuildContext context) {
    final (icon, bg, fg) = switch (a.tone) {
      AdviceTone.urgent => (PhosphorIconsRegular.usersThree, const Color(0xFFFEECEC), AppTheme.accentRed),
      AdviceTone.fix => (PhosphorIconsRegular.trendDown, const Color(0xFFFFF6E0), AppTheme.accentAmber),
      AdviceTone.good => (PhosphorIconsRegular.trendUp, const Color(0xFFEBF7F0), AppTheme.accentGreen),
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
              child: Icon(icon, size: 17, color: fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark, height: 1.3)),
                  const SizedBox(height: 2),
                  Text(a.detail, style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight, height: 1.35)),
                ],
              ),
            ),
            if (a.tone != AdviceTone.good) ...[
              const SizedBox(width: 6),
              const Icon(PhosphorIconsRegular.caretRight, size: 14, color: AppTheme.textMuted),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Takings
// ---------------------------------------------------------------------------

class _TakingsSection extends StatefulWidget {
  final _Summary s;
  final AppData state;
  final InsightsData insights;
  final DateTime month;
  final VoidCallback onExport;
  const _TakingsSection({required this.s, required this.state, required this.insights, required this.month, required this.onExport});

  @override
  State<_TakingsSection> createState() => _TakingsSectionState();
}

class _TakingsSectionState extends State<_TakingsSection> {
  int? _pickedBar;

  @override
  void didUpdateWidget(_TakingsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.month != widget.month) _pickedBar = null;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final state = widget.state;
    final insights = widget.insights;
    final month = widget.month;
    final cur = s.cur, prev = s.prev;
    final months = _sixMonthsTo(month);
    final selectedIdx = (_pickedBar ?? months.length - 1).clamp(0, months.length - 1);
    final selectedMonth = months[selectedIdx];
    final selectedSales = insights.month(selectedMonth).sales;
    final branches = cur.group('byBranch');
    final branchNames = {for (final b in state.branches) b.id: b.name};
    final gross = cur.serviceSales + cur.productSales;
    final now = DateTime.now();
    final isCurrent = month.year == now.year && month.month == now.month;
    final daysCounted = isCurrent ? now.day : DateTime(month.year, month.month + 1, 0).day;
    final curRate = isCurrent ? cur.sales / daysCounted : cur.sales;
    final prevRate = isCurrent ? prev.sales / DateTime(s.prevMonth.year, s.prevMonth.month + 1, 0).day : prev.sales;
    final last30 = RollupStats.sum(insights.days.values);
    final paid = [
      ('UPI', last30['collected_UPI'], AppTheme.primaryBlue),
      ('Cash', last30['collected_CASH'], const Color(0xFF64748B)),
      ('Package', cur['packageUsed'], const Color(0xFFCBD5E1)),
      ('Card', last30['collected_CARD'], const Color(0xFF94A3B8)),
    ].where((e) => e.$2 > 0).toList();
    final paidMax = paid.fold<double>(0, (m, e) => math.max(m, e.$2));
    final packageSold = cur['packageSales'], packageUsed = cur['packageUsed'];
    final creditLeft = state.clientPackages
        .where((p) => p.balance > 0 && p.expiresAt.isAfter(now))
        .fold<double>(0, (a, p) => a + p.balance);
    final cmp = changeVsLastMonth(curRate, prevRate, s.prevMonth, perDay: isCurrent);

    return DsColumns(
      children: [
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Takings by month', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                  ),
                  Container(
                    key: const Key('reportsAnswer'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: AppTheme.primaryBlue, borderRadius: BorderRadius.circular(20)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${reportMonthShort(selectedMonth)} · ',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                        Text(
                          formatInr(selectedSales),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (cur.sales > 0 || prev.sales > 0) ...[
                const SizedBox(height: 3),
                Text(cmp, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
              ],
              const SizedBox(height: 16),
              if (months.every((m) => insights.month(m).sales <= 0))
                const InsightEmpty('No takings in these six months yet.')
              else
                _CleanMonthBarChart(
                  key: ValueKey('takings-${monthKey(month)}'),
                  labels: [for (final m in months) reportMonthShort(m)],
                  values: [for (final m in months) insights.month(m).sales],
                  onSelect: (i) => setState(() => _pickedBar = i),
                ),
            ],
          ),
        ),
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Services and products', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 12),
              if (gross <= 0)
                const InsightEmpty('Shows once bills are raised in this month.')
              else ...[
                _StackedRatioBar([
                  (AppTheme.primaryBlue, cur.serviceSales),
                  (const Color(0xFFE5E6E8), cur.productSales),
                ]),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppTheme.primaryBlue, shape: BoxShape.circle)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Services ${formatInr(cur.serviceSales)}',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                      ),
                    ),
                    Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFE5E6E8), shape: BoxShape.circle)),
                    const SizedBox(width: 7),
                    Text(
                      'Products ${formatInr(cur.productSales)}',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (paidMax > 0) ...[
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('How clients paid', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                const SizedBox(height: 14),
                for (var i = 0; i < paid.length; i++) ...[
                  if (i > 0) const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: Text(paid[i].$1, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark))),
                      Text(
                        formatInr(paid[i].$2),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.slateDark,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  _SlimBar(paid[i].$2 / paidMax, color: paid[i].$3),
                ],
              ],
            ),
          ),
        ],
        if (packageSold > 0 || packageUsed > 0 || creditLeft > 0) ...[
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Prepaid packages', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Sold', style: TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                          const SizedBox(height: 3),
                          Text(
                            formatInr(packageSold),
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.slateDark, fontFeatures: [FontFeature.tabularFigures()]),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Spent', style: TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                          const SizedBox(height: 3),
                          Text(
                            formatInr(packageUsed),
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.slateDark, fontFeatures: [FontFeature.tabularFigures()]),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (branches.length > 1) ...[
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('By branch', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                const SizedBox(height: 6),
                for (var i = 0; i < branches.length; i++)
                  Builder(builder: (context) {
                    final sorted = branches.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
                    final e = sorted[i];
                    return _KVRow(branchNames[e.key] ?? 'Closed branch', formatInr(e.value), showTopBorder: i > 0);
                  }),
              ],
            ),
          ),
        ],
        DsCard(
          onTap: widget.onExport,
          child: Row(
            children: [
              const Icon(PhosphorIconsRegular.downloadSimple, size: 20, color: AppTheme.primaryBlue),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Download ${reportMonthName(month)} bills',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                    const Text('Spreadsheet (CSV), one row per item',
                        style: TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                  ],
                ),
              ),
              const Icon(PhosphorIconsRegular.caretRight, size: 15, color: AppTheme.textMuted),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Profit
// ---------------------------------------------------------------------------

class _ProfitSection extends ConsumerWidget {
  final _Summary s;
  final InsightsData insights;
  final DateTime month;
  const _ProfitSection({required this.s, required this.insights, required this.month});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = s.pnl;
    if (s.pnlLoading || p == null) return const _SectionSkeleton();
    final loss = p.profit < 0;
    final months = _sixMonthsTo(month);
    final allExpenses = ref.watch(expensesProvider).valueOrNull ?? const <Expense>[];
    final six = computePnl(
      months: months,
      rollups: insights.months,
      expenses: allExpenses,
      salaries: ref.watch(salaryRecordsProvider).valueOrNull ?? const [],
    );
    String neg(double v) => v > 0 ? '−${formatInr(v)}' : formatInr(0);

    final shareItems = <(String label, double val, Color color)>[
      if (p.productCost > 0) ('Product', p.productCost, const Color(0xFFE5E6E8)),
      if (p.expenses > 0) ('Expenses', p.expenses, const Color(0xFFC5CDD8)),
      if (p.payroll > 0) ('Salaries', p.payroll, const Color(0xFF6B809D)),
      if (!loss && p.profit > 0) ('Profit', p.profit, AppTheme.primaryBlue),
    ];

    return DsColumns(
      children: [
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Profit & loss', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 8),
              _KVRow('Takings without GST', formatInr(p.revenue)),
              _KVRow('Product cost', neg(p.productCost), valueColor: AppTheme.slateLight, showTopBorder: true),
              _KVRow('Expenses', neg(p.expenses), valueColor: AppTheme.slateLight, showTopBorder: true),
              _KVRow('Salaries & commission', neg(p.payroll), valueColor: AppTheme.slateLight, showTopBorder: true),
              if (p.packageBonus > 0)
                _KVRow('Package free part', neg(p.packageBonus), valueColor: AppTheme.slateLight, showTopBorder: true),
              Container(
                padding: const EdgeInsets.only(top: 11, bottom: 2),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.borderSubtle))),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        loss ? 'Loss' : 'Profit',
                        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                      ),
                    ),
                    Text(
                      formatInr(p.profit.abs()),
                      key: const Key('reportsAnswer'),
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: loss ? AppTheme.accentRed : AppTheme.slateDark,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (p.payrollEstimated)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    "Payroll hasn't been run for this month, so staff pay is only the commission earned so far.",
                    style: TextStyle(fontSize: 12, height: 1.4, color: AppTheme.slateLight),
                  ),
                ),
            ],
          ),
        ),
        if (p.revenue > 0 && shareItems.isNotEmpty) ...[
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Where every ₹100 goes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                const SizedBox(height: 12),
                _StackedRatioBar([for (final x in shareItems) (x.$3, x.$2)]),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    for (final x in shareItems)
                      SizedBox(
                        width: 136,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 8, height: 8, decoration: BoxDecoration(color: x.$3, shape: BoxShape.circle)),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '${x.$1} ₹${(x.$2 / p.revenue * 100).round()}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.slateMedium),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Profit by month', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 16),
              if (six.every((m) => m.revenue <= 0 && m.profit == 0))
                const InsightEmpty('No takings or costs in these six months yet.')
              else
                _CleanMonthBarChart(
                  key: ValueKey('profit-${monthKey(month)}'),
                  labels: [for (final m in six) reportMonthShort(m.month)],
                  values: [for (final m in six) m.profit],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Expenses
// ---------------------------------------------------------------------------

class _ExpensesSection extends ConsumerWidget {
  final _Summary s;
  final DateTime month;
  const _ExpensesSection({required this.s, required this.month});

  static const _title = TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark);
  static const _note = TextStyle(fontSize: 12.5, height: 1.4, color: AppTheme.slateLight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(expensesProvider);
    final all = async.valueOrNull;
    if (async.hasError && all == null) {
      return _NotAvailable(error: async.error!, onRetry: () => ref.invalidate(expensesProvider));
    }
    if (all == null) return const _SectionSkeleton();

    double totalOf(DateTime m) => expensesByKind(all, m).fold(0, (sum, e) => sum + e.value);
    final kinds = expensesByKind(all, month);
    final before = {for (final e in expensesByKind(all, s.prevMonth)) e.key: e.value};
    final total = totalOf(month), prevTotal = totalOf(s.prevMonth);
    final lastMonth = reportMonthName(s.prevMonth);
    final months = _sixMonthsTo(month);
    final biggest = all.where((e) => e.date?.year == month.year && e.date?.month == month.month).toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));

    String against(double now, double then) => then <= 0
        ? 'None in $lastMonth'
        : now == then
            ? 'Same as $lastMonth'
            : '${formatInr((now - then).abs())} ${now > then ? 'more' : 'less'} than $lastMonth';

    return DsColumns(
      children: [
        DsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Spent in ${reportMonthName(month)}',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
              const SizedBox(height: 4),
              Text(
                formatInr(total),
                key: const Key('reportsAnswer'),
                style: const TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.7,
                  color: AppTheme.slateDark,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              Text(against(total, prevTotal), style: _note),
              if (total > 0 && s.cur.sales > 0)
                Text('₹${(total / s.cur.sales * 100).round()} of every ₹100 taken went on these.', style: _note),
              const Text('Staff salaries are in Profit, not here.', style: _note),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('reportsAddExpense'),
                onPressed: () => showAddExpenseDialog(context, ref),
                icon: const Icon(PhosphorIconsBold.plus, size: 15),
                label: const Text('Add expense'),
              ),
            ],
          ),
        ),
        DsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Where it went', style: _title),
              const SizedBox(height: 12),
              if (kinds.isEmpty)
                const InsightEmpty('Rent, light bill, tea, supplies - add each one to see where the money goes.')
              else
                for (final (i, e) in kinds.indexed) ...[
                  if (i > 0) const SizedBox(height: 14),
                  DsValueRow(label: expenseCategoryLabel(e.key), value: formatInr(e.value)),
                  _SlimBar(e.value / kinds.first.value),
                  const SizedBox(height: 4),
                  Text(against(e.value, before[e.key] ?? 0), style: _note),
                ],
            ],
          ),
        ),
        DsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Expenses by month', style: _title),
              const SizedBox(height: 16),
              if (months.every((m) => totalOf(m) <= 0))
                const InsightEmpty('No expenses in these six months yet.')
              else
                _CleanMonthBarChart(
                  key: ValueKey('expenses-${monthKey(month)}'),
                  labels: [for (final m in months) reportMonthShort(m)],
                  values: [for (final m in months) totalOf(m)],
                ),
            ],
          ),
        ),
        if (biggest.isNotEmpty)
          DsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Biggest expenses', style: _title),
                const SizedBox(height: 6),
                for (final (i, e) in biggest.take(6).indexed)
                  _KVRow('${e.title} · ${e.date!.day} ${reportMonthShort(month)}', formatInr(e.amount), showTopBorder: i > 0),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Team & services
// ---------------------------------------------------------------------------

class _TeamSection extends StatelessWidget {
  final _Summary s;
  final AppData state;
  final DateTime month;
  const _TeamSection({required this.s, required this.state, required this.month});

  @override
  Widget build(BuildContext context) {
    final working = s.staff.where((x) => x.sales > 0 || x.daysPresent > 0).toList();
    final services = s.services.take(8).toList();
    final maxSvc = services.fold<double>(0, (m, x) => math.max(m, x.takings));
    final categories = s.cur.group('byCategory');
    final catNames = {for (final c in state.categories) c.id: c.name};
    final sortedCats = categories.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final maxCat = sortedCats.fold<double>(0, (m, e) => math.max(m, e.value));
    final leastSold = s.services.length > 8 ? s.services.reversed.take(5).toList() : const <ServiceMonth>[];

    return DsColumns(
      children: [
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Team', key: Key('reportsAnswer'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 12),
              if (working.isEmpty)
                const InsightEmpty('No staff takings or attendance this month yet.')
              else ...[
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(flex: 5, child: Text('Name', style: TextStyle(fontSize: 11.5, color: AppTheme.slateLight))),
                      Expanded(flex: 4, child: Text('Takings', textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, color: AppTheme.slateLight))),
                      Expanded(flex: 2, child: Text('Bills', textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, color: AppTheme.slateLight))),
                      Expanded(flex: 2, child: Text('Days', textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, color: AppTheme.slateLight))),
                    ],
                  ),
                ),
                for (var i = 0; i < working.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFF1F2F0)))),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                working[i].employee.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                              ),
                              Text(
                                '${working[i].hoursOnShift.round()} hrs',
                                style: const TextStyle(fontSize: 11.5, color: AppTheme.slateLight),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 4,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                formatInr(working[i].sales),
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.slateDark,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            '${working[i].billsServed}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            '${working[i].daysPresent}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Top services', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 14),
              if (services.isEmpty)
                InsightEmpty(s.cur.serviceSales > 0
                    ? 'Per-service figures start with bills raised after this update.'
                    : 'No services billed this month yet.')
              else
                for (var i = 0; i < services.length; i++) ...[
                  if (i > 0) const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(
                        '${i + 1}. ',
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                      ),
                      Expanded(
                        child: Text(
                          services[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatInr(services[i].takings),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.slateDark,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  _SlimBar(maxSvc <= 0 ? 0 : services[i].takings / maxSvc),
                ],
            ],
          ),
        ),
        if (leastSold.isNotEmpty) ...[
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Slow services', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                const SizedBox(height: 6),
                for (var i = 0; i < leastSold.length; i++)
                  _KVRow(
                    leastSold[i].name,
                    '${leastSold[i].count} sold',
                    valueColor: AppTheme.slateLight,
                    showTopBorder: i > 0,
                  ),
              ],
            ),
          ),
        ],
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('By category', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 14),
              if (sortedCats.isEmpty)
                const InsightEmpty('No services billed this month yet.')
              else
                for (var i = 0; i < sortedCats.length; i++) ...[
                  if (i > 0) const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          catNames[sortedCats[i].key] ?? 'Uncategorised',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatInr(sortedCats[i].value),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.slateDark,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  _SlimBar(maxCat <= 0 ? 0 : sortedCats[i].value / maxCat),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Clients
// ---------------------------------------------------------------------------

class _ClientsSection extends StatefulWidget {
  final _Summary s;
  final AppData state;
  final InsightsData insights;
  final DateTime month;
  final ValueChanged<Customer> onOpenClient;
  const _ClientsSection({
    required this.s,
    required this.state,
    required this.insights,
    required this.month,
    required this.onOpenClient,
  });

  @override
  State<_ClientsSection> createState() => _ClientsSectionState();
}

class _ClientsSectionState extends State<_ClientsSection> {
  final Set<RecencyBand> _expanded = {};

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final state = widget.state;
    final now = DateTime.now();
    final waReady = state.settings?.whatsappReady ?? false;
    final mix = computeClientMix(state.customers, _sixMonthsTo(widget.month).first);

    final byBand = <RecencyBand, List<Customer>>{
      RecencyBand.green: [],
      RecencyBand.yellow: [],
      RecencyBand.red: [],
    };
    for (final c in state.customers) {
      final b = recencyBandFor(c, now);
      if (b != null && byBand.containsKey(b)) byBand[b]!.add(c);
    }
    for (final list in byBand.values) {
      list.sort((a, b) => b.totalSpent.compareTo(a.totalSpent));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('New vs returning', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 12),
              if (mix.total == 0)
                const InsightEmpty('No client visits in this period.')
              else ...[
                _StackedRatioBar([
                  (AppTheme.primaryBlue, mix.newClients.toDouble()),
                  (const Color(0xFFE5E6E8), mix.returning.toDouble()),
                ]),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppTheme.primaryBlue, shape: BoxShape.circle)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'New ${mix.newClients}',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                      ),
                    ),
                    Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFE5E6E8), shape: BoxShape.circle)),
                    const SizedBox(width: 7),
                    Text(
                      'Returning ${mix.returning}',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Padding(
          padding: EdgeInsets.only(left: 2, bottom: 10),
          child: Text(
            'Client follow-up',
            key: Key('reportsAnswer'),
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
          ),
        ),
        DsColumns(gap: 12, children: [
          for (final band in const [RecencyBand.green, RecencyBand.yellow, RecencyBand.red])
            _followUpGroupCard(context, band, byBand[band]!, now, state.settings?.salonName),
        ]),
        const SizedBox(height: 12),
        if (waReady) ...[
          const SizedBox(height: 2),
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('WhatsApp results', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _waStat('Receipts', '${s.cur['wa.receipts'].round()}'),
                    _waStat('Birthdays', '${s.cur['wa.birthdays'].round()}'),
                    _waStat('Reminders', '${s.cur['wa.reminders'].round()}'),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '${s.cur.reminderReturns} client${s.cur.reminderReturns == 1 ? '' : 's'} came back after a reminder',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.accentGreen),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _waStat(String label, String value) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
            const SizedBox(height: 3),
            Text(
              value,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppTheme.slateDark,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );

  Widget _followUpGroupCard(
    BuildContext context,
    RecencyBand band,
    List<Customer> clients,
    DateTime now,
    String? salonName,
  ) {
    final (dot, pillBg, pillFg) = switch (band) {
      RecencyBand.green => (AppTheme.primaryBlue, AppTheme.primaryLight, AppTheme.primaryBlue),
      RecencyBand.yellow => (AppTheme.accentAmber, const Color(0xFFFEF3C7), const Color(0xFFB45309)),
      RecencyBand.red => (AppTheme.accentRed, const Color(0xFFFEECEC), AppTheme.accentRed),
      RecencyBand.active => (AppTheme.slateLight, AppTheme.bgMuted, AppTheme.slateLight),
    };
    final info = RecencyBandInfo.of(band);
    final expanded = _expanded.contains(band);
    final visible = expanded ? clients.take(15).toList() : clients.take(1).toList();

    return DsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: clients.length > 1
                ? () => setState(() => expanded ? _expanded.remove(band) : _expanded.add(band))
                : null,
            child: Row(
              children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${info.name} (${info.range})',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: pillBg, borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    '${clients.length}',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pillFg),
                  ),
                ),
              ],
            ),
          ),
          if (clients.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('None right now', style: TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
            )
          else ...[
            const SizedBox(height: 10),
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) const Divider(height: 16, color: Color(0xFFF1F2F0)),
              Builder(builder: (context) {
                final c = visible[i];
                final days = c.lastVisitAt == null ? 0 : daysSinceVisit(c.lastVisitAt!, now);
                return Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => widget.onOpenClient(c),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$days days ago · ${formatInr(c.totalSpent)} spent',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _circleIconBtn(
                      icon: PhosphorIconsRegular.phone,
                      tooltip: 'Call ${c.name}',
                      onTap: c.phone.trim().isEmpty
                          ? null
                          : () {
                              final num = c.phone.replaceAll(RegExp(r'[^\d+]'), '');
                              if (num.isEmpty || !openLink('tel:$num')) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Could not start a call to ${c.phone}.')),
                                );
                              }
                            },
                    ),
                    const SizedBox(width: 8),
                    _circleIconBtn(
                      icon: PhosphorIconsRegular.chatCircleText,
                      tooltip: 'Message ${c.name} on WhatsApp',
                      onTap: c.phone.trim().isEmpty
                          ? null
                          : () {
                              final num = whatsappNumber(c.phone);
                              final text = Uri.encodeComponent(winBackMessage(band, c, salonName));
                              if (num == null || !openLink('https://wa.me/$num?text=$text')) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('${c.phone} does not look like a WhatsApp number.')),
                                );
                              }
                            },
                    ),
                  ],
                );
              }),
            ],
            if (clients.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: InkWell(
                  onTap: () => setState(() => expanded ? _expanded.remove(band) : _expanded.add(band)),
                  child: Text(
                    expanded ? 'Show fewer' : 'See all ${clients.length}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryBlue),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _circleIconBtn({required IconData icon, required String tooltip, VoidCallback? onTap}) => Tooltip(
        message: tooltip,
        child: Material(
          color: const Color(0xFFF1F2F4),
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 34,
              height: 34,
              child: Icon(icon, size: 16, color: onTap == null ? AppTheme.textMuted : AppTheme.slateDark),
            ),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// Stock
// ---------------------------------------------------------------------------

class _StockSection extends StatelessWidget {
  final _Summary s;
  final AppData state;
  const _StockSection({required this.s, required this.state});

  @override
  Widget build(BuildContext context) {
    final st = s.stock;
    final branchNames = {for (final b in state.branches) b.id: b.name};
    final lowItems = (st.products
            .where((p) => p.item.stockCount <= p.item.minAlertThreshold || (p.daysLeft != null && p.daysLeft! <= 14))
            .toList()
          ..sort((a, b) => a.item.stockCount.compareTo(b.item.stockCount)))
        .take(8)
        .toList();
    final bestSellers = (st.products.where((p) => p.unitsSold > 0).toList()
          ..sort((a, b) => b.unitsSold.compareTo(a.unitsSold)))
        .take(5)
        .toList();

    return DsColumns(
      children: [
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Stock value', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      formatInr(st.valueAtCost),
                      key: const Key('reportsAnswer'),
                      style: const TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.7,
                        color: AppTheme.slateDark,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const Text('at cost', style: TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
                ],
              ),
            ],
          ),
        ),
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Running low', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 8),
              if (lowItems.isEmpty)
                const InsightEmpty('Nothing is running low right now.')
              else
                for (var i = 0; i < lowItems.length; i++)
                  Builder(builder: (context) {
                    final p = lowItems[i];
                    final critical = p.item.stockCount <= 1;
                    final branch = branchNames.length < 2
                        ? null
                        : p.item.branchIds.length == 1
                        ? branchNames[p.item.branchIds.first]
                        : p.item.branchStock.entries
                            .where((e) => e.value <= p.item.minAlertThreshold)
                            .map((e) => branchNames[e.key])
                            .whereType<String>()
                            .firstOrNull;
                    return Container(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: i > 0 ? const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFF1F2F0)))) : null,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${branch != null ? '$branch · ' : ''}Reorder at ${p.item.minAlertThreshold}',
                                  style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: critical ? const Color(0xFFFEECEC) : const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '${p.item.stockCount} left',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: critical ? AppTheme.accentRed : const Color(0xFFB45309),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
            ],
          ),
        ),
        if (bestSellers.isNotEmpty) ...[
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Best sellers', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                    ),
                    Text('Last ${st.daysCovered} days', style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                  ],
                ),
                const SizedBox(height: 6),
                for (var i = 0; i < bestSellers.length; i++)
                  _KVRow(
                    bestSellers[i].item.name,
                    '${bestSellers[i].unitsSold} unit${bestSellers[i].unitsSold == 1 ? '' : 's'}',
                    showTopBorder: i > 0,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// States
// ---------------------------------------------------------------------------

class _SectionSkeleton extends StatelessWidget {
  const _SectionSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => FractionallySizedBox(
          widthFactor: w,
          alignment: Alignment.centerLeft,
          child: Container(height: h, decoration: BoxDecoration(color: AppTheme.borderSubtle, borderRadius: BorderRadius.circular(6))),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bar(0.35, 12),
          const SizedBox(height: 10),
          bar(0.5, 28),
          const SizedBox(height: 10),
          bar(0.4, 12),
          const SizedBox(height: 20),
          Container(height: 160, decoration: BoxDecoration(color: AppTheme.cardBg, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppTheme.borderSubtle))),
        ],
      ),
    );
  }
}

class _NotAvailable extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const _NotAvailable({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final code = error is FirebaseException ? (error as FirebaseException).code : '';
    final text = code == 'permission-denied'
        ? "Reports aren't switched on for your salon yet. Ask the Stylux team to update it."
        : "Couldn't load your reports. Check the connection and try again.";
    return DsCard(
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium, height: 1.4))),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
