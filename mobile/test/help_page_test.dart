import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mobile/features/support/help_page.dart';
import 'package:mobile/widgets/install_app.dart';

Future<void> _pump(WidgetTester tester, InstallHow how) => tester.pumpWidget(MaterialApp(
      home: Scaffold(body: HelpSupportPage(salonName: 'Amits Salon', role: 'Owner', install: how)),
    ));

void main() {
  testWidgets('iPhone in a browser: contact rows and the 3 home-screen steps', (tester) async {
    await _pump(tester, InstallHow.ios);
    expect(tester.takeException(), isNull);
    expect(find.text('WhatsApp us'), findsOneWidget);
    expect(find.text('Email us'), findsOneWidget);
    expect(find.textContaining('Add to Home Screen'), findsOneWidget);
  });

  testWidgets('already on the home screen: no install card', (tester) async {
    await _pump(tester, InstallHow.installed);
    expect(find.text('Add Stylux to your home screen'), findsNothing);
    expect(find.text('WhatsApp us'), findsOneWidget);
  });

  testWidgets('Android Chrome with an install offer: one button', (tester) async {
    await _pump(tester, InstallHow.prompt);
    expect(find.widgetWithText(FilledButton, 'Add to home screen'), findsOneWidget);
  });

  testWidgets('Home card: shown once, gone after Not now (also next time)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Future<void> pumpCard(InstallHow how) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: InstallAppCard(key: UniqueKey(), salonName: 'Amits Salon', role: 'Owner', install: how)),
      ));
      await tester.pumpAndSettle();
    }

    await pumpCard(InstallHow.installed);
    expect(find.text('Add Stylux to your home screen'), findsNothing);

    await pumpCard(InstallHow.ios);
    expect(find.text('Add Stylux to your home screen'), findsOneWidget);
    expect(find.text('Show me how'), findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Add Stylux to your home screen'), findsNothing);

    await pumpCard(InstallHow.ios); // e.g. the next time Home opens
    expect(find.text('Add Stylux to your home screen'), findsNothing);
  });
}
