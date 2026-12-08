import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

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
import 'package:ai_teacher/widgets/lesson_rich_text.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_crash_diagnostics_kit/smart_crash_diagnostics_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_share_card/smart_share_card.dart';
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
  List<AiMessage>? lastQuizMessages;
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
    lastQuizMessages = messages;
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
    controller.add(const AiStreamEvent(
      type: AiStreamEventType.done,
      accumulatedText: 'Carbon dioxide is used because chlorophyll needs it.',
      provider: 'google',
      model: 'gemini-test',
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

/// [subject] is what the home screen passes when Chat Studio is opened from
/// a subject; without it a quiz needs a lesson or a subject pick first.
Widget _app(TeacherServices services,
    {double textScale = 1, String subject = ''}) {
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
      home: ChatStudioScreen(initialSubject: subject),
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
    var retries = 0;
    var shares = 0;
    String? sharedCaption;
    int? sharedBytes;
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
                  onRetryMissed: () => retries++,
                  onShare: () => shares++,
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

    // Q2 wrong, Q3 right → scorecard with the miss-driven retry + share.
    await tester.tap(_option(2, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('hub-quiz-next')));
    await tester.pumpAndSettle();
    await tester.tap(_option(3, 1));
    await tester.pumpAndSettle();
    expect(find.text('ফলাফল দেখো'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('hub-quiz-next')));
    await tester.pumpAndSettle();
    expect(find.text('৩-এর মধ্যে ২'), findsOneWidget);
    expect(find.text('ভুলগুলো দিয়ে নতুন quiz'), findsOneWidget);
    expect(find.text('আরেকটা টিপস দাও'), findsNothing);
    await tester
        .tap(find.byKey(const ValueKey<String>('hub-quiz-retry-missed')));
    expect(retries, 1);
    await tester.tap(find.byKey(const ValueKey<String>('hub-quiz-share')));
    await tester.pumpAndSettle();
    expect(shares, 1);

    // Share sheet: branded card preview + both exits; sender is faked so no
    // plugin is touched.
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showHubQuizShareSheet(
                ctx,
                quiz: quiz,
                isBangla: true,
                sender: (png, caption) async {
                  sharedCaption = caption;
                  sharedBytes = png.length;
                },
                capture: (_) async => Uint8List.fromList(<int>[1, 2, 3]),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(ScoreShareCard), findsOneWidget);
    expect(find.text('২/৩'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey<String>('hub-quiz-share-send')));
    await tester.pumpAndSettle();
    expect(sharedCaption, contains('২/৩'));
    expect(sharedCaption, contains('AI Teacher'));
    expect(sharedBytes, 3);
    expect(find.byType(ScoreShareCard), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ChatStudioScreen: 🎮 chip builds a quiz card and answers never call the model',
      (WidgetTester tester) async {
    final ai = _QuizTeacher();
    final services = await _services(ai);
    await tester.pumpWidget(_app(services, subject: 'Science'));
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

    // Quick replies sit under the newest reply only. Not tapped here: the
    // free tier allows 2 doubts/day and this test already spent both (quiz +
    // explanation). Routing is covered by the next test.
    expect(find.byKey(const ValueKey<String>('studio-quick-replies')),
        findsOneWidget);
    expect(find.text('আরও সহজ করো'), findsOneWidget);
    expect(find.text('🎮 Quiz খেলো'), findsOneWidget);
  });

  testWidgets(
      'quick replies under the latest reply: quiz chip → quiz card, others → chat',
      (WidgetTester tester) async {
    final ai = _QuizTeacher();
    final now = DateTime(2026, 12, 2);
    final session = HubChatSession(
      id: 's-qr',
      title: 'Quick replies',
      createdAt: now,
      updatedAt: now,
      messages: <HubChatTurn>[
        HubChatTurn(
          id: 'u1',
          role: HubTurnRole.user,
          content: 'সালোকসংশ্লেষ কী?',
          createdAt: now,
        ),
        HubChatTurn(
          id: 'a1',
          role: HubTurnRole.assistant,
          content:
              'সালোকসংশ্লেষ হলো সবুজ উদ্ভিদের আলো থেকে খাদ্য তৈরির প্রক্রিয়া।',
          createdAt: now,
          meta: const HubTurnMeta(model: 'gemini-test'),
        ),
      ],
    );
    final services = await _services(ai);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[session.toJson()]),
    });
    await tester.pumpWidget(_app(services));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('studio-quick-replies')),
        findsOneWidget);
    for (var i = 0; i < 5; i++) {
      expect(find.byKey(ValueKey<String>('studio-quick-reply-$i')),
          findsOneWidget);
    }
    expect(find.byKey(const ValueKey<String>('studio-quick-reply-5')),
        findsNothing);
    expect(find.text('আরও সহজ করো'), findsOneWidget);
    expect(find.text('উদাহরণ দাও'), findsOneWidget);
    expect(find.text('📊 ছবি দাও'), findsOneWidget);
    expect(find.text('পরীক্ষার টিপস'), findsOneWidget);

    // The quiz chip is one JSON call → a card, not a streamed reply.
    final quizChip = find.text('🎮 Quiz খেলো');
    await tester.ensureVisible(quizChip);
    await tester.pumpAndSettle();
    await tester.tap(quizChip);
    await tester.pumpAndSettle();
    expect(ai.quizCalls, 1);
    expect(ai.streamCalls, 0);
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsOneWidget);
    // Now the newest turn is the quiz card: the row stays, minus the quiz
    // chip (the card has its own buttons).
    expect(find.text('🎮 Quiz খেলো'), findsNothing);
    expect(find.text('আরও সহজ করো'), findsOneWidget);

    // A plain chip is a normal chat turn carrying its prompt.
    final simpler = find.text('আরও সহজ করো');
    await tester.ensureVisible(simpler);
    await tester.pumpAndSettle();
    await tester.tap(simpler);
    await tester.pumpAndSettle();
    expect(ai.quizCalls, 1);
    expect(ai.streamCalls, 1);
    final sent = ai.lastStreamMessages!
        .where((m) => m.role == 'user')
        .map((m) => m.content ?? '')
        .join('\n');
    expect(sent, contains('আরও সহজ করে'));
  });

  testWidgets('result card: "ভুলগুলো দিয়ে নতুন quiz" rebuilds on the misses',
      (WidgetTester tester) async {
    final ai = _QuizTeacher();
    final services = await _services(ai);
    await tester.pumpWidget(_app(services, subject: 'Science'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('studio-quiz-chip')));
    await tester.pumpAndSettle();

    // Q1 wrong (0), Q2 + Q3 right.
    for (final (q, pick) in <(int, int)>[(1, 0), (2, 2), (3, 1)]) {
      await tester.ensureVisible(_option(q, pick));
      await tester.pumpAndSettle();
      await tester.tap(_option(q, pick));
      await tester.pumpAndSettle();
      final next = find.byKey(const ValueKey<String>('hub-quiz-next'));
      await tester.ensureVisible(next);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
    }
    expect(find.text('৩-এর মধ্যে ২'), findsOneWidget);
    expect(find.text('ভুলগুলো দিয়ে নতুন quiz'), findsOneWidget);

    final retry = find.byKey(const ValueKey<String>('hub-quiz-retry-missed'));
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    await tester.tap(retry);
    await tester.pumpAndSettle();

    expect(ai.quizCalls, 2);
    expect(ai.streamCalls, 0);
    final sent = ai.lastQuizMessages!.map((m) => m.content ?? '').join('\n');
    expect(sent, contains('PREVIOUSLY GOT THESE WRONG'));
    expect(sent, contains('সাঁতারে কোন চালে'));
    expect(sent, contains('correct answer: ব্রেস্টস্ট্রোক'));
    expect(sent, isNot(contains('Which gas do plants absorb')));
    // The retry's user bubble has scrolled out of the built viewport
    // (ListView.builder), so read it back from the persisted session.
    final prefs = await SharedPreferences.getInstance();
    final stored = (jsonDecode(prefs.getString('ai_teacher_hub_sessions_v1')!)
            as List<dynamic>)
        .first as Map<String, dynamic>;
    final lastUserTurn = ((stored['messages'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .lastWhere((t) => t['role'] == 'user'))['content'] as String;
    expect(lastUserTurn, contains('quiz দাও'));
    // The old card is above the built viewport; the visible one is the new
    // quiz, back at question 1 with a fresh score of 0.
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsOneWidget);
    expect(find.text('প্রশ্ন ১/৩'), findsOneWidget);
    expect(find.text('⭐ ০'), findsOneWidget);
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

  testWidgets('the quiz prompt carries the West Bengal rule (পানি, India)',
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

    final system = ai.lastQuizMessages!.first.content!;
    // Owner lives in West Bengal: the quiz must be written in its Bangla and
    // set in India, so questions never say a bare "জল" or ask about Dhaka.
    expect(system, contains('পশ্চিমবঙ্গ'));
    expect(system, contains('পানি (আলাদা "জল" নয়)'));
    expect(system, contains('₹'));
    expect(system, contains('মাধ্যমিক'));
  });

  testWidgets(
      'prose instead of JSON degrades to a normal reply (no error bubble)',
      (WidgetTester tester) async {
    final ai = _QuizTeacher()..quizReply = 'চলো খেলি! প্রথম প্রশ্ন: ২+২ = ?';
    final services = await _services(ai);
    await tester.pumpWidget(_app(services, subject: 'Science'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('studio-quiz-chip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsNothing);
    expect(find.textContaining('প্রথম প্রশ্ন'), findsOneWidget);
    expect(find.textContaining('এখন উত্তর আনা যায়নি'), findsNothing);
  });

  testWidgets('long bubbles render in full (no "আরও পড়ো") and open the reader',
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

    // The whole answer goes straight to the renderer — no clipping, no
    // "show more" step, however long the bubble is.
    expect(find.byKey(const ValueKey<String>('studio-collapsible-long')),
        findsNothing);
    expect(
        find.byKey(const ValueKey<String>('studio-show-more')), findsNothing);
    final rendered = tester
        .widgetList<LessonRichText>(find.byType(LessonRichText))
        .map((w) => w.text)
        .toList();
    expect(
        rendered.any((t) =>
            t.contains('Exam tip: always write "chlorophyll" and "sunlight"')),
        isTrue,
        reason: 'the last line of a long answer must be rendered');
    expect(tester.takeException(), isNull);

    // The reader sits in the answer's ⋯ menu.
    final menu = find.byKey(const ValueKey<String>('studio-turn-menu-long'));
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    final expand = find.byKey(const ValueKey<String>('studio-expand-long'));
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('studio-reader-close')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('studio-reader-close')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'bare quiz in a subject-less chat: Madam asks which subject first (no AI call), a chip starts the quiz',
      (WidgetTester tester) async {
    final ai = _QuizTeacher();
    final services = await _services(ai);
    await tester.pumpWidget(_app(services));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('studio-quiz-chip')));
    await tester.pumpAndSettle();

    expect(ai.quizCalls, 0, reason: 'asking is local — no credit, no model');
    expect(ai.streamCalls, 0);
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsNothing);
    expect(find.textContaining('কোন বিষয়ে খেলবে?'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('studio-quick-replies')),
        findsOneWidget);
    // No profile yet → the catalog's common subjects, in Bangla.
    expect(find.text('ইংরেজি'), findsOneWidget);
    expect(find.text('বিজ্ঞান'), findsOneWidget);
    expect(find.text('🎮 Quiz খেলো'), findsNothing,
        reason: 'the subject chips replace the default follow-ups');

    final science = find.text('বিজ্ঞান');
    await tester.ensureVisible(science);
    await tester.pumpAndSettle();
    await tester.tap(science);
    await tester.pumpAndSettle();

    expect(ai.quizCalls, 1);
    expect(ai.streamCalls, 0);
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsOneWidget);
    // The chip sent a normal quiz request for that subject (the student's
    // bubble is Markdown, so check the wire instead of the screen).
    final system =
        ai.lastQuizMessages!.firstWhere((m) => m.role == 'system').content!;
    expect(system, contains('subject: Science'));
    expect(system, contains('বিজ্ঞান'));
    final user =
        ai.lastQuizMessages!.firstWhere((m) => m.role == 'user').content!;
    expect(user, contains('TOPIC: বিজ্ঞান'));
    expect(user, isNot(contains('LESSON DATA')));
  });

  testWidgets(
      'quiz after an explanation is set on that explanation and the result is auto-remembered',
      (WidgetTester tester) async {
    final ai = _QuizTeacher();
    final now = DateTime(2026, 12, 2);
    final session = HubChatSession(
      id: 's-taught',
      title: 'Taught',
      createdAt: now,
      updatedAt: now,
      messages: <HubChatTurn>[
        HubChatTurn(
          id: 'u1',
          role: HubTurnRole.user,
          content: 'সালোকসংশ্লেষ কী?',
          createdAt: now,
        ),
        HubChatTurn(
          id: 'a1',
          role: HubTurnRole.assistant,
          content:
              'সালোকসংশ্লেষে ক্লোরোফিল সূর্যালোক শোষণ করে, পানি ও কার্বন ডাই-অক্সাইড '
              'থেকে গ্লুকোজ তৈরি করে এবং অক্সিজেন ছাড়ে।',
          createdAt: now,
          meta: const HubTurnMeta(model: 'gemini-test'),
        ),
      ],
    );
    final services = await _services(ai);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[session.toJson()]),
    });
    await tester.pumpWidget(_app(services));
    await tester.pumpAndSettle();

    final quizChip = find.text('🎮 Quiz খেলো');
    await tester.ensureVisible(quizChip);
    await tester.pumpAndSettle();
    await tester.tap(quizChip);
    await tester.pumpAndSettle();

    expect(ai.quizCalls, 1);
    final system =
        ai.lastQuizMessages!.firstWhere((m) => m.role == 'system').content!;
    expect(system, contains('your own explanation from this chat'));
    final user =
        ai.lastQuizMessages!.firstWhere((m) => m.role == 'user').content!;
    expect(user, contains('LESSON DATA'));
    expect(user, contains('Student asked: সালোকসংশ্লেষ কী?'));
    expect(user, contains('ক্লোরোফিল সূর্যালোক শোষণ করে'));
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsOneWidget);

    // Finish the quiz (all correct) → the scorecard is the "played" moment.
    for (var q = 1; q <= 3; q++) {
      final correct = <int>[1, 2, 1][q - 1];
      await tester.ensureVisible(_option(q, correct));
      await tester.pumpAndSettle();
      await tester.tap(_option(q, correct));
      await tester.pumpAndSettle();
      final next = find.byKey(const ValueKey<String>('hub-quiz-next'));
      await tester.ensureVisible(next);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
    }
    expect(find.text('৩-এর মধ্যে ৩'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('ai_teacher_hub_memories_v1');
    expect(raw, isNotNull);
    final items =
        (jsonDecode(raw!) as List).cast<Map<String, dynamic>>().toList();
    final logged = items
        .where((m) => m['auto'] == true)
        .map((m) => '${m['content']}')
        .toList();
    expect(
        logged.any((c) =>
            c.contains('Quiz') &&
            c.contains('সালোকসংশ্লেষ কী?') &&
            c.contains('score 3/3')),
        isTrue,
        reason: 'played quiz with its score should be logged: $logged');
  });

  testWidgets('narrow 320px viewport with 1.3× Bangla text never overflows',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final ai = _QuizTeacher();
    final services = await _services(ai);
    await tester.pumpWidget(_app(services, textScale: 1.3, subject: 'Science'));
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
