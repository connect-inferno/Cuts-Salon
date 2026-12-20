import 'package:flutter/material.dart';

import '../theme.dart';
import 'open_link.dart';

/// The real WhatsApp logo and a plain handset. Use these everywhere: the icon
/// set's own drawings of them don't read as WhatsApp and Call.
const kWhatsAppIcon = IconData(0xe900, fontFamily: 'Stylux Icons');
const kCallIcon = Icons.call;

/// Opens WhatsApp on this phone with [text] (may be empty) ready for [phone]; says so when
/// the number can't be a WhatsApp number or nothing could open it. Takes the
/// messenger, not a context, so a snackbar's action can call it after the page
/// that showed it has closed.
void sendWhatsApp(ScaffoldMessengerState messenger, String phone, String text) {
  final number = whatsappNumber(phone);
  if (number == null || !openLink('https://wa.me/$number?text=${Uri.encodeComponent(text)}')) {
    messenger.showSnackBar(SnackBar(
      content: Text(number == null ? '$phone does not look like a WhatsApp number.' : 'Could not open WhatsApp here.'),
      backgroundColor: AppTheme.accentRed,
    ));
  }
}

/// Starts a call to [phone]; says so when it can't.
void callNumber(ScaffoldMessengerState messenger, String phone) {
  final number = phone.replaceAll(RegExp(r'[^\d+]'), '');
  if (number.isEmpty || !openLink('tel:$number')) {
    messenger.showSnackBar(SnackBar(
      content: Text('Could not start a call to $phone.'),
      backgroundColor: AppTheme.accentRed,
    ));
  }
}

/// Whether [phone] can be a WhatsApp number - show the button only then.
bool whatsappNumberOk(String phone) => whatsappNumber(phone) != null;

/// The app's one WhatsApp button: a round icon, or a full button when it has a
/// [label]. Not there at all when [phone] can't be on WhatsApp.
class WhatsAppButton extends StatelessWidget {
  final String phone;

  /// The message, worked out on the tap. None = just opens the chat.
  final String Function()? text;

  /// Read out, and shown on hover, for the round icon.
  final String tooltip;
  final String? label;

  const WhatsAppButton({
    super.key,
    required this.phone,
    this.text,
    this.tooltip = 'Message on WhatsApp',
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    if (!whatsappNumberOk(phone)) return const SizedBox.shrink();
    void send() => sendWhatsApp(ScaffoldMessenger.of(context), phone, text?.call() ?? '');
    final label = this.label;
    if (label == null) {
      return _ContactIcon(
        icon: kWhatsAppIcon,
        color: AppTheme.whatsapp,
        tooltip: tooltip,
        onTap: send,
      );
    }
    return OutlinedButton.icon(
      onPressed: send,
      icon: const Icon(kWhatsAppIcon, size: 18, color: AppTheme.whatsapp),
      label: Text(label),
    );
  }
}

/// Starts a call; looks the same as the round [WhatsAppButton] beside it.
class CallButton extends StatelessWidget {
  final String phone;
  final String tooltip;

  const CallButton({super.key, required this.phone, this.tooltip = 'Call'});

  @override
  Widget build(BuildContext context) => phone.trim().isEmpty
      ? const SizedBox.shrink()
      : _ContactIcon(
          icon: kCallIcon,
          color: AppTheme.call,
          tooltip: tooltip,
          onTap: () => callNumber(ScaffoldMessenger.of(context), phone),
        );
}

/// A 36px circle in a 44px tap area.
class _ContactIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  const _ContactIcon({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        padding: EdgeInsets.zero,
        // One size on every device: phones would pad it to 48.
        style: IconButton.styleFrom(
          shape: const CircleBorder(),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
        ),
        onPressed: onTap,
        icon: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: Icon(icon, size: 20, color: Colors.white),
        ),
      );
}
