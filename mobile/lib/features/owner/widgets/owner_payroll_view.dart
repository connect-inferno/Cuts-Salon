import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../../data/salary_provider.dart';
import '../../../router.dart';
import '../../../theme.dart';
import '../../../widgets/branch_button.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/async_state_views.dart';
import '../../auth/auth_provider.dart';
import 'owner_customers_employees_tab.dart' show OwnerEmployeeDetailPage;

const _kMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _rupees(double amount) {
  final whole = amount.round().toString();
  if (whole.length <= 3) return '₹$whole';
  final last3 = whole.substring(whole.length - 3);
  final rest = whole.substring(0, whole.length - 3);
  final grouped = rest.replaceAllMapped(RegExp(r'\B(?=(\d{2})+(?!\d))'), (m) => ',');
  return '₹$grouped,$last3';
}

/// The branch Payroll is showing; null = all. Forgotten when it closes.
final _payrollBranch = StateProvider.autoDispose<String?>((_) => null);

/// Payroll across the whole team, as a section of Team Settings.
///
/// What each person is owed was only ever visible one employee at a time,
/// on their own profile page - so "what does this month cost me" meant
/// opening every staff member in turn and adding it up by hand. The numbers
/// here are the same ones their profile shows: base salary from their
/// record, and [AppData.pendingCommissionFor] for commission, so the two
/// views can't disagree.
class OwnerPayrollView extends ConsumerWidget {
  const OwnerPayrollView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncData = ref.watch(appDataProvider);
    // Salary rows load with this screen rather than at sign-in. Both have to
    // be ready before anything renders: alreadyPaid is derived from them, and
    // showing a settled employee as unpaid for even one frame invites paying
    // them twice.
    final asyncSalary = ref.watch(salaryRecordsProvider);

    if (asyncSalary.isLoading && !asyncSalary.hasValue) return const AppLoadingView();
    if (asyncSalary.hasError && !asyncSalary.hasValue) {
      return AppErrorView(
        error: asyncSalary.error!,
        onRetry: () => ref.read(salaryRecordsProvider.notifier).refresh(),
      );
    }
    final salaryRecords = asyncSalary.value ?? const <SalaryRecord>[];

    return asyncData.when(
      loading: () => const AppLoadingView(),
      error: (err, st) => AppErrorView(
        error: err,
        onRetry: () => ref.read(appDataProvider.notifier).refresh(),
      ),
      data: (state) {
        // The owner isn't on payroll - they showed up as a ₹0 slip "still
        // to make" every month.
        final ownerId = ref.read(authControllerProvider).userId;
        final everyone = state.employees.where((e) => e.id != ownerId).toList();
        final branchId = ref.watch(_payrollBranch);
        final staff = everyone.where((e) => e.worksAt(branchId)).toList();
        if (everyone.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32.0),
              child: Text(
                'No staff on the roster yet.',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.slateLight,
                ),
              ),
            ),
          );
        }

        final now = DateTime.now();
        final rows = staff.map((emp) {
          final pending = state.pendingCommissionFor(emp.id);
          final paidThisMonth = salaryRecords.any(
            (s) => s.employeeId == emp.id && s.month == now.month && s.year == now.year,
          );
          return _PayrollRow(
            employee: emp,
            commission: pending.total,
            alreadyPaid: paidThisMonth,
          );
        }).toList();

        final totalBase = staff.fold<double>(0, (s, e) => s + e.baseSalary);
        final totalCommission = rows.fold<double>(0, (s, r) => r.commission + s);
        final outstandingRows = rows.where((r) => !r.alreadyPaid).length;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            BranchFilter(
              value: branchId,
              title: 'Show payroll for',
              pill: true,
              onChanged: (id) => ref.read(_payrollBranch.notifier).state = id,
            ),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.borderSubtle),
                boxShadow: AppTheme.cardShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Total payroll · ${_kMonths[now.month - 1]} ${now.year}',
                    style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                  ),
                  const SizedBox(height: 4),
                  // The design's headline: what goes out, and to how many.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: DsCountUp(
                      value: totalBase + totalCommission,
                      format: (v) => '${_rupees(v)} to pay · ${staff.length} ${staff.length == 1 ? 'person' : 'people'}',
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.slateDark, letterSpacing: -0.5),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _summaryRow('Base salaries', _rupees(totalBase)),
                  _summaryRow('Commission owed', _rupees(totalCommission)),
                  const SizedBox(height: 6),
                  Text(
                    outstandingRows == 0
                        ? 'Every slip for this month has been generated.'
                        : '$outstandingRows slip${outstandingRows == 1 ? '' : 's'} still to make - tap a person below.',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.slateLight,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            for (final row in rows) ...[
              _buildStaffRow(context, row, showBranch: state.branches.length > 1),
              const SizedBox(height: 9),
            ],
          ],
        );
      },
    );
  }

  Widget _summaryRow(String label, String value, {bool emphasise = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: emphasise ? 13.5 : 12.5,
              fontWeight: emphasise ? FontWeight.w700 : FontWeight.w600,
              color: emphasise ? AppTheme.slateDark : AppTheme.slateMedium,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: emphasise ? 17 : 12.5,
              fontWeight: emphasise ? FontWeight.w700 : FontWeight.w700,
              color: emphasise ? AppTheme.slateDark : AppTheme.slateMedium,
              letterSpacing: emphasise ? -0.5 : 0,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStaffRow(BuildContext context, _PayrollRow row, {required bool showBranch}) {
    final total = row.employee.baseSalary + row.commission;

    // Tapping opens the person's page, which is where their slip is made -
    // these rows used to be dead ends, with nothing saying where to go.
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => pushAppRoute(
          context,
          OwnerEmployeeDetailPage(employeeId: row.employee.id),
        ),
        child: Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.employee.name,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  [
                    row.employee.roleTitle.isEmpty ? 'Staff' : row.employee.roleTitle,
                    if (showBranch && row.employee.branchName != null) row.employee.branchName!,
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                ),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium, height: 1.4),
                    children: [
                      TextSpan(text: 'Base ${_rupees(row.employee.baseSalary)} + Commission ${_rupees(row.commission)} = '),
                      TextSpan(text: _rupees(total), style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // The slip is made on the person's page, so this is a status, not a button.
          row.alreadyPaid ? const DsPill('Slip made', color: AppTheme.accentGreen) : const DsPill('Pending', color: AppTheme.accentAmber),
        ],
      ),
        ),
      ),
    );
  }
}

class _PayrollRow {
  final EmployeeProfile employee;
  final double commission;
  final bool alreadyPaid;

  const _PayrollRow({
    required this.employee,
    required this.commission,
    required this.alreadyPaid,
  });
}
