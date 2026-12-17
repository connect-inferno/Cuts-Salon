// Creating a staff account sets a login, a roster entry and a pay agreement
// in one go. Two things there are worth pinning: the commission labels must
// be readable, and the password option + validation have to survive edits.
//
// The page only touches appDataProvider on the success path, so everything
// below runs under a bare ProviderScope and never reaches Firestore.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/data/models.dart';
import 'package:mobile/features/owner/widgets/add_employee_page.dart';

Branch _branch(String id, String name) => Branch(
      id: id,
      name: name,
      active: true,
      employeeCount: 0,
      customerCount: 0,
      monthlyRevenue: 0,
    );

Future<void> _pump(
  WidgetTester tester, {
  List<Branch>? branches,
  Size size = const Size(375, 812),
  bool frontDesk = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: AddEmployeePage(
            assignableBranches: branches ?? [_branch('b1', 'Vishram bagh')],
            frontDesk: frontDesk,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _fillRequired(
  WidgetTester tester, {
  String? salary = '15000',
}) async {
  await tester.enterText(find.byType(TextField).at(0), 'Jamie Davis');
  await tester.enterText(find.byType(TextField).at(1), '9876543210');
  if (salary != null) {
    await tester.enterText(find.byType(TextField).at(2), salary);
  }
  await tester.pump();
}

void main() {
  group('commission labels', () {
    for (final size in const [Size(320, 640), Size(375, 812)]) {
      testWidgets('are shown in full at ${size.width.toInt()}px', (tester) async {
        await _pump(tester, size: size);

        expect(find.text('Service commission %'), findsOneWidget);
        expect(find.text('Product commission %'), findsOneWidget);
      });
    }
  });

  testWidgets('a stylist has no email or password; a receptionist does', (tester) async {
    await _pump(tester);

    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Email'), findsNothing);
    expect(find.text('Password'), findsNothing);
    expect(find.text('Phone (optional)'), findsOneWidget);
    expect(find.text('+91'), findsOneWidget);
    expect(find.text('Job'), findsOneWidget);
    expect(find.text('Stylist'), findsOneWidget);
    expect(find.text('Receptionist'), findsOneWidget);
    expect(find.text('Branch'), findsNothing); // one branch: nothing to choose
    expect(find.text('Base salary'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Add to team'), findsOneWidget);

    await tester.tap(find.text('Receptionist'));
    await tester.pump();
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
  });

  testWidgets('the front desk fills in only name and phone', (tester) async {
    await _pump(tester, frontDesk: true);

    expect(find.byType(TextField), findsNWidgets(2));
    for (final label in ['Job', 'Branch', 'Base salary', 'Service commission %', 'Product commission %']) {
      expect(find.text(label), findsNothing);
    }
    expect(find.text('The owner sets their salary and commission.'), findsOneWidget);
  });

  group('validation', () {
    testWidgets('an empty form is rejected', (tester) async {
      await _pump(tester);

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Add to team'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add to team'));
      await tester.pump();

      expect(find.text('Enter their name.'), findsOneWidget);
    });

    testWidgets('a short password is rejected', (tester) async {
      await _pump(tester);
      await tester.tap(find.text('Receptionist'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).at(0), 'Jamie Davis');
      await tester.enterText(find.byType(TextField).at(1), 'jamie@salon.com');
      await tester.enterText(find.byType(TextField).at(2), 'short');

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Add to team'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add to team'));
      await tester.pump();

      expect(find.text('Password must be at least 8 characters.'), findsOneWidget);
    });

    testWidgets('a blank phone is accepted', (tester) async {
      await _pump(tester);
      await _fillRequired(tester, salary: null);
      await tester.enterText(find.byType(TextField).at(1), '');

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Add to team'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add to team'));
      await tester.pump();

      // Past the phone, stopped only by the salary.
      expect(find.textContaining('Enter their monthly base salary'), findsOneWidget);
    });

    testWidgets('missing salary is rejected', (tester) async {
      await _pump(tester);
      await _fillRequired(tester, salary: null);

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Add to team'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add to team'));
      await tester.pump();

      expect(
        find.text('Enter their monthly base salary (0 if they are paid only commission).'),
        findsOneWidget,
      );
    });

    testWidgets('the password rule reports progress as you type', (tester) async {
      await _pump(tester);
      await tester.tap(find.text('Receptionist'));
      await tester.pump();

      await tester.enterText(find.byType(TextField).at(2), 'abc');
      await tester.pump();
      expect(find.text('5 more characters needed'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(2), 'abcdefg');
      await tester.pump();
      expect(find.text('1 more character needed'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(2), 'abcdefgh');
      await tester.pump();
      expect(find.text('Long enough'), findsOneWidget);
    });
  });

  testWidgets('the password can be revealed and hidden', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Receptionist'));
    await tester.pump();

    TextField passwordField() => tester.widget<TextField>(find.byType(TextField).at(2));

    expect(passwordField().obscureText, isTrue);
    await tester.ensureVisible(find.byTooltip('Show password'));
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(passwordField().obscureText, isFalse);

    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(passwordField().obscureText, isTrue);
  });

  testWidgets('choosing Receptionist resets commission rates to 0', (tester) async {
    await _pump(tester);

    // The last two fields, whichever job is picked.
    TextField svcField() => tester.widgetList<TextField>(find.byType(TextField)).toList().reversed.elementAt(1);
    TextField prodField() => tester.widgetList<TextField>(find.byType(TextField)).last;

    expect(svcField().controller?.text, '10');
    expect(prodField().controller?.text, '5');

    await tester.ensureVisible(find.text('Receptionist'));
    await tester.tap(find.text('Receptionist'));
    await tester.pump();

    expect(svcField().controller?.text, '0');
    expect(prodField().controller?.text, '0');

    await tester.tap(find.text('Stylist'));
    await tester.pump();

    expect(svcField().controller?.text, '10');
    expect(prodField().controller?.text, '5');
  });

  group('branch', () {
    testWidgets('a single branch is not asked about', (tester) async {
      await _pump(tester);
      expect(find.byKey(const Key('addEmployeeBranch')), findsNothing);
      expect(find.text('Vishram bagh'), findsNothing);
    });

    testWidgets('several branches are offered and switchable', (tester) async {
      await _pump(tester, branches: [
        _branch('b1', 'Vishram bagh'),
        _branch('b2', 'Camp'),
        _branch('b3', 'Kothrud'),
      ]);

      expect(find.text('Vishram bagh'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('addEmployeeBranch')));
      await tester.tap(find.byKey(const Key('addEmployeeBranch')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kothrud').last);
      await tester.pumpAndSettle();

      expect(find.text('Kothrud'), findsOneWidget);
    });

    testWidgets('many branches render cleanly in dropdown at 320px', (tester) async {
      await _pump(
        tester,
        size: const Size(320, 640),
        branches: [
          for (var i = 0; i < 6; i++) _branch('b$i', 'Branch Number $i'),
        ],
      );

      expect(find.text('Branch Number 0'), findsOneWidget);
    });
  });
}
