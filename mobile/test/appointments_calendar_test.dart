import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/appointments/appointments_page.dart';

void main() {
  testWidgets('month calendar marks booked days and picks a tapped day', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final booked = DateTime(now.year, now.month, today.day == 15 ? 16 : 15);
    DateTime? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MonthCalendar(selected: today, marked: {booked}, onSelect: (d) => picked = d),
      ),
    ));

    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('^${booked.day} [A-Za-z]+, has appointments')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('has appointments')), findsOneWidget);
    semantics.dispose();

    await tester.tap(find.text('${booked.day}'));
    expect(picked, booked);

    // Next month, then back to today with the "Today" button.
    await tester.tap(find.byTooltip('Next month'));
    await tester.pump();
    expect(find.text('Today'), findsOneWidget);
    await tester.tap(find.text('Today'));
    await tester.pump();
    expect(picked, today);
    expect(find.text('Today'), findsNothing);
  });

  testWidgets('on a phone it shows one week, steps by week, and opens to the month', (tester) async {
    // A week that crosses two months: Mon 28 Sep - Sun 4 Oct 2026.
    var day = DateTime(2026, 9, 30);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, set) => MonthCalendar(
            weekOnly: true,
            selected: day,
            marked: const {},
            onSelect: (d) => set(() => day = d),
          ),
        ),
      ),
    ));
    expect(find.text('28'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('15'), findsNothing);

    await tester.tap(find.text('4'));
    await tester.pumpAndSettle();
    expect(day, DateTime(2026, 10, 4));
    expect(find.text('October 2026'), findsOneWidget);

    await tester.tap(find.byTooltip('Next week'));
    await tester.pumpAndSettle();
    expect(day, DateTime(2026, 10, 11));

    await tester.tap(find.byKey(const Key('calendarToggle')));
    await tester.pumpAndSettle();
    expect(find.text('31'), findsOneWidget);
    expect(day, DateTime(2026, 10, 11));
  });
}
