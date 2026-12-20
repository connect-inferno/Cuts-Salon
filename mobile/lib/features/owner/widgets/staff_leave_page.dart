import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/appointment.dart';
import '../../../data/appointments_provider.dart';
import '../../../data/attendance_labels.dart';
import '../../../data/models.dart';
import '../../../data/staff_leave.dart';
import '../../../data/text_case.dart';
import '../../../theme.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/motion.dart';
import '../../../widgets/app_select_field.dart';
import '../../../widgets/ds.dart';

const _kMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _day(DateTime d) => '${d.day} ${_kMonths[d.month - 1]}${d.year == DateTime.now().year ? '' : ' ${d.year}'}';

String _dates(DateTime from, DateTime to) {
  final n = daysBetween(from, to).length;
  return n == 1 ? _day(from) : '${_day(from)} - ${_day(to)} · $n days';
}

String _message(Object e) => e.toString().replaceFirst('Exception: ', '');

/// The kinds of day off, for the roster's Mark menu and the leave form.
const kLeaveOptions = <AppChoiceOption<String>>[
  AppChoiceOption(
    value: kPaidLeave,
    label: 'Paid leave',
    subtitle: 'Full salary for the day',
    icon: PhosphorIconsRegular.calendarCheck,
  ),
  AppChoiceOption(
    value: kUnpaidLeave,
    label: 'Unpaid leave',
    subtitle: "One day's salary is cut",
    icon: PhosphorIconsRegular.calendarMinus,
  ),
  AppChoiceOption(
    value: kWeekOff,
    label: 'Week off',
    subtitle: 'Their usual day off, no pay cut',
    icon: PhosphorIconsRegular.calendarBlank,
  ),
];

/// Team > Attendance > Leave and holidays (owner only).
class StaffLeavePage extends ConsumerWidget {
  const StaffLeavePage({super.key});

  Future<void> _remove(
      BuildContext context, String done, Future<void> Function() remove, Future<void> Function() undo) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await remove();
      showUndo(messenger, done, undo);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_message(e)), backgroundColor: AppTheme.accentRed));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appDataProvider).valueOrNull;
    if (state == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final spells = leaveSpells(state.attendance).where((s) => !s.to.isBefore(DateTime(now.year, now.month))).toList();
    final holidays =
        (state.settings?.holidays ?? const <SalonHoliday>[]).where((h) => h.date.compareTo(ymd(now)) >= 0).toList();
    final notifier = ref.read(appDataProvider.notifier);
    String nameOf(LeaveSpell s) => state.employeeById(s.employeeId)?.name ?? 'Staff member';

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _section(
              title: 'Staff leave',
              action: 'Add leave',
              onAction: () => _openForm(context, const _LeaveForm()),
              empty: 'Nobody is on leave this month or later.',
              rows: [
                for (final s in spells)
                  _row(
                    title: nameOf(s),
                    subtitle: '${attendanceStatusLabel(s.status)} · ${_dates(s.from, s.to)}',
                    removeLabel: 'Remove leave',
                    onRemove: () => _remove(
                      context,
                      '${nameOf(s)}, ${_dates(s.from, s.to)}: leave removed.',
                      () => notifier.setLeave(employeeId: s.employeeId, from: s.from, to: s.to, status: ''),
                      () => notifier.setLeave(employeeId: s.employeeId, from: s.from, to: s.to, status: s.status),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            _section(
              title: 'Salon holidays',
              action: 'Add holiday',
              onAction: () => _openForm(context, const _HolidayForm()),
              empty: 'No holidays added. Bookings are refused on a holiday, and staff show as "Holiday".',
              rows: [
                for (final h in holidays)
                  _row(
                    title: h.name.isEmpty ? 'Closed' : h.name,
                    subtitle: _day(DateTime.parse(h.date)),
                    removeLabel: 'Remove holiday',
                    onRemove: () => _remove(
                      context,
                      'Holiday removed. The salon is open on ${_day(DateTime.parse(h.date))}.',
                      () => notifier.removeHoliday(h),
                      () => notifier.addHoliday(DateTime.parse(h.date), h.name),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row({
    required String title,
    required String subtitle,
    required String removeLabel,
    required VoidCallback onRemove,
  }) =>
      DsListRow(
        title: title,
        subtitle: subtitle,
        showChevron: false,
        trailing: IconButton(
          tooltip: removeLabel,
          onPressed: onRemove,
          icon: const Icon(PhosphorIconsRegular.trash, size: 18, color: AppTheme.slateLight),
        ),
      );

  Widget _section({
    required String title,
    required String action,
    required VoidCallback onAction,
    required String empty,
    required List<Widget> rows,
  }) =>
      DsCard(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(children: [
                Expanded(
                  child: Text(title,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                ),
                TextButton(onPressed: onAction, child: Text('+ $action')),
              ]),
            ),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text(empty, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
              ),
            ...rows,
          ],
        ),
      );
}

void _openForm(BuildContext context, Widget form) => showAppDialog<void>(context: context, builder: (_) => form);

Widget _formShell({
  required String title,
  required List<Widget> children,
  required String? error,
  required String saveLabel,
  required bool saving,
  required VoidCallback? onSave,
}) =>
    AppDialog(
      title: title,
      actions: AppDialogActions(submitLabel: saveLabel, submitting: saving, onSubmit: onSave),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...children,
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(error, style: const TextStyle(fontSize: 13, color: AppTheme.accentRed)),
          ],
        ],
      ),
    );

Widget _dateButton(String label, VoidCallback onPressed) => SizedBox(
      height: 48,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: const Icon(PhosphorIconsRegular.calendarBlank, size: 18),
        label: Text(label),
      ),
    );

class _LeaveForm extends ConsumerStatefulWidget {
  const _LeaveForm();

  @override
  ConsumerState<_LeaveForm> createState() => _LeaveFormState();
}

class _LeaveFormState extends ConsumerState<_LeaveForm> {
  String? _employeeId;
  String _status = kPaidLeave;
  DateTimeRange? _range;
  bool _saving = false;
  String? _error;

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _range,
      // Attendance is loaded from the 1st of last month, so a day they
      // clocked in on is always known here.
      firstDate: DateTime(now.year, now.month - 1),
      lastDate: DateTime(now.year + 1, now.month, now.day),
      helpText: 'First and last day off',
      saveText: 'Done',
      // Flutter's range picker fills the screen; on a laptop keep it a card.
      builder: (context, child) => MediaQuery.sizeOf(context).width < 600
          ? child!
          : Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(width: 460, height: 600, child: child),
              ),
            ),
    );
    if (picked != null && mounted) setState(() => _range = picked);
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(appDataProvider.notifier)
          .setLeave(employeeId: _employeeId!, from: _range!.start, to: _range!.end, status: _status);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _message(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final staff = (ref.watch(appDataProvider).valueOrNull?.employees ?? const <EmployeeProfile>[])
        .where((e) => e.active && e.role != 'OWNER')
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final range = _range;
    return _formShell(
      title: 'Add leave',
      error: _error,
      saveLabel: 'Save leave',
      saving: _saving,
      onSave: _employeeId == null || range == null ? null : _save,
      children: [
        AppSelectField<String>(
          key: const Key('leaveStaff'),
          label: 'Who is off',
          sheetTitle: 'Who is off',
          icon: PhosphorIconsRegular.user,
          value: _employeeId,
          options: [
            for (final e in staff)
              AppChoiceOption<String>(
                value: e.id,
                label: e.name,
                subtitle: e.roleTitle.isNotEmpty ? e.roleTitle : 'Stylist',
                icon: PhosphorIconsRegular.user,
              ),
          ],
          onChanged: (id) => setState(() => _employeeId = id),
        ),
        const SizedBox(height: 12),
        AppSelectField<String>(
          key: const Key('leaveKind'),
          label: 'Kind of leave',
          sheetTitle: 'Kind of leave',
          icon: PhosphorIconsRegular.calendarCheck,
          value: _status,
          options: kLeaveOptions,
          onChanged: (s) => setState(() => _status = s),
        ),
        const SizedBox(height: 12),
        _dateButton(range == null ? 'Choose the days' : _dates(range.start, range.end), _pickDates),
      ],
    );
  }
}

class _HolidayForm extends ConsumerStatefulWidget {
  const _HolidayForm();

  @override
  ConsumerState<_HolidayForm> createState() => _HolidayFormState();
}

class _HolidayFormState extends ConsumerState<_HolidayForm> {
  final _name = TextEditingController();
  DateTime? _date;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 1, now.month, now.day),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(appDataProvider.notifier).addHoliday(_date!, _name.text);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _message(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final date = _date;
    final booked = date == null
        ? 0
        : (ref.watch(appointmentsProvider).valueOrNull ?? const <Appointment>[])
            .where((a) => a.isBooked && ymd(a.startAt) == ymd(date))
            .length;
    return _formShell(
      title: 'Add holiday',
      error: _error,
      saveLabel: 'Save holiday',
      saving: _saving,
      onSave: date == null ? null : _save,
      children: [
        _dateButton(date == null ? 'Choose the day' : _day(date), _pickDate),
        const SizedBox(height: 12),
        TextField(
          key: const Key('holidayName'),
          controller: _name,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: kCapitalFirst,
          decoration: const InputDecoration(labelText: 'Name (optional)', hintText: 'e.g. Diwali'),
        ),
        if (booked > 0)
          Text(
            booked == 1
                ? '1 booking is already on that day. Move or cancel it in Appointments.'
                : '$booked bookings are already on that day. Move or cancel them in Appointments.',
            style: const TextStyle(fontSize: 13, color: AppTheme.accentAmber),
          ),
      ],
    );
  }
}
