import 'package:ai_teacher/models/ai_language.dart';
import 'package:ai_teacher/screens/profile_screen.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/services/voice_service.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

Future<TeacherServices> _makeServices({
  required bool uiBangla,
  String aiLanguage = AiLanguages.autoCode,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final pulse = AppPulseController(
    source: MemoryPulseSource(const PulseConfig()),
    storage: InMemoryPulseStorage(),
    appVersion: '1.0.0',
    buildNumber: 1,
  );
  await pulse.init();
  final review = SmartReviewController(
    feedbackSink: MemoryFeedbackSink(),
    storage: InMemoryReviewStorage(),
    storeAdapter: FakeStoreReviewAdapter(),
    appName: 'AI Teacher',
    appVersion: '1.0.0',
    buildNumber: '1',
  );
  await review.init();
  return TeacherServices.forShots(
    preferences: AppPreferences.inMemory(
      isBangla: uiBangla,
      aiLanguage: aiLanguage,
    ),
    pulseController: pulse,
    reviewController: review,
  );
}

void main() {
  test(
      'English UI with Bangla or Hindi AI keeps UI in English while switching AI & voice locale',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final rawPrefs = await SharedPreferences.getInstance();
    final fakeVoice = FakeVoiceBackend();
    final prefs = AppPreferences.inMemory(isBangla: false, aiLanguage: 'bn');
    final voice = TeacherVoiceController(
      prefs: rawPrefs,
      backend: fakeVoice,
      preferences: prefs,
    );

    expect(prefs.isBangla, isFalse);
    expect(prefs.locale.languageCode, 'en');
    expect(prefs.resolvedAiLanguageCode, 'bn');
    expect(prefs.resolvedAiVoiceLocale, 'bn-IN');

    // Switch to Hindi while UI stays English:
    await prefs.setAiLanguage('hi');
    expect(prefs.isBangla, isFalse);
    expect(prefs.resolvedAiLanguageCode, 'hi');
    expect(prefs.resolvedAiVoiceLocale, 'hi-IN');

    await voice.speak('Namaste students, let us learn matter.');
    expect(fakeVoice.spokenLocales.single, 'hi-IN');

    // Switch to Spanish for international launch:
    await prefs.setAiLanguage('es');
    expect(prefs.resolvedAiLanguageCode, 'es');
    await voice.speak('Hola estudiantes, hoy aprenderemos ciencias.');
    expect(fakeVoice.spokenLocales.last, 'es-ES');

    // Vault export/import preserves aiLanguage:
    final exported = await prefs.exportVaultData();
    final restored = AppPreferences.inMemory(isBangla: true);
    await restored.importVaultData(exported);
    expect(restored.aiLanguage, 'es');
    expect(restored.resolvedAiLanguageCode, 'es');
  });

  test('TeacherPrompts build instructions for Hindi, Spanish, Arabic & Tamil',
      () {
    for (final entry in <String, String>{
      'hi': 'Hindi (हिन्दी)',
      'es': 'Spanish (Español)',
      'ar': 'Arabic (العربية)',
      'ta': 'Tamil (தமிழ்)',
      'id': 'Indonesian (Bahasa Indonesia)',
    }.entries) {
      final sys = TeacherPrompts.system(entry.key);
      final usr = TeacherPrompts.user(
        subject: 'Science',
        language: entry.key,
        mode: ExplainMode.explain,
      );
      expect(sys, contains(entry.value));
      expect(usr, contains('Reply language: ${entry.value}.'));
    }
  });

  testWidgets(
      'ProfileScreen lets English-UI student select বাংলা, हिन्दी, or Tamil AI teaching language without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final services = await _makeServices(uiBangla: false);
    await tester.pumpWidget(
      TeacherScope(
        services: services,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const ProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Initially UI is English and AI follows UI ('en'):
    expect(services.isBangla, isFalse);
    expect(services.languageCode, 'en');

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('profile-ai-language-card')),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // Select বাংলা chip while App UI stays English:
    await tester.tap(find.byKey(const ValueKey<String>('ai-lang-chip-bn')));
    await tester.pumpAndSettle();
    expect(services.isBangla, isFalse);
    expect(services.languageCode, 'bn');
    expect(find.text('My profile'), findsOneWidget);

    // Open full 13+ global language picker sheet and choose Tamil ('ta'):
    await tester.tap(
      find.byKey(const ValueKey<String>('open-ai-language-sheet')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('ai-language-search')),
      'Tamil',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('ai-lang-option-ta')));
    await tester.pumpAndSettle();

    expect(services.isBangla, isFalse);
    expect(services.languageCode, 'ta');
    expect(services.aiLanguage.ttsLocale, 'ta-IN');
    expect(tester.takeException(), isNull);
  });
}
