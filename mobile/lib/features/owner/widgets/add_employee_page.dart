import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../../data/salon_plan.dart';
import '../../../data/text_case.dart';
import '../../../theme.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/app_select_field.dart';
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

  late final SalonPlan _plan = ref.read(appDataProvider).valueOrNull?.plan ?? SalonPlan.full;

  /// Salary and commission are asked: never at the front desk, nor on a plan
  /// without pay.
  late final bool _asksPay = !widget.frontDesk && _plan.has(SalonFeature.pay);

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
    for (final n in [_nameFocus, _emailFocus, _passwordFocus, _salaryFocus]) {
      n.dispose();
    }
    super.dispose();
  }

  /// Add was tapped: from then on, what's wrong is said under its box.
  bool _tried = false;
  final _nameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _salaryFocus = FocusNode();

  String? get _nameError => _nameController.text.trim().isEmpty ? 'Enter their name.' : null;
  String? get _emailError =>
      _receptionist && _emailController.text.trim().isEmpty ? 'Enter the email they will sign in with.' : null;
  String? get _passwordError =>
      _receptionist && _passwordController.text.length < 8 ? 'Password must be at least 8 characters.' : null;
  String? get _salaryError => _asksPay &&
          double.tryParse(_salaryController.text.replaceAll(',', '').replaceAll('₹', '').trim()) == null
      ? 'Enter their monthly base salary (0 if they are paid only commission).'
      : null;

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final phone = _phoneController.text.trim();
    final password = _passwordController.text;

    final cleanSalary = _salaryController.text.replaceAll(',', '').replaceAll('₹', '').trim();
    final wrong = [
      if (_nameError != null) _nameFocus,
      if (_emailError != null) _emailFocus,
      if (_passwordError != null) _passwordFocus,
      if (_salaryError != null) _salaryFocus,
    ];
    if (wrong.isNotEmpty) {
      setState(() => _tried = true);
      // Scrolls the first one into view too.
      wrong.first.requestFocus();
      return;
    }

    final salary = double.tryParse(cleanSalary) ?? 15000;
    final cleanSvc = _serviceCommController.text.replaceAll('%', '').trim();
    final cleanProd = _productCommController.text.replaceAll('%', '').trim();
    final serviceComm = double.tryParse(cleanSvc) ?? 10;
    final productComm = double.tryParse(cleanProd) ?? 5;

    // Removing someone keeps their record, so adding them again means
    // bringing that record back, not making a second one.
    final known = staffWithPhone(ref.read(appDataProvider).valueOrNull?.employees ?? const [], phone);
    if (known != null) {
      if (known.active) {
        _warn('${known.name} is already on the team with this number. To change their details, open them in Team.');
      } else if (widget.frontDesk) {
        _warn('${known.name} was removed from the team. Ask the owner to bring them back.');
      } else if (_receptionist || known.role != 'EMPLOYEE') {
        _warn('${known.name} was removed from the team. Bring them back from Team > Removed.');
      } else {
        await _bringBack(known, {
          'active': true,
          'name': name,
          'phone': phone,
          'branchId': _branchId,
          if (_asksPay) ...{
            'baseSalary': salary,
            'serviceCommissionPct': serviceComm,
            'productCommissionPct': productComm,
          },
        });
      }
      return;
    }

    setState(() => _submitting = true);
    try {
      await ref.read(appDataProvider.notifier).addEmployee(
            name: name,
            phone: phone,
            roleTitle: _receptionist ? 'Receptionist' : 'Stylist',
            baseSalary: _asksPay ? salary : null,
            serviceCommissionPct: _asksPay ? serviceComm : 0,
            productCommissionPct: _asksPay ? productComm : 0,
            // Typed, then switched to Stylist: not a login.
            email: _receptionist ? email : '',
            password: _receptionist ? password : '',
            branchId: _branchId,
            role: _receptionist ? 'RECEPTIONIST' : 'EMPLOYEE',
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _receptionist
                ? 'Account created for $name. They can log in with the password you just set.'
                : '$name added to the team.',
          ),
          backgroundColor: AppTheme.accentGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _warn(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _bringBack(EmployeeProfile known, Map<String, dynamic> details) async {
    final yes = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Bring back ${known.name}?',
        actions: AppDialogActions(
          submitLabel: 'Bring back',
          cancelLabel: 'Go back',
          onSubmit: () => Navigator.pop(ctx, true),
        ),
        child: Text(
          'This number belongs to someone you removed from the team. They come back with the '
          '${_asksPay ? 'name and pay' : 'name'} you just typed, and keep their old bills and attendance.',
          style: const TextStyle(fontSize: 14, color: AppTheme.slateMedium, height: 1.4),
        ),
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _submitting = true);
    try {
      await ref.read(appDataProvider.notifier).updateEmployee(known.id, details);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text('${details['name']} is back on the team.'), backgroundColor: AppTheme.accentGreen),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _warn(e.toString().replaceFirst('Exception: ', ''));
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
        // The button stays in view; only the fields scroll.
        child: Column(children: [
          Expanded(child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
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
                      focus: _nameFocus,
                      error: _tried ? _nameError : null,
                      label: 'Name',
                      hint: 'Full name',
                      textCapitalization: TextCapitalization.words,
                    ),
                    const SizedBox(height: 14),
                    if (!widget.frontDesk && _plan.has(SalonFeature.frontDesk)) ...[
                      _rolePicker(),
                      const SizedBox(height: 14),
                    ],
                    // Only the front desk signs in.
                    if (_receptionist) ...[
                      _field(
                        controller: _emailController,
                        focus: _emailFocus,
                        error: _tried ? _emailError : null,
                        label: 'Email',
                        hint: 'name@salon.com',
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 14),
                      _field(
                        controller: _passwordController,
                        focus: _passwordFocus,
                        error: _tried ? _passwordError : null,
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
                    ],
                    _phoneField(),
                    if (!widget.frontDesk && widget.assignableBranches.length > 1) ...[
                      const SizedBox(height: 14),
                      _branchDropdown(),
                    ],
                    if (_asksPay) ...[
                      const SizedBox(height: 14),
                      _field(
                        controller: _salaryController,
                        focus: _salaryFocus,
                        error: _tried ? _salaryError : null,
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
                    ? 'The owner sets their salary and commission.'
                    : _receptionist
                        ? 'They sign in to bill and book clients.'
                        : _plan.has(SalonFeature.attendance)
                            ? 'Stylists don\'t sign in. Mark their attendance in Team > Attendance.'
                            : 'They don\'t sign in. Pick their name on each bill they work on.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
              ),
            ],
          ),
          )),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.of(context).padding.bottom),
            child: SizedBox(
                height: 50,
                width: double.infinity,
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
          ),
        ]),
      ),
    );
  }

  Widget _phoneField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Phone (optional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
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
                  color: AppTheme.bgMuted,
                  border: Border(right: BorderSide(color: AppTheme.borderSubtle)),
                ),
                child: const Text('+91', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateLight)),
              ),
              Expanded(
                child: TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                  decoration: const InputDecoration(
                    hintText: '98201 45678',
                    hintStyle: TextStyle(fontSize: 14, color: AppTheme.textMuted),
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
        const Text('Job', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
        const SizedBox(height: 6),
        Container(
          height: 42,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: AppTheme.bgMuted, borderRadius: BorderRadius.circular(12)),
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
        borderRadius: BorderRadius.circular(8),
        elevation: selected ? 0.5 : 0,
        shadowColor: Colors.black26,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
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
    return AppSelectField<String>(
      key: const Key('addEmployeeBranch'),
      label: 'Branch',
      sheetTitle: 'Select branch',
      showLabelAbove: true,
      fillColor: Colors.white,
      value: _branchId,
      options: [
        for (final b in widget.assignableBranches)
          AppChoiceOption<String>(
            value: b.id,
            label: b.name,
            subtitle: b.address,
            icon: PhosphorIconsRegular.storefront,
          ),
      ],
      onChanged: (id) => setState(() => _branchId = id),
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
    FocusNode? focus,
    String? error,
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
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
        ),
        const SizedBox(height: 6),
        TextField(
          inputFormatters: textCapitalization == TextCapitalization.none ? null : kCapitalFirst,
          controller: controller,
          focusNode: focus,
          onChanged: (_) => _tried ? setState(() {}) : null,
          keyboardType: keyboardType,
          textCapitalization: textCapitalization,
          obscureText: obscure,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
          decoration: InputDecoration(
            hintText: hint,
            errorText: error,
            errorMaxLines: 2,
            hintStyle: const TextStyle(fontSize: 14, color: AppTheme.textMuted),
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
