import 'insights.dart';
import 'money.dart';
import 'report_summary.dart';

/// Reports > Overview: the month's scorecard and the "what to work on" list.
///
/// Everything here reads figures the app already has (the month rollups and
/// the data sign-in loaded) - no extra Firestore reads. Pure Dart, tested in
/// test/report_insights_test.dart.

/// One figure on the scorecard, with how it compares with the month before.
class ReportKpi {
  final String label;
  final String value;

  /// "₹56,000 in Oct" - what the same figure was last month.
  final String? previous;

  /// "+12% vs Oct" / "-8% vs Oct, per day" / "+3 pts"; null when there is nothing to compare with.
  final String? change;

  /// 1 = better than last month, -1 = worse, 0 = level or not comparable.
  /// "Better" knows that a smaller discount share is the good direction.
  /// Sets the colour.
  final int trend;

  /// 1 = the figure went up, -1 = down, 0 = level. Sets the arrow, so a
  /// fall in discounts reads as a green arrow pointing down, not up.
  final int direction;

  /// One of the three figures the Overview leads with; the rest sit under
  /// "More figures".
  final bool headline;

  const ReportKpi(this.label, this.value,
      {this.previous, this.change, this.trend = 0, int? direction, this.headline = false})
      : direction = direction ?? trend;
}

int _daysIn(DateTime m) => DateTime(m.year, m.month + 1, 0).day;

bool _isCurrent(DateTime month, DateTime now) => month.year == now.year && month.month == now.month;

/// Bills on each weekday (index 0 = Monday) from the month's `slots` grid.
List<double> weekdayBills(RollupStats month) {
  final out = List<double>.filled(7, 0);
  month.group('slots').forEach((k, v) {
    final d = int.tryParse(k.split('_').first);
    if (d != null && d >= 1 && d <= 7) out[d - 1] += v;
  });
  return out;
}

/// Bills in each hour of the day (0-23) from the month's `slots` grid.
List<double> hourBills(RollupStats month) {
  final out = List<double>.filled(24, 0);
  month.group('slots').forEach((k, v) {
    final parts = k.split('_');
    final h = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (h != null && h >= 0 && h < 24) out[h] += v;
  });
  return out;
}

const kWeekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

double servicesPerBill(RollupStats m) => m.billCount == 0 ? 0 : m['serviceCount'] / m.billCount;
double productAttachPct(RollupStats m) => m.billCount == 0 ? 0 : m.billsWithProduct / m.billCount * 100;
double discountPct(RollupStats m) {
  // Discounts are taken off the price, so the share is of the price before
  // them - "₹6 off every ₹100 on the menu".
  final list = m.serviceSales + m.productSales;
  return list <= 0 ? 0 : m.discount / list * 100;
}

/// Product sales as a share of services + products ("retail %").
double productSharePct(RollupStats m) {
  final gross = m.serviceSales + m.productSales;
  return gross <= 0 ? 0 : m.productSales / gross * 100;
}

/// Staff pay as a share of takings without GST ("staff cost %").
double staffPayPct(MonthPnl p) => p.revenue <= 0 ? 0 : p.payroll / p.revenue * 100;

double productMarginPct(RollupStats m) =>
    m.productSales <= 0 ? 0 : (m.productSales - m.productCost) / m.productSales * 100;

/// The month's scorecard.
///
/// While [month] is still running, totals (takings, bills, new clients) are
/// compared as a daily rate - three weeks of November against all of October
/// would always read as a fall. Rates (average bill, shares) compare as they
/// are.
List<ReportKpi> monthScorecard({
  required RollupStats cur,
  required RollupStats prev,
  required DateTime month,
  required DateTime prevMonth,
  required DateTime now,
  MonthPnl? pnl,
  MonthPnl? prevPnl,
}) {
  final current = _isCurrent(month, now);
  final curDays = current ? now.day : _daysIn(month);
  final prevDays = _daysIn(prevMonth);
  final was = reportMonthShort(prevMonth);

  ReportKpi total(String label, double c, double p, String Function(double) fmt, {bool headline = false}) {
    if (p <= 0) return ReportKpi(label, fmt(c), headline: headline);
    final pct = (((c / curDays) - (p / prevDays)) / (p / prevDays) * 100).round();
    return ReportKpi(
      label,
      fmt(c),
      previous: '${fmt(p)} in $was',
      change: pct == 0 ? 'level' : '${pct > 0 ? '+' : ''}$pct% vs $was${current ? ', per day' : ''}',
      trend: pct.sign,
      headline: headline,
    );
  }

  ReportKpi rate(String label, double c, double p, String Function(double) fmt,
      {bool lowerIsBetter = false, bool points = false, bool known = true, bool prevKnown = true, bool headline = false}) {
    if (!known) return ReportKpi(label, '-', headline: headline);
    if (!prevKnown) return ReportKpi(label, fmt(c), headline: headline);
    final diff = points ? (c - p).round() : (p == 0 ? 0 : ((c - p) / p * 100).round());
    return ReportKpi(
      label,
      fmt(c),
      previous: '${fmt(p)} in $was',
      change: diff == 0 ? 'level' : '${diff > 0 ? '+' : ''}$diff${points ? ' pts' : '%'}',
      trend: lowerIsBetter ? -diff.sign : diff.sign,
      direction: diff.sign,
      headline: headline,
    );
  }

  String count(double v) => v.round().toString();
  String pct(double v) => '${v.round()}%';
  final avg = cur.billCount == 0 ? 0.0 : cur.sales / cur.billCount;
  final prevAvg = prev.billCount == 0 ? 0.0 : prev.sales / prev.billCount;

  return [
    total('Takings', cur.sales, prev.sales, (v) => formatInr(v), headline: true),
    total('Bills', cur.billCount.toDouble(), prev.billCount.toDouble(), count),
    rate('Average bill', avg, prevAvg, (v) => formatInr(v),
        known: cur.billCount > 0, prevKnown: prev.billCount > 0, headline: true),
    total('New clients', cur.newClients.toDouble(), prev.newClients.toDouble(), count),
    rate('Services per bill', servicesPerBill(cur), servicesPerBill(prev), (v) => v.toStringAsFixed(1),
        known: cur.hasBreakdown, prevKnown: prev.hasBreakdown),
    rate('Bills with a product', productAttachPct(cur), productAttachPct(prev), pct,
        points: true, known: cur.billCount > 0, prevKnown: prev.billCount > 0),
    rate('Discounts', discountPct(cur), discountPct(prev), (v) => '${pct(v)} of prices',
        points: true, lowerIsBetter: true, known: cur.hasBreakdown, prevKnown: prev.hasBreakdown),
    rate('Products', productSharePct(cur), productSharePct(prev), (v) => '${pct(v)} of takings',
        points: true, known: cur.hasBreakdown, prevKnown: prev.hasBreakdown),
    // Only once payroll has run: before that staff pay is commission alone
    // and the share would look far better than it is.
    if (pnl != null && !pnl.payrollEstimated && pnl.revenue > 0)
      rate('Staff pay', staffPayPct(pnl), prevPnl == null ? 0 : staffPayPct(prevPnl), (v) => '${pct(v)} of takings',
          points: true,
          lowerIsBetter: true,
          prevKnown: prevPnl != null && !prevPnl.payrollEstimated && prevPnl.revenue > 0),
    if (pnl != null)
      ReportKpi(
        '${pnl.profit < 0 ? 'Loss' : 'Left after costs'}${pnl.payrollEstimated ? ', before salaries' : ''}',
        formatInr(pnl.profit.abs()),
        previous: prevPnl == null || (prevPnl.revenue <= 0 && prevPnl.profit == 0)
            ? null
            : '${formatInr(prevPnl.profit)} in $was',
        // A running month has no salaries in yet, so "up on last month"
        // would be flattering it.
        trend: current || prevPnl == null || prevPnl.revenue <= 0 ? (pnl.profit < 0 ? -1 : 0) : (pnl.profit - prevPnl.profit).sign.toInt(),
        change: pnl.revenue > 0 ? '${pnl.marginPct.round()}% margin' : null,
        headline: true,
      ),
  ];
}

// ---------------------------------------------------------------------------
// What to work on
// ---------------------------------------------------------------------------

enum AdviceTone { good, fix, urgent }

/// Where a piece of advice is acted on - Reports opens that section ([dues]:
/// the Dues page, [atRisk]: those clients).
enum AdviceTarget { money, team, clients, services, dues, atRisk }

class ReportAdvice {
  final AdviceTone tone;
  final String title;
  final String detail;
  final AdviceTarget target;
  const ReportAdvice(this.tone, this.title, this.detail, this.target);
}

/// Everything [monthAdvice] looks at, gathered by the page.
class AdviceInput {
  final RollupStats cur;
  final RollupStats prev;
  final DateTime month;
  final DateTime prevMonth;
  final DateTime now;
  final MonthPnl? pnl;

  /// Clients who have visited at all / exactly once (all time).
  final int visitedClients;
  final int oneTimeClients;

  /// Not in for 60 days or more.
  final int atRiskClients;
  final int totalClients;
  final int whatsappOptIn;
  final bool whatsappReady;

  final double owed;
  final double owedOver30Days;

  final int productsRunningOut;
  final double idleStockValue;
  final int idleStockCount;

  /// (name, takings) for staff who worked this month, biggest first.
  final List<(String, double)> staff;

  /// (name, takings) for the month's services, biggest first.
  final List<(String, double)> services;

  const AdviceInput({
    required this.cur,
    required this.prev,
    required this.month,
    required this.prevMonth,
    required this.now,
    this.pnl,
    this.visitedClients = 0,
    this.oneTimeClients = 0,
    this.atRiskClients = 0,
    this.totalClients = 0,
    this.whatsappOptIn = 0,
    this.whatsappReady = false,
    this.owed = 0,
    this.owedOver30Days = 0,
    this.productsRunningOut = 0,
    this.idleStockValue = 0,
    this.idleStockCount = 0,
    this.staff = const [],
    this.services = const [],
  });
}

/// Plain-words findings for the month: problems first (most urgent on top),
/// then what is going well. Every line is a comparison with the salon's own
/// numbers - nothing here quotes an outside benchmark, because the published
/// ones differ by country and by who is counting.
List<ReportAdvice> monthAdvice(AdviceInput x) {
  final out = <ReportAdvice>[];
  final cur = x.cur, prev = x.prev;
  final current = _isCurrent(x.month, x.now);
  final was = reportMonthName(x.prevMonth);
  String people(int n, [String one = 'client']) => '$n ${n == 1 ? one : '${one}s'}';

  // --- money ---------------------------------------------------------------
  final p = x.pnl;
  if (p != null && p.profit < 0 && !current) {
    out.add(ReportAdvice(AdviceTone.urgent, 'The month ended in a loss of ${formatInr(-p.profit)}',
        'Costs were more than takings. See which cost is the biggest under Profit & loss.', AdviceTarget.money));
  }
  if (x.owedOver30Days > 0) {
    out.add(ReportAdvice(AdviceTone.urgent, '${formatInr(x.owedOver30Days)} has been due for over a month',
        'Old dues are the hardest to collect. Call these clients first.', AdviceTarget.dues));
  } else if (x.owed > 0 && cur.sales > 0 && x.owed > cur.sales * 0.1) {
    out.add(ReportAdvice(AdviceTone.fix, '${formatInr(x.owed)} is still due from clients',
        'That is more than a tenth of the month\'s takings.', AdviceTarget.dues));
  }

  // --- takings -------------------------------------------------------------
  final curDays = current ? x.now.day : _daysIn(x.month);
  final enoughDays = !current || x.now.day >= 7;
  if (prev.sales > 0 && cur.sales > 0 && enoughDays) {
    final rateChange = ((cur.sales / curDays) - (prev.sales / _daysIn(x.prevMonth))) / (prev.sales / _daysIn(x.prevMonth)) * 100;
    if (rateChange <= -10) {
      out.add(ReportAdvice(AdviceTone.fix, 'Takings are running ${(-rateChange).round()}% below $was',
          'Per day, ${formatInr(cur.sales / curDays)} against ${formatInr(prev.sales / _daysIn(x.prevMonth))}.', AdviceTarget.money));
    } else if (rateChange >= 10) {
      out.add(ReportAdvice(AdviceTone.good, 'Takings are running ${rateChange.round()}% above $was',
          'Per day, ${formatInr(cur.sales / curDays)} against ${formatInr(prev.sales / _daysIn(x.prevMonth))}.', AdviceTarget.money));
    }
  }
  final avg = cur.billCount == 0 ? 0.0 : cur.sales / cur.billCount;
  final prevAvg = prev.billCount == 0 ? 0.0 : prev.sales / prev.billCount;
  if (cur.billCount >= 10 && prevAvg > 0) {
    final ch = (avg - prevAvg) / prevAvg * 100;
    if (ch <= -8) {
      out.add(ReportAdvice(AdviceTone.fix, 'The average bill fell to ${formatInr(avg)}',
          'It was ${formatInr(prevAvg)} in $was. Offering one add-on service per client brings it back.', AdviceTarget.money));
    } else if (ch >= 8) {
      out.add(ReportAdvice(AdviceTone.good, 'The average bill rose to ${formatInr(avg)}',
          'Up from ${formatInr(prevAvg)} in $was.', AdviceTarget.money));
    }
  }
  if (cur.hasBreakdown && discountPct(cur) >= 10) {
    out.add(ReportAdvice(AdviceTone.fix, '${formatInr(cur.discount)} went in discounts',
        'That is ₹${discountPct(cur).round()} off every ₹100 of menu price. Check who is giving them and why.', AdviceTarget.money));
  }
  if (cur.billCount >= 20 && cur.hasBreakdown) {
    final attach = productAttachPct(cur);
    if (attach < 10) {
      out.add(ReportAdvice(AdviceTone.fix, 'Only ${attach.round()} in 100 bills include a product',
          'Products are extra money from a client already in the chair. Ask staff to suggest one at the counter.', AdviceTarget.money));
    } else if (attach >= 25) {
      out.add(ReportAdvice(AdviceTone.good, '${attach.round()} in 100 bills include a product',
          'The team is selling products well.', AdviceTarget.money));
    }
  }

  // Quietest and busiest weekday - only once each weekday has had a fair
  // chance to happen (a full past month, or three weeks into this one).
  final byDay = weekdayBills(cur);
  if (cur.billCount >= 30 && (!current || x.now.day >= 21)) {
    var lo = 0, hi = 0;
    for (var i = 1; i < 7; i++) {
      if (byDay[i] < byDay[lo]) lo = i;
      if (byDay[i] > byDay[hi]) hi = i;
    }
    if (byDay[hi] >= 4 && byDay[lo] <= byDay[hi] / 3) {
      out.add(ReportAdvice(AdviceTone.fix, '${kWeekdayNames[lo]} is the quiet day',
          '${byDay[lo].round()} bill${byDay[lo].round() == 1 ? '' : 's'} against ${byDay[hi].round()} on ${kWeekdayNames[hi]}s. A ${kWeekdayNames[lo]} offer could fill empty chairs.',
          AdviceTarget.money));
    }
  }

  // --- clients -------------------------------------------------------------
  if (x.visitedClients >= 10) {
    final once = x.oneTimeClients / x.visitedClients * 100;
    if (once >= 50) {
      out.add(ReportAdvice(AdviceTone.fix, '${(once / 10).round()} in 10 clients have come only once',
          'A message a few weeks after a first visit is the cheapest way to turn them into regulars.', AdviceTarget.clients));
    } else if (once <= 30) {
      out.add(ReportAdvice(AdviceTone.good, '${(10 - once / 10).round()} in 10 clients have come back',
          'Most people who try the salon return.', AdviceTarget.clients));
    }
  }
  if (x.atRiskClients > 0) {
    out.add(ReportAdvice(AdviceTone.fix, '${people(x.atRiskClients)} not seen for two months or more',
        'They may be going elsewhere. There is a ready WhatsApp message for each.', AdviceTarget.atRisk));
  }
  if (x.whatsappReady && x.totalClients >= 10 && x.whatsappOptIn / x.totalClients < 0.5) {
    out.add(ReportAdvice(AdviceTone.fix, 'Only ${people(x.whatsappOptIn)} of ${x.totalClients} can get WhatsApp messages',
        'Reminders and birthday wishes reach only clients with the WhatsApp box ticked. Ask at the counter.', AdviceTarget.clients));
  }
  if (cur.reminderReturns > 0) {
    out.add(ReportAdvice(AdviceTone.good, '${people(cur.reminderReturns)} came back after a reminder',
        'They spent ${formatInr(cur.reminderReturnSales)} - takings the reminders brought in.', AdviceTarget.clients));
  }

  // --- team & services -----------------------------------------------------
  final earners = x.staff.where((s) => s.$2 > 0).toList();
  if (earners.length >= 2) {
    final top = earners.first, low = earners.last;
    if (top.$2 >= low.$2 * 3) {
      out.add(ReportAdvice(AdviceTone.fix, '${top.$1} brings in ${(top.$2 / low.$2).round()} times what ${low.$1} does',
          '${formatInr(top.$2)} against ${formatInr(low.$2)}. Worth a look at who is getting which clients, or some training.', AdviceTarget.team));
    }
  }
  final serviceTotal = x.services.fold<double>(0, (s, e) => s + e.$2);
  if (x.services.length >= 3 && serviceTotal > 0 && x.services.first.$2 / serviceTotal >= 0.4) {
    out.add(ReportAdvice(AdviceTone.fix, '${x.services.first.$1} is ${(x.services.first.$2 / serviceTotal * 100).round()}% of service takings',
        'The salon leans on one service. Promoting the next two spreads the risk.', AdviceTarget.services));
  }

  // --- stock ---------------------------------------------------------------
  if (x.productsRunningOut > 0) {
    out.add(ReportAdvice(AdviceTone.fix, '${people(x.productsRunningOut, 'product')} will run out within two weeks',
        'Reorder before the shelf is empty.', AdviceTarget.services));
  }
  if (x.idleStockCount > 0 && x.idleStockValue >= 1000) {
    out.add(ReportAdvice(AdviceTone.fix, '${formatInr(x.idleStockValue)} of stock has not sold in a month',
        '${people(x.idleStockCount, 'product')} sitting on the shelf. Put them at the counter or stop reordering.', AdviceTarget.services));
  }

  int rank(AdviceTone t) => switch (t) { AdviceTone.urgent => 0, AdviceTone.fix => 1, AdviceTone.good => 2 };
  // A stable sort keeps the order above within each tone.
  final indexed = [for (var i = 0; i < out.length; i++) (i, out[i])]
    ..sort((a, b) {
      final r = rank(a.$2.tone).compareTo(rank(b.$2.tone));
      return r != 0 ? r : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}
