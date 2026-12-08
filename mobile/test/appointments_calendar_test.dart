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
}
