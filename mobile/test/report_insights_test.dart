// Reports > Overview: the scorecard's comparisons and the "what to work on"
// list (lib/data/report_insights.dart).

import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/insights.dart';
import 'package:mobile/data/report_insights.dart';

RollupStats _month({
  double sales = 60000,
  int bills = 120,
  double discount = 1000,
  int withProduct = 30,
  Map<String, num> slots = const {},
}) =>
    RollupStats.fromDoc({
      'sales': sales,
      'billCount': bills,
      'discount': discount,
      'serviceSales': 50000,
      'productSales': 10000,
      'productCost': 6000,
      'serviceCount': 180,
      'billsWithProduct': withProduct,
      'newClients': 12,
      'slots': slots,
    });

ReportKpi _kpi(List<ReportKpi> all, String label) => all.firstWhere((k) => k.label == label);

void main() {
  final oct = DateTime(2026, 10, 1), sep = DateTime(2026, 9, 1), nov = DateTime(2026, 11, 1);

  group('monthScorecard', () {
    test('a finished month compares totals as they are', () {
      final cards = monthScorecard(
        cur: _month(sales: 62000),
        prev: _month(sales: 60000),
        month: oct,
        prevMonth: sep,
        now: DateTime(2026, 11, 14),
      );
      // 62,000 over 31 days against 60,000 over 30 is level per day.
      final takings = _kpi(cards, 'Takings');
      expect(takings.value, '₹62,000');
      expect(takings.previous, '₹60,000 in Sep');
      expect(takings.change, 'level');
    });

    test('a running month compares totals per day, not against the full month', () {
      // Half of November at the same daily rate as October: level, not -50%.
      final cards = monthScorecard(
        cur: _month(sales: 30000, bills: 60),
        prev: _month(sales: 62000, bills: 124),
        month: nov,
        prevMonth: oct,
        now: DateTime(2026, 11, 15),
      );
      expect(_kpi(cards, 'Takings').trend, 0);
      expect(_kpi(cards, 'Bills').trend, 0);
    });

    test('a smaller discount share counts as better', () {
      final cards = monthScorecard(
        cur: _month(discount: 600),
        prev: _month(discount: 6000),
        month: oct,
        prevMonth: sep,
        now: DateTime(2026, 11, 14),
      );
      final d = _kpi(cards, 'Discounts');
      expect(d.value, '1% of prices');
      expect(d.trend, 1);
      // Better, but it went down - the arrow points down, in green.
      expect(d.direction, -1);
    });

    test('the Overview leads with takings, average bill and what is left', () {
      final cards = monthScorecard(
        cur: _month(sales: 62000),
        prev: _month(sales: 60000),
        month: oct,
        prevMonth: sep,
        now: DateTime(2026, 11, 14),
      );
      expect([for (final k in cards) if (k.headline) k.label], ['Takings', 'Average bill']);
    });

    test('product share and staff pay share, staff pay only once payroll has run', () {
      MonthPnl pnl(DateTime m, double payroll, {bool estimated = false}) => MonthPnl(
          month: m, revenue: 50000, productCost: 0, expenses: 0, payroll: payroll, payrollEstimated: estimated);
      List<ReportKpi> cards(MonthPnl cur) => monthScorecard(
            cur: _month(),
            prev: _month(),
            month: oct,
            prevMonth: sep,
            now: DateTime(2026, 11, 14),
            pnl: cur,
            prevPnl: pnl(sep, 25000),
          );
      // 10,000 of 60,000 services + products.
      expect(_kpi(cards(pnl(oct, 20000)), 'Products').value, '17% of takings');
      final staff = _kpi(cards(pnl(oct, 20000)), 'Staff pay');
      expect(staff.value, '40% of takings');
      expect(staff.change, '-10 pts');
      expect(staff.trend, 1); // a smaller share is better
      expect(cards(pnl(oct, 3000, estimated: true)).any((k) => k.label == 'Staff pay'), isFalse);
    });

    test('nothing last month means no comparison, not a crash', () {
      final cards = monthScorecard(
        cur: _month(),
        prev: RollupStats.empty,
        month: oct,
        prevMonth: sep,
        now: DateTime(2026, 11, 14),
      );
      expect(cards.every((k) => k.previous == null && k.trend == 0), isTrue);
    });
  });

  group('monthAdvice', () {
    AdviceInput input({
      RollupStats? cur,
      RollupStats? prev,
      int visited = 0,
      int oneTime = 0,
      double owedOver30 = 0,
      List<(String, double)> staff = const [],
    }) =>
        AdviceInput(
          cur: cur ?? _month(),
          prev: prev ?? _month(),
          month: oct,
          prevMonth: sep,
          now: DateTime(2026, 11, 14),
          visitedClients: visited,
          oneTimeClients: oneTime,
          owedOver30Days: owedOver30,
          staff: staff,
        );

    test('a steady month with healthy numbers has nothing to fix', () {
      final advice = monthAdvice(input());
      expect(advice.where((a) => a.tone != AdviceTone.good), isEmpty);
    });

    test('flags few product sales, heavy discounts and one-visit clients', () {
      final advice = monthAdvice(input(
        cur: _month(discount: 9000, withProduct: 4),
        visited: 40,
        oneTime: 28,
      ));
      final titles = advice.map((a) => a.title).join('\n');
      expect(titles, contains('Only 3 in 100 bills include a product'));
      expect(titles, contains('went in discounts'));
      expect(titles, contains('7 in 10 clients have come only once'));
    });

    test('old dues come first', () {
      final advice = monthAdvice(input(cur: _month(withProduct: 2), owedOver30: 4500));
      expect(advice.first.tone, AdviceTone.urgent);
      expect(advice.first.title, contains('₹4,500'));
    });

    test('names the quiet weekday once the month has enough bills', () {
      final advice = monthAdvice(input(
        cur: _month(slots: {'6_11': 40, '7_12': 30, '1_11': 20, '2_11': 4, '3_11': 15, '4_11': 15, '5_11': 20}),
      ));
      expect(advice.map((a) => a.title), contains('Tuesday is the quiet day'));
      final one = monthAdvice(input(cur: _month(slots: {'6_11': 40, '7_12': 30, '1_11': 20, '2_11': 1, '3_11': 15, '4_11': 15, '5_11': 20})));
      expect(one.map((a) => a.detail).join(), contains('1 bill against 40'));
    });

    test('a big gap between staff is pointed out by name', () {
      final advice = monthAdvice(input(staff: [('Priya', 45000), ('Rahul', 9000)]));
      expect(advice.map((a) => a.title), contains('Priya brings in 5 times what Rahul does'));
    });

    test('takings falling behind last month are flagged', () {
      final advice = monthAdvice(input(cur: _month(sales: 40000), prev: _month(sales: 60000)));
      expect(advice.any((a) => a.title.startsWith('Takings are running') && a.tone == AdviceTone.fix), isTrue);
    });
  });

  test('weekdayBills and hourBills read the slots grid', () {
    final m = _month(slots: {'6_11': 9, '6_17': 4, '2_10': 1});
    expect(weekdayBills(m)[5], 13);
    expect(weekdayBills(m)[1], 1);
    expect(hourBills(m)[11], 9);
  });
}
