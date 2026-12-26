import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../data/app_data_provider.dart';
import '../../data/client_package.dart';
import '../../data/day_closing.dart';
import '../../data/expenses_provider.dart';
import '../../data/models.dart';
import '../../data/money.dart';
import '../../data/salon_plan.dart';
import '../../data/staff_advance.dart';
import '../../firebase/firestore_app_data.dart';
import '../../firebase/firestore_models.dart';
import '../../firebase/salon_auth.dart';
import '../../firebase/salon_firestore.dart';
import '../../theme.dart';
import '../../widgets/totals_lock.dart';
import '../../widgets/app_page_header.dart';
import '../../widgets/app_sub_page.dart';
import '../../widgets/branch_button.dart';
import '../../widgets/ds.dart';
import '../auth/auth_provider.dart';
import '../owner/widgets/owner_billing_inventory_expenses_tab.dart' show deleteExpense;

/// [onAddExpense] puts the button in its header, for a salon that lists each
/// expense. Basic enters the day's total on the page instead.
Future<void> openDailyClosing(BuildContext context, {String title = 'Daily closing', VoidCallback? onAddExpense}) => openAppSubPage(
      context,
      title: title,
      subtitle: 'Money in, money out, and cash to count',
      actions: [
        if (onAddExpense != null)
          AppPageAction(icon: PhosphorIconsBold.plus, label: 'Expense', tooltip: 'Add an expense', onTap: onAddExpense),
      ],
      child: const DailyClosingPage(),
    );

SalonFirestore? _fs(Ref ref) {
  final app = SalonAuth.currentApp(ref.watch(authControllerProvider).salonId ?? '');
  return app == null ? null : SalonFirestore(app);
}

final closingPaymentsProvider = StreamProvider.autoDispose.family<List<FSPayment>, DateTime>(
    (ref, day) => _fs(ref)?.watchPaymentsOn(day) ?? Stream.value(const []));

final closingPackagesProvider = StreamProvider.autoDispose.family<List<ClientPackage>, DateTime>(
    (ref, day) => _fs(ref)?.watchPackagesSoldOn(day) ?? Stream.value(const []));

final closingExpensesProvider = StreamProvider.autoDispose.family<List<Expense>, DateTime>((ref, day) {
  final auth = ref.watch(authControllerProvider);
  return _fs(ref)
          ?.watchExpensesOn(day, branchId: auth.isReceptionist ? auth.branchId ?? '' : null)
          .map((l) => l.map(expenseFromFS).toList()) ??
      Stream.value(const []);
});

/// Saves a day's expenses as one figure.
final saveDayExpensesProvider = Provider<Future<void> Function(DateTime day, double amount)>((ref) => (day, amount) async {
      final fs = _fs(ref);
      if (fs == null) throw Exception('Not ready yet - try again in a moment');
      await fs.setDayExpenses(day, amount);
      ref.invalidate(expensesProvider);
    });

/// The bills behind [ids] (comma-joined): old dues paid today whose bill is
/// older than the ones sign-in loads. Another branch's is refused to the
/// front desk and simply isn't hers to count; any other failure is an error,
/// never a quietly smaller figure.
final closingOldBillsProvider = FutureProvider.autoDispose.family<List<Bill>, String>((ref, ids) async {
  final fs = _fs(ref);
  if (fs == null || ids.isEmpty) return const [];
  final desk = ref.read(authControllerProvider).isReceptionist;
  final found = await Future.wait(ids.split(',').map((id) async {
    try {
      return await fs.getBill(id);
    } on FirebaseException catch (e) {
      if (desk && e.code == 'permission-denied') return null;
      rethrow;
    }
  }));
  return [
    for (final b in found)
      if (b != null && !b.cancelled) billFromFS(b, items: const []),
  ];
});

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class DailyClosingPage extends ConsumerStatefulWidget {
  const DailyClosingPage({super.key});

  @override
  ConsumerState<DailyClosingPage> createState() => _DailyClosingPageState();
}

class _DailyClosingPageState extends ConsumerState<DailyClosingPage> {
  // null = today, so a page left open past midnight moves on by itself.
  DateTime? _picked;
  String? _branchId;
  final _opening = TextEditingController();
  final _counted = TextEditingController();

  @override
  void dispose() {
    _opening.dispose();
    _counted.dispose();
    super.dispose();
  }

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  void _step(DateTime day, int by) => setState(() {
        final next = DateTime(day.year, day.month, day.day + by);
        _picked = next == _today ? null : next;
        // The counted cash was the other day's.
        _opening.clear();
        _counted.clear();
      });

  /// Whether the loaded bills hold all of [day]'s.
  bool _covers(AppData s, DateTime day) =>
      s.loadedBillCount < SalonFirestore.billsPageSize ||
      [...s.bills, ...s.cancelledBills].any((b) => b.createdAt != null && b.createdAt!.isBefore(day));

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appDataProvider).valueOrNull;
    if (state == null) return const Center(child: CircularProgressIndicator());
    if (ref.watch(totalsHiddenProvider)) return const TotalsLockedPage();
    final auth = ref.watch(authControllerProvider);
    final day = _picked ?? _today;
    final branch = auth.isReceptionist ? auth.branchId ?? '' : _branchId;
    final yesterday = DateTime(day.year, day.month, day.day - 1);

    final payments = ref.watch(closingPaymentsProvider(day));
    final packages = ref.watch(closingPackagesProvider(day));
    final expenses = ref.watch(closingExpensesProvider(day));
    final advances = ref.watch(staffAdvancesProvider);
    final loaded = [...state.bills, ...state.olderUnpaidBills];
    final known = {for (final b in [...loaded, ...state.cancelledBills]) b.id};
    final missing = ({
      for (final p in payments.valueOrNull ?? const <FSPayment>[])
        if (!known.contains(p.billId)) p.billId,
    }.toList()
          ..sort())
        .join(',');
    final older = ref.watch(closingOldBillsProvider(missing));

    final parts = <AsyncValue<Object?>>[payments, packages, expenses, advances, older];
    final Widget body;
    if (parts.any((p) => p.hasError)) {
      // Part of the money would be a wrong total, so no total at all.
      body = DsCard(
        child: Column(children: [
          const Text("Couldn't load all of this day's money, so there's no total to show. Check the connection and try again.",
              textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppTheme.slateMedium)),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () {
              ref.invalidate(closingPaymentsProvider);
              ref.invalidate(closingPackagesProvider);
              ref.invalidate(closingExpensesProvider);
              ref.invalidate(closingOldBillsProvider);
              ref.invalidate(staffAdvancesProvider);
            },
            child: const Text('Try again'),
          ),
        ]),
      );
    } else if (parts.any((p) => !p.hasValue)) {
      body = const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    } else {
      final names = {for (final c in state.customers) c.id: c.name};
      final closing = dayClosing(
        day: day,
        branchId: branch,
        bills: [...older.requireValue, ...loaded],
        payments: [
          for (final p in payments.requireValue) (billId: p.billId, amount: p.amount, method: p.method),
        ],
        packages: packages.requireValue,
        expenses: expenses.requireValue,
        advances: advances.requireValue,
        clientName: (id) => names[id] ?? 'Client',
        staffName: (id) => state.employeeById(id)?.name ?? 'Staff',
      );
      final spent = expenses.requireValue.where((e) => e.id == dayExpenseId(day)).firstOrNull?.amount ?? 0;
      body = ClosingFigures(
        closing: closing,
        simple: !state.plan.isFull,
        // It has no branch, so it is entered (and counted) for the whole salon.
        dayExpenses: auth.isOwner && branch == null && !state.plan.has(SalonFeature.expenses)
            ? DayExpensesCard(key: ValueKey(day), day: day, saved: spent)
            : null,
        opening: _opening,
        counted: _counted,
        onCount: () => setState(() {}),
        onRemove: auth.isOwner ? (e) => deleteExpense(context, ref, e) : null,
        notes: _notes(state, day, branch, closing, isOwner: auth.isOwner),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DsCard(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(children: [
                    IconButton(
                      tooltip: 'Day before',
                      onPressed: _covers(state, yesterday) ? () => _step(day, -1) : null,
                      icon: const Icon(PhosphorIconsBold.caretLeft, size: 16),
                    ),
                    Expanded(
                      child: Text(
                        '${day == _today ? 'Today, ' : '${_days[day.weekday - 1]}, '}${day.day} ${_months[day.month - 1]}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next day',
                      onPressed: day == _today ? null : () => _step(day, 1),
                      icon: const Icon(PhosphorIconsBold.caretRight, size: 16),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                if (auth.isOwner)
                  BranchFilter(
                    value: _branchId,
                    title: 'Close the day for',
                    pill: true,
                    onChanged: (id) => setState(() => _branchId = id),
                  ),
                body,
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// What the figures can't know, said plainly.
  List<String> _notes(AppData s, DateTime day, String? branch, DayClosing c, {required bool isOwner}) {
    bool on(DateTime? at) => at != null && DateTime(at.year, at.month, at.day) == day;
    final replaced = {for (final b in s.bills) b.replacesInvoice};
    return [
      for (final b in s.cancelledBills)
        if (on(b.cancelledAt) &&
            !on(b.createdAt) &&
            (branch == null || b.branchId == branch) &&
            !replaced.contains(b.invoiceNumber) &&
            b.amountPaid - b.packageAmount > 0.009)
          '${b.invoiceNumber} from an earlier day was cancelled. If you gave back ${formatInr(b.amountPaid - b.packageAmount)} in cash, the drawer is that much less.',
      if (!isOwner) 'Expenses the owner logged are not counted here.',
      if (isOwner && branch != null) 'Expenses you logged yourself have no branch, so they show only under All branches.',
      'Salaries are not counted here.',
    ];
  }
}

/// The figures of one day's [closing].
class ClosingFigures extends StatelessWidget {
  final DayClosing closing;
  final TextEditingController opening;
  final TextEditingController counted;
  final VoidCallback onCount;
  final List<String> notes;

  /// Basic: what is left after expenses leads, not the cash.
  final bool simple;

  /// Where the day's expenses are typed as one total (Basic).
  final Widget? dayExpenses;

  /// Takes a mistyped expense off; null for the front desk, who can't.
  final ValueChanged<Expense>? onRemove;

  const ClosingFigures({
    super.key,
    required this.closing,
    required this.opening,
    required this.counted,
    required this.onCount,
    this.notes = const [],
    this.onRemove,
    this.simple = false,
    this.dayExpenses,
  });

  static const _muted = TextStyle(fontSize: 13, color: AppTheme.slateLight, height: 1.4);

  @override
  Widget build(BuildContext context) {
    final c = closing;
    final cash = c.left('CASH');
    final methods = {'CASH', 'UPI', for (final l in c.lines) l.method};
    final came = c.total(out: false), spent = c.total(out: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DsCard(
          color: AppTheme.primaryDarker,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(simple ? 'Left after expenses' : 'Cash from this day', style: const TextStyle(fontSize: 13, color: AppTheme.onNavyMuted)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(formatInr(simple ? came - spent : cash),
                    key: Key(simple ? 'closingLeft' : 'closingCash'),
                    style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: -1)),
              ),
              Text(
                simple
                    ? '${formatInr(came)} came in, ${formatInr(spent)} spent'
                    : '${formatInr(c.total(method: 'CASH', out: false))} in, ${formatInr(c.total(method: 'CASH', out: true))} out',
                style: const TextStyle(fontSize: 13, color: AppTheme.onNavyMuted),
              ),
              for (final m in methods)
                if (simple || m != 'CASH') ...[
                  const SizedBox(height: 12),
                  Divider(height: 1, color: Colors.white.withValues(alpha: 0.16)),
                  const SizedBox(height: 12),
                  Row(children: [
                    Text(paymentMethodLabel(m), style: const TextStyle(fontSize: 14, color: Colors.white)),
                    const SizedBox(width: 12),
                    Expanded(child: Text(
                      '${formatInr(c.total(method: m, out: false))} in'
                      '${c.total(method: m, out: true) > 0 ? ', ${formatInr(c.total(method: m, out: true))} out' : ''}',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
                    )),
                  ]),
                ],
              if (!simple && spent > 0) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: Colors.white.withValues(alpha: 0.16)),
                const SizedBox(height: 12),
                Row(children: [
                  const Expanded(child: Text('Left after money out', style: TextStyle(fontSize: 14, color: Colors.white))),
                  const SizedBox(width: 12),
                  Text(formatInr(came - spent),
                      key: const Key('closingLeft'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                ]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        DsColumns(children: [
          if (dayExpenses != null) dayExpenses!,
          _count(cash),
          _lines('Money in', const [
            (MoneyKind.bill, "This day's bills"),
            (MoneyKind.due, 'Old dues paid'),
            (MoneyKind.package, 'Packages sold'),
          ], 'No money came in on this day'),
          _lines('Money out', const [
            (MoneyKind.expense, 'Expenses'),
            (MoneyKind.advance, 'Salary advances'),
          ], 'Nothing was paid out on this day'),
          DsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < notes.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  Text(notes[i], style: _muted),
                ],
              ],
            ),
          ),
        ]),
      ],
    );
  }

  Widget _count(double cash) {
    final open = double.tryParse(opening.text.trim()) ?? 0;
    final have = double.tryParse(counted.text.trim());
    final expected = open + cash;
    final diff = have == null ? 0.0 : ((have - expected) * 100).round() / 100;
    Widget field(String key, String label, TextEditingController c) => TextField(
          key: Key(key),
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => onCount(),
          decoration: InputDecoration(labelText: label),
        );
    return DsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DsSectionTitle('Count the drawer'),
          const SizedBox(height: 12),
          field('closingOpening', 'Cash at the start of the day (₹)', opening),
          const SizedBox(height: 12),
          field('closingCounted', 'Cash counted now (₹)', counted),
          const SizedBox(height: 8),
          DsValueRow(label: 'There should be', value: formatInr(expected), emphasise: true),
          if (have != null)
            DsValueRow(
              label: diff == 0 ? 'It matches' : (diff < 0 ? 'Short by' : 'Extra'),
              value: diff == 0 ? '✓' : formatInr(diff.abs()),
              emphasise: true,
              valueColor: diff == 0 ? AppTheme.accentGreen : (diff < 0 ? AppTheme.accentRed : AppTheme.accentAmber),
            ),
          const Text('Only a check for you. It is not saved.', style: _muted),
        ],
      ),
    );
  }

  Widget _lines(String title, List<(MoneyKind, String)> kinds, String empty) {
    final used = [for (final k in kinds) if (closing.of(k.$1).isNotEmpty) k];
    return DsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DsSectionTitle(title),
          if (used.isEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(empty, style: _muted)),
          for (final (kind, label) in used) ...[
            const SizedBox(height: 8),
            DsValueRow(label: label, value: formatInr(closing.total(kind: kind)), emphasise: true),
            for (final l in closing.of(kind))
              Row(children: [
                Expanded(child: DsValueRow(label: '${l.title} · ${paymentMethodLabel(l.method)}', value: formatInr(l.amount))),
                if (l.expense case final e? when onRemove != null && !e.id.startsWith('day_'))
                  IconButton(
                    tooltip: 'Remove ${e.title}',
                    onPressed: () => onRemove!(e),
                    icon: const Icon(PhosphorIconsRegular.trash, size: 16, color: AppTheme.slateLight),
                  ),
              ]),
          ],
        ],
      ),
    );
  }
}

/// The day's expenses, typed as one total and taken off what came in.
class DayExpensesCard extends ConsumerStatefulWidget {
  final DateTime day;
  final double saved;

  const DayExpensesCard({super.key, required this.day, required this.saved});

  @override
  ConsumerState<DayExpensesCard> createState() => _DayExpensesCardState();
}

class _DayExpensesCardState extends ConsumerState<DayExpensesCard> {
  late final _amount = TextEditingController(text: _text);
  String? _error;
  bool _busy = false;

  String get _text => widget.saved > 0 ? widget.saved.toStringAsFixed(widget.saved % 1 == 0 ? 0 : 2) : '';

  @override
  void didUpdateWidget(DayExpensesCard old) {
    super.didUpdateWidget(old);
    // Saved here, or changed on another device.
    if (widget.saved != old.saved && _amount.text != _text) _amount.text = _text;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final typed = _amount.text.trim();
    // Emptying the box takes a saved total off again.
    final amount = typed.isEmpty && widget.saved > 0 ? 0.0 : double.tryParse(typed);
    if (amount == null || amount >= 10000000) return setState(() => _error = 'Enter the total amount');
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await ref.read(saveDayExpensesProvider)(widget.day, amount);
      messenger.showSnackBar(const SnackBar(content: Text('Expenses saved'), backgroundColor: AppTheme.accentGreen));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppTheme.accentRed));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => DsCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DsSectionTitle("The day's expenses"),
            const SizedBox(height: 12),
            TextField(
              key: const Key('dayExpenses'),
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(labelText: 'Total spent (₹)', errorText: _error),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('saveDayExpenses'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving...' : 'Save'),
            ),
            const SizedBox(height: 8),
            const Text('One total for the day, counted as paid in cash. Change it any time.', style: ClosingFigures._muted),
          ],
        ),
      );
}
