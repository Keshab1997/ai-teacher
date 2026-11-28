import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// How far the optional Firebase side of the app got.
enum FirebaseState {
  /// No Firebase config was supplied at build time.
  notConfigured,

  /// `Firebase.initializeApp` succeeded — the admin key pool can load.
  ready,

  /// Config was supplied but initialisation threw.
  failed,
}

/// The admin API key pool (`admin_api_key_manager`) is Firestore-backed, so the
/// app needs Firebase — but the student-facing app itself only needs Supabase.
/// That makes Firebase *optional at build time*: pass the `FIREBASE_*`
/// dart-defines and the admin console gets a live key pool; omit them and the
/// rest of the app still works, with the admin console explaining what to add.
class FirebaseBootstrap {
  const FirebaseBootstrap._();

  static FirebaseState state = FirebaseState.notConfigured;
  static String? failureMessage;

  /// True once an anonymous Firebase session exists. Firestore rules for the
  /// key pool require `request.auth != null`, so this is what stops the pool
  /// from being world-readable.
  static bool anonymousSignedIn = false;

  /// True once App Check is attesting this install. With Firestore enforcement
  /// on, an unsigned client cannot read the key pool even though the code is
  /// public — that is the whole point of turning it on before the repo opens up.
  static bool appCheckActive = false;

  static bool get isReady => state == FirebaseState.ready;

  static Future<FirebaseState> init() async {
    if (Firebase.apps.isNotEmpty) {
      state = FirebaseState.ready;
      return state;
    }
    final options = optionsFromEnvironment();
    if (options == null) {
      state = FirebaseState.notConfigured;
      return state;
    }
    try {
      await Firebase.initializeApp(options: options);
      state = FirebaseState.ready;
      await _activateAppCheck();
      await _signInAnonymously();
    } catch (error) {
      state = FirebaseState.failed;
      failureMessage = '$error';
      debugPrint('Firebase init failed: $error');
    }
    return state;
  }

  /// App Check attestation: Play Integrity in release builds, the debug
  /// provider while developing. Without this, a public repo hands everyone the
  /// recipe for reading the Firestore key pool.
  static Future<void> _activateAppCheck() async {
    try {
      await FirebaseAppCheck.instance.activate(
        androidProvider:
            kDebugMode ? AndroidProvider.debug : AndroidProvider.playIntegrity,
      );
      appCheckActive = true;
    } catch (error) {
      // Most commonly: the Play Integrity provider is not registered yet in
      // Firebase console -> App Check.
      debugPrint('App Check activation failed: $error');
    }
  }

  /// Firestore rules require a signed-in user; the app never asks the student
  /// for anything — it just gets an anonymous uid so the key pool is not public.
  /// Enable Authentication → Sign-in method → Anonymous in the console.
  static Future<void> _signInAnonymously() async {
    try {
      if (FirebaseAuth.instance.currentUser != null) {
        anonymousSignedIn = true;
        return;
      }
      await FirebaseAuth.instance.signInAnonymously();
      anonymousSignedIn = true;
    } catch (error) {
      // Most commonly: the Anonymous provider is turned off in the console.
      debugPrint('Firebase anonymous sign-in failed: $error');
    }
  }

  /// The defines a build can pass, in one place so tests can exercise them.
  static const List<String> defineKeys = <String>[
    'FIREBASE_API_KEY',
    'FIREBASE_PROJECT_ID',
    'FIREBASE_APP_ID',
    'FIREBASE_MESSAGING_SENDER_ID',
    'FIREBASE_STORAGE_BUCKET',
  ];

  /// Build-time config, e.g. `--dart-define-from-file=firebase_defines.json`
  /// locally, or the same keys as repository secrets in CI.
  static FirebaseOptions? optionsFromEnvironment() {
    return optionsFrom(<String, String>{
      for (final String key in defineKeys) key: String.fromEnvironment(key),
    });
  }

  /// Pure and testable: builds [FirebaseOptions] from any key/value source, so
  /// the exact console values can be asserted without touching a network.
  static FirebaseOptions? optionsFrom(Map<String, String> env) {
    String read(String key) => (env[key] ?? '').trim();
    final String apiKey = read('FIREBASE_API_KEY');
    final String projectId = read('FIREBASE_PROJECT_ID');
    final String appId = read('FIREBASE_APP_ID');
    final String messagingSenderId = read('FIREBASE_MESSAGING_SENDER_ID');
    final String storageBucket = read('FIREBASE_STORAGE_BUCKET');
    if (apiKey.isEmpty || projectId.isEmpty || appId.isEmpty) return null;
    return FirebaseOptions(
      apiKey: apiKey,
      projectId: projectId,
      appId: appId,
      messagingSenderId: messagingSenderId,
      storageBucket:
          storageBucket.isNotEmpty ? storageBucket : '$projectId.appspot.com',
    );
  }

  /// Which defines are still missing — shown by the admin console.
  static List<String> missingDefines(Map<String, String> env) {
    return defineKeys
        .where((String key) => (env[key] ?? '').trim().isEmpty)
        .toList(growable: false);
  }

  /// Human-readable next step for the admin console.
  static String get setupHint {
    switch (state) {
      case FirebaseState.ready:
        return 'Connected.';
      case FirebaseState.notConfigured:
        return 'Add the FIREBASE_* dart-defines (see docs/FIREBASE_SETUP.md) '
            'to enable the key pool.';
      case FirebaseState.failed:
        return 'Firebase init failed: ${failureMessage ?? 'unknown error'}';
    }
  }
}
