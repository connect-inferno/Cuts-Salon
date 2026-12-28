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
import '../../data/staff_leave.dart';
import '../../data/text_case.dart';
import '../../data/whatsapp_messages.dart';
import '../../router.dart' show pushAppRoute;
import '../../theme.dart';
import '../../widgets/add_customer_page.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/motion.dart';
import '../../widgets/app_page_header.dart';
import '../../widgets/app_sub_page.dart';
import '../../widgets/branch_button.dart';
import '../../widgets/ds.dart';
import '../../widgets/liquid_nav_bar.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/whatsapp_send.dart';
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

/// Blue = booked, amber = late, green = done, red = cancelled.
(String, Color) bookingStatus(Appointment a, DateTime now) => switch (a.status) {
      kAppointmentDone => ('Done', AppTheme.accentGreen),
      kAppointmentCancelled => ('Cancelled', AppTheme.accentRed),
      _ => isLate(a, now) ? ('Late', AppTheme.accentAmber) : ('Booked', AppTheme.accentBlue),
    };

/// Everyone on the booking, main stylist first.
String _allStaff(AppData? s, Appointment a) =>
    {a.employeeId, ...a.serviceIds.map(a.staffFor)}.map((id) => _staffName(s, id)).join(', ');

/// Reminds the client of a booking, or asks after them once it's late.
String _bookingMessage(AppData? s, Customer client, Appointment a) {
  final now = DateTime.now();
  final salon = s?.settings?.salonName;
  return isLate(a, now)
      ? lateBookingText(name: client.name, startAt: a.startAt, now: now, salon: salon)
      : bookingText(name: client.name, startAt: a.startAt, services: a.serviceNames, now: now, salon: salon);
}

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

/// Today's bookings not yet billed or cancelled, for the front desk's Home,
/// and how many of them are already past their time (the client may not
/// have come) - those need billing or cancelling.
({int open, int missed}) openBookingsToday(WidgetRef ref) {
  final now = DateTime.now();
  final open = appointmentsOn(_visible(ref), dayOf(now)).where((a) => a.isBooked).toList();
  return (open: open.length, missed: open.where((a) => a.startAt.isBefore(now)).length);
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
  // null = all branches (the owner's filter).
  String? _branchId;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(appointmentsProvider);
    final all = _visible(ref).where((a) => _branchId == null || a.branchId == _branchId).toList();
    final upcoming = upcomingAppointments(all, DateTime.now()).length;
    final dayList = appointmentsOn(all, _day);

    // On a phone one week, so the day's bookings are in view; the month opens.
    Widget calendar({required bool weekOnly}) => DsCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: MonthCalendar(
        weekOnly: weekOnly,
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
      // Shows the day it was booked for, not the one being looked at.
      onBook: () async {
        final booked = await openAppointmentForm(context, day: _day);
        if (booked != null && mounted) setState(() => _day = dayOf(booked));
      },
      onStartBill: widget.onStartBill,
    );

    return Container(
      color: AppTheme.bgSurface,
      child: Column(
        children: [
          AppPageHeader(
            title: 'Appointments',
            subtitle: upcoming == 0 ? 'Nothing coming up' : '$upcoming coming up',
            trailing: ref.watch(authControllerProvider).isOwner
                ? BranchFilter(value: _branchId, title: 'Show bookings at', onChanged: (id) => setState(() => _branchId = id))
                : null,
            actions: [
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
                padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + LiquidNavBar.barInset),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 1440 : 560),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 380, child: calendar(weekOnly: false)),
                              const SizedBox(width: 24),
                              Expanded(flex: 3, child: day),
                              // The calendar shows one day; this is what's next on any day.
                              if (c.maxWidth >= 1200) ...[
                                const SizedBox(width: 24),
                                Expanded(
                                  flex: 2,
                                  child: UpcomingAppointmentsCard(
                                    onStartBill: widget.onStartBill,
                                    branchId: _branchId,
                                    count: 10,
                                  ),
                                ),
                              ],
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [calendar(weekOnly: true), const SizedBox(height: 16), day],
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

String _closed(SalonHoliday h) => h.name.isEmpty ? 'Salon closed' : 'Salon closed: ${h.name}';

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
    final holiday = holidayOn(ref.watch(appDataProvider).valueOrNull?.settings, day);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Row(children: [Expanded(child: Text(
            '${isToday ? 'Today, ' : '${_weekdayNames[day.weekday - 1]}, '}${day.day} ${_monthNames[day.month - 1]}'
            '${appointments.isEmpty ? '' : '\n${appointments.length} booking${appointments.length == 1 ? '' : 's'}'}'
            '${booked > 0 && booked < appointments.length ? ' ($booked to come)' : ''}'
            '${holiday != null && appointments.isNotEmpty ? '\n${_closed(holiday)}' : ''}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppTheme.slateDark, letterSpacing: -0.2),
          )),
          const SizedBox(width: 10),
          // In the line, not floating: it used to cover a booking's Call and WhatsApp.
          ElevatedButton.icon(
            key: const Key('bookAppointment'),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              elevation: 0,
            ),
            onPressed: onBook,
            icon: const Icon(PhosphorIconsBold.plus, size: 15),
            label: const Text('Book'),
          ),
          ]),
        ),
        if (loading)
          const DsCard(child: Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2))))
        else if (error)
          const DsCard(
            child: Text("Couldn't load appointments. Check the connection and pull down to try again.",
                style: TextStyle(fontSize: 14, color: AppTheme.slateMedium)),
          )
        else if (appointments.isEmpty)
          DsCard(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            child: Column(
              children: [
                const Icon(PhosphorIconsRegular.calendarBlank, size: 26, color: AppTheme.textMuted),
                const SizedBox(height: 8),
                Text(holiday == null ? 'Nothing booked for this day' : _closed(holiday),
                    style: const TextStyle(fontSize: 14, color: AppTheme.slateMedium)),
                if (holiday == null) ...[
                  const SizedBox(height: 4),
                  const Text('Tap Book to add one. You can send it to the client on WhatsApp.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                ],
              ],
            ),
          )
        else
          for (final a in appointments)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 68,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(
                        appointmentTime(a.startAt),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: bookingStatus(a, DateTime.now()).$2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: DsCard(
                      padding: EdgeInsets.zero,
                      child: AppointmentRow(appointment: a, onStartBill: onStartBill, inCard: true),
                    ),
                  ),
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
  /// Starts as the selected day's week; tapping the month's name opens it.
  final bool weekOnly;

  const MonthCalendar({
    super.key,
    required this.selected,
    required this.marked,
    required this.onSelect,
    this.weekOnly = false,
  });

  @override
  State<MonthCalendar> createState() => _MonthCalendarState();
}

class _MonthCalendarState extends State<MonthCalendar> {
  late DateTime _month = DateTime(widget.selected.year, widget.selected.month);

  bool _open = false;

  bool get _week => widget.weekOnly && !_open;

  @override
  void didUpdateWidget(MonthCalendar old) {
    super.didUpdateWidget(old);
    if (widget.selected != old.selected) _month = DateTime(widget.selected.year, widget.selected.month);
  }

  void _shift(int by) {
    final s = widget.selected;
    if (_week) return widget.onSelect(DateTime(s.year, s.month, s.day + 7 * by));
    setState(() => _month = DateTime(_month.year, _month.month + by));
  }

  @override
  Widget build(BuildContext context) {
    final today = dayOf(DateTime.now());
    final offset = _month.weekday - 1; // blanks before the 1st (Monday = 0)
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final weeks = ((offset + days) / 7).ceil();
    final s = widget.selected;
    final monday = DateTime(s.year, s.month, s.day - s.weekday + 1);
    final showsToday = _week
        ? !today.isBefore(monday) && today.isBefore(DateTime(monday.year, monday.month, monday.day + 7))
        : _month.year == today.year && _month.month == today.month;
    final title = Text(
      '${_monthNames[_month.month - 1]} ${_month.year}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
    );

    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 6),
            Expanded(
              child: !widget.weekOnly
                  ? title
                  : Tooltip(
                      message: _open ? 'Show one week' : 'Show the whole month',
                      child: InkWell(
                        key: const Key('calendarToggle'),
                        onTap: () => setState(() {
                          _open = !_open;
                          _month = DateTime(s.year, s.month);
                        }),
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          height: 44,
                          child: Row(
                            children: [
                              Flexible(child: title),
                              const SizedBox(width: 6),
                              Icon(_open ? PhosphorIconsBold.caretUp : PhosphorIconsBold.caretDown,
                                  size: 13, color: AppTheme.slateMedium),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
            if (!showsToday)
              TextButton(
                onPressed: () {
                  setState(() => _month = DateTime(today.year, today.month));
                  widget.onSelect(today);
                },
                child: const Text('Today'),
              ),
            IconButton(
              tooltip: _week ? 'Previous week' : 'Previous month',
              onPressed: () => _shift(-1),
              icon: const Icon(PhosphorIconsBold.caretLeft, size: 16, color: AppTheme.slateMedium),
            ),
            IconButton(
              tooltip: _week ? 'Next week' : 'Next month',
              onPressed: () => _shift(1),
              icon: const Icon(PhosphorIconsBold.caretRight, size: 16, color: AppTheme.slateMedium),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Expanded(
                child: Center(
                  child: Text(w, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.textMuted)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: Column(
            children: [
              if (_week)
                Row(
                  children: [
                    for (var c = 0; c < 7; c++)
                      Expanded(child: _cell(DateTime(monday.year, monday.month, monday.day + c), today)),
                  ],
                )
              else
                for (var w = 0; w < weeks; w++)
                  Row(
                    children: [
                      for (var c = 0; c < 7; c++)
                        Expanded(child: _monthCell(w * 7 + c - offset + 1, days, today)),
                    ],
                  ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _monthCell(int n, int days, DateTime today) =>
      n < 1 || n > days ? const SizedBox(height: 44) : _cell(DateTime(_month.year, _month.month, n), today);

  Widget _cell(DateTime date, DateTime today) {
    final n = date.day;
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
      label: '$n ${_monthNames[date.month - 1]}${marked ? ', has appointments' : ''}',
      child: InkWell(
        onTap: () => widget.onSelect(date),
        customBorder: const CircleBorder(),
        child: SizedBox(
          height: 44,
          child: Center(
            child: Container(
              width: 38,
              height: 38,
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
  // The Appointments day list: time sits outside the card, every row has a
  // status pill (Booked too), no chevron.
  final bool inCard;
  final bool showChevron;
  final bool hideTodayLabel;

  const AppointmentRow({
    super.key,
    required this.appointment,
    required this.onStartBill,
    this.showDay = false,
    this.inCard = false,
    this.showChevron = true,
    this.hideTodayLabel = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appDataProvider).valueOrNull;
    final a = appointment;
    final cancelled = a.status == kAppointmentCancelled;
    final (status, statusColor) = bookingStatus(a, DateTime.now());
    final dayLabel = showDay ? appointmentDay(a.startAt, DateTime.now()) : null;
    final showDayText = dayLabel != null && !(hideTodayLabel && dayLabel == 'Today');
    final client = _client(s, a.customerId);
    final reachable = a.isBooked && client != null && whatsappNumberOk(client.phone);
    return LayoutBuilder(builder: (context, box) {
    // On the smallest phones the name needs the room: open the booking to call.
    final contact = reachable && box.maxWidth >= 270;
    return InkWell(
      onTap: () => showAppointmentSheet(context, a, onStartBill: onStartBill),
      hoverColor: AppTheme.primaryLight.withValues(alpha: 0.5),
      highlightColor: AppTheme.primaryLight,
      splashColor: Colors.transparent,
      child: Padding(
        padding: EdgeInsets.fromLTRB(inCard ? 14 : 16, 13, 16, 13),
        child: Row(
          children: [
            if (!inCard)
              SizedBox(
                width: 80, // "Wed 30 Dec" and a gap
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showDayText)
                      Text(dayLabel, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                    Text(
                      appointmentTime(a.startAt),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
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
                      fontSize: 15,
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
                    style: const TextStyle(fontSize: 13, color: AppTheme.slateLight),
                  ),
                ],
              ),
            ),
            if (status != 'Booked' || (inCard && !(contact && box.maxWidth < 340))) ...[
              const SizedBox(width: 8),
              DsPill(status, color: statusColor),
            ],
            if (contact) ...[
              const SizedBox(width: 4),
              CallButton(phone: client.phone, tooltip: 'Call ${client.name}'),
              WhatsAppButton(phone: client.phone, tooltip: 'WhatsApp ${client.name}', text: () => _bookingMessage(s, client, a)),
            ],
            if (!inCard && showChevron) ...[
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded, size: 20, color: AppTheme.textMuted),
            ],
          ],
        ),
      ),
    );
    });
  }
}

/// The booking's details and what can be done with it: start the bill, edit,
/// mark done, or cancel (asks first).
void showAppointmentSheet(BuildContext context, Appointment a, {required void Function(Appointment) onStartBill}) {
  showAppDialog<void>(
    context: context,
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
          await saveAppointment(ref.read, live.withStatus(status));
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

      return AppDialog(
        title: client?.name ?? 'Client',
        subtitle: live.isBooked
            ? client?.phone
            : '${live.status == kAppointmentCancelled ? 'Cancelled' : 'Done'}${(client?.phone ?? '').isEmpty ? '' : ' · ${client!.phone}'}',
        trailing: live.isBooked && client != null && whatsappNumberOk(client.phone)
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CallButton(phone: client.phone),
                  WhatsAppButton(
                    phone: client.phone,
                    tooltip: 'Send booking on WhatsApp',
                    text: () => _bookingMessage(s, client, live),
                  ),
                ],
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final container = ProviderScope.containerOf(context);
                    try {
                      await saveAppointment(ref.read, live.withStatus(kAppointmentCancelled));
                    } catch (e) {
                      messenger.showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppTheme.accentRed));
                      return;
                    }
                    if (sheet.mounted) Navigator.pop(sheet);
                    showUndo(messenger, 'Booking for ${client?.name ?? 'this client'} cancelled.',
                        () => saveAppointment(container.read, live.withStatus(kAppointmentBooked)));
                  },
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
      );
    }),
  );
}

// ─── Book / edit ──────────────────────────────────────────────────────────

/// Opens the booking form: new (on [day]) or [editing] an existing booking.
/// Returns when it is booked for, or null if it was closed.
Future<DateTime?> openAppointmentForm(BuildContext context, {DateTime? day, Appointment? editing}) =>
    showAppDialog<DateTime>(
      context: context,
      builder: (_) => AppDialog(
        title: editing == null ? 'Book appointment' : 'Edit appointment',
        fills: true,
        child: _AppointmentForm(day: day, editing: editing),
      ),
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
  /// Where the owner will do it (2+ branches; anyone else's is their own).
  late String? _ownerBranch = (widget.editing?.branchId ?? '').isEmpty ? null : widget.editing!.branchId;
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
        .where((e) => e.active && !e.isReceptionist && e.worksAt(auth.isReceptionist ? auth.branchId : null))
        .toList();
  }

  String _branchId(AppData s) {
    final auth = ref.read(authControllerProvider);
    if (auth.isReceptionist) return auth.branchId ?? '';
    final staff = s.employeeById(_employeeId);
    if (staff != null && staff.role != 'OWNER' && staff.branchId.isNotEmpty) return staff.branchId;
    // The owner has no branch of their own. A booking saved without one was
    // invisible to the front desk.
    return _ownerBranch ?? mainBranchId([for (final b in s.branches) (id: b.id, name: b.name)]) ?? '';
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

  Future<void> _pickClient(BuildContext field, AppData s) async {
    final c = await showSearchablePicker<Customer>(
      context: context,
      anchor: field,
      title: 'Choose a client',
      items: s.customers,
      labelOf: (c) => c.name,
      subtitleOf: (c) => c.phone,
      createLabel: 'Add a new client',
      searchHint: 'Name or mobile number',
      matches: customerMatchesQuery,
      onCreate: (ctx, typed) => openAppSubPage<Customer>(
        ctx,
        title: 'Add client',
        subtitle: 'Save their details to start tracking visits',
        child: AddCustomerPage(branches: s.branches, typed: typed),
      ),
    );
    if (c != null) setState(() => _customerId = c.id);
  }

  /// One service done by someone else. Picking the main stylist undoes it.
  Future<void> _pickServiceStaff(BuildContext button, AppData s, String serviceId, String name) async {
    final e = await _chooseStaff(button, s, 'Who will do $name?');
    if (e == null) return;
    setState(() => e.id == _employeeId ? _serviceStaff.remove(serviceId) : _serviceStaff[serviceId] = e.id);
  }

  Future<EmployeeProfile?> _chooseStaff(BuildContext button, AppData s, String title) {
    final multi = s.branches.length > 1;
    return showSearchablePicker<EmployeeProfile>(
      context: context,
      anchor: button,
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
      await saveAppointment(ref.read, a);
      if (!mounted) return;
      Navigator.pop(context, a.startAt);
      final client = _client(s, a.customerId);
      messenger.showSnackBar(SnackBar(
        content: Text(widget.editing != null
            ? 'Appointment updated.'
            : 'Booked ${_clientName(s, a.customerId)} for ${_sentenceDay(a.startAt)}, ${appointmentTime(a.startAt)}.'),
        backgroundColor: AppTheme.accentGreen,
        // One tap to tell the client, from this phone's WhatsApp.
        action: client == null || !whatsappNumberOk(client.phone)
            ? null
            : SnackBarAction(
                label: 'WhatsApp',
                textColor: Colors.white,
                onPressed: () => sendWhatsApp(
                  messenger,
                  client.phone,
                  bookingText(
                    name: client.name,
                    startAt: a.startAt,
                    services: a.serviceNames,
                    now: DateTime.now(),
                    salon: s.settings?.salonName,
                  ),
                ),
              ),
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

    final staffList = _staff(s);
    // Half-hour slots around the chosen time; "Other" opens the clock.
    final start = (_time.hour * 60 + _time.minute) ~/ 30 * 30 - 30;
    final first = start.clamp(0, 24 * 60 - 180);
    final slots = [
      for (var k = 0; k < 6; k++) TimeOfDay(hour: (first + k * 30) ~/ 60, minute: (first + k * 30) % 60),
    ];
    String slotLabel(TimeOfDay t) => appointmentTime(DateTime(2000, 1, 1, t.hour, t.minute));
    final onSlot = slots.any((t) => t == _time);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _label('Client'),
                Builder(builder: (field) => _field(
                  icon: PhosphorIconsRegular.magnifyingGlass,
                  text: client == null ? null : '${client.name} · ${client.phone}',
                  hint: 'Search client by name or phone',
                  onTap: () => _pickClient(field, s),
                )),
                _label('Date'),
                _field(
                  icon: PhosphorIconsRegular.calendarBlank,
                  text: '${_weekdayNames[_date.weekday - 1]}, ${_date.day} ${_monthNames[_date.month - 1]} ${_date.year}',
                  onTap: _pickDate,
                ),
                if (holidayOn(s.settings, _date) case final h?) _warn(_closed(h)),
                _label('Time'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final t in slots) _chip(slotLabel(t), t == _time, () => setState(() => _time = t)),
                    _chip(onSlot ? 'Other' : slotLabel(_time), !onSlot, _pickTime),
                  ],
                ),
                if (inPast) _warn('This time has already passed'),
                _label('Services', action: TextButton(onPressed: () => _pickServices(s), child: const Text('+ Add'))),
                if (_serviceIds.isEmpty)
                  _field(icon: PhosphorIconsRegular.scissors, hint: 'Add services', onTap: () => _pickServices(s))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (i, id) in _serviceIds.toList().indexed)
                        InputChip(
                          label: Text(names[i]),
                          onDeleted: () => setState(() {
                            _serviceIds.remove(id);
                            _serviceStaff.remove(id);
                          }),
                          deleteIcon: const Icon(PhosphorIconsBold.x, size: 12),
                          backgroundColor: AppTheme.bgMuted,
                          side: BorderSide.none,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          labelStyle: const TextStyle(fontSize: 13, color: AppTheme.slateDark),
                        ),
                    ],
                  ),
                if (notOffered) _warn('Not all of these are offered at this branch'),
                _label('Stylist'),
                if (staff?.role == 'OWNER' && ref.watch(authControllerProvider).isOwner)
                  BranchFilter(
                    value: branch,
                    title: 'Which branch?',
                    allowAll: false,
                    pill: true,
                    onChanged: (id) => setState(() => _ownerBranch = id),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in staffList)
                      InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => setState(() => _employeeId = e.id),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 40),
                          padding: const EdgeInsets.fromLTRB(5, 5, 12, 5),
                          decoration: BoxDecoration(
                            color: e.id == _employeeId ? AppTheme.primaryLight : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: e.id == _employeeId ? AppTheme.primaryBlue : AppTheme.borderSubtle),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(
                                radius: 12,
                                backgroundColor: e.id == _employeeId ? AppTheme.primaryBlue : AppTheme.avatarColorsFor(e.name).$1,
                                child: Text(e.name.isEmpty ? '?' : e.name[0].toUpperCase(),
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: e.id == _employeeId ? Colors.white : AppTheme.avatarColorsFor(e.name).$2)),
                              ),
                              const SizedBox(width: 6),
                              Text(e.name.split(' ').first,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                // Only a warning: they may have agreed to come in for this one.
                for (final id in {
                  if (staff != null) _employeeId,
                  for (final e in _serviceStaff.entries)
                    if (_serviceIds.contains(e.key)) e.value,
                })
                  if (ref.watch(dayOffProvider((staffId: id, day: _date))).valueOrNull case final off?)
                    _warn('${_staffName(s, id)} is off that day (${offLabel(off).toLowerCase()}). You can still book.'),
                // Two or more services: each can go to a different stylist.
                // Untouched, they all stay with the main one.
                if (staff != null && _serviceIds.length > 1) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 10, 4, 4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Who does each service', style: TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                        for (final (i, id) in _serviceIds.indexed) ...[
                          if (i > 0) const Divider(height: 1, color: AppTheme.bgMuted),
                          Row(
                            children: [
                              Expanded(
                                child: Text('${names[i]} · ${_staffName(s, _serviceStaff[id] ?? _employeeId)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 14, color: AppTheme.slateDark)),
                              ),
                              Builder(
                                builder: (button) => TextButton(
                                  onPressed: () => _pickServiceStaff(button, s, id, names[i]),
                                  child: const Text('Change'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                _label('Notes (optional)'),
                TextField(
                  controller: _notes,
                  maxLines: 3,
                  minLines: 2,
                  maxLength: 1000,
                  inputFormatters: kCapitalFirst,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: 'Add any preference or reminder',
                    filled: true,
                    fillColor: AppTheme.bgMuted,
                    counterText: '',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: SizedBox(
            height: 50,
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _saving ? null : () => _save(s),
              child: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(widget.editing == null ? 'Book appointment' : 'Save changes'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _label(String text, {Widget? action}) => Padding(
        padding: EdgeInsets.only(top: 16, bottom: action == null ? 6 : 0),
        child: Row(
          children: [
            Expanded(
              child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateMedium)),
            ),
            if (action != null) action,
          ],
        ),
      );

  Widget _warn(String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text, style: const TextStyle(fontSize: 13, color: AppTheme.accentAmber)),
      );

  Widget _field({required IconData icon, String? text, String hint = '', required VoidCallback onTap}) => Material(
        color: AppTheme.bgMuted,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 16, color: AppTheme.slateLight),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(text ?? hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: text == null ? AppTheme.textMuted : AppTheme.slateDark)),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _chip(String text, bool on, VoidCallback onTap) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: on ? AppTheme.primaryLight : AppTheme.bgMuted,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? AppTheme.primaryBlue : Colors.transparent),
          ),
          child: Text(text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                color: on ? AppTheme.primaryBlue : AppTheme.slateDark,
              )),
        ),
      );
}

// ─── Home card ────────────────────────────────────────────────────────────

/// The next few bookings, for Home (owner and front desk). [branchId] limits
/// it to one branch, as the owner's Home can.
class UpcomingAppointmentsCard extends ConsumerWidget {
  /// Null on the Appointments page itself.
  final VoidCallback? onOpenAll;
  final void Function(Appointment) onStartBill;
  final String? branchId;

  final int count;

  const UpcomingAppointmentsCard({super.key, this.onOpenAll, required this.onStartBill, this.branchId, this.count = 4});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = upcomingAppointments(_visible(ref), DateTime.now(), branchId: branchId);
    final shown = next.take(count).toList();
    return DsCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Upcoming appointments',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.slateDark,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                if (onOpenAll != null) InkWell(
                  onTap: onOpenAll,
                  borderRadius: BorderRadius.circular(6),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      'See all',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.primaryBlue),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Nothing booked yet.', style: TextStyle(fontSize: 14, color: AppTheme.slateLight)),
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
              if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
              AppointmentRow(
                appointment: shown[i],
                onStartBill: onStartBill,
                showDay: true,
                showChevron: false,
                hideTodayLabel: true,
              ),
            ],
        ],
      ),
    );
  }
}
