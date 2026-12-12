import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/employee/front_desk_home.dart';
import 'package:mobile/features/owner/widgets/needs_attention.dart';
import 'package:mobile/firebase/firestore_app_data.dart';

import 'front_desk_today_test.dart' show bill, client, data, now;

void main() {
  test('what a client owes beyond the loaded bills is their balance less those bills', () {
    expect(
      owedOnOlderBills(
        {'old': 2000, 'both': 700, 'recent': 300, 'clear': 0},
        [
          bill('a', customer: 'both', total: 500, paid: 300),
          bill('b', customer: 'recent', total: 300, paid: 0),
        ],
      ),
      {'old': 2000.0, 'both': 500.0},
    );
  });

  test('an unpaid bill older than the loaded page still counts everywhere dues are shown', () {
    final d = data(
      bills: [bill('new', total: 300, paid: 0), bill('paid')],
      customers: [client('c1'), client('c2')],
    ).copyWith(olderUnpaidBills: [
      bill('old', customer: 'c2', at: DateTime(2026, 9, 1), total: 2000, paid: 0),
      bill('settled', customer: 'c2', at: DateTime(2026, 9, 2)), // cleared since loading
    ]);
    expect(d.unpaidBills.map((b) => b.id), ['new', 'old']);
    expect(d.bills, hasLength(2));
    final desk = deskToday(d, 'br1', now);
    expect((desk.owed, desk.owingClients), (2300.0, 2));
    expect(attentionItems(d, now).single.title, contains('2,300'));
  });
}
