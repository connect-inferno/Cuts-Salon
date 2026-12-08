import 'package:flutter/material.dart';
import '../../../data/text_case.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../../data/phone.dart';
import '../../../widgets/app_dialog.dart';
import '../../../theme.dart';
import '../../../widgets/account_security.dart';
import '../../auth/auth_provider.dart';
import '../../../widgets/app_sub_page.dart';
import '../../../widgets/ds.dart';
import 'owner_management_tabs.dart' show OwnerBranchTab, OwnerSettingsTab;
import 'owner_qr_codes.dart';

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
    final role = me?.roleTitle.isNotEmpty == true ? me!.roleTitle : 'Owner';
    final branch = me?.branchName ??
        state?.branches.where((b) => b.id == me?.branchId).map((b) => b.name).firstOrNull;
    final salonName = state?.settings?.salonName ?? auth.salonName ?? 'Salon';
    final branchCount = state?.branches.length ?? 0;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _identityCard(name: name, role: role, salonName: salonName),
          const SizedBox(height: 14),

          _section(
            title: 'Account',
            // Only with a staff record to save into (see the note below).
            onEdit: me == null ? null : () => _editAccount(context, ref, me),
            rows: [
              _Row(PhosphorIconsRegular.envelopeSimple, 'Email', email),
              if (phone != null) _Row(PhosphorIconsRegular.phone, 'Phone', phone),
              // (User ID and Salon ID used to be listed too - internal
              // Firebase ids that mean nothing to an owner. Find them in the
              // Firebase Console when debugging.)
            ],
          ),
          const SizedBox(height: 14),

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
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.slateLight)),
                ),
                DsListRow(
                  key: const Key('openBusiness'),
                  leading: const Icon(PhosphorIconsRegular.storefront, size: 20, color: AppTheme.primaryBlue),
                  title: 'Business',
                  subtitle: 'Name, phone, address, GST, late-day pay cut, WhatsApp',
                  onTap: () => openOwnerBusinessSettings(context),
                ),
                DsListRow(
                  key: const Key('openBranches'),
                  leading: const Icon(PhosphorIconsRegular.buildings, size: 20, color: AppTheme.primaryBlue),
                  title: 'Branches',
                  subtitle: branchCount > 1
                      ? '$branchCount branches. Staff and bills are each tied to one.'
                      : '${branch ?? 'One location'}. Add a branch to track takings separately.',
                  onTap: () => openAppSubPage(
                    context,
                    title: 'Branches',
                    subtitle: salonName,
                    child: const OwnerBranchTab(),
                  ),
                ),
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
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: const Text(
                'No staff record is linked to this login, so only the details '
                'from the sign-in session are shown here.',
                style: TextStyle(fontSize: 12, height: 1.4, color: Color(0xFF92400E)),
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

  Widget _identityCard({
    required String name,
    required String role,
    required String salonName,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppTheme.primaryDarker,
              shape: BoxShape.circle,
            ),
            child: Text(
              _initials(name),
              style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            name,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.primaryLight,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              role,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            salonName,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight),
          ),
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
    showDialog(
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
            icon: PhosphorIconsRegular.userCircle,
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
              onCancel: () => Navigator.pop(ctx),
              onSubmit: save,
            ),
          );
        },
      ),
    );
  }

  Widget _section({required String title, required List<_Row> rows, VoidCallback? onEdit}) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, onEdit == null ? 14 : 4, onEdit == null ? 16 : 4, onEdit == null ? 8 : 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.slateLight,
                    ),
                  ),
                ),
                if (onEdit != null)
                  TextButton.icon(
                    key: Key('edit$title'),
                    onPressed: onEdit,
                    icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 15),
                    label: const Text('Edit'),
                  ),
              ],
            ),
          ),
          for (int i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, color: AppTheme.bgMuted),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(rows[i].icon, size: 17, color: AppTheme.slateLight),
                  const SizedBox(width: 12),
                  Text(
                    rows[i].label,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.slateLight,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      rows[i].value,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.slateDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  static String _initials(String? name) {
    final parts = (name ?? '').trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'OW';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }
}

class _Row {
  final IconData icon;
  final String label;
  final String value;

  const _Row(this.icon, this.label, this.value);
}
