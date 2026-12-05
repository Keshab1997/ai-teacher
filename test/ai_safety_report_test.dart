import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/screens/homework_screen.dart';
import 'package:ai_teacher/screens/study_memory_screen.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/homework_store.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/study_memory_store.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/widgets/lesson_message_bubble.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

import 'homework_test.dart' show correctChoices, homeworkTask, mcqTask, review;
import 'page_study_test.dart' show PageTeacher;
import 'study_memory_test.dart' show memory;

Future<TeacherServices> _buildSafetyServices({bool isBangla = false}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final pulse = AppPulseController(
    source: MemoryPulseSource(const PulseConfig()),
    storage: InMemoryPulseStorage(),
    appVersion: '1.0.0',
    buildNumber: 1,
  );
  await pulse.init();
  final reviewController = SmartReviewController(
    feedbackSink: MemoryFeedbackSink(),
    storage: InMemoryReviewStorage(),
    storeAdapter: FakeStoreReviewAdapter(),
    appName: 'AI Teacher',
    appVersion: '1.0.0',
    buildNumber: '1',
  );
  await reviewController.init();
  return TeacherServices(
    preferences: AppPreferences.inMemory(isBangla: isBangla),
    entitlement: await EntitlementService.init(
      prefs: prefs,
      billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
    ),
    ai: PageTeacher(),
    scans: ScanStore(prefs: prefs),
    homework: HomeworkStore(prefs: prefs),
    memory: StudyMemoryStore(prefs: prefs),
    pdf: PdfImportService(),
    voice: await SmartVoiceController.init(prefs: prefs),
    admin: await AdminService.init(prefs: prefs),
    remoteConfig: await RemoteConfigService.init(prefs: prefs),
    pulseController: pulse,
    reviewController: reviewController,
    legalController: await LegalConsentController.create(prefs: prefs),
  );
}

void main() {
  testWidgets(
    'assistant bubble flags and submits report; user and error bubbles hide flag',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final legal = await LegalConsentController.create();
      final now = DateTime(2026, 11, 30);

      final userMsg = AiChatMessage(
        id: 'u-1',
        role: AiMessageRole.user,
        text: 'What is photosynthesis?',
        createdAt: now,
      );
      final assistantMsg = AiChatMessage(
        id: 'a-1',
        role: AiMessageRole.assistant,
        text: 'Plants use sunlight to make food.',
        createdAt: now,
      );
      final errorMsg = AiChatMessage(
        id: 'e-1',
        role: AiMessageRole.assistant,
        text: 'AI unavailable',
        createdAt: now,
        isError: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: <Widget>[
                LessonMessageBubble(
                  message: userMsg,
                  strings: const AiChatStrings(),
                  legalController: legal,
                ),
                LessonMessageBubble(
                  message: assistantMsg,
                  strings: const AiChatStrings(),
                  legalController: legal,
                  promptText: userMsg.text,
                ),
                LessonMessageBubble(
                  message: errorMsg,
                  strings: const AiChatStrings(),
                  legalController: legal,
                  onRetry: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AiReportFlagButton), findsOneWidget);

      await tester.tap(find.byType(AiReportFlagButton));
      await tester.pumpAndSettle();

      expect(find.byType(AiOutputReportSheet), findsOneWidget);
      expect(find.text('Report AI Output'), findsOneWidget);

      await tester.tap(find.text('Offensive or inappropriate language'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'Needs textbook verification',
      );
      await tester.ensureVisible(find.text('Submit Report'));
      await tester.tap(find.text('Submit Report'));
      await tester.pumpAndSettle();

      expect(legal.flaggedReports, hasLength(1));
      final report = legal.flaggedReports.single;
      expect(report.reason, AiReportReason.offensive);
      expect(report.responseSnippet, 'Plants use sunlight to make food.');
      expect(report.promptSnippet, 'What is photosynthesis?');
      expect(report.note, 'Needs textbook verification');
    },
  );

  testWidgets(
    'standalone LessonMessageBubble without TeacherScope renders cleanly',
    (WidgetTester tester) async {
      final msg = AiChatMessage(
        id: 'a-standalone',
        role: AiMessageRole.assistant,
        text: 'Chlorophyll captures sunlight.',
        createdAt: DateTime(2026, 11, 30),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LessonMessageBubble(
              message: msg,
              strings: const AiChatStrings(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Chlorophyll captures sunlight.'), findsOneWidget);
      expect(find.byType(AiReportFlagButton), findsNothing);
    },
  );

  testWidgets(
    'LessonMessageBubble resolves legalController and Bangla strings from TeacherScope',
    (WidgetTester tester) async {
      final services = await _buildSafetyServices(isBangla: true);
      const bnStrings = LegalStrings.bn();
      final msg = AiChatMessage(
        id: 'a-bn-scope',
        role: AiMessageRole.assistant,
        text: 'উদ্ভিদ সূর্যালোক থেকে খাদ্য তৈরি করে।',
        createdAt: DateTime(2026, 11, 30),
      );

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            home: Scaffold(
              body: LessonMessageBubble(
                message: msg,
                strings: const AiChatStrings.bn(),
                promptText: 'সালোকসংশ্লেষ কী?',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip(bnStrings.reportAiTooltip), findsOneWidget);
      await tester.tap(find.byType(AiReportFlagButton));
      await tester.pumpAndSettle();

      expect(find.text(bnStrings.reportAiSheetTitle), findsOneWidget);
      expect(find.text(bnStrings.reportReasonInaccurate), findsOneWidget);
      expect(find.text(bnStrings.submitReportLabel), findsOneWidget);

      await tester.ensureVisible(find.text(bnStrings.submitReportLabel));
      await tester.tap(find.text(bnStrings.submitReportLabel));
      await tester.pumpAndSettle();

      expect(services.legalController!.flaggedReports, hasLength(1));
      expect(
        services.legalController!.flaggedReports.single.promptSnippet,
        'সালোকসংশ্লেষ কী?',
      );
    },
  );

  testWidgets(
    'the page chat shows the AI disclaimer banner and flags an assistant reply',
    (WidgetTester tester) async {
      final services = await _buildSafetyServices();
      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: const MaterialApp(
            home: ChatStudioScreen(
              initialSubject: 'Science',
              sourcePage: HubSourcePage(
                pageText: 'Plants use sunlight to make food.',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DomainDisclaimerBanner), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick-explain-page')));
      await tester.pumpAndSettle();
      final chatScrollable = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      final flag = find.byType(AiReportFlagButton);
      await tester.scrollUntilVisible(
        flag,
        120,
        scrollable: chatScrollable,
      );
      await Scrollable.ensureVisible(
        tester.element(flag),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(flag, findsOneWidget);

      await tester.tap(flag);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Submit Report'));
      await tester.tap(find.text('Submit Report'));
      await tester.pumpAndSettle();

      final reports = services.legalController!.flaggedReports;
      expect(reports, hasLength(1));
      expect(reports.single.promptSnippet, 'Explain this page.');
      expect(
        reports.single.responseSnippet,
        'Plants use sunlight to make food.',
      );
    },
  );

  testWidgets(
    'StudyMemoryScreen exposes report flag and disclaimer on AI memory answer',
    (WidgetTester tester) async {
      final services = await _buildSafetyServices();
      await services.memory.capture(
        memory(content: 'MEMORY EVIDENCE FOR PLANTS'),
      );

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: const MaterialApp(home: StudyMemoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AiReportFlagButton), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey<String>('memory-question')),
        'What did I learn about plants?',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('ask-memory')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('ask-memory')));
      await tester.pumpAndSettle();

      final flag = find.byType(AiReportFlagButton);
      await tester.scrollUntilVisible(
        flag,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(flag);
      await tester.pumpAndSettle();
      expect(flag, findsOneWidget);
      expect(find.textContaining('AI-generated answer'), findsOneWidget);

      await tester.tap(flag);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Submit Report'));
      await tester.tap(find.text('Submit Report'));
      await tester.pumpAndSettle();

      final reports = services.legalController!.flaggedReports;
      expect(reports, hasLength(1));
      expect(reports.single.promptSnippet, 'What did I learn about plants?');
      expect(
        reports.single.responseSnippet,
        'Plants use sunlight to make food.',
      );
    },
  );

  testWidgets(
    'HomeworkScreen exposes disclaimer and report flags on MCQ keys and suggestions',
    (WidgetTester tester) async {
      final services = await _buildSafetyServices(isBangla: true);
      final reviewedMcq = mcqTask().grade(correctChoices(), bangla: true);
      await services.homework.add(reviewedMcq);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(home: HomeworkScreen(existingId: reviewedMcq.id)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DomainDisclaimerBanner), findsOneWidget);

      final mcqFlag = find.byType(AiReportFlagButton).first;
      await tester.scrollUntilVisible(
        mcqFlag,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(mcqFlag);
      await tester.pumpAndSettle();
      await tester.tap(mcqFlag);
      await tester.pumpAndSettle();

      const bnStrings = LegalStrings.bn();
      expect(find.text(bnStrings.reportAiSheetTitle), findsOneWidget);
      await tester.ensureVisible(find.text(bnStrings.submitReportLabel));
      await tester.tap(find.text(bnStrings.submitReportLabel));
      await tester.pumpAndSettle();
      expect(services.legalController!.flaggedReports, hasLength(1));

      final studyTab = find.byKey(const ValueKey<String>('homework-study-tab'));
      await tester.scrollUntilVisible(
        studyTab,
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(studyTab);
      await tester.tap(studyTab);
      await tester.pumpAndSettle();

      expect(find.byType(DomainDisclaimerBanner), findsOneWidget);
      final suggestionFlag = find.byType(AiReportFlagButton).first;
      await tester.scrollUntilVisible(
        suggestionFlag,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(suggestionFlag, findsOneWidget);
    },
  );

  testWidgets(
    'HomeworkScreen legacy written review shows disclaimer and report flag',
    (WidgetTester tester) async {
      final services = await _buildSafetyServices();
      final written =
          homeworkTask().submit('1. Sunlight', false).withReview(review());
      await services.homework.add(written);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(home: HomeworkScreen(existingId: written.id)),
        ),
      );
      await tester.pumpAndSettle();

      final banner = find.byType(DomainDisclaimerBanner);
      await tester.scrollUntilVisible(
        banner,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(banner, findsOneWidget);

      final flag = find.byType(AiReportFlagButton);
      await tester.scrollUntilVisible(
        flag,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(flag);
      await tester.pumpAndSettle();
      expect(flag, findsOneWidget);
    },
  );
}
