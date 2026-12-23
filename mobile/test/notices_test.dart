import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/client_package.dart';
import 'package:mobile/data/client_reminders.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/data/notices.dart';
import 'package:mobile/features/owner/widgets/needs_attention.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime _day(DateTime from, int days) => DateTime(from.year, from.month, from.day + days);

String _birthday(DateTime d) => '${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

Customer _c(String id, DateTime now, {String? birthday, int? beardEvery, int visited = 4}) => Customer(
      id: id,
      name: 'Client $id',
      phone: '9876500001',
      isVip: false,
      branchId: 'b1',
      visitCount: 4,
      lastVisitAt: _day(now, -visited),
      birthday: birthday,
      serviceReminders: {
        if (beardEvery != null) 'b': ServiceReminder(name: 'Beard', days: beardEvery, last: _day(now, -visited)),
      },
    );

ClientPackage _pack(String id, String client, DateTime expires, {double balance = 800}) => ClientPackage(
      id: id,
      customerId: client,
      paidAmount: 1000,
      creditValue: 1200,
      balance: balance,
      paymentMethod: 'UPI',
      expiresAt: expires,
    );

AppData _data(DateTime now) => AppData(
      branches: const [],
      employees: const [],
      customers: [
        _c('tomorrow', now, birthday: _birthday(_day(now, 1))),
        _c('later', now, birthday: _birthday(_day(now, 2))),
        _c('beard', now, beardEvery: 5),
        _c('notyet', now, beardEvery: 6),
        _c('birthday', now, birthday: _birthday(now)),
        _c('pack', now),
      ],
      categories: const [],
      services: const [],
      inventory: const [],
      bills: const [],
      salesTargets: const [],
      commissions: const [],
      attendance: const [],
      dashboard: null,
      settings: null,
      clientPackages: [
        _pack('p1', 'pack', _day(now, 5)),
        _pack('p2', 'pack', _day(now, 30)),
        _pack('p3', 'pack', _day(now, 5), balance: 0),
      ],
    );

class _Stub extends AppDataNotifier {
  @override
  Future<AppData> build() async => _data(DateTime.now());
}

Future<void> _pump(WidgetTester tester, {required double width, VoidCallback? onSeeAll}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [appDataProvider.overrideWith(_Stub.new)],
    child: MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: NeedsAttentionCard(onOpen: (_) {}, onSeeAll: onSeeAll),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final now = DateTime(2026, 12, 31, 14);

  test('birthdays today, then reminders, ending packages and tomorrow\'s birthdays', () {
    final notices = clientNotices(_data(now), now);
    expect(notices.map((n) => n.client.id), ['birthday', 'beard', 'pack', 'tomorrow']);
    expect(notices.map((n) => n.text),
        ['Birthday today', 'Beard due tomorrow', '₹800 package credit ends 5 Jan 2027', 'Birthday tomorrow']);
    expect(notices.last.message, isNull); // nothing to wish a day early
    expect(notices[1].message!('Cuts'), contains('your Beard at Cuts is due tomorrow'));
  });

  test('done stays done, but the next day\'s birthday is a new notice', () {
    final d = _data(now);
    final tomorrow = clientNotices(d, now).last;
    final all = {for (final n in clientNotices(d, now)) n.id};
    expect(openNotices(d, all, now), isEmpty);
    expect(openNotices(d, {tomorrow.id}, _day(now, 1)).first.text, 'Birthday today');
  });

  test('clients named by their own reminder are not counted a second time', () {
    final d = _data(now);
    expect(attentionItems(d, now), isEmpty);
    final withOther = d.copyWith(customers: [...d.customers, _c('away', now, visited: 30)]);
    expect(attentionItems(withOther, now).single.title, '2 clients due back');
  });

  testWidgets('ticking one off folds it away, and Undo brings it back', (tester) async {
    await _pump(tester, width: 320);
    expect(tester.takeException(), isNull);
    expect(find.text('Client beard'), findsOneWidget);
    await tester.tap(find.byTooltip('Mark done').at(1));
    await tester.pumpAndSettle();
    expect(find.text('Client beard'), findsNothing);
    expect((await SharedPreferences.getInstance()).getStringList('stylux.doneNotices.'), hasLength(1));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Client beard'), findsOneWidget);
  });

  testWidgets('Home shows the first three and a way to the rest', (tester) async {
    var opened = false;
    await _pump(tester, width: 320, onSeeAll: () => opened = true);
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Mark done'), findsNWidgets(3));
    await tester.tap(find.text('See all 4'));
    expect(opened, isTrue);
  });
}
