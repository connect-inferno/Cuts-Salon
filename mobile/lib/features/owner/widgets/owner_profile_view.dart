import 'package:flutter/material.dart';
import '../../../data/text_case.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../../data/salon_plan.dart';
import '../../../data/phone.dart';
import '../../../widgets/app_dialog.dart';
import '../../../theme.dart';
import '../../../widgets/account_security.dart';
import '../../auth/auth_provider.dart';
import '../../../widgets/app_sub_page.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/totals_lock.dart';
import 'owner_management_tabs.dart' show OwnerBranchTab, OwnerSettingsTab;
import 'owner_qr_codes.dart';
import 'your_plan_page.dart';

/// The signed-in owner's own account page.
///
/// Every field comes from data already loaded: the `employees/{uid}` document
/// that lives in the AppData snapshot, with the auth session filling whatever
/// that document does not carry (or standing in entirely, for a salon whose
/// owner was provisioned without an employee record). Opening this page
/// therefore costs no Firestore read.
/// The owner's own name and phone, tidied for saving, or the problem with
/// them in plain words. A blank phone is allowed (it's optional on a staff
/// record); anything typed must be a 10-digit Indian mobile, the same test
/// clients get.
({String name, String phone, String? error}) checkAccountEdit(String rawName, String rawPhone) {
  final name = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
  final typed = rawPhone.trim();
  final phone = typed.isEmpty ? '' : indianMobile(typed);
  if (name.isEmpty) return (name: name, phone: typed, error: 'Enter your name.');
  if (phone == null) {
    return (name: name, phone: typed, error: 'Enter a 10-digit mobile number, like 98765 43210.');
  }
  return (name: name, phone: phone, error: null);
}

/// Salon Settings > Business, on its own page. Profile opens it, and so
/// does Home's "Add your salon's phone and address" step.
void openOwnerBusinessSettings(BuildContext context) => openAppSubPage(
      context,
      title: 'Business',
      subtitle: 'Shown on bills and WhatsApp messages',
      child: const OwnerSettingsTab(),
    );

class OwnerProfileView extends ConsumerWidget {
  const OwnerProfileView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final state = ref.watch(appDataProvider).valueOrNull;
    final me = state?.employeeById(auth.userId ?? '');

    final name = me?.name ?? auth.name ?? 'Owner';
    final email = me?.email.isNotEmpty == true ? me!.email : (auth.email ?? '-');
    final phone = me?.phone.isNotEmpty == true ? me!.phone : null;
    final salonName = state?.settings?.salonName ?? auth.salonName ?? 'Salon';
    final branchCount = state?.branches.length ?? 0;
    final plan = watchPlan(ref);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Who you are: a plain header, as the design has it. Edit keeps
          // the name/phone change that used to sit on its own Account card.
          Row(
            children: [
              DsAvatar(name, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                    Text([email, if (phone != null) phone].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                  ],
                ),
              ),
              if (me != null)
                TextButton(
                  key: const Key('editAccount'),
                  onPressed: () => _editAccount(context, ref, me),
                  child: const Text('Edit'),
                ),
            ],
          ),
          const SizedBox(height: 16),

          // Salon settings live here (Home's gear is gone): one place for
          // everything about the salon and the person running it.
          DsCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Text('Salon settings',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                ),
                DsListRow(
                  key: const Key('openBusiness'),
                  title: 'Business',
                  subtitle: [
                    'Name, GST',
                    if (plan.has(SalonFeature.pay) && plan.has(SalonFeature.attendance)) 'late-day pay cut',
                    if (plan.has(SalonFeature.whatsapp)) 'WhatsApp',
                  ].join(', '),
                  onTap: () => openOwnerBusinessSettings(context),
                ),
                if (plan.has(SalonFeature.branches) || branchCount != 1)
                DsListRow(
                  key: const Key('openBranches'),
                  title: 'Branches',
                  subtitle: branchCount > 0
                      ? state!.branches.map((b) => b.name).join(', ')
                      : 'Add a branch to start billing',
                  onTap: () => openAppSubPage(
                    context,
                    title: 'Branches',
                    subtitle: salonName,
                    child: const OwnerBranchTab(),
                  ),
                ),
                DsListRow(
                  key: const Key('yourPlan'),
                  title: 'Your plan',
                  subtitle: planLine(plan, DateTime.now()),
                  onTap: () => openYourPlan(context),
                ),
                if (!plan.isFull) const TotalsPinRow(),
                const SizedBox(height: 6),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (me == null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: const Text(
                'No staff record is linked to this login, so only the details '
                'from the sign-in session are shown here.',
                style: TextStyle(fontSize: 12, height: 1.4, color: AppTheme.accentAmber),
              ),
            ),
          if (me == null) const SizedBox(height: 14),

          // Payment QR and Google review QR, shown from Home's header.
          const OwnerQrCodesCard(),
          const SizedBox(height: 14),

          // Change password, reset link, privacy policy, disclaimer, log out.
          const AccountAndLegalCard(),
        ],
      ),
    );
  }

  /// Name and phone - the owner's own `employees/{uid}` record, through the
  /// same updateEmployee every staff edit uses (the rules let an owner edit
  /// their own record; they refuse only demoting or deactivating it). Email
  /// is the sign-in and stays as it is: changing it means changing the
  /// Firebase login and the login directory, which only the Stylux team can
  /// write.
  void _editAccount(BuildContext context, WidgetRef ref, EmployeeProfile me) {
    final nameCtl = TextEditingController(text: me.name);
    final phoneCtl = TextEditingController(text: me.phone);
    String? error;
    var saving = false;
    showAppDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          Future<void> save() async {
            final checked = checkAccountEdit(nameCtl.text, phoneCtl.text);
            if (checked.error != null) return setState(() => error = checked.error);
            final (name, phone) = (checked.name, checked.phone);
            setState(() {
              saving = true;
              error = null;
            });
            try {
              await ref.read(appDataProvider.notifier).updateEmployee(me.id, {'name': name, 'phone': phone});
              if (ctx.mounted) Navigator.pop(ctx);
            } catch (e) {
              setState(() {
                saving = false;
                error = e.toString().replaceFirst('Exception: ', '');
              });
            }
          }

          return AppDialog(
            title: 'Edit your details',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(inputFormatters: kCapitalFirst, 
                  key: const Key('profileName'),
                  controller: nameCtl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Your name'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('profilePhone'),
                  controller: phoneCtl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Phone'),
                  onSubmitted: (_) => saving ? null : save(),
                ),
                const SizedBox(height: 10),
                Text(
                  'Your email (${me.email}) is how you sign in, so it can\'t be changed here.',
                  style: const TextStyle(fontSize: 12, height: 1.4, color: AppTheme.slateLight),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!, style: const TextStyle(fontSize: 13, color: AppTheme.accentRed)),
                ],
              ],
            ),
            actions: AppDialogActions(
              submitLabel: 'Save',
              submitting: saving,
              onSubmit: save,
            ),
          );
        },
      ),
    );
  }

}
