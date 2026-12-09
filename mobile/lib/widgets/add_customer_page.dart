import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/app_data_provider.dart';
import '../data/models.dart';
import '../data/privacy_notice.dart';
import '../data/text_case.dart';
import '../theme.dart';
import 'birthday_picker.dart';
import 'ds.dart';
import 'open_link.dart';

/// Add or edit client page.
class AddCustomerPage extends ConsumerStatefulWidget {
  final List<Branch> branches;
  final Customer? existing;

  const AddCustomerPage({super.key, required this.branches, this.existing});

  bool get isEdit => existing != null;

  @override
  ConsumerState<AddCustomerPage> createState() => _AddCustomerPageState();
}

class _AddCustomerPageState extends ConsumerState<AddCustomerPage> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _notesController = TextEditingController();
  String? _birthday;
  String? _gender;
  bool _whatsappOptIn = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _nameController.text = e.name;
      _phoneController.text = e.phone;
      _notesController.text = e.notes ?? '';
      _gender = switch ((e.gender ?? '').toUpperCase()) {
        'FEMALE' || 'F' => 'FEMALE',
        'MALE' || 'M' => 'MALE',
        'OTHER' || 'O' => 'OTHER',
        _ => null,
      };
      _birthday = e.birthday;
      _whatsappOptIn = e.whatsappOptIn;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  static String _tidy(String raw) => raw
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1))
      .join(' ');

  Future<void> _submit() async {
    final name = _tidy(_nameController.text);
    final phone = _phoneController.text.trim();
    final missing = [
      if (name.isEmpty) 'name',
      if (phone.isEmpty) 'phone number',
    ];
    if (missing.isNotEmpty) {
      final list = missing.length == 1
          ? missing.first
          : '${missing.sublist(0, missing.length - 1).join(', ')} and ${missing.last}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please add the $list.'), backgroundColor: AppTheme.accentRed),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final notifier = ref.read(appDataProvider.notifier);
      final existing = widget.existing;
      final created = existing != null
          ? await notifier.updateCustomer(
              existing.id,
              name: name,
              phone: phone,
              email: existing.email,
              gender: _gender,
              birthday: _birthday,
              whatsappOptIn: _whatsappOptIn,
              notes: _notesController.text,
            )
          : await notifier.addCustomer(
              name: name,
              phone: phone,
              gender: _gender,
              birthday: _birthday,
              whatsappOptIn: _whatsappOptIn,
              notes: _notesController.text,
              registeredAtBranchId: widget.branches.isNotEmpty ? widget.branches.first.id : null,
            );
      if (!mounted) return;
      Navigator.of(context).pop(created);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(existing != null ? '$name saved.' : '$name added.'),
          backgroundColor: AppTheme.accentGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 768;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isMobile ? double.infinity : 540),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 24 + MediaQuery.of(context).padding.bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DsCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _field(
                      controller: _nameController,
                      label: 'Name',
                      hint: 'Full name',
                      textCapitalization: TextCapitalization.words,
                    ),
                    const SizedBox(height: 14),
                    _phoneField(),
                    const SizedBox(height: 14),
                    const Text('Gender', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
                    const SizedBox(height: 6),
                    Container(
                      height: 42,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: const Color(0xFFF1F2F4), borderRadius: BorderRadius.circular(12)),
                      child: Row(
                        children: [
                          Expanded(child: _genderOption('FEMALE', 'Female')),
                          Expanded(child: _genderOption('MALE', 'Male')),
                          Expanded(child: _genderOption('OTHER', 'Other')),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Birthday (day and month)',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                    ),
                    const SizedBox(height: 6),
                    BirthdayPicker(compact: true, initial: _birthday, onChanged: (b) => _birthday = b),
                    const SizedBox(height: 12),
                    WhatsAppOptInTile(
                      compact: true,
                      value: _whatsappOptIn,
                      onChanged: (v) => setState(() => _whatsappOptIn = v),
                      recordedAt: widget.existing?.whatsappConsentAt,
                      recordedBy: widget.existing?.whatsappConsentByName,
                    ),
                    const SizedBox(height: 12),
                    _field(
                      controller: _notesController,
                      label: 'Notes (optional)',
                      hint: 'Allergies, colour formula, preferences',
                      textCapitalization: TextCapitalization.sentences,
                      maxLines: 3,
                      action: TextInputAction.newline,
                    ),
                  ],
                ),
              ),
              if (!widget.isEdit) ...[
                const SizedBox(height: 14),
                _privacyNotice(),
              ],
              const SizedBox(height: 14),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(widget.isEdit ? 'Save changes' : 'Save client'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _phoneField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Phone', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
        const SizedBox(height: 6),
        Container(
          height: 46,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.borderSubtle),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                height: double.infinity,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Color(0xFFF4F4F5),
                  border: Border(right: BorderSide(color: AppTheme.borderSubtle)),
                ),
                child: const Text('+91', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
              ),
              Expanded(
                child: TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                  decoration: const InputDecoration(
                    hintText: '98201 45678',
                    hintStyle: TextStyle(fontSize: 13.5, color: AppTheme.textMuted),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _genderOption(String code, String label) {
    final selected = _gender == code;
    return Material(
      color: selected ? Colors.white : Colors.transparent,
      elevation: selected ? 0.5 : 0,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        key: Key('gender$label'),
        borderRadius: BorderRadius.circular(9),
        onTap: () => setState(() => _gender = selected ? null : code),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? AppTheme.slateDark : AppTheme.slateLight,
            ),
          ),
        ),
      ),
    );
  }

  Widget _privacyNotice() {
    final salon = ref.watch(appDataProvider).valueOrNull?.settings?.salonName ?? 'The salon';
    final text = privacyNoticeText(salon);
    final number = whatsappNumber(_phoneController.text);
    return Container(
      key: const Key('privacyNotice'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Tell the client', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
          const SizedBox(height: 8),
          const Text(
            'We keep your name, phone, visit history, and formula notes.',
            style: TextStyle(fontSize: 12.5, height: 1.4, color: AppTheme.slateLight),
          ),
          const SizedBox(height: 6),
          const Text(
            'Used only for bookings, bills, and reminders you agree to.',
            style: TextStyle(fontSize: 12.5, height: 1.4, color: AppTheme.slateLight),
          ),
          const SizedBox(height: 6),
          const Text(
            'You can ask to view, change, or delete your details anytime.',
            style: TextStyle(fontSize: 12.5, height: 1.4, color: AppTheme.slateLight),
          ),
          const SizedBox(height: 10),
          InkWell(
            key: const Key('sendPrivacyNotice'),
            borderRadius: BorderRadius.circular(8),
            onTap: number == null
                ? null
                : () {
                    if (!openLink('https://wa.me/$number?text=${Uri.encodeComponent(text)}')) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text("Couldn't open WhatsApp on this device")),
                      );
                    }
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    PhosphorIconsRegular.chatText,
                    size: 15,
                    color: number == null ? AppTheme.textMuted : AppTheme.slateDark,
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      'Send this on WhatsApp',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: number == null ? AppTheme.textMuted : AppTheme.slateDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    TextCapitalization textCapitalization = TextCapitalization.none,
    TextInputAction action = TextInputAction.next,
    int maxLines = 1,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppTheme.borderSubtle),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
        const SizedBox(height: 6),
        TextField(
          inputFormatters: textCapitalization == TextCapitalization.none ? null : kCapitalFirst,
          controller: controller,
          keyboardType: maxLines > 1 ? TextInputType.multiline : TextInputType.text,
          maxLines: maxLines,
          minLines: maxLines,
          textCapitalization: textCapitalization,
          textInputAction: action,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 13.5, color: AppTheme.textMuted),
            filled: true,
            fillColor: Colors.white,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: border,
            enabledBorder: border,
            focusedBorder: border.copyWith(borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5)),
          ),
        ),
      ],
    );
  }
}
