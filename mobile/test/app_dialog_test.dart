import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/widgets/app_dialog.dart';

Future<void> _open(WidgetTester tester, {Color? submitColor}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (page) => TextButton(
          onPressed: () => showDialog<void>(
            context: page,
            builder: (_) => AppDialog(
              title: 'Log expense',
              actions: AppDialogActions(
                submitLabel: 'Save',
                submitColor: submitColor,
                onSubmit: () =>
                    ScaffoldMessenger.of(page).showSnackBar(const SnackBar(content: Text('Enter an amount'))),
              ),
              child: const TextField(decoration: InputDecoration(labelText: 'Amount')),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a message shown while it is open can be read above it', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter an amount').hitTestable(), findsOneWidget);
  });

  testWidgets('a tap on the card keeps it open, a tap outside closes it', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Log expense'));
    await tester.pumpAndSettle();
    expect(find.text('Log expense'), findsOneWidget);
    await tester.tapAt(const Offset(200, 60));
    await tester.pumpAndSettle();
    expect(find.text('Log expense'), findsNothing);
  });

  testWidgets('only a risky action has a Cancel beside it', (tester) async {
    await _open(tester);
    expect(find.text('Cancel'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await _open(tester, submitColor: Colors.red);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Log expense'), findsNothing);
  });

  testWidgets('it stays above the keyboard', (tester) async {
    await _open(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(TextField)).bottom, lessThan(844 - 336));
  });
}
