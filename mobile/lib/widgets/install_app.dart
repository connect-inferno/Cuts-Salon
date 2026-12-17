/// "Add Stylux to your home screen": how this phone or browser can do it.
/// The web build looks at the browser; the Android app (and tests) is
/// already installed, so it reports [InstallHow.none].
library;

export 'install_app_stub.dart' if (dart.library.js_interop) 'install_app_web.dart';

enum InstallHow {
  /// Not something to offer here (the Android app, tests).
  none,

  /// Already opened from the home screen.
  installed,

  /// Android Chrome kept an install offer: one tap shows it.
  prompt,

  /// iPhone / iPad: Apple gives websites no button, so we show the steps.
  ios,

  /// Any other browser: install it from the browser's own menu.
  browserMenu,
}
