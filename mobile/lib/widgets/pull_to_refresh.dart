import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_data_provider.dart';
import '../data/expenses_provider.dart';
import '../data/insights_provider.dart';
import '../data/payment_requests_provider.dart';
import '../data/salary_provider.dart';
import '../theme.dart';

/// Swipe down from the top of a main tab to reload the salon's data.
///
/// Wraps each bottom-bar tab (owner and staff) and, in router.dart, every
/// page opened over them. Every page under it can be
/// pulled even when its content is shorter than the screen - a nearly
/// empty list is exactly when someone pulls to see if anything new came
/// in - so scroll views without their own physics get always-scrollable
/// physics here.
class PullToRefresh extends ConsumerStatefulWidget {
  final Widget child;

  /// What a pull does. Defaults to reloading the salon's data; tests pass
  /// their own.
  final Future<void> Function()? onRefresh;

  const PullToRefresh({super.key, required this.child, this.onRefresh});

  @override
  ConsumerState<PullToRefresh> createState() => _PullToRefreshState();
}

class _PullToRefreshState extends ConsumerState<PullToRefresh> {
  // Where the list being pulled starts, below this page's header. The
  // spinner comes out of that edge, into the gap the pull opens.
  double _listTop = 0;

  bool _isVertical(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    // Measured when a finger starts to drag, so headers of any height - or none
    // - need no number here. A list that settles because its content changed
    // also "starts", mid-layout, when nothing may be measured.
    if (n is ScrollStartNotification && n.dragDetails != null) {
      final list = n.context?.findRenderObject();
      final me = context.findRenderObject();
      if (list is RenderBox && me is RenderBox && list.attached && me.attached) {
        final top = list.localToGlobal(Offset.zero, ancestor: me).dy;
        if ((top - _listTop).abs() > 0.5) setState(() => _listTop = top);
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppTheme.primaryBlue,
      backgroundColor: Colors.white,
      edgeOffset: _listTop,
      onRefresh: widget.onRefresh ??
          () {
            // Loaded by their own pages (Reports, Expenses, Payroll, the bell):
            // only one that is open reloads now, the rest when next opened.
            ref.invalidate(insightsProvider);
            ref.invalidate(pastMonthDaysProvider);
            ref.invalidate(monthTotalsProvider);
            ref.invalidate(expensesProvider);
            ref.invalidate(salaryRecordsProvider);
            ref.invalidate(paymentRequestsProvider);
            return ref.read(appDataProvider.notifier).refresh();
          },
      // Any vertical scroll in the page, not only the outermost one - some
      // tabs nest their list one level down.
      notificationPredicate: _isVertical,
      // The app's own scroll behaviour (scrollbars, drag devices) with only
      // the physics changed: short pages can still be pulled, and every
      // platform gets the rubber band (Android's stretch hid the gap).
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        ),
        child: widget.child,
      ),
    );
  }
}
