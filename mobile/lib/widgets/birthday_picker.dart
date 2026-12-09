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

  @override
  Widget build(BuildContext context) {
    final maxDay = _month == null ? 31 : daysInBirthdayMonth(_month!);
    return Row(
      children: [
        Expanded(
          flex: widget.compact ? 1 : 2,
          child: _dropdown<int>(
            key: const Key('birthdayDay'),
            hint: 'Day',
            icon: widget.compact ? null : PhosphorIconsRegular.cake,
            value: _day,
            items: [for (var d = 1; d <= maxDay; d++) DropdownMenuItem(value: d, child: Text('$d'))],
            onChanged: (d) => _set(day: d),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: widget.compact ? 1 : 3,
          child: _dropdown<int>(
            key: const Key('birthdayMonth'),
            hint: 'Month',
            value: _month,
            items: [
              for (var m = 1; m <= 12; m++)
                DropdownMenuItem(value: m, child: Text(birthdayMonthNames[m - 1])),
            ],
            onChanged: (m) => _set(month: m),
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

  Widget _dropdown<T>({
    required Key key,
    required String hint,
    IconData? icon,
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppTheme.borderSubtle),
    );
    return InputDecorator(
      decoration: InputDecoration(
        prefixIcon: icon == null ? null : Icon(icon, size: 18, color: AppTheme.slateLight),
        filled: true,
        fillColor: widget.compact ? Colors.white : AppTheme.bgSubtle,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: border,
        enabledBorder: border,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          key: key,
          value: value,
          hint: Text(
            hint,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppTheme.textMuted),
            overflow: TextOverflow.ellipsis,
          ),
          items: items,
          onChanged: onChanged,
          isExpanded: true,
          isDense: true,
          menuMaxHeight: 320,
          icon: const Icon(PhosphorIconsRegular.caretDown, size: 15, color: AppTheme.slateLight),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.slateDark),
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
