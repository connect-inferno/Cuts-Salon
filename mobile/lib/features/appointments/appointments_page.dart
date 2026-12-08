import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../data/app_data.dart';
import '../../data/app_data_provider.dart';
import '../../data/appointment.dart';
import '../../data/appointments_provider.dart';
import '../../data/branch_menu.dart';
import '../../data/client_search.dart';
import '../../data/models.dart';
import '../../data/service_menu.dart';
import '../../data/text_case.dart';
import '../../router.dart' show pushAppRoute;
import '../../theme.dart';
import '../../widgets/add_customer_page.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_page_header.dart';
import '../../widgets/app_sub_page.dart';
import '../../widgets/ds.dart';
import '../../widgets/liquid_nav_bar.dart';
import '../../widgets/searchable_picker.dart';
import '../auth/auth_provider.dart';
import '../owner/widgets/service_picker_page.dart';

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

Customer? _client(AppData? s, String id) => s?.customers.where((c) => c.id == id).firstOrNull;
String _clientName(AppData? s, String id) => _client(s, id)?.name ?? 'Client';
String _staffName(AppData? s, String id) => s?.employeeById(id)?.name ?? 'Team member';
/// "Haircut, Beard Trim · amit", or "Haircut · amit, Beard Trim · Prachi"
/// when the services are split between stylists.
String _servicesWithStaff(AppData? s, Appointment a) => a.serviceStaff.isEmpty
    ? '${a.serviceNames.join(', ')} · ${_staffName(s, a.employeeId)}'
    : [
        for (var i = 0; i < a.serviceIds.length; i++)
          '${i < a.serviceNames.length ? a.serviceNames[i] : 'Service'} · ${_staffName(s, a.staffFor(a.serviceIds[i]))}',
      ].join(', ');

/// Everyone on the booking, main stylist first.
String _allStaff(AppData? s, Appointment a) =>
    {a.employeeId, ...a.serviceIds.map(a.staffFor)}.map((id) => _staffName(s, id)).join(', ');

String? _branchName(AppData s, String id) => s.branches.where((b) => b.id == id).firstOrNull?.name;

/// "today" / "tomorrow" mid-sentence; a date stays as it is.
String _sentenceDay(DateTime d) {
  final label = appointmentDay(d, DateTime.now());
  return label.contains(' ') ? label : label.toLowerCase();
}

/// The front desk sees and books her own branch only.
List<Appointment> _visible(WidgetRef ref) {
  final auth = ref.watch(authControllerProvider);
  final all = ref.watch(appointmentsProvider).valueOrNull ?? const <Appointment>[];
  return auth.isReceptionist ? all.where((a) => a.branchId == auth.branchId).toList() : all;
}

// ─── The page ─────────────────────────────────────────────────────────────

/// A month calendar with a dot under each day that has a booking, and that
/// day's appointments under it. "Book" adds one for the day being looked at.
class AppointmentsPage extends ConsumerStatefulWidget {
  /// Opens New Bill filled in from this booking (its "Start bill").
  final void Function(Appointment) onStartBill;
  final VoidCallback? onOpenNotifications;
  final int notificationCount;

  const AppointmentsPage({
    super.key,
    required this.onStartBill,
    this.onOpenNotifications,
    this.notificationCount = 0,
  });

  @override
  ConsumerState<AppointmentsPage> createState() => _AppointmentsPageState();
}

class _AppointmentsPageState extends ConsumerState<AppointmentsPage> {
  DateTime _day = dayOf(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(appointmentsProvider);
    final all = _visible(ref);
    final upcoming = upcomingAppointments(all, DateTime.now()).length;
    final dayList = appointmentsOn(all, _day);

    final calendar = DsCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: MonthCalendar(
        selected: _day,
        marked: bookedDays(all),
        onSelect: (d) => setState(() => _day = d),
      ),
    );
    final day = _DayList(
      day: _day,
      appointments: dayList,
      loading: async.isLoading && all.isEmpty,
      error: async.hasError,
      onBook: () => openAppointmentForm(context, day: _day),
      onStartBill: widget.onStartBill,
    );

    return Container(
      color: AppTheme.bgSurface,
      child: Column(
        children: [
          AppPageHeader(
            title: 'Appointments',
            subtitle: upcoming == 0 ? 'Nothing coming up' : '$upcoming coming up',
            actions: [
              AppPageAction(
                icon: PhosphorIconsBold.plus,
                label: 'Book',
                tooltip: 'Book an appointment',
                onTap: () => openAppointmentForm(context, day: _day),
              ),
              if (widget.onOpenNotifications != null)
                AppPageAction(
                  icon: PhosphorIconsRegular.bell,
                  tooltip: 'Notifications',
                  badgeCount: widget.notificationCount,
                  onTap: widget.onOpenNotifications!,
                ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final wide = c.maxWidth >= 900;
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + LiquidNavBar.barInset),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 1080 : 560),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 380, child: calendar),
                              const SizedBox(width: 24),
                              Expanded(child: day),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [calendar, const SizedBox(height: 20), day],
                          ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _DayList extends ConsumerWidget {
  final DateTime day;
  final List<Appointment> appointments;
  final bool loading;
  final bool error;
  final VoidCallback onBook;
  final void Function(Appointment) onStartBill;

  const _DayList({
    required this.day,
    required this.appointments,
    required this.loading,
    required this.error,
    required this.onBook,
    required this.onStartBill,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final booked = appointments.where((a) => a.isBooked).length;
    final isToday = day == dayOf(DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  '${isToday ? 'Today, ' : '${_weekdayNames[day.weekday - 1]}, '}${day.day} ${_monthNames[day.month - 1]}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppTheme.slateDark, letterSpacing: -0.2),
                ),
              ),
              if (booked > 0)
                Text('$booked booked', style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
            ],
          ),
        ),
        if (loading)
          const DsCard(child: Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2))))
        else if (error)
          const DsCard(
            child: Text("Couldn't load appointments. Check the connection and pull down to try again.",
                style: TextStyle(fontSize: 13.5, color: AppTheme.slateMedium)),
          )
        else if (appointments.isEmpty)
          DsCard(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            child: Column(
              children: [
                const Icon(PhosphorIconsRegular.calendarBlank, size: 26, color: AppTheme.textMuted),
                const SizedBox(height: 8),
                const Text('Nothing booked for this day', style: TextStyle(fontSize: 14, color: AppTheme.slateMedium)),
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: onBook,
                  icon: const Icon(PhosphorIconsBold.plus, size: 15),
                  label: const Text('Book for this day'),
                ),
              ],
            ),
          )
        else
          DsCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < appointments.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppTheme.borderSubtle),
                  AppointmentRow(appointment: appointments[i], onStartBill: onStartBill),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

// ─── Calendar ─────────────────────────────────────────────────────────────

/// One month, Monday first. Today is ringed, the chosen day filled navy, and
/// a dot sits under every day in [marked].
class MonthCalendar extends StatefulWidget {
  final DateTime selected;
  final Set<DateTime> marked;
  final ValueChanged<DateTime> onSelect;

  const MonthCalendar({super.key, required this.selected, required this.marked, required this.onSelect});

  @override
  State<MonthCalendar> createState() => _MonthCalendarState();
}

class _MonthCalendarState extends State<MonthCalendar> {
  late DateTime _month = DateTime(widget.selected.year, widget.selected.month);

  void _shift(int by) => setState(() => _month = DateTime(_month.year, _month.month + by));

  @override
  Widget build(BuildContext context) {
    final today = dayOf(DateTime.now());
    final offset = _month.weekday - 1; // blanks before the 1st (Monday = 0)
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final weeks = ((offset + days) / 7).ceil();
    final onThisMonth = _month.year == today.year && _month.month == today.month;

    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${_monthNames[_month.month - 1]} ${_month.year}',
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
              ),
            ),
            if (!onThisMonth)
              TextButton(
                onPressed: () {
                  setState(() => _month = DateTime(today.year, today.month));
                  widget.onSelect(today);
                },
                child: const Text('Today'),
              ),
            IconButton(
              tooltip: 'Previous month',
              onPressed: () => _shift(-1),
              icon: const Icon(PhosphorIconsBold.caretLeft, size: 16, color: AppTheme.slateMedium),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: () => _shift(1),
              icon: const Icon(PhosphorIconsBold.caretRight, size: 16, color: AppTheme.slateMedium),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final w in const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])
              Expanded(
                child: Center(
                  child: Text(w, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.textMuted)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var w = 0; w < weeks; w++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(child: _cell(w * 7 + c - offset + 1, days, today)),
            ],
          ),
      ],
    );
  }

  Widget _cell(int n, int days, DateTime today) {
    if (n < 1 || n > days) return const SizedBox(height: 48);
    final date = DateTime(_month.year, _month.month, n);
    final selected = date == widget.selected;
    final isToday = date == today;
    final marked = widget.marked.contains(date);
    final past = date.isBefore(today);
    final fg = selected
        ? Colors.white
        : isToday
            ? AppTheme.primaryBlue
            : past
                ? AppTheme.textMuted
                : AppTheme.slateDark;
    return Semantics(
      button: true,
      selected: selected,
      label: '$n ${_monthNames[_month.month - 1]}${marked ? ', has appointments' : ''}',
      child: InkWell(
        onTap: () => widget.onSelect(date),
        customBorder: const CircleBorder(),
        child: SizedBox(
          height: 48,
          child: Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? AppTheme.primaryBlue : null,
                border: isToday && !selected ? Border.all(color: AppTheme.primaryBlue, width: 1.5) : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(height: 4),
                  Text(
                    '$n',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: selected || isToday ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: !marked ? Colors.transparent : (selected ? Colors.white : AppTheme.primaryBlue),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── One appointment ──────────────────────────────────────────────────────

/// Time on the left, then who and what. [showDay] adds "Today" / "Wed 10 Dec"
/// over the time, for lists that span days (Home).
class AppointmentRow extends ConsumerWidget {
  final Appointment appointment;
  final void Function(Appointment) onStartBill;
  final bool showDay;

  const AppointmentRow({super.key, required this.appointment, required this.onStartBill, this.showDay = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appDataProvider).valueOrNull;
    final a = appointment;
    final cancelled = a.status == kAppointmentCancelled;
    return InkWell(
      onTap: () => showAppointmentSheet(context, a, onStartBill: onStartBill),
      hoverColor: AppTheme.primaryLight.withValues(alpha: 0.5),
      highlightColor: AppTheme.primaryLight,
      splashColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            SizedBox(
              width: 74,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showDay)
                    Text(appointmentDay(a.startAt, DateTime.now()),
                        style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                  Text(
                    appointmentTime(a.startAt),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: a.isBooked ? AppTheme.slateDark : AppTheme.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _clientName(s, a.customerId),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: a.isBooked ? AppTheme.slateDark : AppTheme.textMuted,
                      decoration: cancelled ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _servicesWithStaff(s, a),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                  ),
                ],
              ),
            ),
            if (!a.isBooked) ...[
              const SizedBox(width: 8),
              DsPill(cancelled ? 'Cancelled' : 'Done', color: cancelled ? AppTheme.textMuted : AppTheme.accentGreen),
            ] else if (isLate(a, DateTime.now())) ...[
              const SizedBox(width: 8),
              const DsPill('Late', color: AppTheme.accentAmber),
            ],
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, size: 20, color: AppTheme.textMuted),
          ],
        ),
      ),
    );
  }
}

/// The booking's details and what can be done with it: start the bill, edit,
/// mark done, or cancel (asks first).
void showAppointmentSheet(BuildContext context, Appointment a, {required void Function(Appointment) onStartBill}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (sheet) => Consumer(builder: (sheet, ref, _) {
      final s = ref.watch(appDataProvider).valueOrNull;
      // Live copy, so marking it done updates the sheet in place.
      final live = (ref.watch(appointmentsProvider).valueOrNull ?? const <Appointment>[])
              .where((x) => x.id == a.id)
              .firstOrNull ??
          a;
      final client = _client(s, live.customerId);
      final branches = s?.branches ?? const <Branch>[];
      final branch = branches.length > 1 ? branches.where((b) => b.id == live.branchId).firstOrNull?.name : null;

      Future<void> setStatus(String status, String done) async {
        try {
          await saveAppointment(ref, live.withStatus(status));
          if (sheet.mounted) Navigator.pop(sheet);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done), backgroundColor: AppTheme.accentGreen));
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: AppTheme.accentRed),
            );
          }
        }
      }

      Widget line(IconData icon, String text) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: AppTheme.slateLight),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: const TextStyle(fontSize: 14, color: AppTheme.slateMedium, height: 1.35))),
              ],
            ),
          );

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  DsAvatar(client?.name ?? 'Client', size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(client?.name ?? 'Client',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                        if ((client?.phone ?? '').isNotEmpty)
                          Text(client!.phone, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                      ],
                    ),
                  ),
                  if (!live.isBooked)
                    DsPill(
                      live.status == kAppointmentCancelled ? 'Cancelled' : 'Done',
                      color: live.status == kAppointmentCancelled ? AppTheme.textMuted : AppTheme.accentGreen,
                    ),
                ],
              ),
              const SizedBox(height: 18),
              line(PhosphorIconsRegular.calendarBlank,
                  '${appointmentDay(live.startAt, DateTime.now())}, ${appointmentTime(live.startAt)}'),
              line(PhosphorIconsRegular.scissors,
                  live.serviceStaff.isEmpty ? live.serviceNames.join(', ') : _servicesWithStaff(s, live)),
              line(PhosphorIconsRegular.user, 'With ${_allStaff(s, live)}${branch == null ? '' : ' · $branch'}'),
              if (live.notes.isNotEmpty) line(PhosphorIconsRegular.note, live.notes),
              if (live.isBooked) ...[
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  // New Bill opens filled in; the booking is marked done
                  // when that bill is created.
                  onPressed: client == null
                      ? null
                      : () {
                          Navigator.pop(sheet);
                          onStartBill(live);
                        },
                  style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                  icon: const Icon(PhosphorIconsBold.receipt, size: 17),
                  label: const Text('Start bill'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheet);
                          openAppointmentForm(context, editing: live);
                        },
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)),
                        icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 16),
                        label: const Text('Edit'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => setStatus(kAppointmentDone, 'Marked done.'),
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)),
                        icon: const Icon(PhosphorIconsRegular.check, size: 16),
                        label: const Text('Mark done'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () => _confirmCancel(sheet, () => setStatus(kAppointmentCancelled, 'Booking cancelled.'),
                      client?.name ?? 'this client'),
                  style: TextButton.styleFrom(foregroundColor: AppTheme.accentRed, minimumSize: const Size.fromHeight(44)),
                  child: const Text('Cancel booking'),
                ),
              ] else if (live.status == kAppointmentCancelled)
                TextButton(
                  onPressed: () => setStatus(kAppointmentBooked, 'Booking is back on.'),
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  child: const Text('Book it again'),
                ),
            ],
          ),
        ),
      );
    }),
  );
}

void _confirmCancel(BuildContext context, Future<void> Function() cancel, String name) {
  var submitting = false;
  showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AppDialog(
        icon: PhosphorIconsRegular.calendarX,
        iconColor: AppTheme.accentRed,
        iconBackground: AppTheme.accentRedBg,
        title: 'Cancel this booking?',
        subtitle: "$name's appointment stays in the book, marked cancelled.",
        child: const Text(
          'If they change their mind, open it and tap Book it again.',
          style: TextStyle(fontSize: 12.5, color: AppTheme.slateMedium, height: 1.4),
        ),
        actions: AppDialogActions(
          cancelLabel: 'Keep it',
          submitLabel: 'Cancel booking',
          submitColor: AppTheme.accentRed,
          submitting: submitting,
          onCancel: () => Navigator.pop(ctx),
          onSubmit: () async {
            setDialogState(() => submitting = true);
            Navigator.pop(ctx);
            await cancel();
          },
        ),
      ),
    ),
  );
}

// ─── Book / edit ──────────────────────────────────────────────────────────

/// Opens the booking form: new (on [day]) or [editing] an existing booking.
Future<void> openAppointmentForm(BuildContext context, {DateTime? day, Appointment? editing}) => openAppSubPage(
      context,
      title: editing == null ? 'Book appointment' : 'Edit appointment',
      subtitle: 'Client, time, services and who will do it',
      child: _AppointmentForm(day: day, editing: editing),
    );

class _AppointmentForm extends ConsumerStatefulWidget {
  final DateTime? day;
  final Appointment? editing;

  const _AppointmentForm({this.day, this.editing});

  @override
  ConsumerState<_AppointmentForm> createState() => _AppointmentFormState();
}

class _AppointmentFormState extends ConsumerState<_AppointmentForm> {
  late String _customerId = widget.editing?.customerId ?? '';
  late String _employeeId = widget.editing?.employeeId ?? '';
  late DateTime _date = dayOf(widget.editing?.startAt ?? widget.day ?? DateTime.now());
  late TimeOfDay _time = widget.editing != null ? TimeOfDay.fromDateTime(widget.editing!.startAt) : _defaultTime();
  late final Set<String> _serviceIds = {...?widget.editing?.serviceIds};
  /// A service someone other than the main stylist does.
  late final Map<String, String> _serviceStaff = {...?widget.editing?.serviceStaff};
  final Map<String, double> _prices = {};
  late final _notes = TextEditingController(text: widget.editing?.notes ?? '');
  String? _audience;
  bool _saving = false;

  /// Today: the next half hour. Another day: 10 AM.
  TimeOfDay _defaultTime() {
    final now = DateTime.now();
    if (dayOf(widget.day ?? now) != dayOf(now)) return const TimeOfDay(hour: 10, minute: 0);
    final next = now.add(Duration(minutes: 30 - now.minute % 30));
    return TimeOfDay(hour: next.hour, minute: next.minute);
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  List<EmployeeProfile> _staff(AppData s) {
    final auth = ref.read(authControllerProvider);
    return s.employees
        .where((e) => e.active && !e.isReceptionist && (!auth.isReceptionist || e.branchId == auth.branchId))
        .toList();
  }

  String _branchId(AppData s) {
    final auth = ref.read(authControllerProvider);
    if (auth.isReceptionist) return auth.branchId ?? '';
    return s.employeeById(_employeeId)?.branchId ?? widget.editing?.branchId ?? '';
  }

  /// Names for the picked services, from the menu - or the booking's own
  /// copy for one since removed from the menu.
  List<String> _serviceNames(AppData s) {
    final menu = s.services;
    final old = {
      if (widget.editing != null)
        for (var i = 0; i < widget.editing!.serviceIds.length; i++)
          widget.editing!.serviceIds[i]: widget.editing!.serviceNames[i],
    };
    return [
      for (final id in _serviceIds)
        menu.where((m) => m.id == id).map((m) => billLineName(m, menu)).firstOrNull ?? old[id] ?? 'Service',
    ];
  }

  Future<void> _pickClient(AppData s) async {
    final c = await showSearchablePicker<Customer>(
      context: context,
      title: 'Choose a client',
      items: s.customers,
      labelOf: (c) => c.name,
      subtitleOf: (c) => c.phone,
      createLabel: 'Add a new client',
      searchHint: 'Name or mobile number',
      matches: customerMatchesQuery,
      onCreate: (ctx) => openAppSubPage<Customer>(
        ctx,
        title: 'Add client',
        subtitle: 'Save their details to start tracking visits',
        child: AddCustomerPage(branches: s.branches),
      ),
    );
    if (c != null) setState(() => _customerId = c.id);
  }

  Future<void> _pickStaff(AppData s) async {
    final e = await _chooseStaff(s, 'Who will do it?');
    if (e != null) setState(() => _employeeId = e.id);
  }

  /// One service done by someone else. Picking the main stylist undoes it.
  Future<void> _pickServiceStaff(AppData s, String serviceId, String name) async {
    final e = await _chooseStaff(s, 'Who will do $name?');
    if (e == null) return;
    setState(() => e.id == _employeeId ? _serviceStaff.remove(serviceId) : _serviceStaff[serviceId] = e.id);
  }

  Future<EmployeeProfile?> _chooseStaff(AppData s, String title) {
    final multi = s.branches.length > 1;
    return showSearchablePicker<EmployeeProfile>(
      context: context,
      title: title,
      items: _staff(s),
      labelOf: (e) => e.name,
      subtitleOf: (e) => [
        e.roleTitle.isNotEmpty ? e.roleTitle : 'Stylist',
        // By id: the name stored on the staff record can be out of date.
        if (multi && _branchName(s, e.branchId) != null) _branchName(s, e.branchId)!,
      ].join(' · '),
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (d != null) setState(() => _date = dayOf(d));
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time);
    if (t != null) setState(() => _time = t);
  }

  void _pickServices(AppData s) {
    final client = _client(s, _customerId);
    final branch = _branchId(s);
    pushAppRoute(
      context,
      ServicePickerPage(
        clientName: client?.name,
        audience: _audience ?? audienceForGender(client?.gender),
        onAudienceChanged: (a) => _audience = a,
        branchId: branch.isEmpty ? null : branch,
        services: _serviceIds,
        prices: _prices,
        products: const {},
        onChanged: () => setState(() {}),
      ),
    );
  }

  Future<void> _save(AppData s) async {
    final a = Appointment(
      id: widget.editing?.id ?? '',
      customerId: _customerId,
      employeeId: _employeeId,
      branchId: _branchId(s),
      startAt: DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute),
      serviceIds: _serviceIds.toList(),
      serviceNames: _serviceNames(s),
      // Only services still on the booking, and only where it isn't the main stylist.
      serviceStaff: {
        for (final e in _serviceStaff.entries)
          if (_serviceIds.contains(e.key) && e.value != _employeeId) e.key: e.value,
      },
      notes: _notes.text,
      status: widget.editing?.status ?? kAppointmentBooked,
      createdBy: widget.editing?.createdBy ?? '',
    );
    final messenger = ScaffoldMessenger.of(context);
    final problem = a.problem;
    if (problem != null) {
      messenger.showSnackBar(SnackBar(content: Text(problem), backgroundColor: AppTheme.accentRed));
      return;
    }
    setState(() => _saving = true);
    try {
      await saveAppointment(ref, a);
      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(
        content: Text(widget.editing != null
            ? 'Appointment updated.'
            : 'Booked ${_clientName(s, a.customerId)} for ${_sentenceDay(a.startAt)}, ${appointmentTime(a.startAt)}.'),
        backgroundColor: AppTheme.accentGreen,
      ));
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: AppTheme.accentRed),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appDataProvider).valueOrNull;
    if (s == null) return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    final client = _client(s, _customerId);
    final staff = s.employeeById(_employeeId);
    final names = _serviceNames(s);
    final when = DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);
    final inPast = when.isBefore(DateTime.now()) && widget.editing == null;
    final branch = _branchId(s);
    // A service the chosen stylist's branch doesn't offer would be refused at billing.
    final offered = {for (final m in servicesAt(s.services, branch.isEmpty ? null : branch)) m.id};
    final notOffered = _serviceIds.any((id) => !offered.contains(id)) && staff != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DsCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _row(
                      icon: PhosphorIconsRegular.user,
                      label: 'Client',
                      value: client?.name,
                      placeholder: 'Choose a client',
                      detail: client?.phone,
                      onTap: () => _pickClient(s),
                    ),
                    _divider,
                    _row(
                      icon: PhosphorIconsRegular.identificationBadge,
                      label: 'With',
                      value: staff?.name,
                      placeholder: 'Choose who will do it',
                      detail: staff == null ? null : (staff.roleTitle.isNotEmpty ? staff.roleTitle : 'Stylist'),
                      onTap: () => _pickStaff(s),
                    ),
                    _divider,
                    _row(
                      icon: PhosphorIconsRegular.calendarBlank,
                      label: 'Date',
                      value: '${_weekdayNames[_date.weekday - 1]}, ${_date.day} ${_monthNames[_date.month - 1]} ${_date.year}',
                      onTap: _pickDate,
                    ),
                    _divider,
                    _row(
                      icon: PhosphorIconsRegular.clock,
                      label: 'Time',
                      value: appointmentTime(when),
                      detail: inPast ? 'This time has already passed' : null,
                      warn: inPast,
                      onTap: _pickTime,
                    ),
                    _divider,
                    _row(
                      icon: PhosphorIconsRegular.scissors,
                      label: 'Services',
                      value: names.isEmpty ? null : names.join(', '),
                      placeholder: 'Add services',
                      detail: notOffered ? "Not all of these are offered at ${staff.name}'s branch" : null,
                      warn: notOffered,
                      onTap: () => _pickServices(s),
                    ),
                  ],
                ),
              ),
              // Two or more services: each can go to a different stylist.
              // Untouched, they all stay with the main one.
              if (staff != null && _serviceIds.length > 1) ...[
                const SizedBox(height: 16),
                DsCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
                        child: Text('Who does each service',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                      ),
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
                        child: Text('Tap one if someone else does it',
                            style: TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
                      ),
                      for (final (i, id) in _serviceIds.indexed)
                        _staffLine(
                          names[i],
                          _staffName(s, _serviceStaff[id] ?? _employeeId),
                          changed: (_serviceStaff[id] ?? _employeeId) != _employeeId,
                          onTap: () => _pickServiceStaff(s, id, names[i]),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              DsCard(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                  controller: _notes,
                  maxLines: 3,
                  minLines: 2,
                  maxLength: 1000,
                  inputFormatters: kCapitalFirst,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                    hintText: 'e.g. First visit, prefers a quiet chair, colour formula',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _saving ? null : () => _save(s),
                style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
                child: _saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text(widget.editing == null ? 'Book appointment' : 'Save changes'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _divider = Divider(height: 1, indent: 52, color: AppTheme.borderSubtle);

  Widget _staffLine(String service, String who, {required bool changed, required VoidCallback onTap}) => InkWell(
        onTap: onTap,
        hoverColor: AppTheme.primaryLight.withValues(alpha: 0.5),
        highlightColor: AppTheme.primaryLight,
        splashColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(service,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, color: AppTheme.slateMedium)),
                ),
                const SizedBox(width: 12),
                Text(who,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: changed ? AppTheme.primaryBlue : AppTheme.slateDark,
                    )),
                const SizedBox(width: 8),
                const Icon(PhosphorIconsBold.caretRight, size: 13, color: AppTheme.textMuted),
              ],
            ),
          ),
        ),
      );

  Widget _row({
    required IconData icon,
    required String label,
    required String? value,
    String placeholder = '',
    String? detail,
    bool warn = false,
    required VoidCallback onTap,
  }) {
    final missing = value == null;
    return InkWell(
      onTap: onTap,
      hoverColor: AppTheme.primaryLight.withValues(alpha: 0.5),
      highlightColor: AppTheme.primaryLight,
      splashColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppTheme.slateLight),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                    const SizedBox(height: 1),
                    Text(
                      value ?? placeholder,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: missing ? AppTheme.primaryBlue : AppTheme.slateDark,
                      ),
                    ),
                    if (detail != null)
                      Text(detail,
                          style: TextStyle(fontSize: 12.5, color: warn ? AppTheme.accentAmber : AppTheme.slateLight)),
                  ],
                ),
              ),
              const Icon(PhosphorIconsBold.caretRight, size: 13, color: AppTheme.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Home card ────────────────────────────────────────────────────────────

/// The next few bookings, for Home (owner and front desk). [branchId] limits
/// it to one branch, as the owner's Home can.
class UpcomingAppointmentsCard extends ConsumerWidget {
  final VoidCallback onOpenAll;
  final void Function(Appointment) onStartBill;
  final String? branchId;

  const UpcomingAppointmentsCard({super.key, required this.onOpenAll, required this.onStartBill, this.branchId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = upcomingAppointments(_visible(ref), DateTime.now(), branchId: branchId);
    final shown = next.take(4).toList();
    return DsCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
            child: DsSectionTitle(
              'Upcoming appointments',
              actionLabel: next.length > shown.length ? 'See all ${next.length}' : 'Open',
              onAction: onOpenAll,
            ),
          ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Nothing booked yet.', style: TextStyle(fontSize: 13.5, color: AppTheme.slateLight)),
                  ),
                  TextButton.icon(
                    onPressed: () => openAppointmentForm(context, day: DateTime.now()),
                    icon: const Icon(PhosphorIconsBold.plus, size: 14),
                    label: const Text('Book one'),
                  ),
                ],
              ),
            )
          else
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 16, color: AppTheme.borderSubtle),
              AppointmentRow(appointment: shown[i], onStartBill: onStartBill, showDay: true),
            ],
        ],
      ),
    );
  }
}
