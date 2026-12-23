// Menu > Services: the same side list as the Add services screen. Pumped on a
// stub snapshot, so no Firebase.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/app_data.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/data/service_menu.dart';
import 'package:mobile/features/owner/widgets/owner_billing_inventory_expenses_tab.dart';

SalonService _svc(String id, String name, String category, {String? audience, double price = 300}) => SalonService(
      id: id,
      name: name,
      price: price,
      categoryId: 'c-$category',
      categoryName: category,
      audience: audience,
    );

InventoryItem _item(String id, String name, int stock) => InventoryItem(
      id: id,
      sku: 'sku-$id',
      name: name,
      category: 'Styling',
      price: 250,
      costPrice: 100,
      stockCount: stock,
      minAlertThreshold: 5,
    );

AppData _data({List<SalonService>? services, List<InventoryItem> inventory = const [], List<Branch> branches = const []}) => AppData(
      branches: branches,
      employees: const [],
      customers: const [],
      categories: const [],
      services: services ??
          [
            _svc('1', 'Mens Cut', 'Cut with Wash', audience: kAudienceGents),
            _svc('2', 'Eyebrow', 'Threading', audience: kAudienceLadies),
            _svc('3', 'Fruit Facial', 'Facial'),
          ],
      inventory: inventory,
      bills: const [],
      salesTargets: const [],
      commissions: const [],
      attendance: const [],
      dashboard: null,
      settings: null,
    );

class _Stub extends AppDataNotifier {
  _Stub(this._data);
  final AppData _data;

  @override
  Future<AppData> build() async => _data;
}

Future<void> _pump(WidgetTester tester, AppData data,
    {Size size = const Size(390, 844), bool products = false, ValueNotifier<String?>? branch, bool lowFirst = false}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appDataProvider.overrideWith(() => _Stub(data))],
      child: MaterialApp(home: Scaffold(body: OwnerInventoryTab(products: products, branch: branch, lowFirst: lowFirst))),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens on the first category, not the whole menu', (tester) async {
    await _pump(tester, _data());
    expect(find.text('Mens Cut'), findsOneWidget);
    expect(find.text('Fruit Facial'), findsNothing);
    expect(find.text('Eyebrow'), findsNothing);
  });

  testWidgets('a category on the left opens on the right', (tester) async {
    await _pump(tester, _data());
    await tester.tap(find.text('Facial'));
    await tester.pumpAndSettle();
    expect(find.text('Fruit Facial'), findsOneWidget);
    expect(find.text('Mens Cut'), findsNothing);
  });

  testWidgets('Ladies hides Gents services and keeps ones for both', (tester) async {
    await _pump(tester, _data());
    await tester.tap(find.text('Ladies'));
    await tester.pumpAndSettle();
    expect(find.text('Cut with Wash'), findsNothing);
    expect(find.text('Facial'), findsWidgets);
    expect(find.text('Threading'), findsOneWidget);
  });

  testWidgets('services search finds services only, never products', (tester) async {
    await _pump(tester, _data(inventory: [_item('p', 'Hair Gel', 10)]));
    await tester.enterText(find.byType(TextField).first, 'e');
    await tester.pumpAndSettle();
    expect(find.text('Eyebrow'), findsOneWidget);
    expect(find.text('Hair Gel'), findsNothing);
  });

  testWidgets('a search with no match says so', (tester) async {
    await _pump(tester, _data());
    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No service matches "zzz"'), findsOneWidget);
  });

  testWidgets('tapping a service opens its edit form', (tester) async {
    await _pump(tester, _data());
    await tester.tap(find.text('Mens Cut'));
    await tester.pumpAndSettle();
    expect(find.text('Edit service'), findsOneWidget);
  });

  testWidgets('the Services page shows no products or stock', (tester) async {
    await _pump(tester, _data(inventory: [_item('p', 'Hair Gel', 10), _item('q', 'Wax', 2)]));
    expect(find.text('Products'), findsNothing);
    expect(find.text('Low stock'), findsNothing);
    expect(find.text('Hair Gel'), findsNothing);
    expect(find.text('Mens Cut'), findsOneWidget);
  });

  testWidgets('Products lists each product with its stock and Update stock', (tester) async {
    await _pump(tester, _data(inventory: [_item('p', 'Hair Gel', 10)]), products: true);
    expect(find.text('Hair Gel'), findsOneWidget);
    expect(find.text('10 in stock'), findsOneWidget);
    expect(find.text('Update stock'), findsOneWidget);
    expect(find.text('Mens Cut'), findsNothing);
    // Nothing low, so no filter chips to choose from.
    expect(find.byKey(const Key('productsFilter_low')), findsNothing);
  });

  testWidgets('Products can show just what is running low or out', (tester) async {
    await _pump(
      tester,
      _data(inventory: [_item('p', 'Hair Gel', 10), _item('q', 'Wax', 2), _item('r', 'Serum', 0)]),
      products: true,
    );
    expect(find.text('2 left'), findsOneWidget);
    await tester.tap(find.byKey(const Key('productsFilter_low')));
    await tester.pumpAndSettle();
    expect(find.text('Wax'), findsOneWidget);
    expect(find.text('Hair Gel'), findsNothing);
    await tester.tap(find.byKey(const Key('productsFilter_out')));
    await tester.pumpAndSettle();
    expect(find.text('Serum'), findsOneWidget);
    expect(find.text('Wax'), findsNothing);
  });

  testWidgets('low stock at another branch is one tap away', (tester) async {
    InventoryItem item(String id, String name, String at, int stock) => InventoryItem(
        id: id, sku: id, name: name, category: 'Styling', price: 250, costPrice: 100,
        stockCount: stock, minAlertThreshold: 5, branchIds: [at], branchStock: {at: stock});
    final branch = ValueNotifier<String?>('a');
    await _pump(
      tester,
      _data(
        branches: [
          for (final (id, name) in [('a', 'Main'), ('b', 'Baner'), ('c', 'Wakad')])
            Branch(id: id, name: name, active: true, employeeCount: 0, customerCount: 0, monthlyRevenue: 0),
        ],
        inventory: [item('1', 'Gel', 'a', 2), item('2', 'Serum', 'b', 1), item('3', 'Wax', 'c', 50)],
      ),
      size: const Size(320, 640),
      products: true,
      branch: branch,
      lowFirst: true,
    );
    expect(find.textContaining('low at Wakad'), findsNothing);
    await tester.tap(find.text('1 low at Baner'));
    await tester.pumpAndSettle();
    expect(branch.value, 'b');
    expect(find.byKey(const Key('productsFilter_low')), findsOneWidget);
    expect(find.text('1 low at Main'), findsOneWidget);

    // Nothing low here: its products show, not "No product matches".
    branch.value = 'c';
    await tester.pumpAndSettle();
    expect(find.text('Wax'), findsWidgets);
    expect(find.text('No product matches.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no products yet says how to add one', (tester) async {
    await _pump(tester, _data(), products: true);
    expect(find.text('No products yet'), findsOneWidget);
  });

  testWidgets('a price that varies says so', (tester) async {
    final consult = SalonService(
      id: 'v',
      name: 'Botox',
      price: 0,
      categoryId: 'c',
      categoryName: 'Hair Treatment',
      priceVaries: true,
    );
    await _pump(tester, _data(services: [consult]));
    expect(find.text('On consultation'), findsOneWidget);
  });

  testWidgets('an empty menu says what to do', (tester) async {
    await _pump(tester, _data(services: const []));
    expect(find.text('No services yet - tap Add to build your menu.'), findsOneWidget);
  });

  testWidgets('long names fit a small phone', (tester) async {
    await _pump(
      tester,
      _data(
        services: [_svc('1', 'Body Polish Signature Treatment (Cleansing + Scrub + Massage + Pack)', 'Flavoured Waxing / Tan Remover', price: 4500)],
        inventory: [_item('p', 'A very long product name that keeps going', 2)],
      ),
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    await _pump(tester, _data(inventory: [_item('p', 'A very long product name that keeps going', 2)]),
        size: const Size(320, 640), products: true);
    expect(tester.takeException(), isNull);
  });
}
