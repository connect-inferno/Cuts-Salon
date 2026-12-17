import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'install_app.dart';

InstallHow installHow() {
  final nav = web.window.navigator;
  // iPhone sets navigator.standalone; everyone else reports display-mode.
  final standalone = web.window.matchMedia('(display-mode: standalone)').matches ||
      (nav as JSObject).getProperty<JSAny?>('standalone'.toJS).dartify() == true;
  if (standalone) return InstallHow.installed;
  final ua = nav.userAgent;
  // iPadOS reports itself as a Mac, but a Mac has no touch screen.
  if (RegExp('iPhone|iPad|iPod').hasMatch(ua) || (ua.contains('Macintosh') && nav.maxTouchPoints > 1)) {
    return InstallHow.ios;
  }
  return _offer() != null ? InstallHow.prompt : InstallHow.browserMenu;
}

/// Shows the install offer saved in web/index.html; false when there is none.
bool promptInstall() {
  final offer = _offer();
  if (offer == null) return false;
  offer.callMethod<JSAny?>('prompt'.toJS);
  globalContext['__installPrompt'] = null; // the browser allows one prompt per offer
  return true;
}

JSObject? _offer() {
  final offer = globalContext['__installPrompt'];
  return offer.isUndefinedOrNull ? null : offer as JSObject;
}
