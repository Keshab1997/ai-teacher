import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:ai_teacher/chat_studio/hub_chat_engine.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/main.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/server_ai_transport.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_crash_diagnostics_kit/smart_crash_diagnostics_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

SupabaseSessionService _makeFakeSession() => SupabaseSessionService(
      supabaseUrl: 'https://test.supabase.co',
      anonKey: 'anon-key',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode(<String, dynamic>{
            'access_token': 'jwt-token',
            'refresh_token': 'refresh-token',
            'expires_in': 3600,
            'user': <String, dynamic>{'id': 'user-123', 'is_anonymous': true},
          }),
          200,
        ),
      ),
    );

class _SseHttpClient extends http.BaseClient {
  _SseHttpClient(this._responder);
  final Future<http.StreamedResponse> Function(http.BaseRequest) _responder;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _responder(request);
}

class _ControllableStreamingTeacher extends AiTeacherService {
  StreamController<AiStreamEvent>? activeController;
  final List<bool> ecoCalls = <bool>[];
  final List<AiModelTier> tierCalls = <AiModelTier>[];
  final List<List<AiMessage>> studioMessagesLog = <List<AiMessage>>[];

  @override
  bool get isConfigured => true;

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
    ecoCalls.add(ecoMode);
    tierCalls.add(modelTier);
    studioMessagesLog.add(messages);
    final controller = StreamController<AiStreamEvent>();
    activeController = controller;
    return controller.stream;
  }

  @override
  Stream<AiStreamEvent> streamChatAboutPage({
    required String prompt,
    required List<AiChatMessage> history,
    required String subject,
    required String language,
    String? studentContext,
    String? studySessionId,
    String? pageText,
    Uint8List? imageBytes,
    bool ecoMode = false,
    bool autoTrimHistory = true,
    AiModelTier modelTier = AiModelTier.balanced,
  }) {
    ecoCalls.add(ecoMode);
    tierCalls.add(modelTier);
    final controller = StreamController<AiStreamEvent>();
    activeController = controller;
    return controller.stream;
  }

  @override
  Future<AiChatResponse> completeStudioMessages({
    required List<AiMessage> messages,
    String action = 'doubt',
    bool ecoMode = true,
    AiModelTier modelTier = AiModelTier.fast,
  }) async {
    return const AiChatResponse(
      text:
          '• Photosynthesis uses chlorophyll and light.\n• Oxygen is released.',
      model: 'gemini-2.5-flash',
      provider: 'google',
      keyName: '',
      finishReason: 'stop',
      usage: AiUsage(promptTokens: 20, completionTokens: 16, totalTokens: 36),
      latencyMs: 42,
      attempts: 1,
    );
  }
}

Future<TeacherServices> _makeStudioServices(
    _ControllableStreamingTeacher ai) async {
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
    preferences: AppPreferences.inMemory(isBangla: false),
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

void main() {
  test('ServerAiTransport.stream parses SSE meta/delta/done events cleanly',
      () async {
    String? sentBody;
    final ssePayload = <String>[
      'data: {"type":"meta","provider":"google","model":"gemini-2.5-flash","attempts":1}\n\n',
      'data: {"type":"delta","delta":"Ohm\'s Law: "}\n\n',
      'data: {"type":"delta","delta":"V = IR"}\n\n',
      'data: {"type":"done","text":"Ohm\'s Law: V = IR","provider":"google","model":"gemini-2.5-flash","latency_ms":95,"usage":{"prompt_tokens":18,"completion_tokens":7,"total_tokens":25}}\n\n',
      'data: [DONE]\n\n',
    ].join();

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final session = _makeFakeSession();
    addTearDown(session.dispose);
    final transport = ServerAiTransport(
      session: session,
      client: _SseHttpClient((req) async {
        if (req is http.Request) sentBody = req.body;
        return http.StreamedResponse(
          Stream<List<int>>.fromIterable(<List<int>>[utf8.encode(ssePayload)]),
          200,
          headers: const <String, String>{
            'content-type': 'text/event-stream; charset=utf-8',
          },
        );
      }),
    );

    final events = await transport.stream(
      messages: const <AiMessage>[AiMessage.user('State Ohm Law')],
      action: 'doubt',
      eco: true,
      compactHistory: true,
      hedged: true,
      tier: AiModelTier.fast,
    ).toList();

    expect(sentBody, isNotNull);
    final decoded = jsonDecode(sentBody!) as Map<String, dynamic>;
    expect(decoded['stream'], isTrue);
    expect(decoded['eco'], isTrue);
    expect(decoded['compact_history'], isTrue);
    expect(decoded['hedged'], isTrue);
    expect(decoded['tier'], 'fast');

    expect(events.first.isMeta, isTrue);
    expect(events.where((e) => e.isDelta).length, 2);
    expect(events.last.isDone, isTrue);
    expect(events.last.response?.text, "Ohm's Law: V = IR");
  });

  test(
    'HubChatEngine Unicode BM25 RAG focuses relevant Bengali & English pages and compacts older assistant replies',
    () {
      final pages = buildHubDocPagesFromRaw(
        sourceName: 'ভৌত বিজ্ঞান',
        rawPages: const <String>[
          'অধ্যায় ১: পরিমাপ ও একক। দৈর্ঘ্যের একক মিটার এবং ভরের একক কিলোগ্রাম।',
          'অধ্যায় ২: বল ও গতি। নিউটনের প্রথম সূত্র থেকে জাড্যের ধারণা পাওয়া যায়।',
          'অধ্যায় ৩: তড়িৎ প্রবাহ ও ওহমের সূত্র। স্থির উষ্ণতায় পরিবাহীর প্রান্তীয় বিভবপ্রভেদ তড়িৎপ্রবাহমাত্রার সমানুপাতিক (V = IR)।',
          'অধ্যায় ৪: চুম্বকত্ব ও তড়িৎচুম্বক। উত্তর মেরু ও দক্ষিণ মেরু পরস্পরকে আকর্ষণ করে।',
        ],
      );

      final packet = buildHubDocContextPacket(
        pages: pages,
        query: 'ওহমের সূত্র এবং বিভবপ্রভেদ V = IR বুঝিয়ে দাও',
        mode: HubDocContextMode.smartFocus,
        tokenBudget: 220,
      );

      expect(packet.includedPageNumbers, contains(3));
      expect(packet.includedPageNumbers, isNot(contains(1)));
      expect(packet.includedPageNumbers, isNot(contains(4)));
      expect(packet.contextBlock, contains('ওহমের সূত্র'));
      expect(packet.savingsPercent, greaterThanOrEqualTo(0));

      const longReply = 'Sure! Here is a detailed explanation:\n\n'
          '1. Chlorophyll absorbs sunlight in green leaves.\n'
          '2. Water and carbon dioxide combine to form glucose.\n'
          '```dart\nvoid demo() { print("very long code block"); }\n```\n'
          'Feel free to ask if you have more questions!';
      final compacted = compactHubAssistantReplyText(longReply, maxChars: 140);
      expect(compacted.length, lessThan(longReply.length));
      expect(compacted, isNot(contains('Sure!')));
      expect(compacted, contains('[code omitted]'));
    },
  );

  testWidgets(
    'HomeScreen opens standalone ChatStudioScreen, streams tokens live, supports Red Stop button, Eco toggle, and Document Vault RAG',
    (WidgetTester tester) async {
      final ai = _ControllableStreamingTeacher();
      final services = await _makeStudioServices(ai);

      await tester.pumpWidget(
        TeacherApp(services: services, initialShowOnboarding: false),
      );
      await tester.pumpAndSettle();

      final studioCard = find.byKey(const ValueKey<String>('home-chat-studio'));
      await tester.scrollUntilVisible(
        studioCard,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(studioCard);
      await tester.pumpAndSettle();
      await tester.tap(studioCard);
      await tester.pumpAndSettle();

      expect(find.byType(ChatStudioScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Toggle Eco Mode ON (it lives behind the context bar's settings button)
      await tester
          .tap(find.byKey(const ValueKey<String>('studio-options-btn')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
          find.byKey(const ValueKey<String>('studio-eco-toggle')));
      await tester.tap(find.byKey(const ValueKey<String>('studio-eco-toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Eco Mode'), findsOneWidget);
      Navigator.of(tester.element(find.textContaining('Eco Mode'))).pop();
      await tester.pumpAndSettle();

      // Open Document Vault and paste textbook notes
      await tester.tap(
        find.byKey(const ValueKey<String>('studio-open-vault-chip')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('vault-paste-notes')),
        'Page 1: Photosynthesis occurs in chloroplasts.\n\n---PAGE---\n\nPage 2: Ohm Law states V = IR.',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('vault-add-notes-btn')),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(ChatStudioScreen))).pop();
      await tester.pumpAndSettle();

      // Send a question and verify live SSE delta streaming + Red Stop button!
      await tester.enterText(
        find.byKey(const ValueKey<String>('studio-composer-input')),
        'Explain Ohm Law V = IR',
      );
      await tester.tap(find.byKey(const ValueKey<String>('studio-send-btn')));
      await tester.pump();

      expect(ai.ecoCalls.last, isTrue);
      expect(
        jsonEncode(ai.studioMessagesLog.last.map((m) => m.toJson()).toList()),
        contains('Ohm Law states V = IR'),
      );

      // While streaming, the red Stop button replaces Send!
      expect(find.byKey(const ValueKey<String>('studio-stop-btn')),
          findsOneWidget);

      ai.activeController!.add(
        const AiStreamEvent(
          type: AiStreamEventType.delta,
          delta: 'Partial streamed answer...',
          accumulatedText: 'Partial streamed answer...',
        ),
      );
      await tester.pump();
      expect(find.textContaining('Partial streamed answer...'), findsOneWidget);

      // Tap Stop mid-stream!
      await tester.tap(find.byKey(const ValueKey<String>('studio-stop-btn')));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const ValueKey<String>('studio-stop-btn')), findsNothing);
      expect(find.textContaining('Partial streamed answer...'), findsOneWidget);
    },
  );

  testWidgets(
    'every Chat Studio request carries the Indian (West Bengal) context rule',
    (WidgetTester tester) async {
      final ai = _ControllableStreamingTeacher();
      final services = await _makeStudioServices(ai);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ChatStudioScreen(initialSubject: 'Science'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('studio-composer-input')),
        'Explain photosynthesis',
      );
      await tester.tap(find.byKey(const ValueKey<String>('studio-send-btn')));
      await tester.pump();

      final system = ai.studioMessagesLog.last.first.content!;
      expect(system, contains(TeacherPrompts.regional('en')));
      expect(system, contains('West Bengal'));
      expect(system, contains('₹'));

      // Stop the fake stream the way a student would; no settle afterwards —
      // the caret keeps blinking while the answer is on screen.
      await tester.tap(find.byKey(const ValueKey<String>('studio-stop-btn')));
      await tester.pump();
    },
  );

  testWidgets(
    'page chat streams tokens live, supports the Red Stop button, Eco toggle, and Pin to Study Memory',
    (WidgetTester tester) async {
      final ai = _ControllableStreamingTeacher();
      final services = await _makeStudioServices(ai);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ChatStudioScreen(
              initialSubject: 'Physical Science',
              sourcePage: HubSourcePage(
                pageText: 'Ohm Law: V = IR',
                pageNumber: 5,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Toggle Eco ON in the options sheet — the same one as every Deepa chat
      await tester
          .tap(find.byKey(const ValueKey<String>('studio-options-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('studio-eco-toggle')));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.textContaining('Eco Mode'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('quick-explain-page')));
      await tester.pump();

      expect(ai.ecoCalls.last, isTrue);
      // The page rides along with the question the model is asked.
      final sent = ai.studioMessagesLog.last;
      expect(
        sent.lastWhere((m) => m.role == 'user').content,
        contains('Ohm Law: V = IR'),
      );
      expect(
        find.byKey(const ValueKey<String>('studio-stop-btn')),
        findsOneWidget,
      );

      ai.activeController!
        ..add(
          const AiStreamEvent(
            type: AiStreamEventType.delta,
            delta: 'Live token 1 · ',
            accumulatedText: 'Live token 1 · ',
          ),
        )
        ..add(
          const AiStreamEvent(
            type: AiStreamEventType.done,
            accumulatedText: 'Live token 1 · V equals I times R.',
          ),
        );
      unawaited(ai.activeController!.close());
      await tester.pumpAndSettle();

      expect(find.textContaining('V equals I times R.'), findsOneWidget);
      expect(
          find.byKey(const ValueKey<String>('studio-stop-btn')), findsNothing);

      // Pin assistant reply to Study Memory (the answer's ⋯ menu)
      final menu = find.byWidgetPredicate((w) =>
          w.key is ValueKey<String> &&
          (w.key as ValueKey<String>).value.startsWith('studio-turn-menu-'));
      await tester.ensureVisible(menu.first);
      await tester.pumpAndSettle();
      await tester.tap(menu.first);
      await tester.pumpAndSettle();
      final pinBtn = find.text('Pin to Memory');
      await tester.tap(pinBtn);
      await tester.pumpAndSettle();
      expect(
        services.memory.records.any((m) => m.kind == 'pinned_note'),
        isTrue,
      );
    },
  );
}
