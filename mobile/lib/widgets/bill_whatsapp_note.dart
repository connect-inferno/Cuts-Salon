import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_data_provider.dart';
import '../theme.dart';

/// One line under "Bill Generated" saying whether the bill is going to the
/// client on WhatsApp. The sending itself is automatic (the
/// whatsappBillReceipt Cloud Function fires when the bill is saved); this
/// only tells staff whether it will, so nobody hands over a paper bill
/// "just in case" or promises one that isn't coming.
///
/// Shows nothing while the salon's WhatsApp switch is off.
class BillWhatsAppNote extends ConsumerWidget {
  final String customerId;

  const BillWhatsAppNote({super.key, required this.customerId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appDataProvider).valueOrNull;
    // Both: switched on AND actually set up. A salon could flip the switch
    // before WhatsApp was configured, and this used to then say the bill
    // was going out when nothing would be sent.
    if (data?.settings?.whatsappEnabled != true || data?.settings?.whatsappReady != true) {
      return const SizedBox.shrink();
    }
    final matches = data!.customers.where((c) => c.id == customerId);
    if (matches.isEmpty) return const SizedBox.shrink();
    final customer = matches.first;
    final optedIn = customer.whatsappOptIn;
    final firstName = customer.name.trim().split(' ').first;

    // A small white pill with a status dot, as the design has it.
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: optedIn ? AppTheme.accentGreen : AppTheme.slateLight,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                optedIn
                    ? 'Receipt is going to $firstName on WhatsApp'
                    : 'Not sent on WhatsApp - $firstName hasn\'t agreed to WhatsApp messages',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.slateMedium),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
