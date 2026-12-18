import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-in dashboard's side menu, drawn beside every page opened over it
/// on a big screen. [label] is the menu item whose page is showing.
typedef DesktopMenu = ({
  double minWidth,
  Widget Function(BuildContext context, WidgetRef ref, String? label) build,
});

/// Set by the dashboard on screen (owner or staff), cleared when it goes.
DesktopMenu? desktopMenu;

bool showsDesktopMenu(BuildContext context) =>
    desktopMenu != null && MediaQuery.sizeOf(context).width >= desktopMenu!.minWidth;

/// True for anything tapped in the side menu of a page already open over the
/// dashboard: its page should replace that one, not pile on top.
bool inOpenPageMenu(BuildContext context) => context.getInheritedWidgetOfExactType<_OpenPageMenu>() != null;

/// The menu item the page around [context] was opened from.
String? menuLabelOf(BuildContext context) => context.getInheritedWidgetOfExactType<_MenuLabel>()?.label;

/// A page opened over the dashboard, with the side menu still on its left when
/// the screen is wide enough. The tree keeps one shape, so resizing the window
/// doesn't reset the page.
class PageBesideMenu extends ConsumerWidget {
  final String? label;
  final Widget child;

  const PageBesideMenu({super.key, required this.label, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = desktopMenu;
    return Row(
      children: [
        if (menu != null && showsDesktopMenu(context))
          _OpenPageMenu(child: Builder(builder: (context) => menu.build(context, ref, label))),
        Expanded(key: const ValueKey('page'), child: _MenuLabel(label: label, child: child)),
      ],
    );
  }
}

class _OpenPageMenu extends InheritedWidget {
  const _OpenPageMenu({required super.child});
  @override
  bool updateShouldNotify(_OpenPageMenu old) => false;
}

class _MenuLabel extends InheritedWidget {
  final String? label;
  const _MenuLabel({required this.label, required super.child});
  @override
  bool updateShouldNotify(_MenuLabel old) => label != old.label;
}
