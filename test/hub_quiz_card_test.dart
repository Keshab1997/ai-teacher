import 'dart:async';
import 'dart:convert';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/chat_studio/hub_quiz_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:ai_teacher/widgets/hub_quiz_card.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_crash_diagnostics_kit/smart_crash_diagnostics_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

const String kQuizJson = '{"questions":['
    '{"id":1,"prompt":"সাঁতারে কোন চালে হাত ও পা একসাথে নড়ে?","options":["ক্রল","ব্রেস্টস্ট্রোক","বাটারফ্লাই","ফ্রিস্টাইল"],"correct_index":1,"explanation":"ব্রেস্টস্ট্রোকে হাত-পা মিলিয়ে চলে।"},'
    '{"id":2,"prompt":"Which gas do plants absorb?","options":["Oxygen","Nitrogen","Carbon dioxide","Hydrogen"],"correct_index":2,"explanation":"Photosynthesis takes in CO2."},'
    '{"id":3,"prompt":"ভারতের রাজধানী কোথায়?","options":["কলকাতা","দিল্লি","মুম্বাই","চেন্নাই"],"correct_index":1,"explanation":"দিল্লি ভারতের রাজধানী।"}'
    ']}';

const String kLongAnswer =
    'Sure! Here is the detailed explanation you asked for.\n\n'
    '1. Photosynthesis is the process by which green plants make their own food.\n'
    '2. Chlorophyll in the chloroplasts absorbs light energy from the sun.\n'
    '3. Water from the soil and carbon dioxide from the air combine to make glucose.\n'
    '4. Oxygen is released as a by-product through the stomata.\n'
    '5. The whole process needs light, so it happens mainly in the daytime.\n\n'
    'Remember the word equation: carbon dioxide + water → glucose + oxygen.\n'
    'Exam tip: always write "chlorophyll" and "sunlight" when asked what is needed.';

/// Quiz replies are non-streaming JSON; the "explain my misses" follow-up is
/// a normal streaming chat turn. Both are recorded so the test can prove
/// answering never reaches the model.
class _QuizTeacher extends AiTeacherService {
  int quizCalls = 0;
  int streamCalls = 0;
  List<AiMessage>? lastStreamMessages;
  String quizReply = kQuizJson;

  @override
  bool get isConfigured => true;

  @override
  Future<AiChatResponse> completeStudioMessages({
    required List<AiMessage> messages,
    String action = 'doubt',
    bool ecoMode = true,
    AiModelTier modelTier = AiModelTier.fast,
  }) async {
    quizCalls++;
    return AiChatResponse(
      text: quizReply,
      model: 'gemini-test',
      provider: 'google',
      keyName: '',
      finishReason: 'stop',
      usage: const AiUsage(
          promptTokens: 20, completionTokens: 160, totalTokens: 180),
      latencyMs: 900,
      attempts: 1,
    );
  }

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
    streamCalls++;
    lastStreamMessages = messages;
    final controller = StreamController<AiStreamEvent>();
    controller.add(const AiStreamEvent(
      type: AiStreamEventType.delta,
      delta: 'Carbon dioxide is used because',
      accumulatedText: 'Carbon dioxide is used because',
    ));
    unawaited(controller.close());
    return controller.stream;
  }
}

Future<TeacherServices> _services(_QuizTeacher ai) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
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
  final entitlement = await EntitlementService.init(
    prefs: prefs,
    billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
  );
  return TeacherServices(
    preferences: AppPreferences.inMemory(isBangla: true),
    entitlement: entitlement,
    ai: ai,
    scans: ScanStore(prefs: prefs),
    pdf: PdfImportService(),
    voice: await SmartVoiceController.init(prefs: prefs),
    admin: await AdminService.init(prefs: prefs),
    remoteConfig: await RemoteConfigService.init(prefs: prefs),
    pulseController: pulse,
    reviewController: review,
    diagnosticsController: await CrashDiagnosticsController.init(
      appName: 'AI Teacher',
      installErrorHooks: false,
    ),
    onboardingController: OnboardingController(),
    legalController: await LegalConsentController.create(),
  );
}

Widget _app(TeacherServices services, {double textScale = 1}) {
  return TeacherScope(
    services: services,
    child: MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: const ChatStudioScreen(),
    ),
  );
}

Finder _option(int q, int i) =>
    find.byKey(ValueKey<String>('quiz-option-$q-$i'));

void main() {
  testWidgets('HubQuizCard: tap grades locally, reveals, advances, finishes',
      (WidgetTester tester) async {
    var quiz = HubQuizState.parseAiResponse(kQuizJson, topic: 'সাঁতার');
    int? answered;
    var nexts = 0;
    var restarts = 0;
    var explains = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return SingleChildScrollView(
                child: HubQuizCard(
                  quiz: quiz,
                  isBangla: true,
                  onAnswer: (i) {
                    answered = i;
                    setState(() => quiz = quiz.answer(i));
                  },
                  onNext: () {
                    nexts++;
                    setState(() => quiz = quiz.next());
                  },
                  onRestart: () => restarts++,
                  onExplainMissed: () => explains++,
                ),
              );
            },
          ),
        ),
      ),
    );

    expect(find.text('প্রশ্ন ১/৩'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('hub-quiz-progress')),
        findsOneWidget);
    for (var i = 0; i < 4; i++) {
      expect(_option(1, i), findsOneWidget);
    }
    // Explanation is hidden before answering.
    expect(find.textContaining('ব্রেস্টস্ট্রোকে হাত-পা'), findsNothing);
    expect(find.byKey(const ValueKey<String>('hub-quiz-next')), findsNothing);

    await tester.tap(_option(1, 1));
    await tester.pumpAndSettle();
    expect(answered, 1);
    expect(find.byKey(const ValueKey<String>('hub-quiz-feedback')),
        findsOneWidget);
    expect(find.text('✅ বাহ! সঠিক উত্তর।'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('hub-quiz-next')));
    await tester.pumpAndSettle();
    expect(nexts, 1);
    expect(find.text('প্রশ্ন ২/৩'), findsOneWidget);
  });

  testWidgets(
      'ChatStudioScreen: 🎮 chip builds a quiz card and answers never call the model',
      (WidgetTester tester) async {
    final ai = _QuizTeacher();
    final services = await _services(ai);
    await tester.pumpWidget(_app(services));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('studio-quiz-chip')));
    await tester.pumpAndSettle();

    expect(ai.quizCalls, 1);
    expect(ai.streamCalls, 0);
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsOneWidget);
    expect(find.textContaining('চলো খেলি!'), findsOneWidget);
    expect(find.text('প্রশ্ন ১/৩'), findsOneWidget);

    // Q1: wrong on purpose (correct is 2 → ব্রেস্টস্ট্রোক).
    await tester.ensureVisible(_option(1, 0));
    await tester.pumpAndSettle();
    await tester.tap(_option(1, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('সঠিক উত্তর ২ নম্বর'), findsOneWidget);
    expect(ai.quizCalls, 1);
    expect(ai.streamCalls, 0);
    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('hub-quiz-next')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('hub-quiz-next')));
    await tester.pumpAndSettle();

    // Q2 correct, Q3 correct.
    await tester.ensureVisible(_option(2, 2));
    await tester.pumpAndSettle();
    await tester.tap(_option(2, 2));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('hub-quiz-next')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('hub-quiz-next')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_option(3, 1));
    await tester.pumpAndSettle();
    await tester.tap(_option(3, 1));
    await tester.pumpAndSettle();
    expect(find.text('ফলাফল দেখো'), findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('hub-quiz-next')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('hub-quiz-next')));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey<String>('hub-quiz-result')), findsOneWidget);
    expect(find.text('৩-এর মধ্যে ২'), findsOneWidget);
    expect(ai.quizCalls, 1, reason: 'grading is local');
    expect(ai.streamCalls, 0);

    // The quiz survived persistence with its answers.
    final raw = await SharedPreferences.getInstance();
    final sessions = jsonDecode(
      raw.getString('ai_teacher_hub_sessions_v1')!,
    ) as List<dynamic>;
    final turns =
        (sessions.first as Map<String, dynamic>)['messages'] as List<dynamic>;
    final quizTurn =
        turns.cast<Map<String, dynamic>>().firstWhere((t) => t['quiz'] != null);
    expect((quizTurn['quiz'] as Map<String, dynamic>)['answers'],
        <String, dynamic>{'1': 0, '2': 2, '3': 1});
    expect(quizTurn['api_text'], contains('ইন্টারঅ্যাক্টিভ কুইজ'));
    expect(quizTurn['api_text'], contains('স্কোর ২/৩'));

    // "Explain what I missed" is ONE normal chat turn, grounded on the miss.
    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('hub-quiz-explain')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('hub-quiz-explain')));
    await tester.pumpAndSettle();
    expect(ai.streamCalls, 1);
    expect(ai.quizCalls, 1);
    final sent = ai.lastStreamMessages!
        .where((m) => m.role == 'user')
        .map((m) => m.content ?? '')
        .join('\n');
    expect(sent, contains('সাঁতারে কোন চালে'));
    expect(sent, contains('আমি বেছেছি: ক্রল'));
    expect(sent, contains('সঠিক: ব্রেস্টস্ট্রোক'));
    expect(sent, isNot(contains('Which gas')));
    expect(
        find.textContaining('Carbon dioxide is used because'), findsOneWidget);
  });

  testWidgets('typing "গেম খেলি" routes to a quiz; a plain doubt does not',
      (WidgetTester tester) async {
    final ai = _QuizTeacher();
    final services = await _services(ai);
    await tester.pumpWidget(_app(services));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('studio-composer-input')),
      'সাঁতার নিয়ে গেম খেলি',
    );
    await tester.tap(find.byKey(const ValueKey<String>('studio-send-btn')));
    await tester.pumpAndSettle();
    expect(ai.quizCalls, 1);
    expect(ai.streamCalls, 0);
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('studio-composer-input')),
      'ওহমের সূত্র বুঝিয়ে দাও',
    );
    await tester.tap(find.byKey(const ValueKey<String>('studio-send-btn')));
    await tester.pumpAndSettle();
    expect(ai.quizCalls, 1);
    expect(ai.streamCalls, 1);
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsOneWidget);
  });

  testWidgets(
      'prose instead of JSON degrades to a normal reply (no error bubble)',
      (WidgetTester tester) async {
    final ai = _QuizTeacher()..quizReply = 'চলো খেলি! প্রথম প্রশ্ন: ২+২ = ?';
    final services = await _services(ai);
    await tester.pumpWidget(_app(services));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('studio-quiz-chip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsNothing);
    expect(find.textContaining('প্রথম প্রশ্ন'), findsOneWidget);
    expect(find.textContaining('এখন উত্তর আনা যায়নি'), findsNothing);
  });

  testWidgets('long bubbles collapse, expand, and open the full reader',
      (WidgetTester tester) async {
    final ai = _QuizTeacher();
    final longTurn = HubChatTurn(
      id: 'long',
      role: HubTurnRole.assistant,
      content: kLongAnswer,
      createdAt: DateTime(2026, 12, 2),
    );
    final session = HubChatSession(
      id: 's-long',
      title: 'Long',
      createdAt: DateTime(2026, 12, 2),
      updatedAt: DateTime(2026, 12, 2),
      messages: <HubChatTurn>[
        HubChatTurn(
          id: 'q',
          role: HubTurnRole.user,
          content: 'সালোকসংশ্লেষ বুঝিয়ে দাও',
          createdAt: DateTime(2026, 12, 2),
        ),
        longTurn,
      ],
    );
    final services = await _services(ai);
    // Seed after _services(): it resets the mock store for its own prefs.
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[session.toJson()]),
    });
    await tester.pumpWidget(_app(services));
    await tester.pumpAndSettle();

    final collapsible =
        find.byKey(const ValueKey<String>('studio-collapsible-long'));
    expect(collapsible, findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('studio-show-more')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('studio-show-more')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey<String>('studio-show-more')), findsNothing);

    final expand = find.byKey(const ValueKey<String>('studio-expand-long'));
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('studio-reader-close')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('studio-reader-close')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow 320px viewport with 1.3× Bangla text never overflows',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final ai = _QuizTeacher();
    final services = await _services(ai);
    await tester.pumpWidget(_app(services, textScale: 1.3));
    await tester.pumpAndSettle();
    final chip = find.byKey(const ValueKey<String>('studio-quiz-chip'));
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_option(1, 1));
    await tester.pumpAndSettle();
    await tester.tap(_option(1, 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('hub-quiz-feedback')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    final next = find.byKey(const ValueKey<String>('hub-quiz-next'));
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_option(2, 2));
    await tester.pumpAndSettle();
    await tester.tap(_option(2, 2));
    await tester.pumpAndSettle();
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_option(3, 1));
    await tester.pumpAndSettle();
    await tester.tap(_option(3, 1));
    await tester.pumpAndSettle();
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('৩-এর মধ্যে ৩'), findsOneWidget);
    expect(find.text('আরেকটা টিপস দাও'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
