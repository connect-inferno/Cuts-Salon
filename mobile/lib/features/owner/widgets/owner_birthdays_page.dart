import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/birthday.dart';
import '../../../data/models.dart';
import '../../../theme.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/open_link.dart';
import 'owner_customers_employees_tab.dart' show showClientBirthdayDialog;

/// Clients' birthdays, opened from the Birthdays button on Clients.
class OwnerBirthdaysPage extends ConsumerWidget {
  const OwnerBirthdaysPage({super.key});

  /// Days from today until [cust]'s next birthday, or null when none saved.
  static int? daysUntil(Customer cust, DateTime today) {
    final parsed = parseBirthday(cust.birthday);
    if (parsed == null) return null;
    final (month, day) = parsed;
    final base = DateTime(today.year, today.month, today.day);
    DateTime on(int year) {
      final leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;
      return (month == 2 && day == 29 && !leap) ? DateTime(year, 2, 28) : DateTime(year, month, day);
    }

    var next = on(today.year);
    if (next.isBefore(base)) next = on(today.year + 1);
    return next.difference(base).inDays;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(appDataProvider).when(
          loading: () => const AppLoadingView(shape: SkeletonShape.list),
          error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
          data: (state) => _buildBody(context, ref, state),
        );
  }

  Widget _buildBody(BuildContext context, WidgetRef ref, AppData state) {
    final today = DateTime.now();
    final withDays = <(Customer, int)>[];
    final missing = <Customer>[];
    for (final c in state.customers) {
      final d = daysUntil(c, today);
      if (d == null) {
        missing.add(c);
      } else {
        withDays.add((c, d));
      }
    }
    withDays.sort((a, b) => a.$2.compareTo(b.$2));
    final todayList = withDays.where((e) => e.$2 == 0).toList();
    final weekList = withDays.where((e) => e.$2 >= 1 && e.$2 <= 6).toList();
    final monthList = withDays.where((e) => e.$2 >= 7 && e.$2 <= 30).toList();
    final autoOn = state.settings?.whatsappEnabled == true;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 28 + MediaQuery.paddingOf(context).bottom),
          children: [
            if (withDays.isEmpty && missing.isNotEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No birthdays saved yet. Add them below - they power the automatic WhatsApp wishes.',
                  style: TextStyle(fontSize: 13, color: AppTheme.slateLight),
                ),
              ),
            ..._section(context, ref, 'Today', todayList),
            ..._section(context, ref, 'This week', weekList),
            ..._section(context, ref, 'Later this month', monthList),
            if (withDays.isNotEmpty && todayList.isEmpty && weekList.isEmpty && monthList.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No birthdays in the next 30 days.', style: TextStyle(fontSize: 13, color: AppTheme.slateLight)),
              ),
            if (missing.isNotEmpty) ...[
              const SizedBox(height: 12),
              _heading('No birthday saved', missing.length),
              DsCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (var i = 0; i < missing.length && i < 50; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          children: [
                            _neutralAvatar(missing[i].name),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    missing[i].name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                                  ),
                                  Text(
                                    missing[i].phone,
                                    style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: () => showClientBirthdayDialog(context, ref, missing[i]),
                              child: const Text('Add'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (missing.length > 50)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'and ${missing.length - 50} more - add birthdays from each client\'s page.',
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            _autoWishCard(autoOn),
          ],
        ),
      ),
    );
  }

  static Widget _neutralAvatar(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.isEmpty ? '?' : parts.take(2).map((p) => p[0].toUpperCase()).join();
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: Color(0xFFF1F2F4), shape: BoxShape.circle),
      child: Text(initials, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
    );
  }

  static Widget _heading(String title, int count) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
              ),
            ),
            Text('$count', style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
          ],
        ),
      );

  Widget _autoWishCard(bool autoOn) {
    final color = autoOn ? AppTheme.accentGreen : AppTheme.slateLight;
    return DsCard(
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(11)),
            child: Icon(PhosphorIconsRegular.whatsappLogo, size: 19, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  autoOn ? 'Automatic wishes are on' : 'Automatic wishes are off',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                ),
                const SizedBox(height: 2),
                Text(
                  autoOn
                      ? 'Clients who agreed to WhatsApp get a wish at 10 AM on their birthday.'
                      : 'Turn them on in Profile > Business > WhatsApp Messages, or send wishes yourself below.',
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _section(BuildContext context, WidgetRef ref, String title, List<(Customer, int)> items) {
    if (items.isEmpty) return const [];
    return [
      const SizedBox(height: 6),
      _heading(title, items.length),
      DsCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
              _row(context, ref, items[i].$1, items[i].$2),
            ],
          ],
        ),
      ),
      const SizedBox(height: 10),
    ];
  }

  Widget _row(BuildContext context, WidgetRef ref, Customer cust, int days) {
    return InkWell(
      onTap: () => showClientBirthdayDialog(context, ref, cust),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            _neutralAvatar(cust.name),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cust.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                  ),
                  if (days == 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      '${formatBirthday(cust.birthday)} · Today',
                      style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (days == 0)
              ElevatedButton(
                onPressed: () => _sendWish(context, cust),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                child: const Text('Wish on WhatsApp'),
              )
            else
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatBirthday(cust.birthday) ?? '',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    days == 1 ? 'Tomorrow' : 'in $days days',
                    style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  void _sendWish(BuildContext context, Customer cust) {
    final number = whatsappNumber(cust.phone);
    final first = cust.name.trim().split(' ').first;
    final text = Uri.encodeComponent('Happy birthday, $first! Wishing you a wonderful year ahead.');
    if (number == null || !openLink('https://wa.me/$number?text=$text')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${cust.phone} does not look like a WhatsApp number.'),
          backgroundColor: AppTheme.accentRed,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}
