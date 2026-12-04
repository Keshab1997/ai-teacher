// The Chat Studio redesign: a student-facing screen instead of a developer
// console — one slim context bar, no telemetry on the tiles, a single row of
// follow-ups, a "+" for everything that is not typing — plus the "smart"
// parts: a personalised empty state and Madam's welcome-back revision prompt.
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
import 'package:ai_teacher/services/student_profile_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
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

const String _kQuizJson =
    '{"questions":[{"id":1,"prompt":"সালোকসংশ্লেষ কোথায় হয়?","options":["মাইটোকন্ড্রিয়া","ক্লোরোপ্লাস্ট","নিউক্লিয়াস","রাইবোসোম"],"correct_index":1,"explanation":"ক্লোরোপ্লাস্ট।"},'
    '{"id":2,"prompt":"Which gas do plants absorb?","options":["Oxygen","Nitrogen","Carbon dioxide","Hydrogen"],"correct_index":2,"explanation":"CO2."}]}';

/// Records every model call; a stream can be held open so the test can look
/// at the "typing" state before the first word arrives.
class _Teacher extends AiTeacherService {
  int quizCalls = 0;
  int streamCalls = 0;
  final Completer<void> release = Completer<void>();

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
    // ignore: prefer_const_constructors
    final response = AiChatResponse(
      text: _kQuizJson,
      model: 'gemini-test',
      provider: 'google',
      keyName: '',
      finishReason: 'stop',
      // A new object every call: the test asserts on this response's text.
      // ignore: prefer_const_constructors
      usage: AiUsage(promptTokens: 20, completionTokens: 160, totalTokens: 180),
      latencyMs: 900,
      attempts: 1,
    );
    return response;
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
    final controller = StreamController<AiStreamEvent>();
    unawaited(() async {
      await release.future;
      controller.add(const AiStreamEvent(
        type: AiStreamEventType.delta,
        delta: 'সালোকসংশ্লেষ হলো ',
        accumulatedText: 'সালোকসংশ্লেষ হলো ',
      ));
      controller.add(const AiStreamEvent(
        type: AiStreamEventType.done,
        accumulatedText:
            'সালোকসংশ্লেষ হলো সবুজ উদ্ভিদের আলো থেকে খাদ্য তৈরির প্রক্রিয়া।',
        provider: 'google',
        model: 'gemini-test',
      ));
      await controller.close();
    }());
    return controller.stream;
  }
}

Future<TeacherServices> _services(_Teacher ai) async {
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

Future<void> _pump(
  WidgetTester tester,
  _Teacher ai, {
  Map<String, Object> seed = const <String, Object>{},
  double textScale = 1,
  Size viewport = const Size(390, 844),
  void Function(TeacherServices services)? tune,
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final services = await _services(ai);
  tune?.call(services);
  // Seed after _services(): it resets the mock store for its own prefs.
  SharedPreferences.setMockInitialValues(seed);
  await tester.pumpWidget(_app(services, textScale: textScale));
  await tester.pumpAndSettle();
}

HubChatSession _explainedSession(DateTime at, {String id = 's-old'}) {
  return HubChatSession(
    id: id,
    title: 'সালোকসংশ্লেষ',
    subject: 'Life Science',
    createdAt: at,
    updatedAt: at,
    messages: <HubChatTurn>[
      HubChatTurn(
        id: 'u-$id',
        role: HubTurnRole.user,
        content: 'সালোকসংশ্লেষ কী?',
        createdAt: at,
      ),
      HubChatTurn(
        id: 'a-$id',
        role: HubTurnRole.assistant,
        content:
            'সালোকসংশ্লেষ হলো সবুজ উদ্ভিদের আলোর উপস্থিতিতে নিজেদের খাদ্য তৈরি করার প্রক্রিয়া। এতে ক্লোরোফিল সূর্যালোক শোষণ করে এবং অক্সিজেন বের হয়।',
        createdAt: at.add(const Duration(minutes: 1)),
        meta: const HubTurnMeta(
          model: 'gemini-3-flash-preview',
          ttftMs: 812,
          promptTokens: 120,
          completionTokens: 340,
        ),
      ),
    ],
  );
}

HubChatSession _quizSession(DateTime at) {
  var quiz = HubQuizState.parseAiResponse(_kQuizJson,
      topic: 'সালোকসংশ্লেষ', subject: 'Life Science');
  quiz = quiz.answer(0).next().answer(2).next();
  return HubChatSession(
    id: 's-quiz',
    title: 'কুইজ',
    subject: 'Life Science',
    createdAt: at,
    updatedAt: at,
    messages: <HubChatTurn>[
      HubChatTurn(
        id: 'uq',
        role: HubTurnRole.user,
        content: 'সালোকসংশ্লেষ নিয়ে গেম খেলি',
        createdAt: at,
      ),
      HubChatTurn(
        id: 'aq',
        role: HubTurnRole.assistant,
        content: 'চলো খেলি!',
        apiText: quiz.apiSummary(bn: true),
        createdAt: at.add(const Duration(minutes: 1)),
        quiz: quiz,
      ),
    ],
  );
}

Finder _keyPrefix(String prefix) => find.byWidgetPredicate((w) =>
    w.key is ValueKey<String> &&
    (w.key as ValueKey<String>).value.startsWith(prefix));

void main() {
  testWidgets('header and context bar speak student, not stack',
      (tester) async {
    final ai = _Teacher();
    await _pump(tester, ai);
    await tester.tap(find.byKey(const ValueKey<String>('studio-new-chat-btn')));
    await tester.pumpAndSettle();

    expect(find.text('দীপা ম্যাডাম'), findsOneWidget);
    expect(find.textContaining('তোমার পড়ার সঙ্গী · অনলাইন'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('studio-subject-chip')),
        findsOneWidget);
    expect(find.text('বিষয় বাছো'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('studio-open-vault-chip')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('studio-quiz-chip')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('studio-options-btn')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('studio-plus-btn')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('studio-mic-btn')), findsOneWidget);
    // The developer strip is gone from the surface.
    expect(find.textContaining('SSE'), findsNothing);
    expect(find.textContaining('Ctx '), findsNothing);
    expect(find.textContaining('RAG'), findsNothing);
    expect(find.textContaining('Eco'), findsNothing);
    expect(find.textContaining('vision tokens'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('picking a subject sets the context and the header follows',
      (tester) async {
    final ai = _Teacher();
    await _pump(tester, ai, seed: <String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[
        _explainedSession(DateTime.now()).toJson(),
      ]),
    });
    expect(find.textContaining('· অনলাইন'), findsOneWidget);
    final first = _keyPrefix('studio-subject-pick-');
    await tester.tap(find.byKey(const ValueKey<String>('studio-subject-chip')));
    await tester.pumpAndSettle();
    expect(find.text('কোন বিষয় নিয়ে কথা বলব?'), findsOneWidget);
    await tester.tap(first.first);
    await tester.pumpAndSettle();
    expect(find.text('কোন বিষয় নিয়ে কথা বলব?'), findsNothing);
    final chip = tester.widget<Text>(find.descendant(
        of: find.byKey(const ValueKey<String>('studio-subject-chip')),
        matching: find.byType(Text)));
    expect(chip.data, isNot('বিষয় বাছো'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'an answer shows one action and a menu; telemetry is a dialog away',
      (tester) async {
    final ai = _Teacher();
    await _pump(tester, ai, seed: <String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[
        _explainedSession(DateTime.now()).toJson(),
      ]),
    });
    expect(find.text('আজ'), findsOneWidget, reason: 'a day marker for today');
    expect(find.textContaining('TTFT'), findsNothing);
    expect(find.textContaining('tok'), findsNothing);
    expect(find.textContaining('gemini-3'), findsNothing);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    expect(find.byIcon(Icons.copy_rounded), findsNothing);
    expect(find.byIcon(Icons.refresh_rounded), findsNothing);

    await tester
        .tap(find.byKey(const ValueKey<String>('studio-turn-menu-a-s-old')));
    await tester.pumpAndSettle();
    expect(find.text('কপি করো'), findsOneWidget);
    expect(find.text('আবার তৈরি করো'), findsOneWidget);
    expect(find.text('মেমরিতে রাখো'), findsOneWidget);
    await tester.tap(find.text('টেকনিক্যাল তথ্য'));
    await tester.pumpAndSettle();
    expect(find.text('উত্তরের তথ্য'), findsOneWidget);
    expect(find.text('gemini-3-flash-preview'), findsOneWidget);
    expect(find.text('812 ms'), findsOneWidget);
    await tester.tap(find.text('ঠিক আছে'));
    await tester.pumpAndSettle();
    expect(find.text('উত্তরের তথ্য'), findsNothing);

    // The settings sheet carries Eco and the transcript export.
    await tester.tap(find.byKey(const ValueKey<String>('studio-options-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('studio-eco-toggle')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('studio-export-btn')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the "+" sheet holds photo, vault, presets and the language',
      (tester) async {
    final ai = _Teacher();
    await _pump(tester, ai);
    await tester.tap(find.byKey(const ValueKey<String>('studio-plus-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('studio-attach-image-chip')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('studio-open-vault-item')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('studio-language-toggle')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('studio-attach-image-chip')),
        findsOneWidget);
    Navigator.of(tester.element(find.text('ছবি যুক্ত করো'))).pop();
    await tester.pumpAndSettle();
    expect(ai.streamCalls, 0);
    expect(ai.quizCalls, 0);
  });

  testWidgets('after a quiz the follow-ups point forward, in one scrolling row',
      (tester) async {
    final ai = _Teacher();
    await _pump(tester, ai, seed: <String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[
        _quizSession(DateTime.now()).toJson(),
      ]),
    });
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsOneWidget);
    expect(find.text('আরও সহজ করো'), findsOneWidget);
    expect(find.text('উদাহরণ দাও'), findsOneWidget);
    expect(find.text('পরের টপিক'), findsOneWidget);
    expect(find.text('পরীক্ষার টিপস'), findsNothing);
    expect(find.text('🎮 Quiz খেলো'), findsNothing);
    final row = tester.widget<ListView>(find.descendant(
        of: find.byKey(const ValueKey<String>('studio-quick-replies')),
        matching: find.byType(ListView)));
    expect(row.scrollDirection, Axis.horizontal);
    expect(tester.takeException(), isNull);
  });

  testWidgets('before the first word arrives Madam shows typing dots',
      (tester) async {
    final ai = _Teacher();
    await _pump(tester, ai);
    await tester.enterText(
        find.byKey(const ValueKey<String>('studio-composer-input')),
        'সালোকসংশ্লেষ কী?');
    await tester.tap(find.byKey(const ValueKey<String>('studio-send-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('দীপা ম্যাডাম লিখছেন…'), findsOneWidget);
    expect(find.textContaining('· লিখছেন…'), findsOneWidget,
        reason: 'the header status follows too');
    expect(
        find.byKey(const ValueKey<String>('studio-stop-btn')), findsOneWidget);
    ai.release.complete();
    await tester.pumpAndSettle();
    expect(find.text('দীপা ম্যাডাম লিখছেন…'), findsNothing);
    expect(find.textContaining('সবুজ উদ্ভিদের'), findsOneWidget);
    expect(ai.streamCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'a new chat after a gap opens with a local revision prompt (no model)',
      (tester) async {
    final ai = _Teacher();
    final threeDaysAgo = DateTime.now().subtract(const Duration(days: 3));
    await _pump(tester, ai, seed: <String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[
        _explainedSession(threeDaysAgo).toJson(),
      ]),
    });
    // Opening the screen keeps the old lesson where it was; only a new chat
    // gets the welcome-back.
    expect(find.textContaining('আবার স্বাগতম'), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('studio-new-chat-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('আবার স্বাগতম'), findsOneWidget);
    expect(find.textContaining('৩ দিন আগে'), findsOneWidget);
    expect(find.text('“সালোকসংশ্লেষ কী?” নিয়ে quiz খেলি'), findsOneWidget);
    // Follow-ups are one scrolling row; the second chip may sit past the edge.
    final repliesScroll = find.descendant(
        of: find.byKey(const ValueKey<String>('studio-quick-replies')),
        matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(find.text('আবার বুঝিয়ে দাও'), 120,
        scrollable: repliesScroll);
    await tester.pumpAndSettle();
    expect(find.text('আবার বুঝিয়ে দাও'), findsOneWidget);
    expect(ai.streamCalls, 0);
    expect(ai.quizCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'a new chat the same day stays quiet; the empty state is personal',
      (tester) async {
    final ai = _Teacher();
    await _pump(
      tester,
      ai,
      seed: <String, Object>{
        'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[
          _explainedSession(DateTime.now(), id: 's-today').toJson(),
        ]),
      },
      tune: (services) {
        services.studentProfile.profile = const StudentProfile(
          name: 'Riya',
          classLevel: '৮',
          board: 'NCTB',
          subjects: <String>['Life Science', 'Physical Science'],
        );
      },
    );
    await tester.tap(find.byKey(const ValueKey<String>('studio-new-chat-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('আবার স্বাগতম'), findsNothing);
    expect(find.byKey(const ValueKey<String>('studio-resume-card')),
        findsOneWidget);
    expect(find.textContaining('শেষবার পড়েছিলে · আজ'), findsOneWidget);
    expect(
        find.byKey(
            const ValueKey<String>('studio-subject-starter-Life Science')),
        findsOneWidget);
    expect(
        find.byKey(
            const ValueKey<String>('studio-subject-starter-Physical Science')),
        findsOneWidget);
    expect(find.text('জীবনবিজ্ঞান পড়ো'), findsOneWidget);
    expect(find.text('বিজ্ঞান তুলনা ছক'), findsOneWidget,
        reason: 'the generic ideas stay below');
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow 320px with 1.3× Bangla text: the empty state fits',
      (tester) async {
    final ai = _Teacher();
    await _pump(tester, ai, viewport: const Size(320, 720), textScale: 1.3);
    expect(find.text('বিজ্ঞান তুলনা ছক'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('studio-options-btn')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow 320px with 1.3× Bangla text: a quiz turn fits',
      (tester) async {
    final ai = _Teacher();
    await _pump(
      tester,
      ai,
      viewport: const Size(320, 720),
      textScale: 1.3,
      seed: <String, Object>{
        'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[
          _quizSession(DateTime.now()).toJson(),
        ]),
      },
    );
    // The card sits below the fold on a small phone: scroll the timeline
    // (the first downward scrollable; the composer's multi-line TextField
    // holds the other one) until it is built, then check everything fits.
    final timeline = find
        .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down)
        .first;
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('hub-quiz-card')), 150,
        scrollable: timeline);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('hub-quiz-card')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('studio-quick-replies')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('studio-plus-btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
