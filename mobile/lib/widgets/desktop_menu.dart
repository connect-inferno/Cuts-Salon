import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';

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
    return MenuBeside(
      menu: menu != null && showsDesktopMenu(context)
          ? _OpenPageMenu(child: Builder(builder: (context) => menu.build(context, ref, label)))
          : null,
      child: _MenuLabel(label: label, child: child),
    );
  }
}

/// Whether the side menu is folded to its icons. Kept on this device.
final menuFoldedProvider = NotifierProvider<MenuFolded, bool>(MenuFolded.new);

class MenuFolded extends Notifier<bool> {
  static const _key = 'stylux.menuFolded';
  bool _touched = false;

  @override
  bool build() {
    SharedPreferences.getInstance().then((p) {
      if (!_touched) state = p.getBool(_key) ?? false;
    }).ignore();
    return false;
  }

  void toggle() {
    _touched = true;
    state = !state;
    SharedPreferences.getInstance().then((p) => p.setBool(_key, state)).ignore();
  }
}

/// [child] with the side [menu] on its left. Folded, the menu is a strip of
/// icons that opens over the page while the mouse is on it, so the page never
/// moves; its top button keeps it open.
class MenuBeside extends ConsumerStatefulWidget {
  static const double openWidth = 272, foldedWidth = 72;

  final Widget? menu;
  final Widget child;

  const MenuBeside({super.key, required this.menu, required this.child});

  @override
  ConsumerState<MenuBeside> createState() => _MenuBesideState();
}

class _MenuBesideState extends ConsumerState<MenuBeside> {
  // Where the menu was last pressed. The page that opens draws its own menu under
  // the same resting mouse, which must not count as pointing at it.
  static Offset? _pressedAt;
  bool _peek = false;
  bool _wide = false; // as last drawn
  bool _closing = false; // sliding shut: the words stay until it has

  void _shut() => setState(() {
        _peek = false;
        _closing = _wide; // nothing to shut if the mouse left before it was drawn
      });

  void _enter(PointerEnterEvent e) {
    if (_pressedAt != null && (e.position - _pressedAt!).distance < 4) return;
    if (ref.read(menuFoldedProvider)) setState(() => _peek = true);
  }

  void _picked() {
    if (_peek) _shut();
  }

  @override
  Widget build(BuildContext context) {
    final folded = ref.watch(menuFoldedProvider);
    final notch = MediaQuery.paddingOf(context).left;
    final still = MediaQuery.disableAnimationsOf(context);
    _wide = !folded || _peek;
    final open = _wide || (_closing && !still);
    double width(bool folded) => notch + (folded ? MenuBeside.foldedWidth : MenuBeside.openWidth);
    return Stack(
      children: [
        Positioned.fill(
          key: const ValueKey('page'),
          left: widget.menu == null ? 0 : width(folded),
          child: RepaintBoundary(child: widget.child),
        ),
        if (widget.menu != null)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: MouseRegion(
              onEnter: _enter,
              onExit: (_) {
                if (_peek) _shut();
              },
              child: Listener(
                onPointerDown: (e) => _pressedAt = e.position,
                child: AnimatedContainer(
                  duration: still ? Duration.zero : const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  onEnd: still || !_closing ? null : () => setState(() => _closing = false),
                  width: width(folded && !_peek),
                  decoration: BoxDecoration(boxShadow: folded && _peek ? AppTheme.cardShadow : null),
                  // Laid out once at full width and uncovered as the strip
                  // widens: building it again on every frame made it lag.
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.centerLeft,
                      minWidth: open ? width(false) : null,
                      maxWidth: open ? width(false) : null,
                      child: RepaintBoundary(
                        child: MenuFold(
                          folded: folded,
                          open: open,
                          toggle: () {
                            _peek = false;
                            _closing = !folded;
                            ref.read(menuFoldedProvider.notifier).toggle();
                          },
                          picked: _picked,
                          child: widget.menu!,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// How the menu inside [MenuBeside] folds itself, and says something was picked.
class MenuFold extends InheritedWidget {
  final bool folded;

  /// Its words are showing: not folded, or open under the mouse.
  final bool open;
  final VoidCallback toggle, picked;

  const MenuFold({super.key, required this.folded, required this.open, required this.toggle, required this.picked, required super.child});

  static MenuFold? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MenuFold>();

  @override
  bool updateShouldNotify(MenuFold old) => folded != old.folded || open != old.open;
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
