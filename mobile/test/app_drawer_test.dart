import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'package:mobile/widgets/app_drawer.dart';
import 'package:mobile/widgets/desktop_menu.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the side menu folds to icons, opens under the mouse, and can be kept open', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var opened = 0;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: MenuBeside(
            menu: AppDrawer(
              isModal: false,
              title: 'Amits Salon',
              userName: 'Amit Lad',
              userRole: 'Owner',
              avatarInitials: 'AL',
              onProfileTap: () {},
              sections: [
                AppDrawerSection(title: 'Go to', items: [
                  AppDrawerItem(icon: PhosphorIconsRegular.receipt, label: 'Billing', badgeCount: 2, onTap: () => opened++),
                ]),
              ],
            ),
            child: const SizedBox.expand(key: Key('thePage')),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    double page() => tester.getTopLeft(find.byKey(const Key('thePage'))).dx;
    double menu() => tester.getSize(find.byType(AppDrawer)).width;
    final icon = find.byIcon(PhosphorIconsRegular.receipt);
    final iconAt = tester.getCenter(icon);
    expect((page(), menu()), (272, 272));

    await tester.tap(find.byKey(const Key('foldMenu')));
    await tester.pumpAndSettle();
    expect((page(), menu()), (72, 72));
    expect(tester.getCenter(icon), iconAt); // icons never move
    expect((await SharedPreferences.getInstance()).getBool('stylux.menuFolded'), isTrue);
    await tester.tap(icon); // a finger: straight there, nothing opens
    await tester.pumpAndSettle();
    expect((opened, menu()), (1, 72));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 400));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(iconAt); // resting where it just clicked, as on a page that opened
    await tester.pumpAndSettle();
    expect(menu(), 72);
    await mouse.moveTo(const Offset(700, 400));
    await mouse.moveTo(iconAt + const Offset(0, 60));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(menu(), 272); // full width at once, only uncovered: never laid out on the way
    await tester.pumpAndSettle();
    expect((page(), menu()), (72, 272)); // over the page, which stays put
    await mouse.moveTo(const Offset(700, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(menu(), 272);
    await tester.pumpAndSettle();
    expect(menu(), 72);
    await mouse.moveTo(iconAt + const Offset(0, 60)); // flicked across between two frames
    await mouse.moveTo(const Offset(700, 400));
    await tester.pumpAndSettle();
    expect(menu(), 72);

    await mouse.moveTo(iconAt + const Offset(0, 60));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Keep the menu open'));
    await tester.pumpAndSettle();
    expect((page(), menu()), (272, 272));
    expect(find.byTooltip('Fold the menu'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('salon on top, the person, opening their profile, at the bottom', (tester) async {
    var profile = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AppDrawer(
          isModal: false,
          title: 'Amits Salon with a fairly long name',
          userName: 'Amit Lad',
          userRole: 'Owner',
          avatarInitials: 'AL',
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
