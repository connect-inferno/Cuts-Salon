/// The owner's (and front desk's) notifications about clients. Worked out on
/// this device from data sign-in already loaded, so they cost no Firestore
/// reads; "done" is kept on this device only, so no writes either.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/auth/auth_provider.dart';
import 'app_data.dart';
import 'birthday.dart';
import 'client_package.dart';
import 'client_reminders.dart';
import 'models.dart';
import 'money.dart';
import 'whatsapp_messages.dart';

enum NoticeKind { birthday, reminder, package }

/// A package's credit is worth a nudge this many days before it ends.
const int kPackageEndingDays = 7;

class ClientNotice {
  /// Carries its date, so next year's birthday or the next haircut is new again.
  final String id;
  final NoticeKind kind;
  final Customer client;
  final String text;

  /// The ready WhatsApp message; null = nothing to send yet.
  final String Function(String? salon)? message;

  const ClientNotice({required this.id, required this.kind, required this.client, required this.text, this.message});
}

/// Everything to tell the owner about their clients at [now], most pressing
/// first: birthdays today, reminders, packages about to end, birthdays tomorrow.
List<ClientNotice> clientNotices(AppData state, DateTime now) {
  final today = <ClientNotice>[];
  final tomorrow = <ClientNotice>[];
  final reminders = <(DateTime, ClientNotice)>[];
  for (final c in state.customers) {
    final days = daysUntilBirthday(c.birthday, now);
    if (days == 0 || days == 1) {
      (days == 0 ? today : tomorrow).add(ClientNotice(
        id: 'birthday|${c.id}|${reminderDay(now)}',
        kind: NoticeKind.birthday,
        client: c,
        text: days == 0 ? 'Birthday today' : 'Birthday tomorrow',
        message: days == 0 ? (salon) => birthdayText(name: c.name, salon: salon) : null,
      ));
    }
    // Never been in: nothing to come back for yet.
    final due = c.lastVisitAt == null ? const <ServiceReminder>[] : dueReminders(c, now);
    if (due.isNotEmpty) {
      reminders.add((
        due.first.dueOn!,
        ClientNotice(
          // A second service falling due is news, so it's a new one.
          id: 'reminder|${c.id}|${[for (final r in due) '${r.name} ${reminderDay(r.dueOn!)}'].join(',')}',
          kind: NoticeKind.reminder,
          client: c,
          text: dueReminderLabel(due, now),
          message: (salon) => remindersText(c, due, salon, now),
        ),
      ));
    }
  }
  reminders.sort((a, b) => a.$1.compareTo(b.$1));

  final byId = {for (final c in state.customers) c.id: c};
  final ending = [
    for (final p in state.clientPackages)
      if (p.isUsableAt(now) && daysSinceVisit(now, p.expiresAt) <= kPackageEndingDays && byId[p.customerId] != null) p,
  ]..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
  return [
    ...today,
    for (final r in reminders) r.$2,
    for (final p in ending)
      ClientNotice(
        id: 'package|${p.id}|${reminderDay(p.expiresAt)}',
        kind: NoticeKind.package,
        client: byId[p.customerId]!,
        text: '${formatInr(p.balance)} package credit ends ${packageDate(p.expiresAt)}',
        message: (salon) => packageEndingText(
          name: byId[p.customerId]!.name,
          left: p.balance,
          until: packageDate(p.expiresAt),
          salon: salon,
        ),
      ),
    ...tomorrow,
  ];
}

/// The notices marked done on this device.
final doneNoticesProvider = NotifierProvider<DoneNotices, Set<String>>(DoneNotices.new);

class DoneNotices extends Notifier<Set<String>> {
  late String _key;

  @override
  Set<String> build() {
    final key = _key = 'stylux.doneNotices.${ref.watch(authControllerProvider.select((a) => a.salonId)) ?? ''}';
    SharedPreferences.getInstance().then((prefs) {
      final saved = prefs.getStringList(key);
      if (saved != null && key == _key) state = {...saved, ...state};
      // No storage (private window): done lasts until the app is closed.
    }).catchError((_) {});
    return const {};
  }

  void done(String id) => _set({...state, id});

  void undo(String id) => _set({...state}..remove(id));

  void _set(Set<String> ids) {
    state = ids;
    // Only the newest: old ones are about days long past.
    final keep = ids.length > 500 ? ids.skip(ids.length - 500).toList() : ids.toList();
    SharedPreferences.getInstance().then((p) => p.setStringList(_key, keep)).ignore();
  }
}
