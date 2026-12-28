/// The front desk's Home: who has dues, whose
/// birthday it is and which stylists are in. All from data sign-in already
/// loaded, except who's in (one attendance get per stylist, by id - the
/// rules let her fetch her branch's records but never list attendance).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/app_data.dart';
import '../../data/attendance_labels.dart';
import '../../data/birthday.dart';
import '../../data/models.dart';
import '../../data/salon_plan.dart';
import '../../data/money.dart';
import '../../data/staff_leave.dart';
import '../../data/whatsapp_messages.dart';
import '../../firebase/firestore_models.dart' show FSAttendanceRecord;
import '../../firebase/salon_auth.dart';
import '../../firebase/salon_firestore.dart';
import '../../theme.dart';
import '../../widgets/ds.dart';
import '../../widgets/whatsapp_send.dart';
import '../auth/auth_provider.dart';

typedef DeskToday = ({
  double owed,
  int owingClients,
  List<Customer> birthdays,
});

/// Today at [branchId]: what the branch's clients still owe, and its clients
/// with a birthday today. The day's money is on Daily closing, not here.
DeskToday deskToday(AppData s, String branchId, DateTime now) {
  var owed = 0.0;
  final owing = <String>{};
  for (final b in s.unpaidBills.where((b) => b.branchId == branchId)) {
    owed += b.amountDue;
    owing.add(b.customerId);
  }
  return (
    owed: owed,
    owingClients: owing.length,
    birthdays: s.customers
        .where((c) => c.branchId == branchId && daysUntilBirthday(c.birthday, now) == 0)
        .toList(),
  );
}

/// Today's attendance for the stylists in a comma-joined id list.
final _teamTodayProvider =
    FutureProvider.autoDispose.family<Map<String, FSAttendanceRecord?>, String>((ref, ids) async {
  final app = SalonAuth.currentApp(ref.read(authControllerProvider).salonId ?? '');
  if (app == null || ids.isEmpty) return const {};
  return SalonFirestore(app).attendanceOn(ids.split(','));
});

class FrontDeskToday extends ConsumerWidget {
  final AppData state;
  final String branchId;
  final VoidCallback onOpenDues;

  const FrontDeskToday({super.key, required this.state, required this.branchId, required this.onOpenDues});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final d = deskToday(state, branchId, now);
    final team = state.employees.where((e) => e.active && !e.isReceptionist && e.branchId == branchId).toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    const muted = TextStyle(fontSize: 13, color: AppTheme.slateLight);
    const figure = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (d.owed > 0) ...[
          const SizedBox(height: 12),
          DsCard(
            key: const Key('deskDues'),
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            onTap: onOpenDues,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${formatInr(d.owed)} due from ${d.owingClients} client${d.owingClients == 1 ? '' : 's'}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.accentAmber),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, size: 20, color: AppTheme.textMuted),
              ],
            ),
          ),
        ],
        if (team.isNotEmpty && state.plan.has(SalonFeature.attendance)) ...[
          const SizedBox(height: 12),
          _TeamToday(team: team),
        ],
        if (state.plan.has(SalonFeature.clients)) for (final c in d.birthdays) ...[
          const SizedBox(height: 12),
          DsCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Birthday today', style: muted),
                      Text(c.name, style: figure),
                    ],
                  ),
                ),
                // Sent from the desk's own WhatsApp - separate from the automatic
                // wishes, which need the client's consent and the salon's switch.
                WhatsAppButton(
                  phone: c.phone,
                  label: 'Wish',
                  text: () => birthdayText(name: c.name, salon: state.settings?.salonName),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// The branch's stylists: on shift, left, or not in yet - so a walk-in can
/// be put with someone who's actually here.
class _TeamToday extends ConsumerWidget {
  final List<EmployeeProfile> team;
  const _TeamToday({required this.team});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(_teamTodayProvider(team.map((e) => e.id).join(',')));
    return DsCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Team today', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
          const SizedBox(height: 4),
          for (final (i, e) in team.indexed) ...[
            if (i > 0) const Divider(height: 1, color: AppTheme.bgMuted),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Expanded(
                    child: Text(e.name, style: const TextStyle(fontSize: 14, color: AppTheme.slateDark)),
                  ),
                  records.when(
                    loading: () => const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    // Rules not deployed yet, or offline: say nothing rather than guess.
                    error: (_, __) => const DsPill('Not known'),
                    data: (r) => inTodayPill(r[e.id]),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Today for one stylist: their clock times, or what the owner marked.
DsPill inTodayPill(FSAttendanceRecord? r) {
  if (isOffStatus(r?.status)) return DsPill(offLabel(r!.status));
  if (r?.clockOut != null) return DsPill('Left ${formatClockTime(r!.clockOut!)}');
  if (r?.clockIn != null) return DsPill('In since ${formatClockTime(r!.clockIn!)}', color: AppTheme.accentGreen);
  return switch (r?.status) {
    'PRESENT' => const DsPill('Present', color: AppTheme.accentGreen),
    'LATE' => const DsPill('Late', color: AppTheme.accentAmber),
    'ABSENT' => const DsPill('Absent', color: AppTheme.accentRed),
    _ => const DsPill('Not in yet'),
  };
}
