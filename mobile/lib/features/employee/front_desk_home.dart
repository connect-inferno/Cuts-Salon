/// The front desk's Home: what her branch took today, who owes, whose
/// birthday it is and which stylists are in. All from data sign-in already
/// loaded, except who's in (one attendance get per stylist, by id - the
/// rules let her fetch her branch's records but never list attendance).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../data/app_data.dart';
import '../../data/attendance_labels.dart';
import '../../data/models.dart';
import '../../data/money.dart';
import '../../firebase/firestore_models.dart' show FSAttendanceRecord;
import '../../firebase/salon_auth.dart';
import '../../firebase/salon_firestore.dart';
import '../../theme.dart';
import '../../widgets/ds.dart';
import '../../widgets/open_link.dart';
import '../auth/auth_provider.dart';
import '../owner/widgets/owner_birthdays_page.dart' show OwnerBirthdaysPage;

typedef DeskToday = ({
  Map<String, double> takenByMethod,
  double owed,
  int owingClients,
  List<Customer> birthdays,
});

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Today at [branchId]: money taken on today's bills by method (package
/// credit left out - no money changed hands), what the branch's clients still
/// owe, and its clients with a birthday today.
/// shortcut: a due cleared today on an older bill isn't in today's takings;
/// read the payments ledger by date if the drawer count must include it.
DeskToday deskToday(AppData s, String branchId, DateTime now) {
  final taken = <String, double>{};
  var owed = 0.0;
  final owing = <String>{};
  for (final b in s.bills.where((b) => b.branchId == branchId)) {
    if (b.createdAt != null && _sameDay(b.createdAt!, now)) {
      b.collectedByMethod.forEach((method, amount) {
        if (method != kPackageMethod) taken[method] = (taken[method] ?? 0) + amount;
      });
    }
    if (b.amountDue > 0) {
      owed += b.amountDue;
      owing.add(b.customerId);
    }
  }
  return (
    takenByMethod: taken,
    owed: owed,
    owingClients: owing.length,
    birthdays: s.customers
        .where((c) => c.branchId == branchId && OwnerBirthdaysPage.daysUntil(c, now) == 0)
        .toList(),
  );
}

/// Today's attendance for the stylists in a comma-joined id list.
final _teamTodayProvider =
    FutureProvider.autoDispose.family<Map<String, FSAttendanceRecord?>, String>((ref, ids) async {
  final app = SalonAuth.currentApp(ref.read(authControllerProvider).salonId ?? '');
  if (app == null || ids.isEmpty) return const {};
  return SalonFirestore(app).todayAttendanceFor(ids.split(','));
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
    final total = d.takenByMethod.values.fold(0.0, (a, b) => a + b);
    final split = d.takenByMethod.entries.where((e) => e.value > 0.009).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final team = state.employees.where((e) => e.active && !e.isReceptionist && e.branchId == branchId).toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Money: what came in today, and what's still owed.
        DsCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Taken today', style: TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                    const SizedBox(height: 2),
                    Text(formatInr(total),
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.slateDark,
                          fontFeatures: [FontFeature.tabularFigures()],
                        )),
                    const SizedBox(height: 2),
                    Text(
                      split.isEmpty
                          ? 'No bills yet today'
                          : split.map((e) => '${paymentMethodLabel(e.key)} ${formatInr(e.value)}').join(' · '),
                      style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium),
                    ),
                  ],
                ),
              ),
              if (d.owed > 0) ...[
                const Divider(height: 1, color: AppTheme.borderSubtle),
                InkWell(
                  onTap: onOpenDues,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                      child: Row(
                        children: [
                          const Icon(PhosphorIconsRegular.handCoins, size: 20, color: AppTheme.accentAmber),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${formatInr(d.owed)} to collect',
                                    style: const TextStyle(
                                        fontSize: 14.5, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                                Text('Owed by ${d.owingClients} client${d.owingClients == 1 ? '' : 's'}',
                                    style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 20, color: AppTheme.textMuted),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (team.isNotEmpty) ...[
          const SizedBox(height: 14),
          _TeamToday(team: team),
        ],
        if (d.birthdays.isNotEmpty) ...[
          const SizedBox(height: 14),
          DsCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: DsSectionTitle('Birthdays today'),
                ),
                for (final c in d.birthdays)
                  DsListRow(
                    leading: DsAvatar(c.name, size: 36),
                    title: c.name,
                    subtitle: c.phone,
                    showChevron: false,
                    trailing: IconButton(
                      tooltip: 'Wish ${c.name} on WhatsApp',
                      icon: const Icon(PhosphorIconsRegular.whatsappLogo, color: AppTheme.accentGreen),
                      onPressed: () => _wish(context, c, state.settings?.salonName),
                    ),
                  ),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// A wish typed and sent from the desk's own WhatsApp - separate from the
  /// automatic ones, which need the client's consent and the salon's switch.
  void _wish(BuildContext context, Customer c, String? salon) {
    final number = whatsappNumber(c.phone);
    final first = c.name.trim().split(' ').first;
    final from = (salon ?? '').trim().isEmpty ? '' : ' from all of us at ${salon!.trim()}';
    final text = Uri.encodeComponent('Happy birthday, $first! Wishing you a wonderful year ahead$from.');
    if (number == null || !openLink('https://wa.me/$number?text=$text')) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${c.phone} does not look like a WhatsApp number.'),
        backgroundColor: AppTheme.accentRed,
      ));
    }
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
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: DsSectionTitle("Who's in today"),
          ),
          for (final e in team)
            DsListRow(
              leading: DsAvatar(e.name, size: 36),
              title: e.name,
              subtitle: e.roleTitle.isNotEmpty ? e.roleTitle : 'Stylist',
              showChevron: false,
              trailing: records.when(
                loading: () => const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                // Rules not deployed yet, or offline: say nothing rather than guess.
                error: (_, __) => const DsPill('Not known'),
                data: (r) => _status(r[e.id]),
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _status(FSAttendanceRecord? r) {
    if (r?.clockIn == null) return const DsPill('Not in yet');
    if (r!.clockOut != null) return DsPill('Left ${formatClockTime(r.clockOut!)}');
    return DsPill('In since ${formatClockTime(r.clockIn!)}', color: AppTheme.accentGreen);
  }
}
