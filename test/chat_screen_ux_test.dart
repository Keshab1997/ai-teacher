import 'dart:async';
import 'dart:typed_data';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/services/voice_service.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:ai_teacher/utils/chat_ux_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

import 'page_study_test.dart' show LocalImagePicker, PageTeacher, studyServices;
import 'support/studio_request.dart';

class SlowControllableVoiceBackend extends VoiceBackend {
  final List<String> spoken = <String>[];
  int stopCalls = 0;
  Completer<void>? activeChunk;

  @override
  Future<void> speakChunk({
    required String text,
    required String localeId,
    required double rate,
  }) async {
    spoken.add(text);
    final c = Completer<void>();
    activeChunk = c;
    await c.future;
  }

  @override
  Future<void> stopSpeaking() async {
    stopCalls++;
    if (activeChunk != null && !activeChunk!.isCompleted) {
      activeChunk!.complete();
    }
  }

  @override
  Future<String?> listenOnce({required String localeId}) async => null;
}

class ChatUxSpyTeacher extends PageTeacher {
  final List<String> receivedPrompts = <String>[];
  final List<String> receivedLanguages = <String>[];

  @override
  Future<String> chatAboutPage({
    required String prompt,
    required List<AiChatMessage> history,
    required String subject,
    required String language,
    String? studentContext,
    String? studySessionId,
    String? pageText,
    Uint8List? imageBytes,
  }) async {
    receivedPrompts.add(prompt);
    receivedLanguages.add(language);
    subjects.add(subject);
    texts.add(pageText);
    return '### মূল সূত্র\n**উত্তর:** \\( V = I \\times R \\) থেকে রোধ নির্ণয় করা যায়।';
  }

  /// The chat studio's path (the language lives inside the system prompt the
  /// request carries as a whole).
  @override
  Stream<AiStreamEvent> streamStudioMessages({
    required List<AiMessage> messages,
    required bool hasVisionImage,
    String action = 'doubt',
    String? studySessionId,
    bool ecoMode = false,
    bool autoTrimHistory = true,
    AiModelTier modelTier = AiModelTier.balanced,
  }) {
    final req = describeStudioRequest(messages);
    receivedPrompts.add(req.prompt);
    texts.add(req.pageText);
    return studioFakeStream(
        '### মূল সূত্র\n**উত্তর:** \\( V = I \\times R \\) থেকে রোধ নির্ণয় করা যায়।');
  }
}

void main() {
  test(
      'ChatUxHelpers.cleanForSpeech strips Markdown and converts LaTeX cleanly',
      () {
    const raw =
        '### মূল কথা\n**গুরুত্বপূর্ণ:** \\( \\frac{a}{b} \\times x^2 \\pm \\sqrt{y} \\)';
    final cleaned = ChatUxHelpers.cleanForSpeech(raw);
    expect(cleaned, isNot(contains('###')));
    expect(cleaned, isNot(contains('**')));
    expect(cleaned, isNot(contains(r'\frac')));
    expect(cleaned, contains('a by b'));
    expect(cleaned, contains('into'));
    expect(cleaned, contains('squared'));
    expect(cleaned, contains('square root of y'));
    // Heading gets its own sentence stop so it never runs into the next line!
    expect(cleaned, contains('মূল কথা।'));
  });

  test(
    'NativeVoiceBackend normalizes flutter_tts rate (no 2x chipmunk speed on Android/iOS) and TeacherVoiceController speaks sentence by sentence',
    () async {
      // Mobile flutter_tts treats 0.5 as 1.0x and 1.0 as 2.0x!
      final mobileBnNormal = NativeVoiceBackend.normalizeTtsRate(
        1.0,
        isWeb: false,
        localeId: 'bn-IN',
      );
      final mobileBnSlow = NativeVoiceBackend.normalizeTtsRate(
        0.75,
        isWeb: false,
        localeId: 'bn-IN',
      );
      final webBnNormal = NativeVoiceBackend.normalizeTtsRate(
        1.0,
        isWeb: true,
        localeId: 'bn-IN',
      );
      expect(mobileBnNormal, lessThan(0.45));
      expect(mobileBnSlow, lessThan(mobileBnNormal));
      expect(webBnNormal, lessThan(0.90));

      const lesson = '### মূল কথা\n'
          'গাছ সূর্যের আলো দিয়ে খাবার তৈরি করে\n'
          '১. পাতার ক্লোরোফিল আলো শোষণ করে\n'
          '২. শিকড় মাটি থেকে জল টানে';
      final cleaned = ChatUxHelpers.cleanForSpeech(lesson);
      final phrases = ChatUxHelpers.splitIntoSpeechPhrases(cleaned);
      expect(phrases.length, 4);
      expect(phrases[0].text, 'মূল কথা।');
      expect(phrases[2].text, startsWith('১, '));
      expect(phrases[2].pauseAfterMs, greaterThanOrEqualTo(400));

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final fakeBackend = FakeVoiceBackend();
      final controller = TeacherVoiceController(
        prefs: prefs,
        backend: fakeBackend,
      );
      await controller.speak(lesson);
      expect(fakeBackend.spokenChunks.length, 4);
    },
  );

  test(
      'ChatUxHelpers.extractPageQuestions finds EN & বাংলা numbered questions locally',
      () {
    const page = '''
অধ্যায় ৪: তড়িৎ প্রবাহ
১. ওহমের সূত্রটি লেখো ও ব্যাখ্যা করো।
Q2. Define electrical resistance and state its SI unit
সাধারণ বিবরণ লাইন যা প্রশ্ন নয়।
Why do green leaves need sunlight?
''';
    final questions = ChatUxHelpers.extractPageQuestions(page);
    expect(questions, hasLength(3));
    expect(questions[0], contains('ওহমের সূত্রটি'));
    expect(questions[1], contains('Define electrical resistance'));
    expect(questions[2], contains('Why do green leaves need sunlight?'));
  });

  testWidgets(
    'Detected page questions appear on context-ready card and send in 1 tap',
    (WidgetTester tester) async {
      final ai = ChatUxSpyTeacher();
      final services = await studyServices(ai);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ChatStudioScreen(
              initialSubject: 'Physical Science',
              sourcePage: HubSourcePage(
                pageText:
                    'Q1. State Ohm’s Law\nQ2. Define electrical resistance\n3. What is photosynthesis?',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('detected-page-questions')),
        findsOneWidget,
      );
      final q1Finder = find.byKey(const ValueKey('detected-question-1'));
      expect(q1Finder, findsOneWidget);

      await Scrollable.ensureVisible(
        tester.element(q1Finder),
        alignment: 0.4,
      );
      await tester.pumpAndSettle();
      await tester.tap(q1Finder);
      await tester.pumpAndSettle();

      expect(ai.receivedPrompts, hasLength(1));
      expect(
        ai.receivedPrompts.single,
        contains('Q2. Define electrical resistance'),
      );

      // Latest assistant reply also surfaces 1-tap contextual follow-ups!
      expect(
        find.byKey(const ValueKey<String>('studio-quick-replies')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Source page peek sheet opens without inline MemoryImage leak and quotes selected passage',
    (WidgetTester tester) async {
      final ai = ChatUxSpyTeacher();
      final services = await studyServices(ai);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: ChatStudioScreen(
              initialSubject: 'Science',
              sourcePage: HubSourcePage(
                imageBytes: LocalImagePicker().bytes,
                pageText:
                    'First law of motion.\nForce equals mass times acceleration.',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The chat itself stays 100% inline MemoryImage-free.
      expect(
        find.byWidgetPredicate((w) => w is Image && w.image is MemoryImage),
        findsNothing,
      );

      final viewPageChip = find.byKey(const ValueKey('chat-view-source-page'));
      await tester.ensureVisible(viewPageChip);
      await tester.pumpAndSettle();
      await tester.tap(viewPageChip);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('source-page-peek-sheet')),
        findsOneWidget,
      );

      // Switch to Extracted text tab and tap "Ask about this" on line 1.
      await tester.tap(find.text('Extracted text'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ask-page-line-1')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('source-page-peek-sheet')),
        findsNothing,
      );
      expect(ai.receivedPrompts, hasLength(1));
      expect(
        ai.receivedPrompts.single,
        contains('Force equals mass times acceleration.'),
      );
    },
  );

  testWidgets(
    'TTS cleans Markdown/LaTeX, shows active Stop bar + speed cycle, and mid-chat language pill switches AI language cleanly on 360x740 @ 1.3x',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(720, 1480);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final ai = ChatUxSpyTeacher();
      final base = await studyServices(ai);
      final voiceBackend = SlowControllableVoiceBackend();
      final customVoice = TeacherVoiceController(
        prefs: prefs,
        backend: voiceBackend,
        preferences: base.preferences,
      );
      final services = TeacherServices(
        preferences: base.preferences,
        entitlement: base.entitlement,
        ai: ai,
        scans: base.scans,
        homework: base.homework,
        memory: base.memory,
        shelf: base.shelf,
        pdf: base.pdf,
        voice: customVoice,
        admin: base.admin,
        remoteConfig: base.remoteConfig,
        pulseController: base.pulseController,
        reviewController: base.reviewController,
      );

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.3),
              ),
              child: child!,
            ),
            home: const ChatStudioScreen(
              initialSubject: 'Physical Science',
              sourcePage: HubSourcePage(
                pageText: 'Q1. State Ohm’s Law: V = IR',
                pageNumber: 3,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Switch AI teaching language mid-chat via the page strip's language pill -> Hindi!
      final langPill = find.byKey(const ValueKey('chat-language-pill'));
      await tester.ensureVisible(langPill);
      await tester.pumpAndSettle();
      await tester.tap(langPill);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('chat-lang-opt-hi')),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.byKey(const ValueKey('chat-lang-opt-hi')));
      await tester.pumpAndSettle();
      expect(services.languageCode, 'hi');

      // Trigger first explanation and test TTS Play -> Active Bar -> Stop!
      final quickExplain = find.byKey(const ValueKey('quick-explain-page'));
      await Scrollable.ensureVisible(
        tester.element(quickExplain),
        alignment: 0.4,
      );
      await tester.pumpAndSettle();
      await tester.tap(quickExplain);
      await tester.pumpAndSettle();
      expect(ai.receivedPrompts, hasLength(1));
      expect(services.languageCode, 'hi');

      // Tap speaker icon on assistant bubble:
      final speakBtn = find.byIcon(Icons.volume_up_rounded).first;
      await Scrollable.ensureVisible(
        tester.element(speakBtn),
        alignment: 0.4,
      );
      await tester.pumpAndSettle();
      await tester.tap(speakBtn);
      await tester.pump();

      expect(voiceBackend.spoken, isNotEmpty);
      expect(voiceBackend.spoken.first, isNot(contains('###')));
      expect(voiceBackend.spoken.first, isNot(contains('**')));
      expect(find.byKey(const ValueKey<String>('studio-tts-active-bar')),
          findsOneWidget);

      await tester
          .tap(find.byKey(const ValueKey<String>('studio-tts-speed-cycle')));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey<String>('studio-tts-stop')));
      await tester.pumpAndSettle();
      expect(voiceBackend.stopCalls, greaterThanOrEqualTo(1));
      expect(find.byKey(const ValueKey<String>('studio-tts-active-bar')),
          findsNothing);
    },
  );
}
