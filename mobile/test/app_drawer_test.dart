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
    expect(find.text('Help & support'), findsOneWidget); // on every role's menu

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

  testWidgets('SpatialDrawerShell opens frosted modal drawer without missing Material or overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var profileTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: SpatialDrawerShell(
          enabled: true,
          drawerBuilder: (ctx, anim, closeMenu) => AppDrawer(
            isModal: true,
            entranceAnimation: anim,
            onClose: closeMenu,
            title: 'Amits Salon',
            subtitle: '2 branches',
            userName: 'Amit Lad',
            userRole: 'Owner',
            avatarInitials: 'AL',
            onProfileTap: () {
              closeMenu();
              profileTapped = true;
            },
            sections: [
              AppDrawerSection(
                title: 'Salon',
                items: [
                  AppDrawerItem(icon: PhosphorIconsRegular.chartLineUp, label: 'Reports', onTap: closeMenu),
                  AppDrawerItem(icon: PhosphorIconsRegular.package, label: 'Products', badgeCount: 2, onTap: closeMenu),
                ],
              ),
            ],
          ),
          bodyBuilder: (ctx, drawerT, openMenu) => Scaffold(
            body: Center(
              child: ElevatedButton(onPressed: openMenu, child: const Text('Menu')),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Amits Salon'), findsOneWidget);
    expect(find.text('2 branches'), findsOneWidget);
    expect(find.text('Reports'), findsOneWidget);

    await tester.tap(find.byKey(const Key('drawerProfile')));
    await tester.pumpAndSettle();
    expect(profileTapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing a page opened from the menu comes back to the open menu', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final shell = GlobalKey<SpatialDrawerShellState>();
    await tester.pumpWidget(MaterialApp(
      home: SpatialDrawerShell(
        key: shell,
        enabled: true,
        drawerBuilder: (ctx, anim, closeMenu) => AppDrawer(
          isModal: true,
          entranceAnimation: anim,
          onClose: closeMenu,
          title: 'Amits Salon',
          userName: 'Amit Lad',
          userRole: 'Owner',
          avatarInitials: 'AL',
          sections: [
            AppDrawerSection(title: 'Salon', items: [
              AppDrawerItem(
                icon: PhosphorIconsRegular.chartLineUp,
                label: 'Reports',
                onTap: () => Navigator.of(ctx).push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('The page')))),
              ),
            ]),
          ],
        ),
        bodyBuilder: (ctx, t, openMenu) => Scaffold(body: ElevatedButton(onPressed: openMenu, child: const Text('Menu'))),
      ),
    ));
    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    expect(find.text('The page'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.text('Reports').hitTestable(), findsOneWidget);

    // Going to a tab still closes it.
    shell.currentState!.close();
    await tester.pumpAndSettle();
    expect(find.text('Reports').hitTestable(), findsNothing);
  });
}
