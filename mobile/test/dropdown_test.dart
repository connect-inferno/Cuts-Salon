import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/widgets/app_select_field.dart';

void main() {
  Future<Rect> openAt(WidgetTester tester, Alignment where, {int options = 3}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: where,
          child: Builder(
            builder: (button) => TextButton(
              onPressed: () => showAppChoices<int>(
                anchor: button,
                title: 'Menu',
                options: [for (var i = 0; i < options; i++) AppChoiceOption(value: i, label: 'Choice $i')],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return tester.getRect(find.ancestor(of: find.text('Choice 0'), matching: find.byType(SingleChildScrollView)));
  }

  testWidgets('opens under the button, inside the screen', (tester) async {
    final list = await openAt(tester, Alignment.topRight);
    final button = tester.getRect(find.byType(TextButton));
    expect(list.top, greaterThanOrEqualTo(button.bottom));
    expect(list.right, lessThanOrEqualTo(320));
    expect(list.left, greaterThanOrEqualTo(0));
  });

  testWidgets('opens above a button at the bottom', (tester) async {
    final list = await openAt(tester, Alignment.bottomLeft);
    expect(list.bottom, lessThanOrEqualTo(tester.getRect(find.byType(TextButton)).top));
  });

  testWidgets('a long list stays on the screen and scrolls', (tester) async {
    final list = await openAt(tester, Alignment.center, options: 40);
    expect(list.top, greaterThanOrEqualTo(0));
    expect(list.bottom, lessThanOrEqualTo(700));
  });
}
