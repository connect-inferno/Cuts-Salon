import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/fuzzy_search.dart';
import 'package:mobile/data/plain_error.dart';
import 'package:mobile/theme.dart';
import 'package:mobile/widgets/app_dialog.dart';
import 'package:mobile/widgets/motion.dart';

List<String> find_(String q) =>
    forgivingSearch(['Haircut', 'Hair Colour', 'Head Massage', 'INV-0041'], q, (s) => [s]);

void main() {
  test('a misspelt search still finds it; a right one shows no near misses', () {
    expect(find_('hiarcut'), ['Haircut']);
    expect(find_('hair clour'), ['Hair Colour']);
    expect(find_('masage'), ['Head Massage']);
    expect(find_('hair'), ['Haircut', 'Hair Colour']);
    expect(find_(''), hasLength(4));
    expect(find_('beard'), isEmpty);
    // A number one digit off is another bill.
    expect(find_('0042'), isEmpty);
    expect(find_('inv-0042'), isEmpty);
  });

  test('errors say what to do', () {
    expect(plainError('Exception: Enter a name'), 'Enter a name');
    expect(plainError('Could not remove it: [cloud_firestore/unavailable] The service is...'),
        'Could not remove it: No internet right now. Check the connection and try again.');
    expect(plainError('[cloud_firestore/permission-denied] Missing'), contains('Ask the owner'));
  });

  Future<BuildContext> page(WidgetTester tester, Widget body) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (_, child) => AppMessenger(child: child!),
      home: Scaffold(body: Builder(builder: (c) {
        context = c;
        return body;
      })),
    ));
    return context;
  }

  testWidgets('the newest message shows at once, but never over an Undo', (tester) async {
    var undone = 0;
    final m = ScaffoldMessenger.of(await page(tester, const SizedBox()));
    m.showSnackBar(const SnackBar(content: Text('one')));
    m.showSnackBar(const SnackBar(content: Text('two'), backgroundColor: AppTheme.accentGreen));
    await tester.pumpAndSettle();
    expect(find.text('one'), findsNothing);
    expect(find.text('two'), findsOneWidget);
    expect(find.byType(DrawnTick), findsOneWidget);

    showUndo(m, 'Deleted', () async => undone++);
    await tester.pumpAndSettle();
    m.showSnackBar(const SnackBar(content: Text('three')));
    await tester.pumpAndSettle();
    expect(find.text('three'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('three'), findsOneWidget);
  });

  testWidgets('Undo goes away by itself', (tester) async {
    final m = ScaffoldMessenger.of(await page(tester, const SizedBox()));
    showUndo(m, 'Deleted', () async {});
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('swiping a row does its action and the row stays', (tester) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var called = 0, sent = 0;
    await page(
      tester,
      SwipeRow(
        key: const ValueKey('r'),
        right: (icon: Icons.chat, label: 'WhatsApp', color: Colors.green, run: () => sent++),
        left: (icon: Icons.phone, label: 'Call', color: Colors.blue, run: () => called++),
        child: const SizedBox(height: 60, width: double.infinity, child: Text('Priya')),
      ),
    );
    await tester.drag(find.text('Priya'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Priya'), const Offset(60, 0));
    await tester.pumpAndSettle();
    expect((called, sent), (1, 0));
    expect(find.text('Priya'), findsOneWidget);
  });

  testWidgets('a reason left out is asked for under its box', (tester) async {
    final context = await page(tester, const SizedBox());
    final answer = askReason(context, title: 'Cancel bill', subtitle: 's', hint: 'h', submitLabel: 'Go');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(find.text('Write a few words first'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'wrong client');
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(await answer, 'Wrong client');
  });

  testWidgets('the bell blinks for something new, then rests; not when one is ticked off', (tester) async {
    var alpha = 1.0;
    Future<bool> blinks(int count) async {
      await tester.pumpWidget(Blink(count: count, builder: (a) {
        alpha = a;
        return const SizedBox();
      }));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final faded = alpha < 0.5;
      await tester.pumpAndSettle();
      expect(alpha, closeTo(1, 0.001));
      return faded;
    }

    expect(await blinks(3), isTrue);
    expect(await blinks(2), isFalse);
    expect(await blinks(3), isTrue);
  });
}
