import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/client_package.dart' show packageDate;
import '../../../data/salon_plan.dart';
import '../../../data/support_contact.dart';
import '../../../theme.dart';
import '../../../widgets/app_sub_page.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/whatsapp_send.dart';

void openYourPlan(BuildContext context) =>
    openAppSubPage(context, title: 'Your plan', subtitle: 'What you have and until when', child: const YourPlanPage());

String _days(int n) => n == 1 ? '1 day' : '$n days';

/// "Full, until 31 Mar 2027" - the plan in one line, for Profile.
String planLine(SalonPlan plan, DateTime now) {
  final end = plan.paidUntil;
  return switch (plan.status(now)) {
    PlanStatus.noDate => '${plan.name} plan',
    PlanStatus.active => '${plan.name}, until ${packageDate(end!)}',
    PlanStatus.endingSoon => '${plan.name}, ends ${packageDate(end!)}',
    PlanStatus.ended => '${plan.name}, ended ${packageDate(end!)}',
  };
}

/// What each part of the app is called, and what it does for the salon.
({IconData icon, String title, String what}) _about(SalonFeature f) => switch (f) {
      SalonFeature.clients => (icon: PhosphorIconsRegular.usersThree, title: 'Client list', what: 'Visits, birthdays, notes and who is due back'),
      SalonFeature.appointments => (icon: PhosphorIconsRegular.calendarBlank, title: 'Appointments', what: 'Book clients and start the bill from the booking'),
      SalonFeature.products => (icon: PhosphorIconsRegular.package, title: 'Products and stock', what: 'Sell products and see what is running low'),
      SalonFeature.packages => (icon: PhosphorIconsRegular.ticket, title: 'Packages and offers', what: 'Prepaid packages and discounts'),
      SalonFeature.expenses => (icon: PhosphorIconsRegular.wallet, title: 'Expenses', what: 'All your costs, month by month'),
      SalonFeature.attendance => (icon: PhosphorIconsRegular.userCheck, title: 'Attendance and leave', what: 'Who is in, late, on leave or on holiday'),
      SalonFeature.pay => (icon: PhosphorIconsRegular.money, title: 'Commission and salaries', what: 'Worked out from the bills, with salary slips'),
      SalonFeature.reports => (icon: PhosphorIconsRegular.chartLineUp, title: 'Reports', what: 'Profit, busy hours and what to work on'),
      SalonFeature.whatsapp => (icon: kWhatsAppIcon, title: 'Automatic WhatsApp messages', what: 'Bills, birthday wishes and come-back reminders'),
      SalonFeature.frontDesk => (icon: PhosphorIconsRegular.identificationBadge, title: 'Receptionist login', what: 'The front desk bills without seeing pay or reports'),
      SalonFeature.branches => (icon: PhosphorIconsRegular.storefront, title: 'More than one branch', what: 'Own prices, stock and staff at each'),
    };

/// Which plan the salon is on, until when, and what it covers. Everything here
/// comes with the salon's own data; opening it reads nothing.
class YourPlanPage extends ConsumerWidget {
  const YourPlanPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = watchPlan(ref);
    final salon = ref.watch(appDataProvider).valueOrNull?.settings?.salonName ?? 'our salon';
    final now = DateTime.now();
    void ask(String text) => sendWhatsApp(ScaffoldMessenger.of(context), kSupportWhatsApp, text);

    final missing = [for (final f in SalonFeature.values) if (!plan.has(f)) f];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      child: DsColumns(children: [
        _PlanCard(
          plan: plan,
          now: now,
          onRenew: () => ask(plan.paidUntil == null
              ? 'Hi, until when is the Stylux ${plan.name} plan for $salon paid?'
              : 'Hi, please renew the Stylux ${plan.name} plan for $salon.'),
          onUpgrade: plan.isFull ? null : () => ask('Hi, we use Stylux Basic at $salon and would like to move to the Full plan.'),
        ),
        _card('What you have', [
          _row(PhosphorIconsRegular.receipt, 'Billing and dues', 'Bills, payments and money still due'),
          _row(PhosphorIconsRegular.scissors, 'Services and team', 'Your menu, prices and people'),
          _row(PhosphorIconsRegular.listChecks, 'Who did what', 'Each person\'s work, by day, week and month'),
          _row(PhosphorIconsRegular.coins, plan.isFull ? 'Daily closing' : 'End of day', 'Money in, money out, and the cash to count'),
          for (final f in SalonFeature.values)
            if (plan.has(f)) _row(_about(f).icon, _about(f).title, _about(f).what),
        ]),
        if (missing.isNotEmpty)
          _card('You can add', [
            for (final f in missing)
              _row(
                _about(f).icon,
                _about(f).title,
                _about(f).what,
                onAdd: () => ask('Hi, we use Stylux Basic at $salon and would like to add: ${_about(f).title}.'),
              ),
          ], note: 'Add only the ones you need. Adding sends us a WhatsApp message; we tell you the price first.'),
        _card('Good to know', [
          _answer('What happens on the last day?',
              'Nothing switches off by itself, and your bills and clients are never deleted. Please renew in time so we can keep supporting your salon.'),
          _answer('How do I renew or change my plan?', 'Use the buttons on the plan card. They open WhatsApp with the message ready to send to us.'),
          _answer('What if I move to a smaller plan?', 'Some pages are hidden. What you saved in them stays, and comes back if you add them again.'),
        ]),
      ]),
    );
  }

  Widget _card(String title, List<Widget> rows, {String? note}) => DsCard(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DsSectionTitle(title),
            if (note != null) ...[
              const SizedBox(height: 4),
              Text(note, style: const TextStyle(fontSize: 13, height: 1.4, color: AppTheme.slateLight)),
            ],
            const SizedBox(height: 6),
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const Divider(height: 1, color: AppTheme.bgMuted),
              row,
            ],
          ],
        ),
      );

  Widget _row(IconData icon, String title, String what, {VoidCallback? onAdd}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 20, color: onAdd == null ? AppTheme.primaryBlue : AppTheme.textMuted),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                  const SizedBox(height: 2),
                  Text(what, style: const TextStyle(fontSize: 13, height: 1.35, color: AppTheme.slateLight)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (onAdd == null)
              const Icon(PhosphorIconsBold.check, size: 16, color: AppTheme.accentGreen, semanticLabel: 'Included')
            else
              TextButton(onPressed: onAdd, child: Text('Add', semanticsLabel: 'Add $title')),
          ],
        ),
      );

  Widget _answer(String q, String a) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(q, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
            const SizedBox(height: 4),
            Text(a, style: const TextStyle(fontSize: 13, height: 1.45, color: AppTheme.slateMedium)),
          ],
        ),
      );
}

/// The plan's name, how long is left, and the one thing to do about it.
class _PlanCard extends StatelessWidget {
  final SalonPlan plan;
  final DateTime now;
  final VoidCallback onRenew;
  final VoidCallback? onUpgrade;

  const _PlanCard({required this.plan, required this.now, required this.onRenew, this.onUpgrade});

  @override
  Widget build(BuildContext context) {
    final status = plan.status(now);
    final left = plan.daysLeft(now) ?? 0;
    final end = plan.paidUntil == null ? '' : packageDate(plan.paidUntil!);
    final (pill, tone) = switch (status) {
      PlanStatus.noDate || PlanStatus.active => ('Active', AppTheme.onNavyGood),
      PlanStatus.endingSoon => ('Ending soon', AppTheme.onNavyDue),
      PlanStatus.ended => ('Ended', AppTheme.onNavyBad),
    };
    final (big, small) = switch (status) {
      PlanStatus.noDate => ('Active', 'No end date is set for your salon yet.'),
      PlanStatus.ended => ('Ended ${_days(-left)} ago', 'It was paid until $end. Please renew.'),
      _ when left == 0 => ('Ends today', 'Paid until $end'),
      _ => ('${_days(left)} left', 'Paid until $end'),
    };
    final addOns = plan.isFull ? 0 : SalonFeature.values.where(plan.has).length;
    return DsCard(
      color: AppTheme.primaryDarker,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${plan.name} plan${addOns == 0 ? '' : ' + $addOns extra${addOns == 1 ? '' : 's'}'}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.onNavyMuted),
                ),
              ),
              if (status != PlanStatus.noDate)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: tone.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(99)),
                  child: Text(pill, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tone)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(big, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.6, height: 1.15, color: Colors.white)),
          const SizedBox(height: 4),
          Text(small, style: const TextStyle(fontSize: 14, height: 1.4, color: AppTheme.onNavyMuted)),
          if (status == PlanStatus.active || status == PlanStatus.endingSoon) ...[
            const SizedBox(height: 16),
            // How much of a year is left.
            DsProgressBar(value: left / 365, onNavy: true),
          ],
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton(
                style: const ButtonStyle(
                  backgroundColor: WidgetStatePropertyAll(Colors.white),
                  foregroundColor: WidgetStatePropertyAll(AppTheme.primaryDarker),
                ),
                onPressed: onRenew,
                child: Text(status == PlanStatus.noDate ? 'Ask for my end date' : 'Renew plan'),
              ),
              if (onUpgrade != null)
                OutlinedButton(
                  style: ButtonStyle(
                    backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
                    foregroundColor: const WidgetStatePropertyAll(Colors.white),
                    side: WidgetStatePropertyAll(BorderSide(color: Colors.white.withValues(alpha: 0.4))),
                  ),
                  onPressed: onUpgrade,
                  child: const Text('Upgrade to Full'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
