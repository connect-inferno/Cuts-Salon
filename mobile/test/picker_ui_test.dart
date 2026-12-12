import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/widgets/app_select_field.dart';
import 'package:mobile/widgets/birthday_picker.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

void main() {
  testWidgets('BirthdayPicker uses day and month grid sheets and clamps impossible Feb 31 dates', (tester) async {
    String? latest;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: BirthdayPicker(onChanged: (v) => latest = v),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('birthdayDay')));
    await tester.pumpAndSettle();
    expect(find.text('Select day'), findsOneWidget);

    await tester.tap(find.text('31').last);
    await tester.pumpAndSettle();
    expect(latest, isNull); // waiting for month

    await tester.tap(find.byKey(const Key('birthdayMonth')));
    await tester.pumpAndSettle();
    expect(find.text('Select month'), findsOneWidget);

    await tester.tap(find.text('Feb').last);
    await tester.pumpAndSettle();

    expect(latest, '02-29');
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppSelectField selects nullable options distinctly from dismissal', (tester) async {
    String? selected = 'e1';
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AppSelectField<String?>(
              key: const Key('mgrField'),
              label: 'Branch Manager',
              sheetTitle: 'Branch manager',
              icon: PhosphorIconsRegular.userGear,
              value: selected,
              options: const [
                AppChoiceOption<String?>(value: null, label: 'Unassigned', subtitle: 'No manager set'),
                AppChoiceOption<String?>(value: 'e1', label: 'Ravi Kumar', subtitle: 'Stylist'),
              ],
              onChanged: (v) => setState(() {
                calls++;
                selected = v;
              }),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Ravi Kumar'), findsOneWidget);

    // Dismissing with close does not trigger onChanged.
    await tester.tap(find.byKey(const Key('mgrField')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(PhosphorIconsRegular.x));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(selected, 'e1');

    // Picking Unassigned calls onChanged(null).
    await tester.tap(find.byKey(const Key('mgrField')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unassigned').last);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(selected, isNull);
    expect(find.text('Unassigned'), findsOneWidget);
  });
}
