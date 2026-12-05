import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/models.dart';
import 'package:mobile/data/service_menu.dart';

SalonService _svc(String id, String name, {String? audience}) =>
    SalonService(id: id, name: name, price: 300, categoryId: 'c', audience: audience);

Customer _client(String id, String? gender) =>
    Customer(id: id, name: id, phone: '98765000$id', isVip: false, branchId: 'b', gender: gender);

Bill _bill(String customerId, List<String> serviceIds) => Bill(
      id: '$customerId-${serviceIds.join()}',
      invoiceNumber: 'INV',
      customerId: customerId,
      branchId: 'b',
      subTotal: 0,
      discountAmount: 0,
      taxAmount: 0,
      finalAmount: 0,
      paymentMethod: 'CASH',
      status: 'COMPLETED',
      items: [
        for (final id in serviceIds)
          BillItem(id: id, type: 'SERVICE', serviceId: id, quantity: 1, unitPrice: 0, discountAmount: 0, employeeId: 'e', calculatedCommission: 0),
      ],
    );

void main() {
  // Like the test salon: Haircut and Beard Trim carry no Gents / Ladies tag,
  // the ladies menu is tagged, and nothing tagged Gents has been billed.
  final services = [
    _svc('cut', 'Haircut'),
    _svc('beard', 'Beard Trim'),
    _svc('layer', 'Step with Layer Cut', audience: kAudienceLadies),
    _svc('brow', 'Eyebrow', audience: kAudienceLadies),
    _svc('mens', 'Mens Cut', audience: kAudienceGents),
  ];
  final customers = [_client('m', 'MALE'), _client('f', 'FEMALE')];
  final bills = [
    _bill('m', ['beard', 'beard', 'cut']),
    _bill('m', ['beard']),
    _bill('f', ['cut', 'layer', 'layer', 'brow']),
  ];
  List<String> names(String? side, [Iterable<Bill>? from]) =>
      [for (final s in popularForSide(from ?? bills, services, customers, side)) s.name];

  test('a ladies client sees the ladies menu only - never untagged Haircut', () {
    expect(names(kAudienceLadies), ['Step with Layer Cut', 'Eyebrow']);
  });

  test('a gents client with nothing tagged Gents billed yet gets what men are billed for', () {
    expect(names(kAudienceGents), ['Beard Trim', 'Haircut']);
  });

  test('once Gents-tagged work is billed, that leads instead', () {
    expect(names(kAudienceGents, [...bills, _bill('m', ['mens'])]), ['Mens Cut']);
  });

  test('no gender on file: the salon overall', () {
    expect(names(null).first, 'Beard Trim');
    expect(names(null), hasLength(4));
  });
}
