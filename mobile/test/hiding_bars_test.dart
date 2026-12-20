import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/widgets/hiding_bars.dart';

void main() {
  Future<void> open(WidgetTester tester, {int rows = 60, double width = 390, int page = 0}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: HidingBars(
        page: page,
        child: Scaffold(
          extendBody: true,
          bottomNavigationBar: const HidingBottomBar(child: SizedBox(key: Key('menu'), height: 80)),
          body: Column(children: [
            const HidingHeader(child: SizedBox(key: Key('header'), height: 100, width: 390)),
            Expanded(child: ListView(children: [for (var i = 0; i < rows; i++) SizedBox(height: 50, child: Text('$i'))])),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  double header(WidgetTester t) => t.getSize(find.byType(HidingHeader)).height;
  double menu(WidgetTester t) => t.getTopLeft(find.byKey(const Key('menu'))).dy;
  Future<void> drag(WidgetTester t, double dy) async {
    await t.drag(find.byType(ListView), Offset(0, dy));
    await t.pumpAndSettle();
  }

  testWidgets('scrolling down hides both bars, scrolling up brings them back', (tester) async {
    await open(tester);
    expect((header(tester), menu(tester)), (100, 720));
    await drag(tester, -300);
    expect(header(tester), 0);
    expect(menu(tester), greaterThanOrEqualTo(800));
    await drag(tester, 100);
    expect((header(tester), menu(tester)), (100, 720));
  });

  testWidgets('a page that barely scrolls keeps its bars', (tester) async {
    await open(tester, rows: 17);
    await drag(tester, -300);
    expect(header(tester), 100);
  });

  testWidgets('another tab, or a list that empties, can get them back', (tester) async {
    await open(tester);
    await drag(tester, -300);
    await open(tester, page: 1);
    expect(header(tester), 100);

    await drag(tester, -300);
    expect(header(tester), 0);
    await open(tester, page: 1, rows: 1);
    expect(header(tester), 100);
  });

  testWidgets('a laptop keeps its bars', (tester) async {
    await open(tester, width: 1200);
    await drag(tester, -300);
    expect(header(tester), 100);
  });
}
