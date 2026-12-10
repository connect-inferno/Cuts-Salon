import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../../data/text_case.dart';
import '../../../theme.dart';
import '../../../widgets/ds.dart';

/// Create Employee Account, as its own page.
class AddEmployeePage extends ConsumerStatefulWidget {
  /// Active branches only - the caller filters, because an empty list is an
  /// error worth reporting before the page is ever pushed.
  final List<Branch> assignableBranches;

  /// The front desk's version: a stylist for the one branch given, with no
  /// job, branch or pay to fill in. The owner sets the pay later.
  final bool frontDesk;

  const AddEmployeePage({super.key, required this.assignableBranches, this.frontDesk = false});

  @override
  ConsumerState<AddEmployeePage> createState() => _AddEmployeePageState();
}

class _AddEmployeePageState extends ConsumerState<AddEmployeePage> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _salaryController = TextEditingController();
  final _serviceCommController = TextEditingController(text: '10');
  final _productCommController = TextEditingController(text: '5');

  late String _branchId = widget.assignableBranches.first.id;
  bool _receptionist = false;
  bool _obscurePassword = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _passwordController.addListener(_rebuild);
    _serviceCommController.addListener(_rebuild);
  }

  void _rebuild() => setState(() {});

  @override
  void dispose() {
    for (final c in [
      _nameController,
      _emailController,
      _passwordController,
      _phoneController,
      _salaryController,
      _serviceCommController,
      _productCommController,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final phone = _phoneController.text.trim();
    final password = _passwordController.text;

    if (name.isEmpty || email.isEmpty) {
      _warn('Name and email are required.');
      return;
    }
    if (password.length < 8) {
      _warn('Password must be at least 8 characters.');
      return;
    }
    final cleanSalary = _salaryController.text.replaceAll(',', '').replaceAll('₹', '').trim();
    if (!widget.frontDesk && double.tryParse(cleanSalary) == null) {
      _warn('Enter their monthly base salary (0 if they are paid only commission).');
      return;
    }

    final salary = double.tryParse(cleanSalary) ?? 15000;
    final cleanSvc = _serviceCommController.text.replaceAll('%', '').trim();
    final cleanProd = _productCommController.text.replaceAll('%', '').trim();
    final serviceComm = double.tryParse(cleanSvc) ?? 10;
    final productComm = double.tryParse(cleanProd) ?? 5;

    setState(() => _submitting = true);
    try {
      await ref.read(appDataProvider.notifier).addEmployee(
            name: name,
            phone: phone,
            roleTitle: _receptionist ? 'Receptionist' : 'Stylist',
            baseSalary: widget.frontDesk ? null : salary,
            serviceCommissionPct: widget.frontDesk ? 0 : serviceComm,
            productCommissionPct: widget.frontDesk ? 0 : productComm,
            email: email,
            password: password,
            branchId: _branchId,
            role: _receptionist ? 'RECEPTIONIST' : 'EMPLOYEE',
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Account created for $name. They can log in with the password you just set.',
          ),
          backgroundColor: AppTheme.accentGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _warn(e.toString());
    }
  }

  void _warn(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppTheme.accentRed),
    );
  }

  void _setReceptionist(bool on) {
    if (on == _receptionist) return;
    setState(() => _receptionist = on);
    _serviceCommController.text = on ? '0' : '10';
    _productCommController.text = on ? '0' : '5';
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 768;
    final password = _passwordController.text;
    final longEnough = password.length >= 8;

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
                    _field(
                      controller: _emailController,
                      label: 'Email',
                      hint: 'name@salon.com',
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 14),
                    _field(
                      controller: _passwordController,
                      label: 'Password',
                      hint: 'At least 8 characters',
                      obscure: _obscurePassword,
                      suffix: IconButton(
                        icon: Icon(
                          _obscurePassword ? PhosphorIconsRegular.eyeSlash : PhosphorIconsRegular.eye,
                          size: 18,
                          color: AppTheme.slateLight,
                        ),
                        tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                      helper: password.isEmpty
                          ? null
                          : _requirement(
                              met: longEnough,
                              text: longEnough
                                  ? 'Long enough'
                                  : '${8 - password.length} more character${8 - password.length == 1 ? '' : 's'} needed',
                            ),
                    ),
                    const SizedBox(height: 14),
                    _phoneField(),
                    if (!widget.frontDesk) ...[
                      const SizedBox(height: 14),
                      _rolePicker(),
                      const SizedBox(height: 14),
                      _branchDropdown(),
                      const SizedBox(height: 14),
                      _field(
                        controller: _salaryController,
                        label: 'Base salary',
                        hint: '₹15,000',
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: _field(
                              controller: _serviceCommController,
                              label: 'Service commission %',
                              hint: '10%',
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _field(
                              controller: _productCommController,
                              label: 'Product commission %',
                              hint: '5%',
                              keyboardType: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                widget.frontDesk
                    ? 'They join your branch. The owner sets their salary and commission.'
                    : 'Receptionists bill and book for their branch only',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
              ),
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
                      : const Text('Add to team'),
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
        const Text('Phone (optional)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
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

  Widget _rolePicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Job', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
        const SizedBox(height: 6),
        Container(
          height: 42,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: const Color(0xFFF1F2F4), borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Expanded(child: _segment('Stylist', !_receptionist, () => _setReceptionist(false))),
              Expanded(child: _segment('Receptionist', _receptionist, () => _setReceptionist(true))),
            ],
          ),
        ),
      ],
    );
  }

  Widget _segment(String label, bool selected, VoidCallback onTap) => Material(
        color: selected ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        elevation: selected ? 0.5 : 0,
        shadowColor: Colors.black26,
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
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

  Widget _branchDropdown() {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppTheme.borderSubtle),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Branch', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: const Key('addEmployeeBranch'),
          initialValue: _branchId,
          isExpanded: true,
          icon: const Icon(PhosphorIconsRegular.caretDown, size: 15, color: AppTheme.slateLight),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.white,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: border,
            enabledBorder: border,
            focusedBorder: border.copyWith(borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5)),
          ),
          items: [
            for (final b in widget.assignableBranches)
              DropdownMenuItem(value: b.id, child: Text(b.name)),
          ],
          onChanged: (id) {
            if (id != null) setState(() => _branchId = id);
          },
        ),
      ],
    );
  }

  Widget _requirement({required bool met, required String text}) {
    final color = met ? AppTheme.accentGreen : AppTheme.slateLight;
    return Row(
      children: [
        Icon(met ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle, size: 12, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    TextInputType? keyboardType,
    TextCapitalization textCapitalization = TextCapitalization.none,
    bool obscure = false,
    Widget? suffix,
    Widget? helper,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppTheme.borderSubtle),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
        ),
        const SizedBox(height: 6),
        TextField(
          inputFormatters: textCapitalization == TextCapitalization.none ? null : kCapitalFirst,
          controller: controller,
          keyboardType: keyboardType,
          textCapitalization: textCapitalization,
          obscureText: obscure,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 13.5, color: AppTheme.textMuted),
            suffixIcon: suffix,
            filled: true,
            fillColor: Colors.white,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: border,
            enabledBorder: border,
            focusedBorder: border.copyWith(borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5)),
          ),
        ),
        if (helper != null) ...[
          const SizedBox(height: 6),
          helper,
        ],
      ],
    );
  }
}
