import 'package:ai_teacher/services/firebase_bootstrap.dart';
import 'package:flutter_test/flutter_test.dart';

/// The real project/app identifiers for ai-teacher-fac7c, with a placeholder API
/// key: the key is a public client identifier, but there is no reason to publish
/// it now that the repository is public. What matters here is that the console
/// values map to the right FirebaseOptions.
const Map<String, String> kAiteacherFirebase = <String, String>{
  'FIREBASE_API_KEY': 'AIzaPlaceholderKeyForTests123456789',
  'FIREBASE_PROJECT_ID': 'ai-teacher-fac7c',
  'FIREBASE_APP_ID': '1:391906082627:android:0883b8835079c86b66b9f6',
  'FIREBASE_MESSAGING_SENDER_ID': '391906082627',
  'FIREBASE_STORAGE_BUCKET': 'ai-teacher-fac7c.firebasestorage.app',
};

void main() {
  test('Firebase config for ai-teacher-fac7c maps to FirebaseOptions', () {
    final options = FirebaseBootstrap.optionsFrom(kAiteacherFirebase);
    expect(options, isNotNull);
    expect(options!.projectId, 'ai-teacher-fac7c');
    expect(options.appId, '1:391906082627:android:0883b8835079c86b66b9f6');
    expect(options.messagingSenderId, '391906082627');
    expect(options.storageBucket, 'ai-teacher-fac7c.firebasestorage.app');
    expect(options.apiKey, startsWith('AIza'));
    expect(FirebaseBootstrap.missingDefines(kAiteacherFirebase), isEmpty);
  });

  test('no config means no Firebase — the app still runs on Supabase alone',
      () {
    expect(FirebaseBootstrap.optionsFrom(const <String, String>{}), isNull);
    expect(
      FirebaseBootstrap.missingDefines(const <String, String>{}),
      FirebaseBootstrap.defineKeys,
    );
  });

  test('a partial config is rejected instead of half-initialising', () {
    final partial = Map<String, String>.from(kAiteacherFirebase)
      ..remove('FIREBASE_APP_ID');
    expect(FirebaseBootstrap.optionsFrom(partial), isNull);
    expect(
      FirebaseBootstrap.missingDefines(partial),
      <String>['FIREBASE_APP_ID'],
    );
  });

  test('storage bucket falls back to the legacy default when absent', () {
    final withoutBucket = Map<String, String>.from(kAiteacherFirebase)
      ..remove('FIREBASE_STORAGE_BUCKET');
    final options = FirebaseBootstrap.optionsFrom(withoutBucket);
    expect(options!.storageBucket, 'ai-teacher-fac7c.appspot.com');
  });
}
