// The Basic plan and its add-ons: what a stored plan means, the figures behind
// Staff work, and a bill without a client.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/insights.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/data/salon_plan.dart';
import 'package:mobile/features/owner/widgets/staff_work_page.dart';
import 'package:mobile/features/owner/widgets/your_plan_page.dart';

BillItem _item(String staff, double price, {int qty = 1, double off = 0}) => BillItem(
    id: '$staff$price', type: 'SERVICE', serviceId: 's', serviceName: 'Cut', quantity: qty, unitPrice: price,
    discountAmount: off, employeeId: staff, employeeName: staff.toUpperCase(), calculatedCommission: 0);

Bill _bill(DateTime at, List<BillItem> items, {String client = ''}) => Bill(
    id: '$at', invoiceNumber: 'INV-1', customerId: client, branchId: 'b1', subTotal: 0, discountAmount: 0,
    taxAmount: 0, finalAmount: 0, paymentMethod: 'CASH', status: 'COMPLETED', createdAt: at, items: items);

void main() {
  group('SalonPlan.fromDoc', () {
    test('no doc, or anything but BASIC, is the Full plan', () {
      for (final doc in [null, <String, dynamic>{}, {'plan': 'FULL'}, {'plan': 'basic'}, {'plan': null}]) {
        final plan = SalonPlan.fromDoc(doc);
        expect(plan.isFull, isTrue, reason: '$doc');
        expect(SalonFeature.values.every(plan.has), isTrue);
      }
    });

    test('Basic has none of the extras', () {
      final plan = SalonPlan.fromDoc({'plan': 'BASIC'});
      expect(plan.isFull, isFalse);
      expect(SalonFeature.values.where(plan.has), isEmpty);
    });

    test('an add-on turns on alone; unknown ones are ignored', () {
      final plan = SalonPlan.fromDoc({'plan': 'BASIC', 'extras': ['products', 'teleport', 3]});
      expect(SalonFeature.values.where(plan.has), [SalonFeature.products]);
      expect(SalonPlan.fromDoc({'plan': 'BASIC', 'extras': 'products'}).has(SalonFeature.products), isFalse);
    });

    test('appointments, packages and WhatsApp bring the client list', () {
      for (final f in ['appointments', 'packages', 'whatsapp']) {
        expect(SalonPlan.fromDoc({'plan': 'BASIC', 'extras': [f]}).has(SalonFeature.clients), isTrue, reason: f);
      }
    });
  });

  group('the end date', () {
    SalonPlan until(String? day) => SalonPlan.fromDoc({'plan': 'FULL', 'paidUntil': day});
    final now = DateTime(2026, 12, 24, 23, 50);

    test('counts whole days, and says when to speak up', () {
      for (final (day, left, status) in [
        ('2027-03-31', 97, PlanStatus.active),
        ('2027-01-24', 31, PlanStatus.active),
        ('2027-01-23', 30, PlanStatus.endingSoon),
        ('2026-12-24', 0, PlanStatus.endingSoon),
        ('2026-12-23', -1, PlanStatus.ended),
      ]) {
        expect((until(day).daysLeft(now), until(day).status(now)), (left, status), reason: day);
      }
    });

    test('no date, or a broken one, is no notice and never less than Full', () {
      for (final day in [null, '', 'soon']) {
        expect((until(day).isFull, until(day).status(now)), (true, PlanStatus.noDate));
      }
    });

    test('Basic keeps it; only the owner sees it', () {
      final plan = SalonPlan.fromDoc({'plan': 'BASIC', 'extras': ['products'], 'paidUntil': '2027-03-31'});
      expect(planLine(plan, now), 'Basic, until 31 Mar 2027');
      expect((plan.withoutEnd.paidUntil, plan.withoutEnd.has(SalonFeature.products)), (null, true));
    });
  });

  // operator-dashboard/ is git-ignored, so CI has no copy to compare.
  final js = File('../operator-dashboard/src/utils/plan.js');
  test('the operator dashboard offers exactly these add-ons', () {
    final ids = RegExp(r'\{ id: "(\w+)"').allMatches(js.readAsStringSync()).map((m) => m[1]).toList();
    expect(ids, [for (final f in SalonFeature.values) f.name]);
  }, skip: js.existsSync() ? false : 'operator-dashboard is not here');

  group('Staff work', () {
    test('adds up each person, counting a shared bill once for each', () {
      final day = DateTime(2026, 12, 23);
      final work = staffWorkSince([
        _bill(DateTime(2026, 12, 23, 11), [_item('a', 200, qty: 2), _item('a', 100, off: 20), _item('b', 50)]),
        _bill(DateTime(2026, 12, 23, 12), [_item('a', 300)]),
        _bill(DateTime(2026, 12, 22, 12), [_item('a', 999)]),
      ], day);
      expect(work, {'a': (amount: 780.0, bills: 2), 'b': (amount: 50.0, bills: 1)});
    });

    test('reads a month from its totals doc', () {
      final month = RollupStats.fromDoc({
        'byStaff': {'a': 500, 'b': 70.5},
        'staffBills': {'a': 3},
      });
      expect(staffWorkOf(month), {'a': (amount: 500.0, bills: 3), 'b': (amount: 70.5, bills: 0)});
    });
  });

  test('a walk-in bill says who and what', () {
    final b = _bill(DateTime(2026), [_item('a', 1), _item('b', 1), _item('a', 2)]);
    expect((b.isWalkIn, b.doneBy, b.whatDone), (true, 'A & B', 'Cut'));
    expect(b.lines.single.employeeName, 'A & B');
    expect(b.lines.single.unitPrice, 4);
    expect(_bill(DateTime(2026), const [], client: 'c1').isWalkIn, isFalse);
  });
}
