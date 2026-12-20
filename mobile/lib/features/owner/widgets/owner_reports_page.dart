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
import '../../../theme.dart';
import '../../../widgets/app_sub_page.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/csv_export.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/dues_view.dart';
import 'client_retention_report.dart';
import 'follow_up_page.dart';
import 'insight_charts.dart';
import 'owner_billing_inventory_expenses_tab.dart' show showAddExpenseDialog;
import 'owner_insights.dart';

/// Reports: one month at a time, in four sections that each answer a question.
/// Money (what came in, went out and is left, plus up to three things to work
/// on), Team (who earned what, when it's busy), Clients (new, back, who to
/// call) and Services & stock (what sells, what to reorder).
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
  money('Money', PhosphorIconsRegular.currencyInr),
  team('Team', PhosphorIconsRegular.usersThree),
  clients('Clients', PhosphorIconsRegular.addressBook),
  services('Services & stock', PhosphorIconsRegular.scissors);

  const ReportSection(this.title, this.icon);
  final String title;
  final IconData icon;
}

/// How far back the month stepper goes: the twelve months insightsProvider
/// loads (plus the one before the oldest, for its comparison).
const _kMonthsBack = 11;

class _OwnerReportsTabState extends ConsumerState<OwnerReportsTab> {
  late DateTime _month;
  ReportSection _section = ReportSection.money;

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
    void followUp(RecencyBand band) => openFollowUp(context, band, onStartBill: widget.onStartBill);
    return switch (_section) {
      ReportSection.money => _MoneySection(s: s, state: state, insights: insights, month: _month,
          onFollowUp: followUp, onOpen: (section) => setState(() => _section = section), onExport: () => _exportMonth(context, state)),
      ReportSection.team => _TeamSection(s: s),
      ReportSection.clients => _ClientsSection(s: s, state: state, insights: insights, month: _month,
          onFollowUp: followUp, onStartBill: widget.onStartBill),
      ReportSection.services => _ServicesSection(s: s, state: state),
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
        'Performed by', 'Commission', 'Bill total', 'Paid', 'Due', 'Payment method'],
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
  final int lowStock;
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
    required this.lowStock,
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
    // A failed read must not pass for "no costs" and flatter the profit.
    if (expenses.hasValue && salaries.hasValue) {
      pnl = computePnl(
        months: [prevMonth, month],
        rollups: insights.months,
        expenses: expenses.valueOrNull ?? const [],
        salaries: salaries.valueOrNull ?? const [],
        employees: state.employees,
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
    final lowStock = state.inventory.where((p) => p.isLowStock).length;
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
      lowStock: lowStock,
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
        staff: [for (final x in staff) if (x.employee.role != 'OWNER') (x.employee.name, x.sales)],
        services: [for (final x in services) (x.name, x.takings)],
      )),
    );
  }

  Map<ReportSection, String> get indexAnswers => {
        ReportSection.money: cur.sales > 0 ? '${formatInr(cur.sales)} taken' : 'No takings yet',
        ReportSection.team: staff.isNotEmpty && staff.first.sales > 0
            ? '${staff.first.employee.name} earned most'
            : 'No staff takings yet',
        ReportSection.clients: '${retention.toContact} to call back',
        ReportSection.services: lowStock > 0 ? '$lowStock running low' : 'Nothing running low',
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
            if (i > 0) const SizedBox(width: 6),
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
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
        '${up ? '▲' : '▼'} $pct${text!.endsWith('a day') ? ' a day' : ''}',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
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
                    fontSize: 12,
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
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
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
                  child: Text(_days[d - 1], style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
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
// Money: what came in, what went out, what is left
// ---------------------------------------------------------------------------

class _MoneySection extends ConsumerStatefulWidget {
  final _Summary s;
  final AppData state;
  final InsightsData insights;
  final DateTime month;
  final ValueChanged<ReportSection> onOpen;
  final VoidCallback onExport;
  final ValueChanged<RecencyBand> onFollowUp;
  const _MoneySection({
    required this.onFollowUp,
    required this.s,
    required this.state,
    required this.insights,
    required this.month,
    required this.onOpen,
    required this.onExport,
  });

  @override
  ConsumerState<_MoneySection> createState() => _MoneySectionState();
}

class _MoneySectionState extends ConsumerState<_MoneySection> {
  // Null until tapped: open on a big screen, folded on a phone.
  bool? _showMoreTapped;
  int? _pickedBar;

  @override
  void didUpdateWidget(_MoneySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.month != widget.month) _pickedBar = null;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final cur = s.cur, prev = s.prev;
    // Three things at a time: a longer list gets read as noise.
    final toFix = s.advice.where((a) => a.tone != AdviceTone.good).take(3).toList();

    final takingsKpi = s.scorecard.where((k) => k.label == 'Takings').firstOrNull;
    final profitKpi = s.scorecard.where((k) => k.label.startsWith('Left after') || k.label.startsWith('Loss')).firstOrNull;
    final billsKpi = s.scorecard.where((k) => k.label == 'Bills').firstOrNull;
    final moreKpis = s.scorecard
        .where((k) => k != takingsKpi && k != profitKpi && k != billsKpi)
        .toList();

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
    final profitAndBills = [
            Expanded(
              child: DsCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text((s.pnl?.payrollEstimated ?? false) ? 'Profit before salaries' : 'Profit',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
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
                    const Text('Bills', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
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
                    if (billsKpi?.change != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        billsKpi!.change!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: billsKpi.trend > 0 ? AppTheme.accentGreen : billsKpi.trend < 0 ? AppTheme.accentRed : AppTheme.slateLight,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!wide) ...[takings, const SizedBox(height: 12)],
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide) ...[Expanded(flex: 2, child: takings), const SizedBox(width: 12)],
              ...profitAndBills,
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Spacer(),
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
        if (toFix.isNotEmpty)
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('What to work on', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 8),
              for (final (i, a) in toFix.indexed) ...[
                if (i > 0) const Divider(height: 1, color: Color(0xFFF1F2F0)),
                _AdviceRow(
                  a,
                  // Money advice is about this very page: nowhere to go.
                  onTap: a.target == AdviceTarget.money
                      ? null
                      : () => switch (a.target) {
                            AdviceTarget.dues => _openDues(context),
                            AdviceTarget.atRisk => widget.onFollowUp(RecencyBand.red),
                            final t => widget.onOpen(ReportSection.values.byName(t.name)),
                          },
                ),
              ],
            ],
          ),
        ),
        ..._cards(prev),
        ]),
      ],
    );
  }

  List<Widget> _cards(RollupStats prev) {
    final s = widget.s;
    final state = widget.state;
    final insights = widget.insights;
    final month = widget.month;
    final cur = s.cur;
    final months = _sixMonthsTo(month);
    final selectedIdx = (_pickedBar ?? months.length - 1).clamp(0, months.length - 1);
    final selectedMonth = months[selectedIdx];
    final selectedSales = insights.month(selectedMonth).sales;
    final branches = cur.group('byBranch');
    final branchNames = {for (final b in state.branches) b.id: b.name};
    final now = DateTime.now();
    final isCurrent = month.year == now.year && month.month == now.month;
    final daysCounted = isCurrent ? now.day : DateTime(month.year, month.month + 1, 0).day;
    final curRate = isCurrent ? cur.sales / daysCounted : cur.sales;
    final prevRate = isCurrent ? prev.sales / DateTime(s.prevMonth.year, s.prevMonth.month + 1, 0).day : prev.sales;
    final pastDays = isCurrent ? null : ref.watch(pastMonthDaysProvider(month));
    final days = isCurrent
        ? RollupStats.sum([
            for (final e in insights.days.entries)
              if (e.key.startsWith(monthKey(month))) e.value,
          ])
        : pastDays?.valueOrNull ?? RollupStats.empty;
    final paid = [
      ('UPI', days['collected_UPI'], AppTheme.primaryBlue),
      ('Cash', days['collected_CASH'], const Color(0xFF64748B)),
      ('Package', cur['packageUsed'], const Color(0xFFCBD5E1)),
      ('Card', days['collected_CARD'], const Color(0xFF94A3B8)),
    ].where((e) => e.$2 > 0).toList();
    final paidMax = paid.fold<double>(0, (m, e) => math.max(m, e.$2));
    final packageSold = cur['packageSales'], packageUsed = cur['packageUsed'];
    final creditLeft = state.clientPackages
        .where((p) => p.balance > 0 && p.expiresAt.isAfter(now))
        .fold<double>(0, (a, p) => a + p.balance);
    final cmp = changeVsLastMonth(curRate, prevRate, s.prevMonth, perDay: isCurrent);


    final p = s.pnl;
    final loss = p != null && p.profit < 0;
    final allExpenses = ref.watch(expensesProvider).valueOrNull ?? const <Expense>[];
    final six = computePnl(
      months: months,
      rollups: insights.months,
      expenses: allExpenses,
      salaries: ref.watch(salaryRecordsProvider).valueOrNull ?? const [],
    );
    String neg(double v) => v > 0 ? '−${formatInr(v)}' : formatInr(0);
    final kinds = expensesByKind(allExpenses, month);
    final before = {for (final e in expensesByKind(allExpenses, s.prevMonth)) e.key: e.value};
    final lastMonth = reportMonthName(s.prevMonth);
    String against(double now, double then) => then <= 0
        ? 'None in $lastMonth'
        : now == then
            ? 'Same as $lastMonth'
            : '${formatInr((now - then).abs())} ${now > then ? 'more' : 'less'} than $lastMonth';

    return [
        if (p == null)
          s.pnlLoading
              ? const _SectionSkeleton()
              : _NotAvailable(
                  error: ref.read(expensesProvider).error ?? ref.read(salaryRecordsProvider).error ?? '',
                  onRetry: () {
                    ref.invalidate(expensesProvider);
                    ref.invalidate(salaryRecordsProvider);
                  },
                )
        else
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
                    "Some salary slips for this month aren't made yet. Until they are, only commission is counted for those staff.",
                    style: TextStyle(fontSize: 12, height: 1.4, color: AppTheme.slateLight),
                  ),
                ),
            ],
          ),
        ),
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
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: AppTheme.primaryBlue, borderRadius: BorderRadius.circular(20)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${reportMonthShort(selectedMonth)} · ',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                        Text(
                          formatInr(selectedSales),
                          style: const TextStyle(
                            fontSize: 12,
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
        if (pastDays != null && !pastDays.hasValue)
          DsCard(
            padding: const EdgeInsets.all(16),
            child: InsightEmpty(pastDays.hasError ? "Couldn't load how clients paid. Pull down to try again." : 'Adding up how clients paid...'),
          )
        else if (paidMax > 0) ...[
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
        if (p != null)
        DsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Where expenses went', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 12),
              if (kinds.isEmpty)
                const InsightEmpty('Rent, light bill, tea, supplies - add each one to see where the money goes.')
              else
                for (final (i, e) in kinds.indexed) ...[
                  if (i > 0) const SizedBox(height: 14),
                  DsValueRow(label: expenseCategoryLabel(e.key), value: formatInr(e.value)),
                  _SlimBar(e.value / kinds.first.value),
                  const SizedBox(height: 4),
                  Text(against(e.value, before[e.key] ?? 0), style: const TextStyle(fontSize: 12, height: 1.4, color: AppTheme.slateLight)),
                ],
              const SizedBox(height: 14),
              OutlinedButton.icon(
                key: const Key('reportsAddExpense'),
                onPressed: () => showAddExpenseDialog(context, ref),
                icon: const Icon(PhosphorIconsBold.plus, size: 15),
                label: const Text('Add expense'),
              ),
            ],
          ),
        ),
        if (p != null)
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
    ];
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
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        ],
      ),
    );
  }
}

class _AdviceRow extends StatelessWidget {
  final ReportAdvice a;
  final VoidCallback? onTap;
  const _AdviceRow(this.a, {this.onTap});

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
            if (onTap != null) ...[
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
// Team
// ---------------------------------------------------------------------------

class _TeamSection extends StatelessWidget {
  final _Summary s;
  const _TeamSection({required this.s});

  @override
  Widget build(BuildContext context) {
    final working = s.staff.where((x) => x.sales > 0 || x.daysPresent > 0 || x.leaveDays > 0).toList();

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
                      Expanded(flex: 5, child: Text('Name', style: TextStyle(fontSize: 12, color: AppTheme.slateLight))),
                      Expanded(flex: 4, child: Text('Takings', textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: AppTheme.slateLight))),
                      Expanded(flex: 2, child: Text('Bills', textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: AppTheme.slateLight))),
                      Expanded(flex: 2, child: Text('Days', textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: AppTheme.slateLight))),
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
                              if (working[i].hoursOnShift >= 1 || working[i].leaveDays > 0)
                              Text(
                                '${working[i].hoursOnShift.round()} hrs'
                                '${working[i].leaveDays > 0 ? ' · ${working[i].leaveDays} leave' : ''}',
                                style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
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
                            working[i].daysPresent == 0 ? '-' : '${working[i].daysPresent}',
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
        if (s.cur.hasData)
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Expanded(
                      child: Text('When the salon is busy', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                    ),
                    Text('Darker means busier', style: TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                  ],
                ),
                const SizedBox(height: 12),
                _CircleHeatmap(slots: s.cur.group('slots')),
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

void _openDues(BuildContext context) =>
    openAppSubPage(context, title: 'Dues', subtitle: 'Money due from clients', child: const DuesView());

class _ClientsSection extends StatelessWidget {
  final _Summary s;
  final AppData state;
  final InsightsData insights;
  final DateTime month;
  final ValueChanged<RecencyBand> onFollowUp;
  final ValueChanged<Customer>? onStartBill;
  const _ClientsSection({
    required this.s,
    required this.state,
    required this.insights,
    required this.month,
    required this.onFollowUp,
    this.onStartBill,
  });

  @override
  Widget build(BuildContext context) {
    final waReady = state.settings?.whatsappReady ?? false;
    final firstVisits = s.cur.newClients, returning = math.max(0, s.cur.billCount - firstVisits);

    final groups = clientsToCallBack(state.customers, DateTime.now());
    final first = groups.values.expand((g) => g).toList()..sort((a, b) => b.totalSpent.compareTo(a.totalSpent));
    final dueClients = state.unpaidBills.map((b) => b.customerId).toSet().length;
    final dueTotal = state.unpaidBills.fold<double>(0, (sum, b) => sum + b.amountDue);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Bills in ${reportMonthName(month)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 12),
              if (s.cur.billCount == 0)
                const InsightEmpty('No bills this month yet.')
              else ...[
                _StackedRatioBar([
                  (AppTheme.primaryBlue, firstVisits.toDouble()),
                  (const Color(0xFFE5E6E8), returning.toDouble()),
                ]),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppTheme.primaryBlue, shape: BoxShape.circle)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'First visit $firstVisits',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                      ),
                    ),
                    Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFE5E6E8), shape: BoxShape.circle)),
                    const SizedBox(width: 7),
                    Text(
                      'Came back $returning',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        DsCard(
          padding: EdgeInsets.zero,
          child: DsListRow(
            key: const Key('reportsDues'),
            title: dueClients == 0
                ? 'No dues right now'
                : '${formatInr(dueTotal)} due from $dueClients client${dueClients == 1 ? '' : 's'}',
            subtitle: dueClients == 0 ? 'Every bill is paid' : 'See who, and collect it',
            onTap: dueClients == 0 ? null : () => _openDues(context),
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
        // Counts and three names only, so this stays short however many there
        // are; the lists themselves are on the follow-up page.
        DsColumns(gap: 12, children: [
          DsCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final band in followUpBands) ...[
                  if (band != followUpBands.first) const Divider(height: 1, color: AppTheme.borderSubtle),
                  _groupRow(band, groups[band]!.length),
                ],
              ],
            ),
          ),
          if (first.isNotEmpty)
            DsCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 14, 16, 2),
                    child: Text('Call these first', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text('They have spent the most', style: TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
                  ),
                  for (final c in first.take(3))
                    FollowUpRow(c, list: 'reports-client', salonName: state.settings?.salonName, onStartBill: onStartBill),
                ],
              ),
            ),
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

  Widget _groupRow(RecencyBand band, int count) {
    final info = RecencyBandInfo.of(band);
    return DsListRow(
      key: Key('reportsFollowUp_${band.name}'),
      leading: Container(width: 8, height: 8, decoration: BoxDecoration(color: info.color, shape: BoxShape.circle)),
      title: info.name,
      subtitle: info.range,
      onTap: count == 0 ? null : () => onFollowUp(band),
      trailing: Text(
        '$count',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: count == 0 ? AppTheme.textMuted : AppTheme.slateDark),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Services & stock
// ---------------------------------------------------------------------------

class _ServicesSection extends StatelessWidget {
  final _Summary s;
  final AppData state;
  const _ServicesSection({required this.s, required this.state});

  @override
  Widget build(BuildContext context) {
    final cur = s.cur;
    final gross = cur.serviceSales + cur.productSales;
    final services = s.services.take(8).toList();
    final maxSvc = services.fold<double>(0, (m, x) => math.max(m, x.takings));
    final categories = s.cur.group('byCategory');
    final catNames = {for (final c in state.categories) c.id: c.name};
    final sortedCats = categories.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final maxCat = sortedCats.fold<double>(0, (m, e) => math.max(m, e.value));
    final leastSold = s.services.length > 8 ? s.services.reversed.take(5).toList() : const <ServiceMonth>[];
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Top services', key: Key('reportsAnswer'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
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
        DsCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Expanded(
                    child: Text('Products to reorder', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                  ),
                  Text('Right now', style: TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                ],
              ),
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
                                fontSize: 12,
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
        if (bestSellers.isNotEmpty) ...[
          DsCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Best-selling products', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Stock on the shelf right now', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      formatInr(st.valueAtCost),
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
