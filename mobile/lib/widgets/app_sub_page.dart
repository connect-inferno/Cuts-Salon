import 'package:flutter/material.dart';
import '../router.dart';

import '../theme.dart';
import 'app_page_header.dart';

/// Pushes [child] as a full page with the standard back header.
///
/// Used for the drawer's destinations - Inventory, Expenses, Reports,
/// Branches - which are real places rather than settings. Anything that
/// configures or supports a section belongs inside that section's settings
/// (see [AppSettingsPage]), not behind another push from here.
Future<T?> openAppSubPage<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  required Widget child,
  List<AppPageAction> actions = const [],
  // A scope control before the actions, e.g. the Services page's branch.
  Widget? trailing,
}) {
  return pushAppRoute<T>(
    context,
    AppSubPage(
      title: title,
      subtitle: subtitle,
      actions: actions,
      trailing: trailing,
      child: child,
    ),
    menuLabel: title,
  );
}

class AppSubPage extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;
  final List<AppPageAction> actions;
  final Widget? trailing;

  const AppSubPage({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.actions = const [],
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bgSurface,
      body: Column(
        children: [
          AppPageHeader(
            title: title,
            subtitle: subtitle,
            leading: AppPageLeading.back,
            actions: actions,
            trailing: trailing,
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
