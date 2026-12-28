// Add Customer moved to a single-card form without a VIP toggle.
// Both the fields and the validation guard have to survive edits cleanly.
//
// The page only touches appDataProvider on the success path, so everything
// below runs under a bare ProviderScope with no overrides and never reaches
// Firestore.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/app_data_provider.dart';
import 'package:mobile/data/models.dart';
import 'package:mobile/widgets/add_customer_page.dart';

Branch _branch(String id, String name) => Branch(
      id: id,
      name: name,
      active: true,
      employeeCount: 0,
      customerCount: 0,
      monthlyRevenue: 0,
    );

Future<void> _pump(WidgetTester tester, {List<Branch> branches = const []}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(body: AddCustomerPage(branches: branches)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final _priya = Customer(
  id: 'c1',
  name: 'Priya Kumari Sharma',
  phone: '9876543210',
  email: 'priya@example.com',
  gender: 'F',
  isVip: false,
  branchId: 'b1',
  visitCount: 7,
  birthday: '03-14',
  whatsappOptIn: true,
  notes: 'Allergic to ammonia',
);

/// Records what Edit client saves instead of writing to Firestore.
class _EditStub extends AppDataNotifier {
  final List<Map<String, Object?>> saved = [];
  String? refuse;

  @override
  Future<AppData> build() async => AppData(
        branches: const [],
        employees: const [],
        customers: [_priya],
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

  @override
  Future<Customer> updateCustomer(
    String id, {
    required String name,
    required String phone,
    String? email,
    String? gender,
    String? birthday,
    required bool whatsappOptIn,
    String? notes,
  }) async {
    if (refuse != null) throw PhoneProblem(refuse!);
    saved.add({
      'id': id,
      'name': name,
      'phone': phone,
      'email': email,
      'gender': gender,
      'birthday': birthday,
      'whatsappOptIn': whatsappOptIn,
      'notes': notes,
    });
    return _priya;
  }
}

Future<_EditStub> _pumpEdit(WidgetTester tester, Customer existing) async {
  final stub = _EditStub();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appDataProvider.overrideWith(() => stub)],
      child: MaterialApp(
        home: Scaffold(body: AddCustomerPage(branches: const [], existing: existing)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return stub;
}

void main() {
  group('edit client', () {
    testWidgets('opens filled in with existing client details', (tester) async {
      await _pumpEdit(tester, _priya);

      String textAt(int index) => tester.widget<TextField>(find.byType(TextField).at(index)).controller!.text;

      expect(textAt(0), 'Priya Kumari Sharma');
      expect(textAt(1), '9876543210');
      expect(textAt(2), 'Allergic to ammonia');
      expect(find.widgetWithText(ElevatedButton, 'Save changes'), findsOneWidget);
      expect(find.byKey(const Key('privacyNotice')), findsNothing);
    });

    testWidgets('saves changed details, preserving email, gender and birthday', (tester) async {
      final stub = await _pumpEdit(tester, _priya);

      await tester.enterText(find.byType(TextField).at(0), 'Priya Kulkarni');
      await tester.enterText(find.byType(TextField).at(2), 'Likes cool brown');
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Save changes'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save changes'));
      await tester.pumpAndSettle();

      expect(stub.saved, hasLength(1));
      final s = stub.saved.single;
      expect(s['id'], 'c1');
      expect(s['name'], 'Priya Kulkarni');
      expect(s['phone'], '9876543210');
      expect(s['email'], 'priya@example.com');
      expect(s['gender'], 'FEMALE');
      expect(s['birthday'], '03-14');
      expect(s['whatsappOptIn'], isTrue);
      expect(s['notes'], 'Likes cool brown');
    });

    testWidgets('a number someone else has is said under the box, not over Save', (tester) async {
      final stub = await _pumpEdit(tester, _priya)
        ..refuse = 'Sagar already has this phone number';
      final save = find.widgetWithText(ElevatedButton, 'Save changes');
      await tester.enterText(find.byType(TextField).at(1), '9800000001');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Sagar already has this phone number'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      stub.refuse = null;
      await tester.enterText(find.byType(TextField).at(1), '9800000002');
      await tester.pumpAndSettle();
      expect(find.text('Sagar already has this phone number'), findsNothing);
      await tester.tap(save); // straight away
      await tester.pumpAndSettle();
      expect(stub.saved.single['phone'], '9800000002');
    });

    testWidgets('a client saved with one name can still be saved', (tester) async {
      final single = Customer(id: 'c2', name: 'Prince', phone: '9800000001', isVip: false, branchId: 'b1');
      final stub = await _pumpEdit(tester, single);

      expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text, 'Prince');

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Save changes'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save changes'));
      await tester.pumpAndSettle();

      expect(stub.saved.single['name'], 'Prince');
    });
  });

  testWidgets('shows expected client fields matching the layout', (tester) async {
    await _pump(tester);

    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('+91'), findsOneWidget);
    expect(find.text('Gender (optional)'), findsOneWidget);
    expect(find.text('Female'), findsOneWidget);
    expect(find.text('Male'), findsOneWidget);
    expect(find.text('Other'), findsOneWidget);
    expect(find.text('Birthday, day and month (optional)'), findsOneWidget);
    expect(find.text('OK to send WhatsApp messages'), findsOneWidget);
    expect(find.text('Notes (optional)'), findsOneWidget);
    expect(find.text('Tell the client'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Save client'), findsOneWidget);
  });

  testWidgets('gender is a Female / Male / Other choice that can be cleared', (tester) async {
    await _pump(tester);

    await tester.ensureVisible(find.byKey(const Key('genderMale')));
    await tester.pumpAndSettle();
    Color textColor(String label) => tester.widget<Text>(find.text(label)).style!.color!;
    final unpicked = textColor('Female');

    await tester.tap(find.byKey(const Key('genderFemale')));
    await tester.pump();
    expect(textColor('Female'), isNot(unpicked));
    expect(textColor('Male'), unpicked);

    await tester.tap(find.byKey(const Key('genderMale')));
    await tester.pump();
    expect(textColor('Female'), unpicked);
    expect(textColor('Male'), isNot(unpicked));

    await tester.tap(find.byKey(const Key('genderOther')));
    await tester.pump();
    expect(textColor('Male'), unpicked);
    expect(textColor('Other'), isNot(unpicked));

    // Tapping the picked option again clears the selection.
    await tester.tap(find.byKey(const Key('genderOther')));
    await tester.pump();
    expect(textColor('Other'), unpicked);
  });

  testWidgets('has no VIP toggle', (tester) async {
    await _pump(tester);

    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(find.textContaining('VIP'), findsNothing);
  });

  testWidgets('submitting with empty fields warns and does not proceed', (tester) async {
    await _pump(tester);

    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Save client'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save client'));
    await tester.pump();

    expect(find.text("Enter the client's name"), findsOneWidget);
    expect(find.text('Enter their mobile number'), findsOneWidget);
    expect(find.text('Name'), findsOneWidget);
  });

  testWidgets('a name without a phone is rejected', (tester) async {
    await _pump(tester);

    await tester.enterText(find.byType(TextField).at(0), 'Priya Sharma');
    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Save client'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save client'));
    await tester.pump();

    expect(find.text("Enter the client's name"), findsNothing);
    expect(find.text('Enter their mobile number'), findsOneWidget);
  });

  testWidgets('whitespace is not accepted as a name', (tester) async {
    await _pump(tester);

    await tester.enterText(find.byType(TextField).at(0), '   ');
    await tester.enterText(find.byType(TextField).at(1), '9876543210');
    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Save client'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save client'));
    await tester.pump();

    expect(find.text("Enter the client's name"), findsOneWidget);
  });

  testWidgets('a new client is told what is kept, and can get it on WhatsApp', (tester) async {
    await _pump(tester);

    expect(find.byKey(const Key('privacyNotice')), findsOneWidget);
    expect(find.textContaining('We keep your name, phone, visit history, and formula notes.'), findsOneWidget);

    InkWell send() => tester.widget<InkWell>(find.byKey(const Key('sendPrivacyNotice')));
    expect(send().onTap, isNull);

    await tester.enterText(find.byType(TextField).at(1), '9876543210');
    await tester.pump();
    expect(send().onTap, isNotNull);
  });

  testWidgets('the name field comes before phone', (tester) async {
    await _pump(tester);
    final nameY = tester.getTopLeft(find.text('Name')).dy;
    expect(nameY, lessThan(tester.getTopLeft(find.text('Phone')).dy));
  });

  for (final entry in const {'narrow': Size(320, 640), 'phone': Size(375, 812)}.entries) {
    testWidgets('lays out without overflow at ${entry.key}', (tester) async {
      tester.view.physicalSize = entry.value;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await _pump(tester, branches: [_branch('b1', 'Main'), _branch('b2', 'Two')]);
      await tester.enterText(find.byType(TextField).at(0), 'Bhuvaneshwari Ramachandran Venkataraman');
      await tester.enterText(find.byType(TextField).at(1), '9820145678');
      await tester.enterText(find.byType(TextField).at(2), 'Prefers ammonia-free tint');
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ElevatedButton, 'Save client'), findsOneWidget);
    });
  }
}
