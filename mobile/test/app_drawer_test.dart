import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'package:mobile/widgets/app_drawer.dart';

void main() {
  testWidgets('salon on top, the person and log out at the bottom', (tester) async {
    var loggedOut = false;
    var profile = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AppDrawer(
          isModal: false,
          title: 'Amits Salon with a fairly long name',
          userName: 'Amit Lad',
          userRole: 'Owner',
          avatarInitials: 'AL',
          onLogout: () => loggedOut = true,
          onProfileTap: () => profile = true,
          sections: [
            AppDrawerSection(title: 'Operations', items: [
              AppDrawerItem(icon: PhosphorIconsRegular.package, label: 'Services', badgeCount: 3, onTap: () {}),
              AppDrawerItem(icon: PhosphorIconsRegular.wallet, label: 'Expenses', selected: true, onTap: () {}),
            ]),
          ],
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('AS'), findsOneWidget); // the salon's monogram
    expect(find.text('Amit Lad'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('drawerProfile')));
    expect(profile, isTrue);
    await tester.tap(find.byKey(const Key('drawerLogout')));
    expect(loggedOut, isTrue);
  });

  testWidgets('no log out icon when the page has none to offer (the owner logs out from Profile)', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AppDrawer(
          isModal: false,
          title: 'Amits Salon',
          userName: 'Amit Lad',
          userRole: 'Owner',
          avatarInitials: 'AL',
          onProfileTap: () {},
          sections: const [],
        ),
      ),
    ));
    expect(find.byKey(const Key('drawerLogout')), findsNothing);
    expect(find.byKey(const Key('drawerProfile')), findsOneWidget);
  });
}
