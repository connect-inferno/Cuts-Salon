import 'package:flutter/material.dart';
import '../../../data/text_case.dart';
import '../../../data/gstin.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../theme.dart';
import '../../../data/app_data_provider.dart';
import '../../../data/models.dart';
import '../../auth/auth_provider.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/app_dialog.dart';
import 'owner_whatsapp_settings.dart';

String _formatRupees(double amount) {
  final whole = amount.round().toString();
  if (whole.length <= 3) return '₹$whole';
  final last3 = whole.substring(whole.length - 3);
  final rest = whole.substring(0, whole.length - 3);
  final grouped = rest.replaceAllMapped(RegExp(r'\B(?=(\d{2})+(?!\d))'), (m) => ',');
  return '₹$grouped,$last3';
}

const _kMonthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// --- BRANCH MANAGEMENT ---

class OwnerBranchTab extends StatelessWidget {
  const OwnerBranchTab({super.key});

  void _showAddBranchDialog(BuildContext context, WidgetRef ref) {
    final nameController = TextEditingController();
    final addressController = TextEditingController();
    final phoneController = TextEditingController();
    bool submitting = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.storefront,
          title: 'Add New Branch',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, controller: nameController, decoration: appDialogFieldDecoration(label: 'Branch Name *', icon: PhosphorIconsRegular.storefront)),
              const SizedBox(height: 12),
              TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, controller: addressController, decoration: appDialogFieldDecoration(label: 'Address', icon: PhosphorIconsRegular.mapPin)),
              const SizedBox(height: 12),
              TextField(controller: phoneController, keyboardType: TextInputType.phone, decoration: appDialogFieldDecoration(label: 'Phone Number', icon: PhosphorIconsRegular.phone)),
            ],
          ),
          actions: AppDialogActions(
            submitLabel: 'Add Branch',
            submitting: submitting,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () async {
              final name = nameController.text.trim();
              if (name.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Branch name is required.'), backgroundColor: AppTheme.accentRed),
                );
                return;
              }
              setDialogState(() => submitting = true);
              try {
                await ref.read(appDataProvider.notifier).addBranch(
                      name: name,
                      address: addressController.text.trim(),
                      phone: phoneController.text.trim(),
                    );
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Branch "$name" added.'), backgroundColor: AppTheme.accentGreen),
                  );
                }
              } catch (e) {
                setDialogState(() => submitting = false);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed));
                }
              }
            },
          ),
        ),
      ),
    );
  }

  void _showEditBranchDialog(BuildContext context, WidgetRef ref, Branch branch, List<EmployeeProfile> branchEmployees) {
    final nameController = TextEditingController(text: branch.name);
    final addressController = TextEditingController(text: branch.address ?? '');
    final phoneController = TextEditingController(text: branch.phone ?? '');
    String? managerId = branch.managerId;
    bool active = branch.active;

    bool submitting = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AppDialog(
          icon: PhosphorIconsRegular.pencilSimple,
          title: 'Edit ${branch.name}',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, controller: nameController, decoration: appDialogFieldDecoration(label: 'Branch Name *', icon: PhosphorIconsRegular.storefront)),
              const SizedBox(height: 12),
              TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, controller: addressController, decoration: appDialogFieldDecoration(label: 'Address', icon: PhosphorIconsRegular.mapPin)),
              const SizedBox(height: 12),
              TextField(controller: phoneController, keyboardType: TextInputType.phone, decoration: appDialogFieldDecoration(label: 'Phone Number', icon: PhosphorIconsRegular.phone)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                value: managerId,
                decoration: appDialogFieldDecoration(label: 'Branch Manager', icon: PhosphorIconsRegular.userGear),
                borderRadius: BorderRadius.circular(14),
                dropdownColor: Colors.white,
                elevation: 3,
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Unassigned')),
                  ...branchEmployees.map((e) => DropdownMenuItem<String?>(value: e.id, child: Text(e.name))),
                ],
                onChanged: (val) => setDialogState(() => managerId = val),
              ),
              const SizedBox(height: 12),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                decoration: BoxDecoration(color: AppTheme.bgSubtle, borderRadius: BorderRadius.circular(12)),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Branch Active', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  value: active,
                  onChanged: (val) => setDialogState(() => active = val),
                ),
              ),
            ],
          ),
          actions: AppDialogActions(
            submitLabel: 'Save Changes',
            submitting: submitting,
            onCancel: () => Navigator.pop(ctx),
            onSubmit: () async {
              final name = nameController.text.trim();
              if (name.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Branch name is required.'), backgroundColor: AppTheme.accentRed),
                );
                return;
              }
              setDialogState(() => submitting = true);
              try {
                await ref.read(appDataProvider.notifier).updateBranch(
                      branch.id,
                      name: name,
                      address: addressController.text.trim(),
                      phone: phoneController.text.trim(),
                      managerId: managerId,
                      active: active,
                    );
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Branch updated.'), backgroundColor: AppTheme.accentGreen),
                  );
                }
              } catch (e) {
                setDialogState(() => submitting = false);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed));
                }
              }
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, child) {
        final asyncData = ref.watch(appDataProvider);
        return asyncData.when(
          loading: () => const AppLoadingView(),
          error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
          data: (state) => _buildBody(context, ref, state),
        );
      },
    );
  }

  /// One stat on a branch card: a quiet label line with its icon, then the
  /// number on its own line at full box width.
  Widget _branchStatBox({
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
      decoration: BoxDecoration(
        color: AppTheme.bgSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.bgMuted),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Label only - at a third of a phone width the little icon in
          // front of it was what pushed "Per staff" into "Per sta...".
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.slateLight,
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: valueColor ?? AppTheme.slateDark,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, WidgetRef ref, AppData state) {
    final totalRevenue = state.branches.fold<double>(0, (sum, b) => sum + b.monthlyRevenue);
    final activeCount = state.branches.where((b) => b.active).length;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 18.0, vertical: 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row: Title & Add Branch Pill Button
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // No hardcoded newline: this page is opened inside Salon
                    // Settings, which already draws a header, so a forced
                    // two-line title stacked a second heading under the first
                    // and pushed the Add Branch button out of line with it.
                    const Text(
                      'Branches',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 19,
                        letterSpacing: -0.4,
                        height: 1.2,
                        color: AppTheme.slateDark,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$activeCount active · ${_formatRupees(totalRevenue)} this month',
                      style: const TextStyle(
                        color: AppTheme.slateLight,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => _showAddBranchDialog(context, ref),
                icon: const Icon(PhosphorIconsBold.plus, size: 14, color: Colors.white),
                label: const Text(
                  'Add branch',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // All-branches total - only with more than one branch; with one it
          // repeated that branch's own number right underneath.
          if (state.branches.length > 1) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.bgMuted, width: 1.2),
              boxShadow: AppTheme.cardShadow,
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTheme.primaryLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    PhosphorIconsFill.buildings,
                    size: 22,
                    color: AppTheme.primaryBlue,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'All branches this month',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.slateLight,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _formatRupees(totalRevenue),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                          color: AppTheme.slateDark,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppTheme.bgMuted,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${state.branches.length} branch${state.branches.length == 1 ? '' : 'es'}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.slateMedium,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_kMonthNames[DateTime.now().month - 1]} ${DateTime.now().year}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          ] else
            const SizedBox(height: 4),

          // Active Branches Vertical List
          if (state.branches.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  'No branches yet. Add your first branch above.',
                  style: TextStyle(color: AppTheme.textMuted),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: state.branches.length,
              separatorBuilder: (_, __) => const SizedBox(height: 16),
              itemBuilder: (context, idx) {
                final branch = state.branches[idx];
                final branchEmployees = state.employees.where((e) => e.branchId == branch.id).toList();
                final revenuePerEmployee = branch.employeeCount > 0 ? branch.monthlyRevenue / branch.employeeCount : 0.0;

                return Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.bgMuted, width: 1.2),
                    boxShadow: AppTheme.cardShadow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Status Badge & Edit Pencil
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: branch.active ? const Color(0xFFDCFCE7) : AppTheme.bgMuted,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: branch.active ? const Color(0xFF16A34A) : AppTheme.textMuted,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  branch.active ? 'Active' : 'Inactive',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: branch.active ? const Color(0xFF16A34A) : AppTheme.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 17, color: AppTheme.slateLight),
                            onPressed: () => _showEditBranchDialog(context, ref, branch, branchEmployees),
                            tooltip: 'Edit Branch',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Branch Name
                      Text(
                        branch.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.slateDark,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 4),

                      // Location & real headcount (no fabricated "chair
                      // occupancy" - there's no such data in this app).
                      Row(
                        children: [
                          const Icon(PhosphorIconsRegular.mapPin, size: 13, color: AppTheme.slateLight),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              branch.address?.isNotEmpty == true
                                  ? branch.address!
                                  : 'No address yet',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.slateLight,
                                fontWeight: FontWeight.w500,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Monthly Revenue Row
                      const Text(
                        'This month',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.slateLight,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatRupees(branch.monthlyRevenue),
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.6,
                          color: AppTheme.slateDark,
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Metrics 3-Item Row.
                      //
                      // Each box stacks its value over its label instead of
                      // sitting the two beside an icon: at a third of a phone
                      // width the horizontal version had about 40px for the
                      // value, which is what turned "4 Stylists" into
                      // "4 Styli..." and made the card look broken. The icon
                      // moved onto the label line, where being clipped would
                      // cost nothing, and the value now gets the full width.
                      // IntrinsicHeight is what makes the stretch legal.
                      //
                      // A Row's cross axis is vertical, and this Row sits in
                      // a Column inside a SingleChildScrollView, so it is
                      // handed maxHeight: infinity. CrossAxisAlignment.stretch
                      // then tries to size the three boxes to that infinite
                      // height, which throws during layout and takes the whole
                      // Branches tab down with it. main.dart logs Flutter
                      // errors without presenting them, so this surfaced as a
                      // silently blank tab - the header, the pills and the
                      // "3 branches" line rendered, and everything below them
                      // was empty - rather than as a red error overlay.
                      //
                      // IntrinsicHeight bounds the cross axis to the tallest
                      // box, which is the equal heights the stretch wanted.
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                          Expanded(
                            child: _branchStatBox(
                              // "Served here", not "belong here" - the client
                              // directory is shared by every branch, so this
                              // counts distinct clients billed at this one.
                              label: 'Served',
                              value: '${branch.customerCount}',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _branchStatBox(
                              label: 'Staff',
                              value: '${branch.employeeCount}',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _branchStatBox(
                              label: 'Per staff',
                              // A dash, not "₹0", when nobody is assigned -
                              // zero staff isn't zero takings per person.
                              value: branch.employeeCount > 0 ? _formatRupees(revenuePerEmployee) : '-',
                              valueColor: AppTheme.primaryBlue,
                            ),
                          ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

          // Bottom Spacing for floating navbar
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class OwnerSettingsTab extends ConsumerStatefulWidget {
  const OwnerSettingsTab({super.key});

  @override
  ConsumerState<OwnerSettingsTab> createState() => _OwnerSettingsTabState();
}

class _OwnerSettingsTabState extends ConsumerState<OwnerSettingsTab> {
  // Empty until _hydrateFrom loads the real settings doc - these used to
  // default to a fabricated business identity ("Cuts Salon & Luxury Spa",
  // a fake phone, a fake address) which _hydrateFrom only overwrites when
  // the real field is non-empty, so a salon that hadn't set a phone/address
  // yet would silently keep - and could save - someone else's made-up
  // contact details as their own.
  final _businessNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _gstRateController = TextEditingController(text: '0');
  final _gstinController = TextEditingController();
  // GST ships off; the rate below only applies once this is on.
  bool _gstEnabled = false;
  // 0 = no late penalty. This used to start at 150 and only hydrate a
  // stored value above zero, so a salon with no penalty saw ₹150 here and
  // the next save of this form quietly started docking its staff for it.
  final _latePenaltyController = TextEditingController(text: '0');
  // 0 = no automatic VIP (data/vip.dart).
  final _vipFromController = TextEditingController(text: '0');
  bool _saving = false;
  // Set the moment the owner touches any field, cleared when a save lands.
  // It's what decides whether an incoming settings change is safe to adopt:
  // see _adoptIfClean.
  bool _dirty = false;

  @override
  void dispose() {
    for (final c in _controllers) {
      c.removeListener(_markDirty);
      c.dispose();
    }
    super.dispose();
  }

  List<TextEditingController> get _controllers => [
        _businessNameController,
        _phoneController,
        _addressController,
        _gstinController,
        _gstRateController,
        _latePenaltyController,
        _vipFromController,
      ];

  // True only while _hydrateFrom is writing, so the controller listeners
  // below can tell the owner typing from us filling the form in.
  bool _hydrating = false;

  @override
  void initState() {
    super.initState();
    // Hydrated here rather than from build(). This used to run inside the
    // Consumer's data branch behind a one-shot `_initialized` latch, which
    // meant writing TextEditingController.text - and so firing
    // notifyListeners - during a build, and meant the form never re-synced
    // afterwards, so a settings change saved elsewhere silently reverted on
    // the next save here. (A separate tax page that also set GST was removed
    // so GST has one switch, which needs a GSTIN.)
    final settings = ref.read(appDataProvider).valueOrNull?.settings;
    if (settings != null) _hydrateFrom(settings);
    // One listener per controller beats onChanged on each TextField: a field
    // added later is covered as soon as its controller joins _controllers,
    // rather than silently not marking the form dirty.
    for (final c in _controllers) {
      c.addListener(_markDirty);
    }
  }

  void _markDirty() {
    if (_hydrating || _dirty) return;
    _dirty = true; // nothing on screen reads it, so no setState
  }

  /// Takes a settings change that arrived from somewhere else - the tax page,
  /// a refresh, another device - but only while the owner has nothing
  /// unsaved. Typing into any field sets [_dirty] and locks this out, so an
  /// incoming update can never overwrite an edit in progress.
  void _adoptIfClean(SalonSettings? settings) {
    if (settings == null || _dirty || _saving) return;
    setState(() => _hydrateFrom(settings));
  }

  void _hydrateFrom(SalonSettings settings) {
    _hydrating = true;
    if (settings.salonName.isNotEmpty) _businessNameController.text = settings.salonName;
    if (settings.phone?.isNotEmpty ?? false) _phoneController.text = settings.phone!;
    if (settings.address?.isNotEmpty ?? false) _addressController.text = settings.address!;
    _gstEnabled = settings.gstEnabled;
    _gstinController.text = settings.gstin ?? '';
    _gstRateController.text = settings.gstRate.toStringAsFixed(0);
    _latePenaltyController.text = settings.lateAttendancePenalty.toStringAsFixed(0);
    _vipFromController.text = settings.vipSpendFrom.toStringAsFixed(0);
    _hydrating = false;
  }

  Future<void> _save(WidgetRef ref) async {
    // GST only with a real GSTIN: a typed one must be valid, and GST can't
    // stay on without one. Said out loud rather than quietly switched off,
    // so a salon already charging GST isn't changed behind its back.
    final gstin = normalizeGstin(_gstinController.text);
    final problem = gstin.isEmpty
        ? (_gstEnabled ? 'Add your GSTIN, or switch GST off' : null)
        : gstinProblem(gstin);
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(problem), backgroundColor: AppTheme.accentRed, behavior: SnackBarBehavior.floating),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(appDataProvider.notifier).updateSettings({
        'salonName': _businessNameController.text.trim(),
        'phone': _phoneController.text.trim(),
        'address': _addressController.text.trim(),
        'gstin': gstin.isEmpty ? null : gstin,
        'gstEnabled': _gstEnabled,
        // Saved even while disabled, so turning GST back on restores the
        // rate they already configured instead of asking for it again.
        'gstRate': double.tryParse(_gstRateController.text.replaceAll('%', '').trim()) ?? 0.0,
        // Unparseable input keeps the stored penalty rather than inventing one.
        'lateAttendancePenalty': double.tryParse(_latePenaltyController.text.replaceAll('₹', '').replaceAll('/ hr', '').trim()) ??
            ref.read(appDataProvider).valueOrNull?.settings?.lateAttendancePenalty ??
            0.0,
        // Blank or unreadable = off; never negative.
        'vipSpendFrom': (double.tryParse(_vipFromController.text.replaceAll('₹', '').replaceAll(',', '').trim()) ?? 0)
            .clamp(0, double.infinity),
      });
      // What's on screen is now what's stored, so later changes from
      // elsewhere are free to land again.
      _dirty = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                Icon(PhosphorIconsFill.checkCircle, color: Colors.white, size: 18),
                SizedBox(width: 8),
                Expanded(child: Text('Salon configuration saved successfully!')),
              ],
            ),
            backgroundColor: const Color(0xFF16A34A),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Settings that land from anywhere else refresh the form, as long as
    // nothing here is unsaved - and outside the build itself, so no
    // controller is written to mid-build.
    ref.listen(appDataProvider, (previous, next) {
      final settings = next.valueOrNull?.settings;
      // Identity, not field equality: SalonSettings declares no ==, and
      // AppData.copyWith carries the same instance through every mutation
      // that doesn't touch settings - so a differing reference means the
      // settings doc really was replaced (a save, or a reload), not that a
      // bill was rung up.
      if (settings == null || identical(settings, previous?.valueOrNull?.settings)) return;
      _adoptIfClean(settings);
    });

    return Consumer(
      builder: (context, ref, child) {
        final authState = ref.watch(authControllerProvider);
        final asyncData = ref.watch(appDataProvider);

        return asyncData.when(
          loading: () => const AppLoadingView(),
          error: (err, st) => AppErrorView(error: err, onRetry: () => ref.read(appDataProvider.notifier).refresh()),
          data: (state) {
            // Null when the signed-in account genuinely has no value, not a
            // stand-in. These used to fall back to 'Rajesh Kumar' /
            // 'owner@cutssalon.com' / 'RK', so an owner whose Firebase Auth
            // profile carries no displayName was shown a stranger's name and
            // address as their own account - the same fabricated-identity
            // bug called out above this class and on _ownerInitials in
            // owner_dashboard.dart.
            final ownerName = authState.name?.trim().isNotEmpty == true ? authState.name!.trim() : null;
            final ownerEmail = authState.email?.trim().isNotEmpty == true ? authState.email!.trim() : null;
            final ownerRole = authState.role?.trim().isNotEmpty == true ? authState.role!.trim() : null;
            final initials = (ownerName ?? '')
                .split(' ')
                .where((e) => e.isNotEmpty)
                .map((e) => e[0].toUpperCase())
                .take(2)
                .join();

            return Align(
              // A form a laptop-screen wide was hard to read across.
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 18.0, vertical: 12.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Owner Account Profile Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.bgMuted, width: 1.2),
                      boxShadow: AppTheme.cardShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: const BoxDecoration(
                                color: AppTheme.primaryBlue,
                                shape: BoxShape.circle,
                              ),
                              // A generic person glyph rather than invented
                              // letters: with no name there are no initials,
                              // and two made-up capitals read exactly like
                              // real ones.
                              child: Center(
                                child: initials.isEmpty
                                    ? const Icon(
                                        PhosphorIconsFill.user,
                                        color: Colors.white,
                                        size: 22,
                                      )
                                    : Text(
                                        initials,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 18,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ownerName ?? 'Name not set',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                      // Italic and muted when it is a
                                      // placeholder, so it cannot be read as
                                      // the account's actual name.
                                      fontStyle: ownerName == null
                                          ? FontStyle.italic
                                          : FontStyle.normal,
                                      color: ownerName == null
                                          ? AppTheme.textMuted
                                          : AppTheme.slateDark,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  // Only when the session actually reports a
                                  // role - it used to print "Role: OWNER
                                  // Account" regardless, asserting something
                                  // it had not been told.
                                  if (ownerRole != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      // "Owner", not the stored code
                                      // ("Role: OWNER Account").
                                      ownerRole == 'OWNER' ? 'Owner' : 'Staff',
                                      style: const TextStyle(
                                        color: AppTheme.slateLight,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                  // The email line is dropped entirely when
                                  // there is none: an address is either the
                                  // account's or it is misinformation, and a
                                  // dash in its place says nothing useful.
                                  if (ownerEmail != null) ...[
                                    const SizedBox(height: 1),
                                    Text(
                                      ownerEmail,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppTheme.textMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            // (A Logout button sat here too - the Menu
                            // drawer's Log Out is the one place for it.)
                          ],
                        ),
                        // (An "Active Owner Mode • Full Access" pill used
                        // to sit here - decoration that told the owner
                        // nothing they didn't know.)
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Salon Business Configuration Card
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.bgMuted, width: 1.2),
                      boxShadow: AppTheme.cardShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryLight,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(PhosphorIconsFill.slidersHorizontal, size: 16, color: AppTheme.primaryBlue),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Salon details',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: AppTheme.slateDark,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Printed on bills. GST and the late-day pay cut are set here too.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.slateLight,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),

                        // BUSINESS TRADING NAME
                        const Text(
                          'Salon name',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.slateLight,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                          controller: _businessNameController,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                          decoration: _buildInputDecoration(
                            icon: PhosphorIconsRegular.storefront,
                            hint: 'e.g. Cuts Salon & Luxury Spa',
                          ),
                        ),
                        const SizedBox(height: 16),

                        // SUPPORT PHONE
                        const Text(
                          'Phone',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.slateLight,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _phoneController,
                          keyboardType: TextInputType.phone,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                          decoration: _buildInputDecoration(
                            icon: PhosphorIconsRegular.phone,
                            hint: 'e.g. +91 98200 12345',
                          ),
                        ),
                        const SizedBox(height: 16),

                        // SALON ADDRESS
                        const Text(
                          'Salon address',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.slateLight,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(inputFormatters: kCapitalFirst, textCapitalization: TextCapitalization.sentences, 
                          controller: _addressController,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                          decoration: _buildInputDecoration(
                            icon: PhosphorIconsRegular.mapPin,
                            hint: 'e.g. Shop 12, Ground Floor, Galleria Arcade',
                          ),
                        ),
                        const SizedBox(height: 16),

                        // The GSTIN comes first: GST can only be charged by a
                        // GST-registered salon, so the switch below needs it.
                        const Text(
                          'GSTIN',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.slateLight),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          key: const Key('settingsGstin'),
                          controller: _gstinController,
                          textCapitalization: TextCapitalization.characters,
                          onChanged: (_) => setState(() {}),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateDark, letterSpacing: 0.5),
                          decoration: _buildInputDecoration(
                            icon: PhosphorIconsRegular.identificationCard,
                            hint: 'Only if registered for GST - e.g. 27ABCDE1234F1Z5',
                          ).copyWith(
                            errorText: _gstinController.text.trim().isEmpty ? null : gstinProblem(_gstinController.text),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // GST on/off. A salon charges no tax until the owner
                        // turns this on - and only with a valid GSTIN above;
                        // the rate field below stays greyed out (but keeps
                        // its value) while it's off.
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.bgSubtle,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppTheme.borderSubtle),
                          ),
                          child: SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: _gstEnabled,
                            onChanged: (val) {
                              if (val && gstinProblem(_gstinController.text) != null) {
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                                  content: Text('Add your GSTIN above first - only a GST-registered salon can charge GST.'),
                                  behavior: SnackBarBehavior.floating,
                                ));
                                return;
                              }
                              setState(() {
                                _gstEnabled = val;
                                _dirty = true;
                              });
                            },
                            title: const Text(
                              'Charge GST on bills',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
                            ),
                            subtitle: Text(
                              _gstEnabled
                                  ? 'Tax is added to every new bill at the rate below.'
                                  : gstinProblem(_gstinController.text) != null
                                      ? 'Needs a valid GSTIN above before it can be switched on.'
                                      : 'Off - bills show no tax line and no tax is charged.',
                              style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // GST Rate & Late Attendance Penalty Row
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'GST rate (%)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: _gstEnabled ? AppTheme.slateLight : AppTheme.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  TextField(
                                    controller: _gstRateController,
                                    enabled: _gstEnabled,
                                    keyboardType: TextInputType.number,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: _gstEnabled ? AppTheme.slateDark : AppTheme.textMuted,
                                    ),
                                    decoration: _buildInputDecoration(
                                      prefixText: '% ',
                                      hint: '18%',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Pay cut per late day',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.slateLight,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  TextField(
                                    controller: _latePenaltyController,
                                    keyboardType: TextInputType.number,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                                    decoration: _buildInputDecoration(
                                      prefixText: '₹ ',
                                      hint: 'e.g. 100',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        const Text(
                          'VIP after total spend of',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.slateLight),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          key: const Key('vipSpendFrom'),
                          controller: _vipFromController,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.slateDark),
                          decoration: _buildInputDecoration(prefixText: '₹ ', hint: 'e.g. 10000'),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Clients who have spent this much get the VIP badge. 0 = only the ones you mark.',
                          style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                        ),
                        const SizedBox(height: 22),

                        // Save - the app's flat primary button colour.
                        Container(
                          height: 48,
                          decoration: BoxDecoration(
                            color: AppTheme.primaryBlue,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: _saving ? null : () => _save(ref),
                              child: Center(
                                child: _saving
                                    ? const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                      )
                                    : const Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(PhosphorIconsFill.checkCircle, size: 18, color: Colors.white),
                                          SizedBox(width: 8),
                                          Text(
                                            'Save changes',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  const OwnerWhatsAppCard(),
                  const SizedBox(height: 24),

                  // Navbar spacing
                  const SizedBox(height: 32),
                ],
              ),
            ),
              ),
            );
          },
        );
      },
    );
  }

  InputDecoration _buildInputDecoration({
    IconData? icon,
    String? prefixText,
    String? hint,
  }) {
    return InputDecoration(
      filled: true,
      fillColor: AppTheme.bgSubtle,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      prefixIcon: icon != null
          ? Icon(icon, size: 18, color: AppTheme.slateLight)
          : null,
      prefixText: prefixText,
      prefixStyle: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.slateLight, fontSize: 13),
      hintText: hint,
      hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppTheme.borderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppTheme.borderSubtle),
      ),
      // Without this, a disabled field (the GST rate while GST is off) falls
      // back to the theme's default and stops looking like the others.
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFEDF1F5)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppTheme.primaryBlue, width: 1.5),
      ),
    );
  }
}
