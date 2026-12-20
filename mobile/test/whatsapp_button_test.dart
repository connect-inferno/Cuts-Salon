import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/widgets/whatsapp_send.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) =>
      tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: child))));

  testWidgets('a round button big enough to tap, or a full one with a label', (tester) async {
    await pump(tester, const WhatsAppButton(phone: '9876500000'));
    expect(tester.getSize(find.byType(IconButton)), const Size(44, 44));
    await pump(tester, const WhatsAppButton(phone: '9876500000', label: 'Wish'));
    expect(find.text('Wish'), findsOneWidget);
  });

  testWidgets('not there for a number WhatsApp cannot use', (tester) async {
    await pump(tester, const WhatsAppButton(phone: '123', label: 'Wish'));
    expect(find.text('Wish'), findsNothing);
    expect(find.byType(IconButton), findsNothing);
  });
}
