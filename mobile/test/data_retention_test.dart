import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/app_data.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/client_package.dart';
import 'package:mobile/data/client_retention.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/features/owner/widgets/owner_archived_clients.dart';

final _now = DateTime(2026, 12, 5);

Customer _c(String id, {DateTime? lastVisit, DateTime? created, double owes = 0, DateTime? erasedAt, bool archived = false}) =>
    Customer(
      id: id,
      name: 'Client $id',
      phone: '9000000000',
      isVip: false,
      branchId: 'b1',
      lastVisitAt: lastVisit,
      createdAt: created,
      outstandingBalance: owes,
      erasedAt: erasedAt,
      archived: archived,
    );

void main() {
  test('only clients gone 3+ years, owing nothing, with no credit, not yet erased', () {
    final long = DateTime(2023, 12, 1);
    final due = clientsPastRetention(
      [
        _c('gone', lastVisit: long),
        _c('recent', lastVisit: DateTime(2025, 6, 1)),
        _c('justInside', lastVisit: DateTime(2023, 12, 6)),
        _c('neverCame', created: long),
        _c('owes', lastVisit: long, owes: 200),
        _c('credit', lastVisit: long),
        _c('expiredCredit', lastVisit: long),
        _c('erased', lastVisit: long, erasedAt: DateTime(2026, 1, 1)),
        _c('noDates'),
      ],
      [
        ClientPackage(id: 'p1', customerId: 'credit', paidAmount: 1, creditValue: 1, balance: 500, paymentMethod: 'UPI', expiresAt: DateTime(2027, 1, 1)),
        ClientPackage(id: 'p2', customerId: 'expiredCredit', paidAmount: 1, creditValue: 1, balance: 500, paymentMethod: 'UPI', expiresAt: DateTime(2024, 1, 1)),
      ],
      _now,
    );
    expect(due.map((c) => c.id), ['gone', 'neverCame', 'expiredCredit']);
  });

  group('the Archived page', () {
    Future<void> pump(WidgetTester tester, List<Customer> customers) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [appDataProvider.overrideWith(() => _Stub(customers))],
        child: const MaterialApp(home: Scaffold(body: OwnerArchivedClientsView())),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('offers to erase long-gone clients, asking first', (tester) async {
      await pump(tester, [_c('a', lastVisit: DateTime(2020, 1, 1)), _c('b', lastVisit: DateTime(2021, 3, 1))]);
      expect(find.textContaining("2 clients haven't visited in 3 years"), findsOneWidget);
      await tester.tap(find.byKey(const Key('eraseRetention')));
      await tester.pumpAndSettle();
      expect(find.text('Erase 2 clients?'), findsOneWidget);
      expect(find.textContaining('cannot be undone'), findsOneWidget);
    });

    testWidgets('says nothing when nobody is due', (tester) async {
      await pump(tester, [_c('a', lastVisit: DateTime.now())]);
      expect(find.byKey(const Key('retentionCard')), findsNothing);
      expect(find.text('Nothing archived'), findsOneWidget);
    });
  });
}

class _Stub extends AppDataNotifier {
  _Stub(this._customers);
  final List<Customer> _customers;

  @override
  Future<AppData> build() async => AppData(
        branches: const [],
        employees: const [],
        customers: _customers,
        categories: const [],
        services: const [],
        inventory: const [],
        bills: const [],
        salesTargets: const [],
        commissions: const [],
        attendance: const [],
        dashboard: null,
        settings: null,
      );
}
