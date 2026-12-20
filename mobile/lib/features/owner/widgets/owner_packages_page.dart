import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/client_package.dart';
import '../../../data/models.dart';
import '../../../data/money.dart';
import '../../../data/offer.dart' show offerDayLabel;
import '../../../data/text_case.dart';
import '../../../theme.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/searchable_picker.dart';
import '../../auth/auth_provider.dart';
import 'owner_offers.dart';

String packageDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String _shortPkgDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]}';
}

String _planAmounts(PackagePlan p) => 'Pay ${formatInr(p.pay)}, get ${formatInr(p.worth)}';

/// Its name, or the amounts when the owner gave it none.
String planLabel(PackagePlan p) => p.name.isEmpty ? _planAmounts(p) : p.name;

String planDetail(PackagePlan p) => [
      if (p.name.isNotEmpty) _planAmounts(p),
      'Valid for ${p.months} month${p.months == 1 ? '' : 's'}',
    ].join(' · ');

void _snack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), backgroundColor: error ? AppTheme.accentRed : AppTheme.accentGreen),
  );
}

String _reason(Object e) => e.toString().replaceFirst('Exception: ', '');

/// Menu > Packages & offers: the packages on sale and Sell, the offers, and
/// who still has credit.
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
    final usable = [for (final p in held) if (p.isUsableAt(now)) p];
    final finished = [for (final p in held.reversed) if (!p.isUsableAt(now)) p];
    final credit = usable.fold(0.0, (t, p) => t + p.balance);
    final holders = {for (final p in usable) p.customerId}.length;
    final ending = usable.where((p) => p.expiresAt.difference(now).inDays <= 30).fold(0.0, (t, p) => t + p.balance);
    final clients = {for (final c in [...state.customers, ...state.archivedCustomers]) c.id: c.name};
    final owner = ref.watch(authControllerProvider).isOwner;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width >= 1200 ? 1440 : 720),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + MediaQuery.of(context).padding.bottom),
          // Packages, offers, who still has credit - side by side when they fit.
          child: DsColumns(gap: 22, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DsCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Packages',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                            ),
                          ),
                          if (owner)
                            TextButton(
                              onPressed: () => _showPlanDialog(context, ref, plans),
                              child: const Text('+ Add package'),
                            ),
                        ],
                      ),
                    ),
                    if (plans.isEmpty)
                      const _Note('The client pays now and gets more to spend later, like pay ₹5,000 and get ₹6,000.')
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
            ]),
            OffersCard(state: state),
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                  'Client balances',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                ),
              ),
              if (usable.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    [
                      '$holders client${holders == 1 ? '' : 's'} can still spend ${formatInr(credit)}',
                      if (ending > 0) '${formatInr(ending)} ends within 30 days',
                    ].join(' · '),
                    style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium),
                  ),
                ),
              DsCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (usable.isEmpty) const _Note('Packages you sell show here until the credit is used.'),
                    for (final (i, p) in usable.indexed) ...[
                      if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
                      _balanceRow(clients[p.customerId] ?? 'Unknown client', p, now),
                    ],
                    if (finished.isNotEmpty)
                      ExpansionTile(
                        title: Text('Used up or expired (${finished.length})',
                            style: const TextStyle(fontSize: 14, color: AppTheme.slateMedium)),
                        shape: const Border(),
                        children: [
                          for (final p in finished) _balanceRow(clients[p.customerId] ?? 'Unknown client', p, now),
                        ],
                      ),
                  ],
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _planRow(PackagePlan p, VoidCallback? onEdit) {
    const small = TextStyle(fontSize: 12.5, color: AppTheme.slateLight);
    final onSale = p.onSaleAt(DateTime.now());
    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    planLabel(p),
                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                  ),
                  Text(planDetail(p), style: small),
                  if (p.note.isNotEmpty) Text(p.note, style: small),
                  if (p.until != null)
                    Text(onSale ? 'On sale until ${offerDayLabel(p.until!)}' : 'Sale ended ${offerDayLabel(p.until!)}',
                        style: small),
                ],
              ),
            ),
            if (p.worth > p.pay) ...[
              const SizedBox(width: 8),
              DsPill('${formatInr(p.worth - p.pay)} extra', color: AppTheme.primaryBlue),
            ],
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
    final name = TextEditingController(text: existing?.name ?? '');
    final note = TextEditingController(text: existing?.note ?? '');
    var until = existing?.until;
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

    showAppDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          title: existing == null ? 'Add package' : 'Edit package',
          subtitle: 'Packages already sold keep the terms they were sold on.',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                inputFormatters: kCapitalFirst,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 40,
                decoration: appDialogFieldDecoration(label: 'Package name (optional)', hint: 'e.g. Diwali package')
                    .copyWith(counterText: ''),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pay,
                keyboardType: TextInputType.number,
                decoration: appDialogFieldDecoration(label: 'Client pays (₹) *',),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: worth,
                keyboardType: TextInputType.number,
                decoration: appDialogFieldDecoration(label: 'Services worth (₹) *',),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: months,
                keyboardType: TextInputType.number,
                decoration: appDialogFieldDecoration(label: 'Valid for (months) *',),
              ),
              const SizedBox(height: 12),
              DayField(
                label: 'Sell it until (optional)',
                empty: 'No end',
                day: until,
                onChanged: (d) => setDialogState(() => until = d),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: note,
                inputFormatters: kCapitalFirst,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 120,
                maxLines: 2,
                decoration: appDialogFieldDecoration(label: 'Note (optional)', hint: 'e.g. Ask for it at the front desk'),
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
            onSubmit: () {
              final plan = PackagePlan(
                pay: double.tryParse(pay.text.trim()) ?? 0,
                worth: double.tryParse(worth.text.trim()) ?? 0,
                months: int.tryParse(months.text.trim()) ?? 0,
                name: name.text.trim(),
                note: note.text.trim(),
                until: until,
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
  final now = DateTime.now();
  final plans = [...?state?.settings?.packagePlans.where((p) => p.onSaleAt(now))];
  if (state == null || plans.isEmpty) {
    _snack(context, 'No package is on sale. Add one in Menu > Packages & offers.', error: true);
    return;
  }
  var client = customer;
  var plan = plans.first;
  var method = 'UPI';
  var selling = false;

  showAppDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AppDialog(
        title: 'Sell package',
        subtitle: 'The credit is for this client only.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Builder(builder: (field) => InkWell(
              onTap: customer != null
                  ? null
                  : () async {
                      final picked = await showSearchablePicker<Customer>(
                        context: ctx,
                        anchor: field,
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
                decoration: appDialogFieldDecoration(label: 'Client *',),
                child: Text(client?.name ?? '', style: const TextStyle(fontSize: 14, color: AppTheme.slateDark)),
              ),
            )),
            const SizedBox(height: 12),
            for (final option in plans)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SelectRow(
                  title: planLabel(option),
                  subtitle: planDetail(option),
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
    final canSell = state.settings?.packagePlans.any((p) => p.onSaleAt(now)) ?? false;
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
