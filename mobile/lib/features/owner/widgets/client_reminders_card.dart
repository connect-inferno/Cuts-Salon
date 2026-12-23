import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/client_reminders.dart';
import '../../../data/models.dart';
import '../../../data/service_menu.dart';
import '../../../theme.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/searchable_picker.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _every(int days) => days == 1 ? 'every day' : 'every $days days';

/// When this client is due back: the usual 21 days, or their own gap per
/// service ("Haircut every 20 days, beard every 5").
class ClientRemindersCard extends ConsumerWidget {
  final Customer client;

  /// Their bills; null while loading.
  final List<Bill>? bills;
  final bool canEdit;

  const ClientRemindersCard({super.key, required this.client, required this.bills, required this.canEdit});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Next due first; one that hasn't started yet goes last.
    final reminders = client.serviceReminders.values.toList()
      ..sort((a, b) => (a.dueOn ?? DateTime(9999)).compareTo(b.dueOn ?? DateTime(9999)));
    return DsCard(
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Reminders',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
              ),
              // Their bills say when they last had each service.
              if (canEdit && bills != null)
                TextButton(
                  key: const Key('editReminders'),
                  onPressed: () => showAppDialog(
                    context: context,
                    builder: (_) => _RemindersDialog(client: client, bills: bills!),
                  ),
                  child: Text(reminders.isEmpty ? 'Set' : 'Edit'),
                ),
            ],
          ),
          if (reminders.isEmpty)
            const Text('Due back $kFollowUpDays days after each visit',
                style: TextStyle(fontSize: 13.5, color: AppTheme.textMuted)),
          for (final r in reminders)
            Padding(
              padding: const EdgeInsets.only(right: 10, bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${r.name}, ${_every(r.days)}',
                        style: const TextStyle(fontSize: 13.5, color: AppTheme.slateDark)),
                  ),
                  const SizedBox(width: 8),
                  _due(r),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _due(ServiceReminder r) {
    final due = r.dueOn;
    if (due == null) {
      return const Text('Starts at first bill', style: TextStyle(fontSize: 12.5, color: AppTheme.textMuted));
    }
    final past = daysSinceVisit(due, DateTime.now());
    return Text(
      past == -1
          ? 'Due tomorrow'
          : past == 0
          ? 'Due today'
          : past > 0
              ? 'Due since ${due.day} ${_months[due.month - 1]}'
              : 'Due ${due.day} ${_months[due.month - 1]}',
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: past >= -1 ? FontWeight.w600 : FontWeight.w400,
        color: past >= -1 ? AppTheme.primaryBlue : AppTheme.slateLight,
      ),
    );
  }
}

class _RemindersDialog extends ConsumerStatefulWidget {
  final Customer client;
  final List<Bill> bills;

  const _RemindersDialog({required this.client, required this.bills});

  @override
  ConsumerState<_RemindersDialog> createState() => _RemindersDialogState();
}

class _RemindersDialogState extends ConsumerState<_RemindersDialog> {
  late final _names = {for (final e in widget.client.serviceReminders.entries) e.key: e.value.name};
  late final _days = {
    for (final e in widget.client.serviceReminders.entries) e.key: TextEditingController(text: '${e.value.days}'),
  };
  bool _tried = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _days.values) {
      c.dispose();
    }
    super.dispose();
  }

  int? _valid(String id) {
    final n = int.tryParse(_days[id]!.text.trim());
    return n != null && n >= 1 && n <= 365 ? n : null;
  }

  /// The last day they had this service; not found = their last visit.
  DateTime? _lastHad(String serviceId) {
    DateTime? last;
    for (final b in widget.bills) {
      final at = b.createdAt;
      if (at == null || b.isCancelled || !b.items.any((i) => i.serviceId == serviceId)) continue;
      if (last == null || at.isAfter(last)) last = at;
    }
    return last ?? widget.client.lastVisitAt;
  }

  Future<void> _add(BuildContext button) async {
    final services = ref.read(appDataProvider).valueOrNull?.services ?? const <SalonService>[];
    final had = {for (final b in widget.bills) for (final i in b.items) i.serviceId};
    final left = services.where((s) => !_days.containsKey(s.id)).toList();
    // What they come in for goes first.
    final items = [...left.where((s) => had.contains(s.id)), ...left.where((s) => !had.contains(s.id))];
    final picked = await showSearchablePicker<SalonService>(
      context: context,
      anchor: button,
      title: 'Which service?',
      items: items,
      labelOf: (s) => billLineName(s, services),
      subtitleOf: (s) => s.categoryName ?? '',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _names[picked.id] = billLineName(picked, services);
      _days[picked.id] = TextEditingController();
    });
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    if (_days.keys.any((id) => _valid(id) == null)) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final was = widget.client.serviceReminders;
    try {
      await ref.read(appDataProvider.notifier).setServiceReminders(widget.client.id, {
        for (final id in _days.keys)
          id: ServiceReminder(
            name: _names[id]!,
            days: _valid(id)!,
            last: was[id]?.last ?? _lastHad(id),
            before: was[id]?.before,
          ),
      });
      if (mounted) Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content: Text('Reminders saved'), backgroundColor: AppTheme.accentGreen));
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppTheme.accentRed));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Reminders',
      subtitle: widget.client.name,
      actions: AppDialogActions(submitLabel: 'Save', submitting: _saving, onSubmit: _save),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _days.isEmpty
                ? 'They are due back $kFollowUpDays days after each visit. Add a service to set their own days for it.'
                : 'Counted from the last time they had it. You are reminded the day before.',
            style: const TextStyle(fontSize: 13.5, color: AppTheme.slateMedium, height: 1.4),
          ),
          const SizedBox(height: 12),
          for (final id in _days.keys)
            Padding(
              key: ValueKey(id),
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: Key('reminderDays_$id'),
                      controller: _days[id],
                      autofocus: _days[id]!.text.isEmpty,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                      onChanged: (_) => setState(() {}),
                      decoration: appDialogFieldDecoration(
                        label: '${_names[id]}, every (days)',
                        error: _tried && _valid(id) == null ? 'Enter 1 to 365 days' : null,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove ${_names[id]}',
                    icon: const Icon(PhosphorIconsRegular.x, size: 18, color: AppTheme.slateLight),
                    onPressed: () => setState(() {
                      _names.remove(id);
                      _days.remove(id);
                    }),
                  ),
                ],
              ),
            ),
          Builder(
            builder: (button) => Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('addReminder'),
                onPressed: () => _add(button),
                icon: const Icon(PhosphorIconsBold.plus, size: 16),
                label: const Text('Add service'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
