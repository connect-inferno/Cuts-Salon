import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme.dart';
import 'desktop_menu.dart';

/// Spatial push transition for pushed sub-pages (forms, details, settings).
///
/// Slides in from the right on `AppTheme.iosSpring` while the page under it
/// moves a little left. Slide only - see `_spatial`.
/// Respects `MediaQuery.disableAnimationsOf(context)`.
class AppSlidePageRoute<T> extends PageRouteBuilder<T> {
  final Widget page;

  AppSlidePageRoute({required this.page, super.settings})
      : super(
          pageBuilder: (context, animation, secondaryAnimation) => page,
          transitionDuration: const Duration(milliseconds: 280),
          reverseTransitionDuration: const Duration(milliseconds: 240),
          transitionsBuilder: AppSlideTransitionPage._spatial,
        );
}

/// The same iOS spatial transition, as a [Page] for GoRouter's declarative stack.
class AppSlideTransitionPage<T> extends CustomTransitionPage<T> {
  const AppSlideTransitionPage({required super.child, super.key})
      : super(
          transitionDuration: const Duration(milliseconds: 280),
          reverseTransitionDuration: const Duration(milliseconds: 240),
          transitionsBuilder: _spatial,
        );

  static Widget _spatial(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    // The side menu is on both pages: fading leaves it still, sliding wouldn't.
    if (showsDesktopMenu(context)) return FadeTransition(opacity: animation, child: child);

    final inCurve = CurvedAnimation(
      parent: animation,
      curve: AppTheme.iosSpring,
      reverseCurve: AppTheme.iosSpring,
    );
    final outCurve = CurvedAnimation(
      parent: secondaryAnimation,
      curve: AppTheme.iosSpring,
      reverseCurve: AppTheme.iosSpring,
    );

    // Slide only: fading or scaling a whole screen redraws it every frame,
    // which is what lagged on phones. A pure move is cheap.
    return SlideTransition(
      position: Tween<Offset>(begin: Offset.zero, end: const Offset(-0.25, 0)).animate(outCurve),
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(inCurve),
        child: child,
      ),
    );
  }
}
