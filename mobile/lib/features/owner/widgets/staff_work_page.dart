import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/insights.dart';
import '../../../data/insights_provider.dart';
import '../../../data/models.dart';
import '../../../data/money.dart';
import '../../../data/salon_plan.dart';
import '../../../firebase/salon_firestore.dart';
import '../../../theme.dart';
import '../../../widgets/app_page_header.dart';
import '../../../widgets/app_sub_page.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/liquid_nav_bar.dart';
import '../../../widgets/totals_lock.dart';
import '../../employee/stylist_work_view.dart';

typedef StaffWork = ({double amount, int bills});

/// What each person's lines on [bills] since [from] add up to.
Map<String, StaffWork> staffWorkSince(Iterable<Bill> bills, DateTime from) {
  final out = <String, StaffWork>{};
  for (final b in bills) {
    if (b.createdAt == null || b.createdAt!.isBefore(from)) continue;
    final mine = <String, double>{};
    for (final i in b.items) {
      mine[i.employeeId] = (mine[i.employeeId] ?? 0) + i.unitPrice * i.quantity - i.discountAmount;
    }
    mine.forEach((id, amount) {
      final so = out[id] ?? (amount: 0.0, bills: 0);
      out[id] = (amount: so.amount + amount, bills: so.bills + 1);
    });
  }
  return out;
}

/// The same from a month's totals doc, which counts every bill however many
/// there were (the app itself holds only the newest 300).
Map<String, StaffWork> staffWorkOf(RollupStats month) {
  final bills = month.group('staffBills');
  return {
    for (final e in month.group('byStaff').entries) e.key: (amount: e.value, bills: (bills[e.key] ?? 0).round()),
  };
}

/// "Who did what, and how much": each person's work today, this week, this
/// month and last month, with the salon's own total on top. Basic's answer to Reports.
class StaffWorkPage extends ConsumerStatefulWidget {
  final VoidCallback? onOpenTeam;

  /// False when opened from the menu, which draws its own header.
  final bool header;

  const StaffWorkPage({super.key, this.onOpenTeam, this.header = true});

  @override
  ConsumerState<StaffWorkPage> createState() => _StaffWorkPageState();
}

class _StaffWorkPageState extends ConsumerState<StaffWorkPage> {
  int _period = 0;
  static const _periods = ['Today', 'This week', 'This month', 'Last month'];

  @override
  Widget build(BuildContext context) {
    final body = ref.watch(totalsHiddenProvider)
        ? const TotalsLockedPage()
        : ref.watch(appDataProvider).when(
          loading: () => const AppLoadingView(shape: SkeletonShape.list),
          error: (e, _) => AppErrorView(error: e, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
          data: _content,
        );
    if (!widget.header) return body;
    return Container(
      color: AppTheme.bgSurface,
      child: Column(children: [
        AppPageHeader(title: 'Staff work', subtitle: 'Who did what, and how much'),
        Expanded(child: body),
      ]),
    );
  }

  Widget _content(AppData state) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Today and this week come from the loaded bills, a month from its doc.
    final from = switch (_period) {
      0 => today,
      1 => DateTime(now.year, now.month, now.day - (now.weekday - 1)),
      _ => null,
    };
    final recent = from == null
        ? const <Bill>[]
        : state.bills.where((b) => b.createdAt != null && !b.createdAt!.isBefore(from)).toList();
    final short = from != null &&
        state.loadedBillCount >= SalonFirestore.billsPageSize &&
        !state.bills.any((b) => b.createdAt != null && b.createdAt!.isBefore(from));
    final month = from != null
        ? null
        : ref.watch(monthTotalsProvider(monthKey(DateTime(now.year, now.month - (_period - 2)))));
    final totals = month?.valueOrNull;
    final work = from != null
        ? staffWorkSince(recent, from)
        : totals == null
            ? const <String, StaffWork>{}
            : staffWorkOf(totals);
    final takings = switch (_period) {
      0 => state.dashboard?.todaySales ?? 0,
      1 => recent.fold(0.0, (s, b) => s + b.finalAmount),
      _ => totals?.sales ?? 0,
    };
    final bills = switch (_period) {
      0 => state.dashboard?.todayBillCount ?? 0,
      1 => recent.length,
      _ => totals?.billCount ?? 0,
    };
    // Everyone on the team, and anyone since removed who worked then.
    final people = state.employees
        .where((e) => work.containsKey(e.id) || e.active && e.role == 'EMPLOYEE')
        .toList()
      ..sort((a, b) => (work[b.id]?.amount ?? 0).compareTo(work[a.id]?.amount ?? 0));
    // How those bills were paid.
    final paid = <String, double>{};
    for (final b in recent) {
      b.collectedByMethod.forEach((method, amount) {
        if (method != kPackageMethod) paid[method] = (paid[method] ?? 0) + amount;
      });
    }
    final done = work.values.fold(0.0, (s, w) => s + w.amount);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, LiquidNavBar.barInset + 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (i, label) in _periods.indexed)
                    ChoiceChip(
                      key: Key('work$i'),
                      label: Text(label),
                      selected: _period == i,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      onSelected: (_) => setState(() => _period = i),
                    ),
                  if (!state.plan.isFull)
                    TextButton.icon(
                      key: const Key('lockTotals'),
                      icon: const Icon(PhosphorIconsRegular.lockKey, size: 16),
                      label: Text(ref.watch(totalsPinProvider.select((l) => l.pin != null && l.on)) ? 'Lock now' : 'Lock with a PIN'),
                      onPressed: () {
                        final lock = ref.read(totalsPinProvider);
                        lock.pin != null && lock.on
                            ? ref.read(totalsPinProvider.notifier).lock()
                            : switchTotalsLock(context, ref, true);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (month != null && month.isLoading && totals == null)
                const SizedBox(height: 240, child: AppLoadingView(shape: SkeletonShape.list))
              else if (month != null && month.hasError)
                AppErrorView(error: month.error!, onRetry: () => ref.invalidate(monthTotalsProvider))
              else ...[
                DsCard(
                  color: AppTheme.primaryDarker,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("${_periods[_period]}'s takings", style: const TextStyle(fontSize: 13, color: AppTheme.onNavyMuted)),
                      const SizedBox(height: 4),
                      DsCountUp(
                        value: takings,
                        format: formatInr,
                        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: -1),
                      ),
                      const SizedBox(height: 2),
                      Text(
                          [
                            '$bills bill${bills == 1 ? '' : 's'}',
                            for (final e in paid.entries)
                              if (e.value > 0) '${paymentMethodLabel(e.key)} ${formatInr(e.value)}',
                          ].join(' · '),
                          style: const TextStyle(fontSize: 13, color: AppTheme.onNavyMuted)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (people.isEmpty)
                  DsCard(
                    padding: EdgeInsets.zero,
                    child: DsListRow(
                      title: 'Add your staff',
                      subtitle: 'Then each bill counts for the person who did it',
                      onTap: widget.onOpenTeam,
                    ),
                  )
                else
                  DsCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final (i, e) in people.indexed) ...[
                          if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
                          _row(state, e, work[e.id]),
                        ],
                      ],
                    ),
                  ),
                if (short) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'So many bills this week that the first days are not all counted here. This month counts every bill.',
                    style: TextStyle(fontSize: 12, height: 1.4, color: AppTheme.textMuted),
                  ),
                ],
                if ((done - takings).abs() > 1) ...[
                  const SizedBox(height: 10),
                  const Text(
                    "Each person's work is counted before the bill's discount and GST, so it can differ from the takings.",
                    style: TextStyle(fontSize: 12, height: 1.4, color: AppTheme.textMuted),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(AppData state, EmployeeProfile e, StaffWork? w) => DsListRow(
        key: ValueKey('work-${e.id}'),
        leading: DsAvatar(e.name),
        title: e.name,
        subtitle: w == null ? 'No bills' : '${w.bills} bill${w.bills == 1 ? '' : 's'}',
        trailing: Text(
          formatInr(w?.amount ?? 0),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: w == null ? AppTheme.textMuted : AppTheme.slateDark,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        // Their services one by one come from the loaded bills, which don't
        // reach back a whole month before this one.
        onTap: _period == 3
            ? null
            : () => openAppSubPage(
                  context,
                  title: e.name,
                  subtitle: 'Work',
                  child: StylistWorkView(
                    profile: e,
                    state: state,
                    self: false,
                    showCommission: state.plan.has(SalonFeature.pay),
                    startPeriod: _period,
                  ),
                ),
      );
}
