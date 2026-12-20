import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'theme.dart';
import 'features/auth/auth_provider.dart';
import 'features/auth/login_screen.dart';
import 'features/legal/legal_pages.dart';
import 'features/owner/owner_dashboard.dart';
import 'features/employee/employee_dashboard.dart';
import 'features/splash/splash_screen.dart';
import 'widgets/hiding_bars.dart';
import 'widgets/app_page_route.dart';
import 'widgets/desktop_menu.dart';
import 'widgets/pull_to_refresh.dart';

/// The single route every stacked screen is pushed onto. One path rather
/// than a route per screen because the pages carry their own state (a
/// customer id, a list of settings sections) that no URL reconstructs.
const _kStackedPath = '/page';

/// The pages opened so far, by the number kept in the browser's history. A
/// widget itself can't be stored there, so going back to one found nothing.
/// shortcut: kept until sign-out or reload, drop old ones if it ever gets big.
final _openedPages = <int, Widget>{};

/// The page a stacked route shows; null after a reload, when it is gone.
Widget? openedPage(Object? id) => _openedPages[id];

/// Pushes [page] over the current screen, with a browser history entry.
///
/// Use this instead of Navigator.push for anything full-screen: the history
/// entry is what makes the iOS back-swipe pop this page rather than unwind
/// the whole app to the splash screen.
///
/// On a big screen the side menu stays beside the page; [menuLabel] is the menu
/// item to light up there (a page opened from another page keeps that one's).
Future<T?> pushAppRoute<T>(BuildContext context, Widget page, {String? menuLabel}) {
  final router = GoRouter.of(context);
  final beside = PageBesideMenu(
    label: menuLabelOf(context) ?? menuLabel,
    // Pull down to refresh on every page, under its header.
    child: HidingBars(child: PullToRefresh(edgeOffset: 72, child: page)),
  );
  final id = _openedPages.length;
  _openedPages[id] = beside;
  return inOpenPageMenu(context)
      ? router.pushReplacement<T>(_kStackedPath, extra: id)
      : router.push<T>(_kStackedPath, extra: id);
}

class RouterListenable extends ChangeNotifier {
  final Ref _ref;

  RouterListenable(this._ref) {
    _ref.listen(authControllerProvider, (previous, next) {
      notifyListeners();
    });
  }
}

final routerListenableProvider = Provider((ref) => RouterListenable(ref));

final goRouterProvider = Provider<GoRouter>((ref) {
  final listenable = ref.watch(routerListenableProvider);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: listenable,
    redirect: (context, state) {
      // The legal pages are public: readable before signing in (the login
      // screen links to them) and from a plain link. Everything else below
      // bounced them to /login, so the links did nothing.
      if (state.matchedLocation == kPrivacyPath || state.matchedLocation == kDisclaimerPath) {
        return null;
      }

      final currentAuth = ref.read(authControllerProvider);
      final isSplash = state.matchedLocation == '/splash';

      // Restoring a persisted Firebase session is async - holding here
      // (instead of defaulting straight to /login) is what stops an
      // already-logged-in user from seeing the login form flash before
      // bouncing to their dashboard.
      if (!currentAuth.sessionChecked) {
        return isSplash ? null : '/splash';
      }

      final isLoggedIn = currentAuth.isAuthenticated;
      final isLoggingIn = state.matchedLocation == '/login';

      if (!isLoggedIn) {
        _openedPages.clear(); // the next person must not go back into these
        return isLoggingIn ? null : '/login';
      }

      if (isLoggingIn || isSplash) {
        return currentAuth.role == 'OWNER' ? '/owner/dashboard' : '/employee/dashboard';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        pageBuilder: (context, state) => _fadeSlidePage(state, const StyluxSplashScreen()),
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (context, state) => _fadeSlidePage(state, const LoginScreen()),
      ),
      GoRoute(
        path: kPrivacyPath,
        pageBuilder: (context, state) => AppSlideTransitionPage<void>(
          key: state.pageKey,
          child: const LegalPage.privacy(),
        ),
      ),
      GoRoute(
        path: kDisclaimerPath,
        pageBuilder: (context, state) => AppSlideTransitionPage<void>(
          key: state.pageKey,
          child: const LegalPage.disclaimer(),
        ),
      ),
      GoRoute(
        path: '/owner/dashboard',
        pageBuilder: (context, state) => _fadeSlidePage(state, const OwnerDashboard()),
      ),
      GoRoute(
        path: '/employee/dashboard',
        pageBuilder: (context, state) => _fadeSlidePage(state, const EmployeeDashboard()),
      ),
      // Every screen that opens on top of a dashboard - a client, a staff
      // member, Expenses, any settings page - comes through here.
      //
      // They used to be Navigator.push()es, which never touch the URL. That
      // left the browser's history holding only /splash -> /login ->
      // /dashboard, so iOS Safari's swipe-back gesture walked THAT instead
      // of the screens on screen: the swipe revealed the splash, the app
      // re-ran its session restore, and the page the user swiped from was
      // gone. Routing them through GoRouter gives each push a history entry,
      // so back - gesture, browser button or Android - pops one screen.
      //
      // `extra` is the page's number in _openedPages, which does not survive
      // a reload. Landing here without its page
      // means a refresh or a pasted link, so it bounces to the dashboard
      // rather than rendering a blank page.
      GoRoute(
        path: _kStackedPath,
        redirect: (context, state) {
          if (openedPage(state.extra) != null) return null;
          final auth = ref.read(authControllerProvider);
          if (!auth.isAuthenticated) return '/login';
          return auth.role == 'OWNER' ? '/owner/dashboard' : '/employee/dashboard';
        },
        pageBuilder: (context, state) => AppSlideTransitionPage<void>(
          key: state.pageKey,
          child: openedPage(state.extra) ?? const _PageGone(),
        ),
      ),
    ],
  );
});

// Fade + subtle upward slide for top-level route changes (login <->
// dashboards) - matches the AppPageSwitcher transition used for in-app
// tab/screen switching so navigation feels consistent everywhere.
CustomTransitionPage _fadeSlidePage(GoRouterState state, Widget child) {
  return CustomTransitionPage(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 380),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final curved = CurvedAnimation(parent: animation, curve: AppTheme.iosSpring);
      final slide = Tween<Offset>(
        begin: const Offset(0, 0.02),
        end: Offset.zero,
      ).animate(curved);
      final scale = Tween<double>(begin: 0.976, end: 1.0).animate(curved);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: slide,
          child: ScaleTransition(scale: scale, child: child),
        ),
      );
    },
  );
}

/// History can point at a page that went with a reload; the redirect above
/// isn't asked then. Goes to the dashboard instead of showing a blank screen.
class _PageGone extends StatefulWidget {
  const _PageGone();

  @override
  State<_PageGone> createState() => _PageGoneState();
}

class _PageGoneState extends State<_PageGone> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go('/splash'); // which sends everyone to their own
    });
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: AppTheme.bgSurface);
}
