import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

// Each salon gets its own Firebase project (Firestore quotas/free-tier are
// per-project, so one salon's usage can never eat into another's). Since
// Firebase Auth is also per-project, there's no built-in place to ask
// "which project does this email belong to" - login_directory.dart is the
// (optional, currently unconfigured) fast answer to that; salon_auth.dart's
// signIn() falls back to trying every project below in turn whenever that
// fast path can't be used. Either way, every employee of a salon listed
// here can log in the moment their account exists in that salon's project,
// with nothing to add here per employee - only a whole new salon needs a
// new entry below.
//
// Firebase web config values (apiKey, appId, etc.) are not secrets - Google's
// own docs say they're safe in client code. The real access boundary is
// Firestore Security Rules + Firebase Auth, not hiding these values.
class SalonFirebaseConfig {
  final String salonId;

  /// The web app's config - what the Vercel build uses.
  final FirebaseOptions options;

  /// The Android app's config ("Stylux Android", package
  /// com.client.salon.mobile, registered in this salon's project). Android
  /// needs its own app ID and API key; the web ones aren't meant for it.
  final FirebaseOptions? androidOptions;

  const SalonFirebaseConfig({required this.salonId, required this.options, this.androidOptions});

  /// The config for the platform this build is running on.
  FirebaseOptions get platformOptions => forPlatform(options, androidOptions);
}

/// [android] on an Android build when there is one, [web] otherwise.
FirebaseOptions forPlatform(FirebaseOptions web, FirebaseOptions? android) =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android && android != null ? android : web;

const List<SalonFirebaseConfig> salonFirebaseConfigs = [
  SalonFirebaseConfig(
    salonId: 'cuts-salon',
    options: FirebaseOptions(
      apiKey: 'AIzaSyAwDOs0LypNlrLKcXxOCevtsOakg6O4f8E',
      authDomain: 'cuts-salon.firebaseapp.com',
      projectId: 'cuts-salon',
      storageBucket: 'cuts-salon.firebasestorage.app',
      messagingSenderId: '149609558350',
      appId: '1:149609558350:web:6c3112390aaaa7f9cbee1f',
    ),
    androidOptions: FirebaseOptions(
      apiKey: 'AIzaSyC5N8EMKjjebjU3U47gS-uyAE_Cby-Qakc',
      appId: '1:149609558350:android:b65f682f8f23e469cbee1f',
      messagingSenderId: '149609558350',
      projectId: 'cuts-salon',
      storageBucket: 'cuts-salon.firebasestorage.app',
    ),
  ),
  SalonFirebaseConfig(
    salonId: 'instyle-salon',
    options: FirebaseOptions(
      apiKey: 'AIzaSyBpZdX-4FN18X6W3m8sn71TJuFpCArsW98',
      authDomain: 'instyle-salon.firebaseapp.com',
      projectId: 'instyle-salon',
      storageBucket: 'instyle-salon.firebasestorage.app',
      messagingSenderId: '103628849521',
      appId: '1:103628849521:web:4acc34e8640888197a76d0',
    ),
    androidOptions: FirebaseOptions(
      apiKey: 'AIzaSyA3y0beoiEzuX2y1XeTCP13fFFBEyqd0Io',
      appId: '1:103628849521:android:418d018293cd99737a76d0',
      messagingSenderId: '103628849521',
      projectId: 'instyle-salon',
      storageBucket: 'instyle-salon.firebasestorage.app',
    ),
  ),
  SalonFirebaseConfig(
    salonId: 'test-salon-ee06a',
    options: FirebaseOptions(
      apiKey: 'AIzaSyC6nK2ddzD9J_-H7jHjSgkJrDHQzEhJgbY',
      authDomain: 'test-salon-ee06a.firebaseapp.com',
      projectId: 'test-salon-ee06a',
      storageBucket: 'test-salon-ee06a.firebasestorage.app',
      messagingSenderId: '451342816330',
      appId: '1:451342816330:web:7030bab7c96586622e02b3',
    ),
    androidOptions: FirebaseOptions(
      apiKey: 'AIzaSyAEWP0eYm5d9mS6jqA8yw9nGRkqFH5C5tI',
      appId: '1:451342816330:android:9592618f25ef89102e02b3',
      messagingSenderId: '451342816330',
      projectId: 'test-salon-ee06a',
      storageBucket: 'test-salon-ee06a.firebasestorage.app',
    ),
  ),
  SalonFirebaseConfig(
    salonId: 'lavish-look-23bda',
    options: FirebaseOptions(
      apiKey: 'AIzaSyA1Fk3n8BECeUUnigKSYAvkxG4ADhmiTWk',
      authDomain: 'lavish-look-23bda.firebaseapp.com',
      projectId: 'lavish-look-23bda',
      storageBucket: 'lavish-look-23bda.firebasestorage.app',
      messagingSenderId: '777517429554',
      appId: '1:777517429554:web:9ba244d72b6ec1accf1d2b',
    ),
    androidOptions: FirebaseOptions(
      apiKey: 'AIzaSyDPYTMgCZECPsWvanZH4pgnsrXjGcBUX7w',
      appId: '1:777517429554:android:35792d8f9a445782cf1d2b',
      messagingSenderId: '777517429554',
      projectId: 'lavish-look-23bda',
      storageBucket: 'lavish-look-23bda.firebasestorage.app',
    ),
  ),
  SalonFirebaseConfig(
    salonId: 'newme-salon',
    options: FirebaseOptions(
      apiKey: 'AIzaSyB4Stt-4EvDxP7H0qBhtDyC6eCvOHQXg8o',
      authDomain: 'newme-salon.firebaseapp.com',
      projectId: 'newme-salon',
      storageBucket: 'newme-salon.firebasestorage.app',
      messagingSenderId: '495412006931',
      appId: '1:495412006931:web:041f2dc5b3447857552fe6',
    ),
    androidOptions: FirebaseOptions(
      apiKey: 'AIzaSyBHTg8TU7NG3DP_oQcnppebQpv-C7H43rA',
      appId: '1:495412006931:android:7f0973390bc40b3c552fe6',
      messagingSenderId: '495412006931',
      projectId: 'newme-salon',
      storageBucket: 'newme-salon.firebasestorage.app',
    ),
  ),
  SalonFirebaseConfig(
    salonId: 'unixs-salon',
    options: FirebaseOptions(
      apiKey: 'AIzaSyBqfbRq2IWILiWDF--oRV1_KlzBcb_NzEk',
      authDomain: 'unixs-salon.firebaseapp.com',
      projectId: 'unixs-salon',
      storageBucket: 'unixs-salon.firebasestorage.app',
      messagingSenderId: '501517042135',
      appId: '1:501517042135:web:f5ae5bc6e6972f17f90b92',
    ),
    androidOptions: FirebaseOptions(
      apiKey: 'AIzaSyBhZKVJvX80jN6X9vYIZL3elFLS2E16Skk',
      appId: '1:501517042135:android:ecc90deb176e964bf90b92',
      messagingSenderId: '501517042135',
      projectId: 'unixs-salon',
      storageBucket: 'unixs-salon.firebasestorage.app',
    ),
  ),
  SalonFirebaseConfig(
    salonId: 'rk-salon-647b0',
    options: FirebaseOptions(
      apiKey: 'AIzaSyBI9Yuq0X2BAwKxGMX7Xj5M_wNgTeYiQF0',
      authDomain: 'rk-salon-647b0.firebaseapp.com',
      projectId: 'rk-salon-647b0',
      storageBucket: 'rk-salon-647b0.firebasestorage.app',
      messagingSenderId: '536325094288',
      appId: '1:536325094288:web:073f3120d46598a0985115',
    ),
    androidOptions: FirebaseOptions(
      apiKey: 'AIzaSyDkV2WkUxYwz1-JVWN72nRasQmnLYcUWrA',
      appId: '1:536325094288:android:bbfa3e0a808abe46985115',
      messagingSenderId: '536325094288',
      projectId: 'rk-salon-647b0',
      storageBucket: 'rk-salon-647b0.firebasestorage.app',
    ),
  ),
  SalonFirebaseConfig(
    salonId: 'ellastouch',
    options: FirebaseOptions(
      apiKey: 'AIzaSyCsF3OXttC9V9ghXHRZmvnFIzC-S6AU6oY',
      authDomain: 'ellastouch.firebaseapp.com',
      projectId: 'ellastouch',
      storageBucket: 'ellastouch.firebasestorage.app',
      messagingSenderId: '348864894302',
      appId: '1:348864894302:web:c5e2d7b494f311ed3f2bcf',
    ),
    androidOptions: FirebaseOptions(
      apiKey: 'AIzaSyA-Tynize6URPxtNIsyMOpnXcOtuvhdYog',
      appId: '1:348864894302:android:812e31e0a326b6fa3f2bcf',
      messagingSenderId: '348864894302',
      projectId: 'ellastouch',
      storageBucket: 'ellastouch.firebasestorage.app',
    ),
  ),
];

SalonFirebaseConfig? configForSalonId(String salonId) {
  for (final config in salonFirebaseConfigs) {
    if (config.salonId == salonId) return config;
  }
  return null;
}

// Returns the already-initialized named app, or initializes it. Deliberately
// never reads Firebase.apps: on web, firebase_core_web's `apps` getter only
// tolerates "no app initialized yet" when the JS error message contains
// "of undefined" - Chrome's wording - so on Safari it rethrows instead of
// returning an empty list, and every sign-in failed before the Firebase JS
// SDK was even loaded. Firebase.app(name) throws in that state on every
// browser, which the catch below turns into "initialize it".
Future<FirebaseApp> firebaseAppNamed(String name, FirebaseOptions options) async {
  try {
    return Firebase.app(name);
  } catch (_) {
    return Firebase.initializeApp(name: name, options: options);
  }
}
