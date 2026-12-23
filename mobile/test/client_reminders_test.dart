import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/client_reminders.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/features/owner/widgets/client_reminders_card.dart';
import 'package:mobile/features/owner/widgets/client_retention_report.dart';
import 'package:mobile/features/owner/widgets/owner_customers_employees_tab.dart' show FollowUp, followUpFor;

final _today = DateTime(2026, 12, 23, 14);
DateTime _ago(int days) => DateTime(2026, 12, 23 - days, 11);

ServiceReminder _every(int days, {required int lastDaysAgo, String name = 'Beard'}) =>
    ServiceReminder(name: name, days: days, last: DateTime(2026, 12, 23 - lastDaysAgo));

Customer _client(int visitedDaysAgo, [Map<String, ServiceReminder> reminders = const {}]) => Customer(
      id: 'c1',
      name: 'Raj Patil',
      phone: '9876500001',
      isVip: false,
      branchId: 'b1',
      visitCount: 4,
      lastVisitAt: _ago(visitedDaysAgo),
      serviceReminders: reminders,
    );

class _Stub extends AppDataNotifier {
  Map<String, ServiceReminder>? saved;

  @override
  Future<AppData> build() async => AppData(
        branches: const [],
        employees: const [],
        customers: [_client(3)],
        categories: const [],
        services: [
          SalonService(id: 'cut', name: 'Haircut', price: 300, categoryId: 'c'),
          SalonService(id: 'beard', name: 'Beard', price: 150, categoryId: 'c'),
        ],
        inventory: const [],
        bills: const [],
        salesTargets: const [],
        commissions: const [],
        attendance: const [],
        dashboard: null,
        settings: null,
      );

  @override
  Future<void> setServiceReminders(String id, Map<String, ServiceReminder> reminders) async => saved = reminders;
}

void main() {
  test('their own reminder decides when they are due, not the 21 days', () {
    FollowUp at(int visited, Map<String, ServiceReminder> r) => followUpFor(_client(visited, r), _today);
    expect(at(1, {'b': _every(5, lastDaysAgo: 1)}), FollowUp.none);
    expect(at(3, {'b': _every(5, lastDaysAgo: 3)}), FollowUp.dueSoon);
    // The day before it's due.
    expect(at(4, {'b': _every(5, lastDaysAgo: 4)}), FollowUp.overdue);
    expect(at(5, {'b': _every(5, lastDaysAgo: 5)}), FollowUp.overdue);
    // 40 days between colours: not chased at 21.
    expect(at(30, {'b': _every(40, lastDaysAgo: 30)}), FollowUp.none);
    // In for a beard yesterday, but the haircut is due.
    final both = {'b': _every(5, lastDaysAgo: 1), 'h': _every(20, lastDaysAgo: 20, name: 'Haircut')};
    expect(at(1, both), FollowUp.overdue);
    expect(dueReminders(_client(1, both), _today).map((r) => r.name), ['Haircut']);
  });

  test('Reports counts them the same, and never at risk after a recent visit', () {
    RecencyBand? band(int visited, Map<String, ServiceReminder> r) => recencyBandFor(_client(visited, r), _today);
    expect(band(5, {'b': _every(5, lastDaysAgo: 5)}), RecencyBand.green);
    expect(band(1, {'h': _every(20, lastDaysAgo: 90)}), RecencyBand.green);
    expect(band(90, {'h': _every(90, lastDaysAgo: 90)}), RecencyBand.green);
    expect(band(90, {'b': _every(5, lastDaysAgo: 90)}), RecencyBand.red);
    expect(band(30, {'h': _every(40, lastDaysAgo: 30)}), RecencyBand.active);
  });

  test('a bill restarts only what was done, and cancelling it puts that back', () {
    final all = {'b': _every(5, lastDaysAgo: 5), 'h': _every(20, lastDaysAgo: 5, name: 'Haircut')};
    final after = restartedBy(all, ['b', 'x', null], _today);
    expect(after.keys, ['b']);
    expect(nextReminderDay({...all, ...after}, _today), '2026-12-27');
    // The beard was skipped: the haircut is next.
    expect(nextReminderDay({'b': _every(5, lastDaysAgo: 9), 'h': all['h']!}, _today), '2027-01-06');
    final back = putBackBy({...all, ...after}, ['b'], _today);
    expect(back['b']!.last, all['b']!.last);
    // A second bill the same day moves nothing, so it keeps the way back.
    expect(restartedBy({...all, ...after}, ['b'], _today), isEmpty);
  });

  test('is saved and read back; a broken entry is skipped', () {
    final read = parseServiceReminders({
      'b': _every(5, lastDaysAgo: 5).toMap(),
      'new': const ServiceReminder(name: 'Spa', days: 30).toMap(),
      'bad': {'last': '2026-12-01'},
    });
    expect(read.keys, ['b', 'new']);
    expect(read['b']!.dueOn, DateTime(2026, 12, 23));
    expect(read['new']!.dueOn, isNull);
    expect(parseServiceReminders(null), isEmpty);
  });

  test('says tomorrow the day before, and an every-day one waits for its day', () {
    String label(int days, int ago) =>
        dueReminderLabel(dueReminders(_client(ago, {'b': _every(days, lastDaysAgo: ago)}), _today), _today);
    expect(label(5, 4), 'Beard due tomorrow');
    expect(label(5, 5), 'Beard due today');
    expect(label(5, 6), 'Beard due');
    expect(dueReminders(_client(0, {'b': _every(1, lastDaysAgo: 0)}), _today), isEmpty);
    expect(label(1, 1), 'Beard due today');
  });

  test('the WhatsApp text names what they are due for', () {
    final c = _client(5, {'b': ServiceReminder(name: 'Beard', days: 5, last: DateTime(2020))});
    expect(winBackMessage(RecencyBand.green, c, 'Cuts'), contains("it's time for your Beard at Cuts"));
  });

  testWidgets('setting a gap on the client page, counted from their last one', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final stub = _Stub();
    final bill = Bill(
      id: 'x', invoiceNumber: 'INV-1', customerId: 'c1', customerName: 'Raj', branchId: 'b1',
      subTotal: 150, discountAmount: 0, taxAmount: 0, finalAmount: 150, paymentMethod: 'CASH',
      amountPaid: 150, status: 'ACTIVE', createdAt: _ago(8),
      items: [BillItem.fromJson({'id': 'i', 'type': 'SERVICE', 'serviceId': 'beard', 'serviceName': 'Beard', 'employeeId': 'e'})],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [appDataProvider.overrideWith(() => stub)],
      child: MaterialApp(home: Scaffold(body: Consumer(builder: (_, ref, _) {
        ref.watch(appDataProvider);
        return ClientRemindersCard(client: _client(3), bills: [bill], canEdit: true);
      }))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Due back 21 days after each visit'), findsOneWidget);
    await tester.tap(find.byKey(const Key('editReminders')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addReminder')));
    await tester.pumpAndSettle();
    expect(find.text('Raj Patil has had'), findsOneWidget);
    await tester.tap(find.text('Beard').last);
    await tester.pumpAndSettle();
    // The service is named beside its days, with when they last had it.
    expect(find.text('Beard'), findsOneWidget);
    expect(find.textContaining('Last had ${_ago(8).day} '), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('1 to 365 days'), findsOneWidget);
    expect(stub.saved, isNull);

    await tester.enterText(find.byKey(const Key('reminderDays_beard')), '5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(stub.saved!.keys, ['beard']);
    expect(stub.saved!['beard']!.days, 5);
    expect(reminderDay(stub.saved!['beard']!.last!), reminderDay(_ago(8)));
  });

  testWidgets('the form lists them in the card\'s order, next due first', (tester) async {
    final client = _client(3, {
      'cut': ServiceReminder(name: 'Haircut', days: 20, last: _ago(1)),
      'beard': ServiceReminder(name: 'Beard', days: 5, last: _ago(1)),
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [appDataProvider.overrideWith(_Stub.new)],
      child: MaterialApp(home: Scaffold(body: ClientRemindersCard(client: client, bills: const [], canEdit: true))),
    ));
    await tester.tap(find.byKey(const Key('editReminders')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Beard')).dy, lessThan(tester.getTopLeft(find.text('Haircut')).dy));
  });
}
