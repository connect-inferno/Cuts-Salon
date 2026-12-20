import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../../data/money.dart';
import '../../../data/salary_provider.dart';
import '../../../theme.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/pay_period_picker.dart';

const _kMonths = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

String _period(int month, int year) => '${_kMonths[month - 1]} $year';

void _say(BuildContext context, String text, {bool bad = false}) => ScaffoldMessenger.of(context)
    .showSnackBar(SnackBar(content: Text(text), backgroundColor: bad ? AppTheme.accentRed : AppTheme.accentGreen));

/// One person's salary slips on the owner's staff page: make one, mark it
/// paid, look back. Their own Earnings page lists the same slips.
class SalarySlipsCard extends ConsumerStatefulWidget {
  final EmployeeProfile employee;

  const SalarySlipsCard({super.key, required this.employee});

  @override
  ConsumerState<SalarySlipsCard> createState() => _SalarySlipsCardState();
}

class _SalarySlipsCardState extends ConsumerState<SalarySlipsCard> {
  bool _all = false;

  Future<void> _markPaid(SalaryRecord r) async {
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Mark as paid?',
        actions: AppDialogActions(
          cancelLabel: 'Not yet',
          submitLabel: 'Mark paid',
          onSubmit: () => Navigator.pop(ctx, true),
        ),
        child: Text(
          '${_period(r.month, r.year)} salary of ${formatInr(r.totalPaid)} to ${widget.employee.name}. '
          "The slip can't be changed after this.",
          style: const TextStyle(fontSize: 14, color: AppTheme.slateMedium, height: 1.4),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(salaryRecordsProvider.notifier).markPaid(r.id);
    } catch (e) {
      if (mounted) _say(context, e.toString().replaceFirst('Exception: ', ''), bad: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(salaryRecordsProvider);
    final slips = (loaded.valueOrNull ?? const <SalaryRecord>[])
        .where((r) => r.employeeId == widget.employee.id)
        .toList()
      ..sort((a, b) => (b.year * 12 + b.month).compareTo(a.year * 12 + a.month));
    final note = loaded.hasError && !loaded.hasValue
        ? "Couldn't load the slips. Pull down to try again."
        : !loaded.hasValue
            ? 'Loading...'
            : widget.employee.payMissing
                ? 'Set their pay first, then you can make a slip.'
                : slips.isEmpty
                    ? 'No slips yet. Make one when you pay their salary.'
                    : null;
    return DsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Expanded(
              child: Text('Salary slips',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
            ),
            TextButton(
              key: const Key('makeSlip'),
              onPressed: !loaded.hasValue || widget.employee.payMissing
                  ? null
                  : () => showAppDialog<void>(
                        context: context,
                        builder: (_) => _MakeSlip(employee: widget.employee, slips: slips),
                      ),
              child: const Text('+ Make slip'),
            ),
          ]),
          if (note != null) Text(note, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
          for (final r in _all ? slips : slips.take(3)) _row(r),
          if (slips.length > 3 && !_all)
            TextButton(onPressed: () => setState(() => _all = true), child: Text('Show all ${slips.length}')),
        ],
      ),
    );
  }

  Widget _row(SalaryRecord r) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.only(top: 10),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.borderSubtle))),
        child: Row(
          children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${_period(r.month, r.year)} · ${formatInr(r.totalPaid)}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                const SizedBox(height: 2),
                Text(
                  'Base ${formatInr(r.baseSalary)} + Commission ${formatInr(r.commissionEarned)}'
                  '${r.deductions > 0 ? ' - Leave and late ${formatInr(r.deductions)}' : ''}',
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            if (r.status == 'PAID')
              const DsPill('Paid', color: AppTheme.accentGreen)
            else
              OutlinedButton(
                onPressed: () => _markPaid(r),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                child: const Text('Mark paid'),
              ),
          ],
        ),
      );
}

class _MakeSlip extends ConsumerStatefulWidget {
  final EmployeeProfile employee;
  final List<SalaryRecord> slips;

  const _MakeSlip({required this.employee, required this.slips});

  @override
  ConsumerState<_MakeSlip> createState() => _MakeSlipState();
}

class _MakeSlipState extends ConsumerState<_MakeSlip> {
  final _now = DateTime.now();
  late int _month = _now.month;
  late int _year = _now.year;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(appDataProvider.notifier)
          .generateSalary(month: _month, year: _year, employeeId: widget.employee.id);
      if (!mounted) return;
      Navigator.pop(context);
      _say(context, '${_period(_month, _year)} slip made for ${widget.employee.name}.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final made = widget.slips.where((r) => r.month == _month && r.year == _year).firstOrNull;
    final paid = made?.status == 'PAID';
    return AppDialog(
      title: made == null || paid ? 'Make salary slip' : 'Update salary slip',
      subtitle: widget.employee.name,
      actions: AppDialogActions(
        key: const Key('saveSlip'),
        submitLabel: made == null || paid ? 'Make slip' : 'Update slip',
        submitting: _saving,
        onSubmit: paid ? null : _save,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PayPeriodPicker(
            month: _month,
            year: _year,
            now: _now,
            onChanged: (m, y) => setState(() {
              _month = m;
              _year = y;
            }),
          ),
          const SizedBox(height: 14),
          Text(
            paid
                ? '${_period(_month, _year)} is already paid, so its slip can\'t be changed.'
                : "Base salary plus that month's commission, less unpaid leave and late days. "
                    "The commission then stops showing as owed, and that can't be undone. "
                    'You can update the slip until you mark it paid.',
            style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium, height: 1.4),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(fontSize: 13, color: AppTheme.accentRed)),
          ],
        ],
      ),
    );
  }
}
