import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/data/insights.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/router.dart' show openedPage, pushAppRoute;
import 'package:mobile/widgets/app_page_route.dart';
import 'package:mobile/widgets/desktop_menu.dart';
import 'package:mobile/widgets/ds.dart';

Widget _menu(BuildContext context, String? open) => SizedBox(
      width: 200,
      child: Column(children: [
        for (final name in ['Reports', 'Products'])
          TextButton(
            onPressed: () => pushAppRoute(context, Text('$name page'), menuLabel: name),
            child: Text(open == name ? '[$name]' : name),
          ),
      ]),
    );

Future<void> _open(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  desktopMenu = (minWidth: 900, build: (context, ref, label) => _menu(context, label));
  addTearDown(() => desktopMenu = null);
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp.router(
      routerConfig: GoRouter(routes: [
        GoRoute(path: '/', builder: (context, _) => Material(child: Row(children: [_menu(context, null), const Text('Home')]))),
        GoRoute(
          path: '/page',
          pageBuilder: (_, state) =>
              AppSlideTransitionPage<void>(key: state.pageKey, child: Material(child: openedPage(state.extra)!)),
        ),
      ]),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Reports'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the side menu stays beside an open page and swaps it', (tester) async {
    await _open(tester, 1400);
    expect(find.text('Reports page'), findsOneWidget);
    expect(find.text('[Reports]'), findsOneWidget);

    await tester.tap(find.text('Products'));
    await tester.pumpAndSettle();
    expect(find.text('Products page'), findsOneWidget);
    expect(find.text('[Products]'), findsOneWidget);

    // Swapped, not stacked: one step back is Home.
    tester.state<NavigatorState>(find.byType(Navigator).last).pop();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.textContaining('page'), findsNothing);
  });

  testWidgets('a phone page still covers the screen', (tester) async {
    await _open(tester, 390);
    expect(find.text('Reports page'), findsOneWidget);
    expect(find.textContaining('Products'), findsNothing);
  });

  testWidgets('cards sit side by side only when they fit', (tester) async {
    Future<double> secondCardTop(double width) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(
          home: DsColumns(children: [SizedBox(height: 50), SizedBox(key: Key('b'), height: 50)])));
      // The cards rise into place first.
      await tester.pumpAndSettle();
      return tester.getTopLeft(find.byKey(const Key('b'))).dy;
    }

    expect(await secondCardTop(1000), 0);
    expect(await secondCardTop(390), 64);
  });

  Bill bill(String id, DateTime at, {double price = 500}) => Bill.fromJson({
        'id': id,
        'invoiceNumber': id,
        'customerId': 'c',
        'branchId': 'b',
        'subtotal': price,
        'finalAmount': price,
        'paymentMethod': 'CASH',
        'createdAt': at.toIso8601String(),
        'items': [
          {'id': 'i', 'type': 'SERVICE', 'serviceId': 's', 'service': {'name': 'Haircut'}, 'quantity': 1, 'unitPrice': price, 'employeeId': 'e', 'employee': {'user': {'name': 'Asha'}, 'name': 'Asha'}},
        ],
      });
  final now = DateTime(2026, 12, 18, 21);

  test('the last seven days leave out older bills', () {
    final week = lastSevenDays([bill('a', now), bill('b', DateTime(2026, 12, 12, 9)), bill('c', DateTime(2026, 12, 11, 23))], now);
    expect((week.days, week.bills, week.takings), (7, 2, 1000.0));
    expect(week.sold.single, (name: 'Haircut', count: 2, sales: 1000.0));
    expect(week.team.single.name, 'Asha');
  });

  test('a salon whose loaded bills stop short says fewer days', () {
    final week = lastSevenDays([bill('a', now), bill('b', DateTime(2026, 12, 15, 9))], now, loadedCap: 2);
    expect((week.days, week.bills), (3, 1));
  });

  test("expenses by kind adds up one month's, biggest first", () {
    Expense spent(String kind, double amount, DateTime date) =>
        Expense(id: '$kind$amount', title: kind, amount: amount, category: kind, date: date);
    final kinds = expensesByKind([
      spent('SUPPLIES', 200, DateTime(2026, 12, 2)),
      spent('RENT', 15000, DateTime(2026, 12, 1)),
      spent('SUPPLIES', 300, DateTime(2026, 12, 31)),
      spent('RENT', 14000, DateTime(2026, 11, 1)),
    ], DateTime(2026, 12));
    expect({for (final e in kinds) e.key: e.value}, {'RENT': 15000.0, 'SUPPLIES': 500.0});
    expect(kinds.first.key, 'RENT');
  });
}
