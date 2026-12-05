// Salon Settings: GST can only be switched on once a valid GSTIN is entered.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/app_data.dart';
import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/features/owner/widgets/owner_management_tabs.dart';

class _StubApp extends AppDataNotifier {
  @override
  Future<AppData> build() async => AppData(
        branches: const [],
        employees: const [],
        customers: const [],
        categories: const [],
        services: const [],
        inventory: const [],
        bills: const [],
        salesTargets: const [],
        commissions: const [],
        attendance: const [],
        dashboard: null,
        settings: SalonSettings(salonName: 'Cuts', gstRate: 18, lateAttendancePenalty: 0),
      );
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [appDataProvider.overrideWith(_StubApp.new)],
    child: const MaterialApp(home: Scaffold(body: OwnerSettingsTab())),
  ));
  await tester.pumpAndSettle();
}

bool _gstOn(WidgetTester tester) => tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value;

void main() {
  testWidgets('GST stays off without a GSTIN, and says why', (tester) async {
    await _pump(tester);
    expect(find.text('Needs a valid GSTIN above before it can be switched on.'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    expect(_gstOn(tester), isFalse);
    expect(find.textContaining('Add your GSTIN above first'), findsOneWidget);
  });

  testWidgets('a wrong GSTIN is pointed out and still blocks GST', (tester) async {
    await _pump(tester);
    await tester.enterText(find.byKey(const Key('settingsGstin')), '27AAPFU0939F1ZW');
    await tester.pumpAndSettle();
    expect(find.textContaining('typo'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    expect(_gstOn(tester), isFalse);
  });

  testWidgets('with a valid GSTIN, GST switches on', (tester) async {
    await _pump(tester);
    await tester.enterText(find.byKey(const Key('settingsGstin')), '27aapfu0939f1zv');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    expect(_gstOn(tester), isTrue);
  });
}
