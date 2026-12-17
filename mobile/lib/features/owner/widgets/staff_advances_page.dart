import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../../data/money.dart';
import '../../../data/staff_advance.dart';
import '../../../data/text_case.dart';
import '../../../router.dart';
import '../../../theme.dart';
import '../../../widgets/app_select_field.dart';
import '../../../widgets/app_sub_page.dart';
import '../../../widgets/ds.dart';
import '../../auth/auth_provider.dart';
import '../../employee/stylist_work_view.dart';
import 'add_employee_page.dart';

const _kMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The front desk's Team: her branch's stylists. Tapping one opens their
/// page with advances only - no pay, commission or salary (the rules keep
/// those owner-only anyway). She can add a stylist here; the owner is then
/// asked to set their pay.
class DeskTeamPage extends ConsumerWidget {
  const DeskTeamPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final branch = ref.watch(appDataProvider).valueOrNull?.branchById(auth.branchId ?? '');
    final staff = (ref.watch(appDataProvider).valueOrNull?.employees ?? const <EmployeeProfile>[])
        .where((e) => e.active && e.role == 'EMPLOYEE' && e.branchId == auth.branchId)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final advances = ref.watch(staffAdvancesProvider).valueOrNull ?? const <StaffAdvance>[];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        if (branch != null) ...[
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              key: const Key('deskAddStylist'),
              onPressed: () => openAppSubPage(context,
                  title: 'Add stylist',
                  subtitle: branch.name,
                  child: AddEmployeePage(assignableBranches: [branch], frontDesk: true)),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Add stylist'),
            ),
          ),
          const SizedBox(height: 14),
        ],
        DsCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              if (staff.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No stylists on your branch yet.', style: TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                ),
              for (final (i, e) in staff.indexed)
                InkWell(
                  onTap: () => pushAppRoute(context, _DeskStaffPage(employee: e)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      border: i == 0 ? null : const Border(top: BorderSide(color: AppTheme.borderSubtle)),
                    ),
                    child: Row(children: [
                      DsAvatar(e.name, size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                          Text(e.roleTitle.isEmpty ? 'Stylist' : e.roleTitle,
                              style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
                        ]),
                      ),
                      Text(_monthLabel(advanceTotalThisMonth(advances, e.id)),
                          style: const TextStyle(fontSize: 12.5, color: AppTheme.slateMedium)),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right_rounded, size: 20, color: AppTheme.textMuted),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static String _monthLabel(double v) => v > 0 ? '${formatInr(v)} advance' : '';
}

double advanceTotalThisMonth(List<StaffAdvance> all, String employeeId) {
  final now = DateTime.now();
  return all
      .where((a) => a.employeeId == employeeId)
      .where((a) => a.createdAt == null || (a.createdAt!.year == now.year && a.createdAt!.month == now.month))
      .fold<double>(0, (t, a) => t + a.amount);
}

class _DeskStaffPage extends StatelessWidget {
  final EmployeeProfile employee;

  const _DeskStaffPage({required this.employee});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bgSurface,
      appBar: AppBar(title: Text(employee.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Row(children: [
            DsAvatar(employee.name, size: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(employee.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                Text(employee.phone.isEmpty ? (employee.roleTitle.isEmpty ? 'Stylist' : employee.roleTitle) : employee.phone,
                    style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          Consumer(builder: (context, ref, _) {
            final state = ref.watch(appDataProvider).valueOrNull;
            return state == null ? const SizedBox.shrink() : StylistWorkRow(employee: employee, state: state, owner: false);
          }),
          const SizedBox(height: 14),
          StaffAdvancesCard(employee: employee),
        ],
      ),
    );
  }
}

/// One person's advances: this month's total, their history, and
/// "Give advance". On the owner's staff page and the front desk's.
class StaffAdvancesCard extends ConsumerWidget {
  final EmployeeProfile employee;

  const StaffAdvancesCard({super.key, required this.employee});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(staffAdvancesProvider).valueOrNull ?? const <StaffAdvance>[];
    final mine = all.where((a) => a.employeeId == employee.id).toList();
    final month = advanceTotalThisMonth(all, employee.id);
    return DsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Expanded(
              child: Text('Advances', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
            ),
            TextButton(
              key: const Key('giveAdvance'),
              onPressed: () => showGiveAdvance(context, employee),
              child: const Text('+ Give advance'),
            ),
          ]),
          Text(month > 0 ? '${formatInr(month)} taken this month' : 'Nothing taken this month',
              style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
          for (final a in mine.take(10)) _row(a),
        ],
      ),
    );
  }

  Widget _row(StaffAdvance a) {
    final d = a.createdAt;
    final when = d == null ? 'Just now' : '${d.day} ${_kMonths[d.month - 1]}';
    final by = a.giverName.isEmpty ? '' : ' · given by ${a.giverName}';
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.only(top: 10),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.borderSubtle))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$when · ${paymentMethodLabel(a.method)}$by',
                  style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium)),
              if (a.note.isNotEmpty) Text(a.note, style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
            ]),
          ),
          Text(formatInr(a.amount), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
        ],
      ),
    );
  }
}

Future<void> showGiveAdvance(BuildContext context, EmployeeProfile employee) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _AdvanceForm(taker: employee),
    );

class _AdvanceForm extends ConsumerStatefulWidget {
  final EmployeeProfile taker;

  const _AdvanceForm({required this.taker});

  @override
  ConsumerState<_AdvanceForm> createState() => _AdvanceFormState();
}

class _AdvanceFormState extends ConsumerState<_AdvanceForm> {
  late EmployeeProfile _taker = widget.taker;
  String? _giverId;
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String _method = 'CASH';
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(List<EmployeeProfile> givers) async {
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    final giver = givers.where((g) => g.id == _giverId).firstOrNull;
    setState(() => _saving = true);
    try {
      await recordStaffAdvance(ref,
          employeeId: _taker.id,
          branchId: _taker.branchId,
          amount: amount,
          method: _method,
          paidBy: giver?.id ?? '',
          paidByName: giver?.name ?? '',
          note: _note.text);
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${formatInr(amount)} advance to ${_taker.name} noted.'), backgroundColor: AppTheme.accentGreen),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: AppTheme.accentRed),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final people = ref.watch(appDataProvider).valueOrNull?.employees ?? const <EmployeeProfile>[];
    // Who took it: stylists the signed-in person may record for.
    final takers = people
        .where((e) => e.active && e.role == 'EMPLOYEE' && (auth.isOwner || e.branchId == auth.branchId))
        .toList();
    if (!takers.any((e) => e.id == _taker.id)) takers.insert(0, _taker);
    // Who gave it: whoever handles the money - owners and the front desk.
    final givers = people
        .where((e) => e.active && (e.role == 'OWNER' || (e.role == 'RECEPTIONIST' && (auth.isOwner || e.branchId == auth.branchId))))
        .toList();
    _giverId ??= givers.any((g) => g.id == auth.userId) ? auth.userId : givers.firstOrNull?.id;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Give advance', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
          const SizedBox(height: 16),
          AppSelectField<String>(
            key: const Key('advanceTaker'),
            label: 'Who took it',
            sheetTitle: 'Who took it',
            sheetSubtitle: 'Select staff member',
            icon: PhosphorIconsRegular.user,
            value: _taker.id,
            options: [
              for (final e in takers)
                AppChoiceOption<String>(
                  value: e.id,
                  label: e.name,
                  subtitle: e.roleTitle.isNotEmpty ? e.roleTitle : 'Stylist',
                  icon: PhosphorIconsRegular.user,
                ),
            ],
            onChanged: (id) => setState(() => _taker = takers.firstWhere((e) => e.id == id)),
          ),
          const SizedBox(height: 12),
          AppSelectField<String>(
            key: const Key('advanceGiver'),
            label: 'Who gave it',
            sheetTitle: 'Who gave it',
            sheetSubtitle: 'Paid out from',
            icon: PhosphorIconsRegular.wallet,
            value: _giverId,
            options: [
              for (final g in givers)
                AppChoiceOption<String>(
                  value: g.id,
                  label: g.name,
                  subtitle: g.role == 'OWNER' ? 'Owner' : 'Front desk',
                  icon: PhosphorIconsRegular.userCheck,
                ),
            ],
            onChanged: (id) => setState(() => _giverId = id),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('advanceAmount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: const InputDecoration(labelText: 'Amount', prefixText: '₹ '),
          ),
          const SizedBox(height: 12),
          Row(children: [
            for (final m in const ['CASH', 'UPI']) ...[
              ChoiceChip(
                key: Key('advance$m'),
                label: Text(paymentMethodLabel(m)),
                selected: _method == m,
                onSelected: (_) => setState(() => _method = m),
              ),
              const SizedBox(width: 8),
            ],
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: kCapitalFirst,
            decoration: const InputDecoration(labelText: 'Note (optional)'),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 48,
            child: ElevatedButton(
              key: const Key('saveAdvance'),
              onPressed: _saving ? null : () => _save(givers),
              child: Text(_saving ? 'Saving...' : 'Save advance'),
            ),
          ),
        ],
      ),
    );
  }
}
