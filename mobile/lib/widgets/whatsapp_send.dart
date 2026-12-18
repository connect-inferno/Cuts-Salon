import 'package:flutter/material.dart';

import '../theme.dart';
import 'open_link.dart';

/// Opens WhatsApp on this phone with [text] ready for [phone]; says so when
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
