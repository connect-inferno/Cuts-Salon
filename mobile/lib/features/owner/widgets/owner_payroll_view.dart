import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../../data/salary_provider.dart';
import '../../../data/staff_leave.dart';
import '../../../router.dart';
import '../../../theme.dart';
import '../../../widgets/totals_lock.dart';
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
    if (ref.watch(totalsHiddenProvider)) return const TotalsLockedPage();
    final asyncData = ref.watch(appDataProvider);
    // Salary rows load with this screen rather than at sign-in. Both have to
    // be ready before anything renders: slipStatus is derived from them, and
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
        final today = DateTime.now();
        // Someone removed stays only while this month still has something of
        // theirs to settle - otherwise their full salary sat in "to pay".
        bool owed(EmployeeProfile e) =>
            e.active ||
            state.pendingCommissionFor(e.id).total > 0 ||
            salaryRecords.any((s) => s.employeeId == e.id && s.month == today.month && s.year == today.year) ||
            state.attendance.any((a) =>
                a.employeeId == e.id && a.clockIn != null && a.date?.month == today.month && a.date?.year == today.year);
        final staff = everyone.where((e) => e.worksAt(branchId) && owed(e)).toList();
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
          final slip = salaryRecords
              .where((s) => s.employeeId == emp.id && s.month == now.month && s.year == now.year)
              .firstOrNull;
          // Once there's a slip, its own figures are what gets paid.
          return _PayrollRow(
            employee: emp,
            base: slip?.baseSalary ?? emp.baseSalary,
            commission: slip?.commissionEarned ?? pending.total,
            cut: slip?.deductions ??
                payCutFor(emp, state.attendance,
                    latePenalty: state.settings?.lateAttendancePenalty ?? 0, year: now.year, month: now.month),
            notOnSlip: slip == null ? 0 : pending.total,
            slipStatus: slip?.status,
          );
        }).toList();

        final toPay = rows.where((r) => r.slipStatus != 'PAID').toList();
        final totalBase = toPay.fold<double>(0, (s, r) => s + r.base);
        final totalCommission = toPay.fold<double>(0, (s, r) => r.commission + s);
        final totalCut = toPay.fold<double>(0, (s, r) => s + r.cut);
        final outstandingRows = rows.where((r) => r.slipStatus == null).length;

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
                    style: const TextStyle(fontSize: 13, color: AppTheme.slateLight),
                  ),
                  const SizedBox(height: 4),
                  // The design's headline: what goes out, and to how many.
                  DsCountUp(
                      value: totalBase + totalCommission - totalCut,
                      format: (v) => '${_rupees(v)} to pay · ${toPay.length} ${toPay.length == 1 ? 'person' : 'people'}',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppTheme.slateDark, letterSpacing: -0.5),
                  ),
                  const SizedBox(height: 10),
                  _summaryRow('Base salaries', _rupees(totalBase)),
                  _summaryRow('Commission not paid yet', _rupees(totalCommission)),
                  if (totalCut > 0) _summaryRow('Cut for leave and late days', '- ${_rupees(totalCut)}'),
                  const SizedBox(height: 6),
                  Text(
                    outstandingRows == 0
                        ? 'Every slip for this month has been made.'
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
              fontSize: emphasise ? 14 : 13,
              fontWeight: emphasise ? FontWeight.w700 : FontWeight.w600,
              color: emphasise ? AppTheme.slateDark : AppTheme.slateMedium,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: emphasise ? 16 : 13,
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
    final total = row.base + row.commission - row.cut;

    // Tapping opens the person's page, which is where their slip is made -
    // these rows used to be dead ends, with nothing saying where to go.
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => pushAppRoute(
          context,
          OwnerEmployeeDetailPage(employeeId: row.employee.id, avatarTag: 'payroll-${row.employee.id}'),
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
          FlyingAvatar('payroll-${row.employee.id}', row.employee.name),
          const SizedBox(width: 12),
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
                    if (!row.employee.active) 'Removed',
                    row.employee.roleTitle.isEmpty ? 'Staff' : row.employee.roleTitle,
                    if (showBranch && row.employee.branchName != null) row.employee.branchName!,
                  ].join(' · '),
                  style: const TextStyle(fontSize: 13, color: AppTheme.slateLight),
                ),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium, height: 1.4),
                    text: 'Base ${_rupees(row.base)} + Commission ${_rupees(row.commission)}'
                        '${row.cut > 0 ? ' - Leave and late ${_rupees(row.cut)}' : ''}',
                  ),
                ),
                if (row.notOnSlip > 0)
                  Text(
                    '${_rupees(row.notOnSlip)} more commission is not on a slip yet - update this one, or make the slip for the month it was earned.',
                    style: const TextStyle(fontSize: 13, color: AppTheme.accentAmber, height: 1.4),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // The slip is made on the person's page, so this is a status, not a button.
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_rupees(total), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              const SizedBox(height: 6),
              switch (row.slipStatus) {
                null => const DsPill('Pending', color: AppTheme.accentAmber),
                'PAID' => const DsPill('Paid', color: AppTheme.accentGreen),
                _ => const DsPill('Slip made'),
              },
            ],
          ),
        ],
      ),
        ),
      ),
    );
  }
}

class _PayrollRow {
  final EmployeeProfile employee;
  final double base;
  final double commission;
  /// Unpaid leave and late days (payCutFor).
  final double cut;
  /// Commission still owed that this month's slip doesn't hold.
  final double notOnSlip;
  /// DRAFT | PAID, or null with no slip for this month yet.
  final String? slipStatus;

  const _PayrollRow({
    required this.employee,
    required this.base,
    required this.commission,
    required this.cut,
    required this.notOnSlip,
    required this.slipStatus,
  });
}
