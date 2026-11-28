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

  static bool get isReady => state == FirebaseState.ready;

  static Future<FirebaseState> init() async {
    if (Firebase.apps.isNotEmpty) {
      state = FirebaseState.ready;
      return state;
    }
    final options = _optionsFromEnvironment();
    if (options == null) {
      state = FirebaseState.notConfigured;
      return state;
    }
    try {
      await Firebase.initializeApp(options: options);
      state = FirebaseState.ready;
      await _signInAnonymously();
    } catch (error) {
      state = FirebaseState.failed;
      failureMessage = '$error';
      debugPrint('Firebase init failed: $error');
    }
    return state;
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

  /// Build-time config, e.g.
  /// `--dart-define=FIREBASE_API_KEY=... --dart-define=FIREBASE_PROJECT_ID=...`
  static FirebaseOptions? _optionsFromEnvironment() {
    const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
    const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
    const appId = String.fromEnvironment('FIREBASE_APP_ID');
    const messagingSenderId =
        String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
    if (apiKey.isEmpty || projectId.isEmpty || appId.isEmpty) return null;
    return const FirebaseOptions(
      apiKey: apiKey,
      projectId: projectId,
      appId: appId,
      messagingSenderId: messagingSenderId,
      storageBucket: '$projectId.appspot.com',
    );
  }

  /// Human-readable next step for the admin console.
  static String get setupHint {
    switch (state) {
      case FirebaseState.ready:
        return 'Connected.';
      case FirebaseState.notConfigured:
        return 'Add FIREBASE_API_KEY / FIREBASE_PROJECT_ID / FIREBASE_APP_ID '
            'dart-defines (or google-services.json) to enable the key pool.';
      case FirebaseState.failed:
        return 'Firebase init failed: ${failureMessage ?? 'unknown error'}';
    }
  }
}
