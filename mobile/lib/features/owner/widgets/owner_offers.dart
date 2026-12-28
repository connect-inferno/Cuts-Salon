import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/money.dart';
import '../../../data/offer.dart';
import '../../../data/service_menu.dart' show serviceAudienceLabel;
import '../../../data/text_case.dart';
import '../../../theme.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/ds.dart';
import '../../../widgets/searchable_picker.dart';
import '../../auth/auth_provider.dart';

void _snack(BuildContext context, Object message) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$message'.replaceFirst('Exception: ', '')), backgroundColor: AppTheme.accentRed),
    );

/// Category or service id -> its name, for an offer's summary line.
Map<String, String> _namesIn(AppData state) => {
      for (final c in state.categories) c.id: c.name,
      for (final s in state.services) s.id: s.name,
    };

/// The offers on the Packages & offers page: what each gives, when, how often
/// it was used, and the owner's switch. The front desk only reads it.
class OffersCard extends ConsumerWidget {
  final AppData state;

  const OffersCard({super.key, required this.state});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = state.settings?.offers ?? const <Offer>[];
    final owner = ref.watch(authControllerProvider).isOwner;
    final names = _namesIn(state);
    return DsCard(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Offers',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                ),
                if (owner)
                  TextButton(
                    onPressed: () => showOfferDialog(context, state),
                    child: const Text('+ Add offer'),
                  ),
              ],
            ),
          ),
          if (offers.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Text(
                owner
                    ? 'Festival discounts, a free service, money off for new clients. Add one and it shows on New Bill.'
                    : 'No offers right now.',
                style: const TextStyle(fontSize: 13, color: AppTheme.slateLight),
              ),
            ),
          for (final (i, offer) in offers.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
            _row(context, ref, offers, offer, names, owner),
          ],
        ],
      ),
    );
  }

  Widget _row(
      BuildContext context, WidgetRef ref, List<Offer> offers, Offer offer, Map<String, String> names, bool owner) {
    final now = DateTime.now();
    final used = state.bills.where((b) => b.discountReason == offer.name && b.discountAmount > 0);
    final given = used.fold(0.0, (s, b) => s + b.discountAmount);
    final status = !offer.active
        ? 'Off'
        : offer.endedBy(now)
            ? 'Ended'
            : offer.startsAfter(now)
                ? 'Not started'
                : 'On';
    final terms = [
      // Offers for one branch read like salon-wide ones otherwise.
      if (offer.branchIds.isNotEmpty)
        'Only at ${[for (final b in state.branches) if (offer.branchIds.contains(b.id)) b.name].join(', ')}',
      if (offerTerms(offer) case final t when t.isNotEmpty) t,
    ].join(' · ');
    return InkWell(
      onTap: owner ? () => showOfferDialog(context, state, existing: offer) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(offer.name,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                      DsPill(status, color: status == 'On' ? AppTheme.primaryBlue : AppTheme.slateLight),
                    ],
                  ),
                  Text(offerSummary(offer, (id) => names[id]),
                      style: const TextStyle(fontSize: 14, color: AppTheme.slateDark)),
                  if (terms.isNotEmpty)
                    Text(terms, style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                  if (used.isNotEmpty)
                    Text('Used on ${used.length} recent bill${used.length == 1 ? '' : 's'} · ${formatInr(given)} off',
                        style: const TextStyle(fontSize: 13, color: AppTheme.slateLight)),
                ],
              ),
            ),
            if (owner)
              Semantics(
                label: '${offer.name} on or off',
                child: Switch(
                  value: offer.active,
                  onChanged: (on) async {
                    try {
                      await ref.read(appDataProvider.notifier).saveOffers([
                        for (final o in offers) o.id == offer.id ? o.withActive(on) : o,
                      ]);
                    } catch (e) {
                      if (context.mounted) _snack(context, e);
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

void showOfferDialog(BuildContext context, AppData state, {Offer? existing}) => showAppDialog(
      context: context,
      builder: (_) => _OfferDialog(state: state, existing: existing),
    );

class _OfferDialog extends ConsumerStatefulWidget {
  final AppData state;
  final Offer? existing;

  const _OfferDialog({required this.state, this.existing});

  @override
  ConsumerState<_OfferDialog> createState() => _OfferDialogState();
}

class _OfferDialogState extends ConsumerState<_OfferDialog> {
  late final Offer _start =
      widget.existing ?? Offer(id: DateTime.now().microsecondsSinceEpoch.toString(), name: '');
  late final _name = TextEditingController(text: _start.name);
  late final _value = TextEditingController(text: _amount(_start.value));
  late final _maxOff = TextEditingController(text: _amount(_start.maxOff));
  late final _minBill = TextEditingController(text: _amount(_start.minBill));
  late OfferKind _kind = _start.kind;
  late OfferOn _on = _start.on;
  late List<String> _ids = [..._start.ids];
  late OfferFor _who = _start.who;
  late String? _from = _start.from;
  late String? _until = _start.until;
  late final Set<int> _weekdays = {..._start.weekdays};
  late final Set<String> _branches = {..._start.branchIds};
  bool _saving = false;

  static String _amount(double v) => v <= 0
      ? ''
      : v == v.roundToDouble()
          ? v.toStringAsFixed(0)
          : '$v';

  static double _typed(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  @override
  void dispose() {
    for (final c in [_name, _value, _maxOff, _minBill]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(List<Offer> Function(List<Offer>) change) async {
    final offers = ref.read(appDataProvider).valueOrNull?.settings?.offers ?? const <Offer>[];
    setState(() => _saving = true);
    try {
      await ref.read(appDataProvider.notifier).saveOffers(change(offers));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(context, e);
    }
  }

  void _submit() {
    final free = _kind == OfferKind.freeService;
    final offer = Offer(
      id: _start.id,
      name: _name.text.trim(),
      kind: _kind,
      value: free ? 0 : _typed(_value),
      maxOff: _kind == OfferKind.percent ? _typed(_maxOff) : 0,
      on: _on,
      ids: _ids,
      minBill: _typed(_minBill),
      who: _who,
      from: _from,
      until: _until,
      weekdays: _weekdays.toList(),
      branchIds: _branches.toList(),
      active: _start.active,
    );
    final problem = offer.problem;
    if (problem != null) return _snack(context, problem);
    _save((all) => widget.existing == null ? [...all, offer] : [for (final o in all) o.id == offer.id ? offer : o]);
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
      );

  Widget _chips(List<(String, bool, VoidCallback)> options) => Wrap(
        spacing: 8,
        children: [
          for (final (label, selected, onTap) in options)
            ChoiceChip(
              label: Text(label),
              selected: selected,
              // Full finger height, on a laptop too.
              materialTapTargetSize: MaterialTapTargetSize.padded,
              visualDensity: VisualDensity.standard,
              onSelected: (_) => setState(onTap),
            ),
        ],
      );

  Widget _money(TextEditingController c, String label, {String? hint}) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: appDialogFieldDecoration(label: label, hint: hint),
      );

  // Picked categories mean nothing once it's on services, and the other way.
  void _setOn(OfferOn on) {
    if (_on != on) _ids = [];
    _on = on;
  }

  /// The categories or services picked so far, and a search to add another.
  Widget _picks(bool categories) {
    final names = _namesIn(widget.state);
    final all = categories
        ? [for (final c in widget.state.categories) (c.id, c.name, '')]
        : [
            for (final s in widget.state.services)
              (s.id, s.name, '${s.categoryName ?? ''} · ${serviceAudienceLabel(s.audience)}'),
          ];
    all.sort((a, b) => a.$2.toLowerCase().compareTo(b.$2.toLowerCase()));
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final id in _ids)
          InputChip(
            label: Text(names[id] ?? 'Removed from the menu'),
            onDeleted: () => setState(() => _ids.remove(id)),
            deleteButtonTooltipMessage: 'Take out',
          ),
        Builder(builder: (button) => TextButton(
          onPressed: () async {
            final picked = await showSearchablePicker<(String, String, String)>(
              context: context,
              anchor: button,
              title: categories ? 'Choose a category' : 'Choose a service',
              items: [
                for (final o in all)
                  if (!_ids.contains(o.$1)) o,
              ],
              labelOf: (o) => o.$2,
              subtitleOf: categories ? null : (o) => o.$3,
            );
            if (picked != null && mounted) setState(() => _ids.add(picked.$1));
          },
          child: Text(categories ? '+ Add category' : '+ Add service'),
        )),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final branches = widget.state.branches;
    final free = _kind == OfferKind.freeService;
    return AppDialog(
      title: widget.existing == null ? 'Add offer' : 'Edit offer',
      subtitle: 'It shows on New Bill. One tap takes the money off.',
      actions: AppDialogActions(submitLabel: 'Save offer', submitting: _saving, onSubmit: _submit),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            inputFormatters: kCapitalFirst,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 40,
            decoration:
                appDialogFieldDecoration(label: 'Offer name *', hint: 'e.g. Diwali special').copyWith(counterText: ''),
          ),
          _heading('What does the client get?'),
          _chips([
            for (final (kind, label) in const [
              (OfferKind.percent, '% off'),
              (OfferKind.amount, '₹ off'),
              (OfferKind.freeService, 'Free service'),
            ])
              (label, _kind == kind, () {
                _kind = kind;
                if (kind == OfferKind.freeService) _setOn(OfferOn.services);
              }),
          ]),
          if (!free) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _money(_value, _kind == OfferKind.percent ? 'Percent off *' : 'Rupees off *')),
                if (_kind == OfferKind.percent) ...[
                  const SizedBox(width: 10),
                  Expanded(child: _money(_maxOff, 'Up to (₹)', hint: 'No limit')),
                ],
              ],
            ),
          ],
          _heading(free ? 'Which service is free?' : 'Off what?'),
          if (!free)
            _chips([
              for (final (on, label) in const [
                (OfferOn.everything, 'Whole bill'),
                (OfferOn.categories, 'Some categories'),
                (OfferOn.services, 'Some services'),
                (OfferOn.products, 'Products'),
              ])
                (label, _on == on, () => _setOn(on)),
            ]),
          if (_on == OfferOn.categories || _on == OfferOn.services) _picks(_on == OfferOn.categories),
          _heading('Who is it for?'),
          _chips([
            for (final who in OfferFor.values) (offerForLabel(who), _who == who, () => _who = who),
          ]),
          const SizedBox(height: 10),
          _money(_minBill, free ? 'Rest of the bill at least (₹)' : 'Only on bills from (₹)', hint: 'Any bill'),
          _heading('When?'),
          Row(
            children: [
              Expanded(
                child: DayField(
                    label: 'First day', empty: 'Now', day: _from, onChanged: (d) => setState(() => _from = d)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DayField(
                    label: 'Last day', empty: 'No end', day: _until, onChanged: (d) => setState(() => _until = d)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _chips([
            ('Every day', _weekdays.isEmpty, _weekdays.clear),
            for (var d = 1; d <= 7; d++)
              (kWeekdayShort[d - 1], _weekdays.contains(d), () => _weekdays.remove(d) || _weekdays.add(d)),
          ]),
          if (branches.length > 1) ...[
            _heading('Which branch?'),
            _chips([
              ('All branches', _branches.isEmpty, _branches.clear),
              for (final b in branches)
                (b.name, _branches.contains(b.id), () => _branches.remove(b.id) || _branches.add(b.id)),
            ]),
          ],
          if (widget.existing != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _saving
                    ? null
                    : () => _save((all) => [
                          for (final o in all)
                            if (o.id != _start.id) o,
                        ]),
                child: const Text('Delete this offer', style: TextStyle(color: AppTheme.accentRed)),
              ),
            ),
        ],
      ),
    );
  }
}

/// A date box holding "YYYY-MM-DD": tap to pick, the cross clears it.
class DayField extends StatelessWidget {
  final String label;

  /// What no date means, shown in its place.
  final String empty;
  final String? day;
  final ValueChanged<String?> onChanged;

  const DayField({super.key, required this.label, required this.empty, required this.day, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final picked = day == null ? null : DateTime.parse(day!);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final first = DateTime(now.year - 1);
        final d = await showDatePicker(
          context: context,
          initialDate: picked ?? now,
          firstDate: picked != null && picked.isBefore(first) ? picked : first,
          lastDate: DateTime(now.year + 3),
        );
        if (d != null) onChanged(offerDay(d));
      },
      child: InputDecorator(
        decoration: appDialogFieldDecoration(label: label).copyWith(
          floatingLabelBehavior: FloatingLabelBehavior.always,
          suffixIcon: day == null
              ? null
              : IconButton(
                  tooltip: 'Clear ${label.toLowerCase()}',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => onChanged(null),
                ),
        ),
        child: Text(
          day == null ? empty : offerDayLabel(day!),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, color: day == null ? AppTheme.slateLight : AppTheme.slateDark),
        ),
      ),
    );
  }
}
