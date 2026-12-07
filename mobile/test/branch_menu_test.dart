import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/branch_menu.dart';
import 'package:mobile/data/models.dart';

SalonService _svc(String id, double price, {List<String> at = const [], Map<String, double> prices = const {}}) =>
    SalonService(id: id, name: id, price: price, categoryId: 'c', branchIds: at, branchPrices: prices);

void main() {
  final everywhere = _svc('cut', 350);
  final mainOnly = _svc('spa', 1200, at: ['main']);
  final cheaperAtTwo = _svc('trim', 150, prices: {'two': 120});

  test('an untagged service is on every branch at its usual price', () {
    expect(servicesAt([everywhere], 'main').single.price, 350);
    expect(servicesAt([everywhere], 'two').single.price, 350);
  });

  test('a service tagged to one branch is only on that branch', () {
    expect(servicesAt([mainOnly], 'main').map((s) => s.id), ['spa']);
    expect(servicesAt([mainOnly], 'two'), isEmpty);
    // No branch chosen yet: everything shows.
    expect(servicesAt([mainOnly], null).map((s) => s.id), ['spa']);
  });

  test("a branch price replaces the usual one only at that branch", () {
    expect(servicesAt([cheaperAtTwo], 'two').single.price, 120);
    expect(servicesAt([cheaperAtTwo], 'main').single.price, 150);
    expect(priceAt(cheaperAtTwo, 'two'), 120);
  });

  group('turning a branch on or off (Services page)', () {
    const all = ['main', 'two'];

    test('off at one branch leaves the others', () {
      expect(branchIdsWith(everywhere, 'two', all, offered: false), ['main']);
    });

    test('back on at every branch saves as "all", so a new branch gets it too', () {
      expect(branchIdsWith(mainOnly, 'two', all, offered: true), isEmpty);
    });

    test('onlyAt spots the last branch (removing it there means removing it)', () {
      expect(onlyAt(mainOnly, 'main'), isTrue);
      expect(onlyAt(everywhere, 'main'), isFalse);
    });

    test("a branch price is set, and the usual price or none clears it", () {
      expect(branchPricesWith(everywhere, 'two', 300), {'two': 300});
      expect(branchPricesWith(cheaperAtTwo, 'two', 150), isEmpty);
      expect(branchPricesWith(cheaperAtTwo, 'two', null), isEmpty);
      expect(branchPricesWith(cheaperAtTwo, 'main', 200), {'two': 120, 'main': 200});
    });
  });

  test('branchNote says where it is and what it costs there', () {
    Branch b(String id, String name) =>
        Branch(id: id, name: name, active: true, employeeCount: 0, customerCount: 0, monthlyRevenue: 0);
    final branches = [b('main', 'Main Branch'), b('two', 'cuts 2')];
    expect(branchNote(everywhere, branches), '');
    expect(branchNote(mainOnly, branches), 'Only at Main Branch');
    expect(branchNote(cheaperAtTwo, branches), contains('at cuts 2'));
  });
}
