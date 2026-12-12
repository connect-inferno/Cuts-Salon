import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/birthday.dart';
import '../theme.dart';

/// Day + month pickers for a client's birthday (no year - see
/// data/birthday.dart). Reports "MM-DD" once both are chosen, null while
/// either is empty or after Clear.
///
/// Used by Add Customer and by the customer options sheet's
/// "Birthday & WhatsApp" dialog, so both store the same shape.
class BirthdayPicker extends StatefulWidget {
  final String? initial;
  final ValueChanged<String?> onChanged;
  final bool compact;

  const BirthdayPicker({super.key, this.initial, required this.onChanged, this.compact = false});

  @override
  State<BirthdayPicker> createState() => _BirthdayPickerState();
}

class _BirthdayPickerState extends State<BirthdayPicker> {
  int? _month;
  int? _day;

  @override
  void initState() {
    super.initState();
    final parsed = parseBirthday(widget.initial);
    if (parsed != null) {
      _month = parsed.$1;
      _day = parsed.$2;
    }
  }

  void _set({int? month, int? day, bool clear = false}) {
    setState(() {
      if (clear) {
        _month = null;
        _day = null;
      } else {
        if (month != null) _month = month;
        if (day != null) _day = day;
        // 31 Jan -> Feb would otherwise leave an impossible "02-31".
        if (_month != null && _day != null && _day! > daysInBirthdayMonth(_month!)) {
          _day = daysInBirthdayMonth(_month!);
        }
      }
    });
    widget.onChanged(_month != null && _day != null ? birthdayKey(_month!, _day!) : null);
  }

  Future<void> _pickDay(int maxDay) async {
    FocusScope.of(context).unfocus();
    final picked = await _showBirthdayGridSheet<int>(
      context: context,
      title: 'Select day',
      subtitle: _month == null ? 'Day of the month' : birthdayMonthNames[_month! - 1],
      columns: 7,
      aspectRatio: 1.15,
      selected: _day,
      items: [for (var d = 1; d <= maxDay; d++) (value: d, label: '$d')],
    );
    if (picked != null) _set(day: picked);
  }

  Future<void> _pickMonth() async {
    FocusScope.of(context).unfocus();
    final picked = await _showBirthdayGridSheet<int>(
      context: context,
      title: 'Select month',
      subtitle: 'Birth month',
      columns: 3,
      aspectRatio: 2.25,
      selected: _month,
      items: [for (var m = 1; m <= 12; m++) (value: m, label: birthdayMonthNames[m - 1])],
    );
    if (picked != null) _set(month: picked);
  }

  @override
  Widget build(BuildContext context) {
    final maxDay = _month == null ? 31 : daysInBirthdayMonth(_month!);
    return Row(
      children: [
        Expanded(
          flex: widget.compact ? 1 : 2,
          child: _pickerField(
            key: const Key('birthdayDay'),
            label: _day == null ? 'Day' : '$_day',
            hasValue: _day != null,
            icon: widget.compact ? null : PhosphorIconsRegular.cake,
            onTap: () => _pickDay(maxDay),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: widget.compact ? 1 : 3,
          child: _pickerField(
            key: const Key('birthdayMonth'),
            label: _month == null ? 'Month' : birthdayMonthNames[_month! - 1],
            hasValue: _month != null,
            onTap: _pickMonth,
          ),
        ),
        if (_month != null || _day != null)
          IconButton(
            tooltip: 'Clear birthday',
            onPressed: () => _set(clear: true),
            icon: const Icon(PhosphorIconsRegular.x, size: 16, color: AppTheme.slateLight),
          ),
      ],
    );
  }

  Widget _pickerField({
    required Key key,
    required String label,
    required bool hasValue,
    IconData? icon,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: widget.compact ? Colors.white : AppTheme.bgSubtle,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppTheme.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: AppTheme.slateLight),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: hasValue ? 14 : 13.5,
                    fontWeight: FontWeight.w500,
                    color: hasValue ? AppTheme.slateDark : AppTheme.textMuted,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(PhosphorIconsRegular.caretDown, size: 15, color: AppTheme.slateLight),
            ],
          ),
        ),
      ),
    );
  }

  Future<T?> _showBirthdayGridSheet<T>({
    required BuildContext context,
    required String title,
    required String subtitle,
    required int columns,
    required double aspectRatio,
    required T? selected,
    required List<({T value, String label})> items,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(color: const Color(0xFFE4E4E7), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
                        const SizedBox(height: 2),
                        Text(subtitle, style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight)),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(ctx),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(color: Color(0xFFF4F4F5), shape: BoxShape.circle),
                      child: const Icon(PhosphorIconsRegular.x, size: 16, color: AppTheme.slateMedium),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: aspectRatio,
                ),
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final item = items[i];
                  final isSelected = item.value == selected;
                  return Material(
                    color: isSelected ? AppTheme.primaryBlue : AppTheme.bgSubtle,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: isSelected ? AppTheme.primaryBlue : AppTheme.borderSubtle),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.pop(ctx, item.value),
                      child: Center(
                        child: Text(
                          item.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                            color: isSelected ? Colors.white : AppTheme.slateDark,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The consent checkbox that goes with it - one wording everywhere it's asked.
///
/// [recordedAt]/[recordedBy]: when an existing client's agreement was saved
/// and who saved it (Customer.whatsappConsentAt), shown under the tick as
/// the salon's record of consent. Leave null for a new client.
class WhatsAppOptInTile extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final DateTime? recordedAt;
  final String? recordedBy;
  final bool compact;

  const WhatsAppOptInTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.recordedAt,
    this.recordedBy,
    this.compact = false,
  });

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  String? get _recordedLine {
    final at = recordedAt;
    if (!value || at == null) return null;
    final by = (recordedBy ?? '').trim();
    return 'Agreed ${at.day} ${_months[at.month - 1]} ${at.year}${by.isEmpty ? '' : ' · recorded by $by'}';
  }

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return InkWell(
        key: const Key('whatsappOptIn'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: Checkbox(
                      value: value,
                      onChanged: (v) => onChanged(v ?? false),
                      activeColor: AppTheme.primaryBlue,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                      side: const BorderSide(color: AppTheme.borderStrong, width: 1.5),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'OK to send WhatsApp messages',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
                    ),
                  ),
                ],
              ),
              if (_recordedLine != null)
                Padding(
                  padding: const EdgeInsets.only(left: 32, top: 2),
                  child: Text(_recordedLine!, style: const TextStyle(fontSize: 12, color: AppTheme.slateLight)),
                ),
            ],
          ),
        ),
      );
    }
    return CheckboxListTile(
      key: const Key('whatsappOptIn'),
      value: value,
      onChanged: (v) => onChanged(v ?? false),
      contentPadding: EdgeInsets.zero,
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      activeColor: const Color(0xFF16A34A),
      title: const Text(
        'OK to send WhatsApp messages',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.slateDark),
      ),
      subtitle: Text(
        [
          'Bill after each visit, birthday wishes and visit reminders. Ask the client first.',
          if (_recordedLine != null) _recordedLine!,
        ].join('\n'),
        style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
      ),
    );
  }
}
