import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/client_package.dart';
import '../../../data/models.dart';
import '../../../data/money.dart';
import '../../../theme.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/searchable_picker.dart';
import '../../auth/auth_provider.dart';

String packageDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String _shortPkgDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]}';
}

String planLabel(PackagePlan p) => 'Pay ${formatInr(p.pay)}, get ${formatInr(p.worth)}';

String planValidity(PackagePlan p) => 'Valid for ${p.months} month${p.months == 1 ? '' : 's'}';

void _snack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), backgroundColor: error ? AppTheme.accentRed : AppTheme.accentGreen),
  );
}

String _reason(Object e) => e.toString().replaceFirst('Exception: ', '');

/// Menu > Packages: Plans on offer, Sell a package CTA, and Client balances.
class OwnerPackagesPage extends ConsumerWidget {
  const OwnerPackagesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(appDataProvider).when(
          loading: () => const AppLoadingView(),
          error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
          data: (state) => _buildBody(context, ref, state),
        );
  }

  Widget _buildBody(BuildContext context, WidgetRef ref, AppData state) {
    final plans = state.settings?.packagePlans ?? const <PackagePlan>[];
    final now = DateTime.now();
    final held = [...state.clientPackages]..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
    final clients = {for (final c in [...state.customers, ...state.archivedCustomers]) c.id: c.name};
    final owner = ref.watch(authControllerProvider).isOwner;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + MediaQuery.of(context).padding.bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DsCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Plans on offer',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                            ),
                          ),
                          if (owner)
                            GestureDetector(
                              onTap: () => _showPlanDialog(context, ref, plans),
                              child: const Text(
                                '+ Add',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppTheme.primaryBlue),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (plans.isEmpty)
                      const _Note('No packages yet. Tap + Add to offer prepaid credit.')
                    else
                      for (var i = 0; i < plans.length; i++) ...[
                        if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
                        _planRow(plans[i], owner ? () => _showPlanDialog(context, ref, plans, index: i) : null),
                      ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: () => showSellPackageDialog(context, ref),
                  child: const Text('Sell a package'),
                ),
              ),
              const SizedBox(height: 22),
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                  'Client balances',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                ),
              ),
              DsCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (held.isEmpty)
                      const _Note('Packages you sell show here until the credit is used.')
                    else
                      for (var i = 0; i < held.length; i++) ...[
                        if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
                        _balanceRow(clients[held[i].customerId] ?? 'Unknown client', held[i], now),
                      ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _planRow(PackagePlan p, VoidCallback? onEdit) {
    final months = '${p.months} month${p.months == 1 ? '' : 's'}';
    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Pay ${formatInr(p.pay)} get ${formatInr(p.worth)} · $months',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: AppTheme.slateDark),
              ),
            ),
            if (onEdit != null) ...[
              const SizedBox(width: 12),
              const Text(
                'Edit',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppTheme.primaryBlue),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Name and expiry, a bar of what's left, then "₹X left of ₹Y".
  Widget _balanceRow(String name, ClientPackage p, DateTime now) {
    final usable = p.isUsableAt(now);
    final soon = usable && p.expiresAt.difference(now).inDays <= 30;
    final left = p.creditValue <= 0 ? 0.0 : (p.balance / p.creditValue).clamp(0.0, 1.0);
    final warnColor = !usable ? AppTheme.accentRed : (soon ? const Color(0xFFB45309) : AppTheme.slateLight);
    final barColor = !usable ? AppTheme.accentRed : (soon ? const Color(0xFFB45309) : AppTheme.primaryBlue);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                ),
              ),
              Text(
                '${usable ? 'expires' : 'expired'} ${_shortPkgDate(p.expiresAt)}',
                style: TextStyle(fontSize: 12.5, color: warnColor),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: left),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (_, t, _) => LinearProgressIndicator(
                value: t,
                minHeight: 6,
                backgroundColor: const Color(0xFFF1F2F4),
                color: barColor,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${formatInr(p.balance)} left of ${formatInr(p.creditValue)}',
            style: const TextStyle(
              fontSize: 12.5,
              color: AppTheme.slateLight,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  void _showPlanDialog(BuildContext context, WidgetRef ref, List<PackagePlan> plans, {int? index}) {
    final existing = index == null ? null : plans[index];
    final pay = TextEditingController(text: existing?.pay.toStringAsFixed(0) ?? '');
    final worth = TextEditingController(text: existing?.worth.toStringAsFixed(0) ?? '');
    final months = TextEditingController(text: existing?.months.toString() ?? '');
    var saving = false;

    Future<void> save(BuildContext ctx, void Function(void Function()) setState, List<PackagePlan> next) async {
      setState(() => saving = true);
      try {
        await ref.read(appDataProvider.notifier).savePackagePlans(next);
        if (ctx.mounted) Navigator.pop(ctx);
      } catch (e) {
        setState(() => saving = false);
        if (context.mounted) _snack(context, _reason(e), error: true);
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.ticket,
          title: existing == null ? 'Add Package' : 'Edit Package',
          subtitle: 'Packages already sold keep the terms they were sold on.',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pay,
                keyboardType: TextInputType.number,
                decoration: appDialogFieldDecoration(label: 'Client pays (₹) *', icon: PhosphorIconsRegular.currencyInr),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: worth,
                keyboardType: TextInputType.number,
                decoration: appDialogFieldDecoration(label: 'Services worth (₹) *', icon: PhosphorIconsRegular.gift),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: months,
                keyboardType: TextInputType.number,
                decoration: appDialogFieldDecoration(label: 'Valid for (months) *', icon: PhosphorIconsRegular.calendarBlank),
              ),
              if (existing != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: saving ? null : () => save(ctx, setDialogState, [...plans]..removeAt(index!)),
                    child: const Text('Stop offering this', style: TextStyle(color: AppTheme.accentRed)),
                  ),
                ),
            ],
          ),
          actions: AppDialogActions(
            submitLabel: 'Save',
            submitting: saving,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () {
              final plan = PackagePlan(
                pay: double.tryParse(pay.text.trim()) ?? 0,
                worth: double.tryParse(worth.text.trim()) ?? 0,
                months: int.tryParse(months.text.trim()) ?? 0,
              );
              final problem = plan.problem;
              if (problem != null) {
                _snack(context, problem, error: true);
                return;
              }
              final next = [...plans];
              if (index == null) {
                next.add(plan);
              } else {
                next[index] = plan;
              }
              save(ctx, setDialogState, next);
            },
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;

  const _Note(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(text, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
    );
  }
}

/// Sells a package, to [customer] or to a client picked here.
void showSellPackageDialog(BuildContext context, WidgetRef ref, {Customer? customer}) {
  final state = ref.read(appDataProvider).valueOrNull;
  final plans = state?.settings?.packagePlans ?? const <PackagePlan>[];
  if (state == null || plans.isEmpty) {
    _snack(context, 'Add a package under Menu > Packages first.', error: true);
    return;
  }
  var client = customer;
  var plan = plans.first;
  var method = 'UPI';
  var selling = false;

  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AppDialog(
        icon: PhosphorIconsRegular.ticket,
        title: 'Sell Package',
        subtitle: 'The credit is for this client only.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: customer != null
                  ? null
                  : () async {
                      final picked = await showSearchablePicker<Customer>(
                        context: ctx,
                        title: 'Choose a client',
                        items: state.customers,
                        labelOf: (c) => c.name,
                        subtitleOf: (c) => c.phone,
                        searchHint: 'Name or mobile number',
                      );
                      if (picked != null) setDialogState(() => client = picked);
                    },
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                isEmpty: client == null,
                decoration: appDialogFieldDecoration(label: 'Client *', icon: PhosphorIconsRegular.user),
                child: Text(client?.name ?? '', style: const TextStyle(fontSize: 14, color: AppTheme.slateDark)),
              ),
            ),
            const SizedBox(height: 12),
            for (final option in plans)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SelectRow(
                  title: planLabel(option),
                  subtitle: planValidity(option),
                  selected: identical(option, plan),
                  onTap: () => setDialogState(() => plan = option),
                ),
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                for (final (i, m) in const ['UPI', 'CASH'].indexed)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
                      child: _SelectRow(
                        title: paymentMethodLabel(m),
                        selected: method == m,
                        onTap: () => setDialogState(() => method = m),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        actions: AppDialogActions(
          submitLabel: 'Sell for ${formatInr(plan.pay)}',
          submitting: selling,
          onCancel: () => Navigator.pop(ctx),
          onSubmit: () async {
            final buyer = client;
            if (buyer == null) {
              _snack(context, 'Choose a client first.', error: true);
              return;
            }
            final branches = state.branches;
            final auth = ref.read(authControllerProvider);
            // The front desk sells for its own branch only.
            final branch = auth.isReceptionist
                ? auth.branchId ?? ''
                : branches.any((b) => b.id == buyer.branchId)
                    ? buyer.branchId
                    : (branches.isEmpty ? '' : branches.first.id);
            setDialogState(() => selling = true);
            try {
              final sold = await ref.read(appDataProvider.notifier).sellPackage(
                    customerId: buyer.id,
                    branchId: branch,
                    plan: plan,
                    paymentMethod: method,
                  );
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                _snack(context, '${formatInr(sold.creditValue)} credit added for ${buyer.name}.');
              }
            } catch (e) {
              setDialogState(() => selling = false);
              if (context.mounted) _snack(context, _reason(e), error: true);
            }
          },
        ),
      ),
    ),
  );
}

class _SelectRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _SelectRow({required this.title, this.subtitle, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppTheme.primaryLight : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? AppTheme.primaryBlue : AppTheme.borderSubtle, width: selected ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
              if (subtitle != null)
                Text(subtitle!, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A client's package credit on their page, and where the next one is sold.
class ClientPackageStrip extends ConsumerWidget {
  final Customer customer;

  const ClientPackageStrip({super.key, required this.customer});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appDataProvider).valueOrNull;
    if (state == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final packages = usablePackages(state.clientPackages, customer.id, now);
    final canSell = state.settings?.packagePlans.isNotEmpty ?? false;
    if (packages.isEmpty && !canSell) return const SizedBox.shrink();
    final credit = usableCredit(state.clientPackages, customer.id, now);

    final worth = packages.fold<double>(0, (t, p) => t + p.creditValue);
    return DsCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Package', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              ),
              if (canSell)
                TextButton(
                  onPressed: () => showSellPackageDialog(context, ref, customer: customer),
                  child: const Text('Sell package'),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: packages.isEmpty
                ? const Text('No package', style: TextStyle(fontSize: 13, color: AppTheme.slateLight))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DsProgressBar(value: worth <= 0 ? 0 : (credit / worth).clamp(0, 1).toDouble()),
                      const SizedBox(height: 8),
                      Text(
                        '${formatInr(credit)} left of ${formatInr(worth)} · expires ${packageDate(packages.first.expiresAt)}',
                        style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
