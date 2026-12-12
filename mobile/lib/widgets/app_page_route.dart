import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme.dart';

/// Spatial push transition for pushed sub-pages (forms, details, settings).
///
/// Slides smoothly in from right with subtle vertical lift, scale (`0.976 -> 1.0`),
/// and fade on `AppTheme.iosSpring`, while easing the underlying page slightly back.
/// Respects `MediaQuery.disableAnimationsOf(context)`.
class AppSlidePageRoute<T> extends PageRouteBuilder<T> {
  final Widget page;

  AppSlidePageRoute({required this.page, super.settings})
      : super(
          pageBuilder: (context, animation, secondaryAnimation) => page,
          transitionDuration: const Duration(milliseconds: 380),
          reverseTransitionDuration: const Duration(milliseconds: 320),
          transitionsBuilder: AppSlideTransitionPage._spatial,
        );
}

/// The same iOS spatial transition, as a [Page] for GoRouter's declarative stack.
class AppSlideTransitionPage<T> extends CustomTransitionPage<T> {
  const AppSlideTransitionPage({required super.child, super.key})
      : super(
          transitionDuration: const Duration(milliseconds: 380),
          reverseTransitionDuration: const Duration(milliseconds: 320),
          transitionsBuilder: _spatial,
        );

  static Widget _spatial(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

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

    final outgoingSlide = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.12, 0),
    ).animate(outCurve);
    final outgoingScale = Tween<double>(begin: 1.0, end: 0.96).animate(outCurve);

    final incomingSlide = Tween<Offset>(
      begin: const Offset(0.18, 0.015),
      end: Offset.zero,
    ).animate(inCurve);
    final incomingScale = Tween<double>(begin: 0.976, end: 1.0).animate(inCurve);

    return SlideTransition(
      position: outgoingSlide,
      child: ScaleTransition(
        scale: outgoingScale,
        child: FadeTransition(
          opacity: inCurve,
          child: SlideTransition(
            position: incomingSlide,
            child: ScaleTransition(
              scale: incomingScale,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
