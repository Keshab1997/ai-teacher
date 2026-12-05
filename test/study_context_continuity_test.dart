import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:ai_teacher/models/study_memory.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/screens/study_memory_screen.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';

import 'support/studio_request.dart';

class _ContinuitySpyTeacher extends AiTeacherService {
  final List<String?> texts = <String?>[];
  final List<String?> studentContexts = <String?>[];
  final List<String> prompts = <String>[];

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
    prompts.add(prompt);
    texts.add(pageText);
    studentContexts.add(studentContext);
    return 'Chlorophyll uses sunlight to help leaves make food.';
  }

  /// The chat studio's path: the page and the linked context ride along
  /// inside the request.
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
    prompts.add(req.prompt);
    texts.add(req.pageText);
    studentContexts.add(req.studentContext);
    return studioFakeStream(
        'Chlorophyll uses sunlight to help leaves make food.');
  }
}

Future<TeacherServices> _buildServices({
  required AiTeacherService ai,
  bool isBangla = false,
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
    preferences: AppPreferences.inMemory(isBangla: isBangla),
    pulseController: pulse,
    reviewController: review,
    ai: ai,
  );
}

final Uint8List _samplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

void main() {
  testWidgets(
    'Page chat with shelfBookId + pageNumber auto-marks page studied and toggles via chat-toggle-page-studied',
    (WidgetTester tester) async {
      final ai = _ContinuitySpyTeacher();
      final services = await _buildServices(ai: ai, isBangla: true);
      final book = await services.shelf.saveBook(
        const ImportedPdf(
          fileName: 'Class6_Science.pdf',
          pageCount: 5,
          pages: <PdfPageText>[
            PdfPageText(pageNumber: 1, text: 'Introduction to living things'),
            PdfPageText(pageNumber: 2, text: 'Leaves and chlorophyll'),
            PdfPageText(pageNumber: 3, text: 'Roots absorb water'),
            PdfPageText(pageNumber: 4, text: 'Stems carry nutrients'),
            PdfPageText(pageNumber: 5, text: 'Flowers and seeds'),
          ],
        ),
        subject: 'Science',
      );
      expect(services.shelf.isBookPageStudied(book.id, 2), isFalse);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: ChatStudioScreen(
              initialSubject: 'Science',
              sourcePage: HubSourcePage(
                pageText: 'Leaves and chlorophyll',
                pageNumber: 2,
                shelfBookId: book.id,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Auto-marked as studied immediately using deterministic local book/page title (0 AI calls).
      expect(services.shelf.isBookPageStudied(book.id, 2), isTrue);
      expect(
        services.shelf.findBook(book.id)?.pageTopics[2],
        'Class6_Science · পৃষ্ঠা 2',
      );

      final toggleChip = find.byKey(const ValueKey('chat-toggle-page-studied'));
      expect(toggleChip, findsOneWidget);
      expect(find.text('পড়া হয়েছে ✓'), findsOneWidget);

      // Toggle OFF -> unmarks page and updates label.
      await tester.tap(toggleChip);
      await tester.pumpAndSettle();
      expect(services.shelf.isBookPageStudied(book.id, 2), isFalse);
      expect(find.text('মার্ক করো'), findsOneWidget);

      // Toggle ON -> marks page studied again.
      await tester.tap(toggleChip);
      await tester.pumpAndSettle();
      expect(services.shelf.isBookPageStudied(book.id, 2), isTrue);
      expect(find.text('পড়া হয়েছে ✓'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Page chat with shelfScanImageId auto-marks scan image studied and allows manual toggle',
    (WidgetTester tester) async {
      final ai = _ContinuitySpyTeacher();
      final services = await _buildServices(ai: ai, isBangla: false);
      final savedScan = await services.shelf.saveScanImage(
        _samplePng,
        title: 'Leaf Diagram',
        subject: 'Science',
      );
      expect(services.shelf.findScanImage(savedScan.id)?.studied, isFalse);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: ChatStudioScreen(
              initialSubject: 'Science',
              sourcePage: HubSourcePage(
                imageBytes: _samplePng,
                shelfScanImageId: savedScan.id,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final updated = services.shelf.findScanImage(savedScan.id);
      expect(updated?.studied, isTrue);
      expect(updated?.topic, 'Leaf Diagram');
      expect(updated?.linkedRecordId, isNotNull);

      final toggleChip = find.byKey(const ValueKey('chat-toggle-page-studied'));
      expect(toggleChip, findsOneWidget);
      expect(find.text('Studied ✓'), findsOneWidget);

      await tester.tap(toggleChip);
      await tester.pumpAndSettle();
      expect(services.shelf.findScanImage(savedScan.id)?.studied, isFalse);
      expect(find.text('Mark studied'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Page chat keeps the first question free of prior memory, and includes book + memory continuity when chat-link-context is toggled ON',
    (WidgetTester tester) async {
      final ai = _ContinuitySpyTeacher();
      final services = await _buildServices(ai: ai, isBangla: false);
      final book = await services.shelf.saveBook(
        const ImportedPdf(
          fileName: 'Biology_Ch3.pdf',
          pageCount: 4,
          pages: <PdfPageText>[
            PdfPageText(pageNumber: 1, text: 'Cell structure basics'),
            PdfPageText(pageNumber: 2, text: 'Current page text'),
            PdfPageText(pageNumber: 3, text: 'Respiration'),
            PdfPageText(pageNumber: 4, text: 'Summary'),
          ],
        ),
        subject: 'Science',
      );
      await services.shelf.markBookPageStudied(
        book.id,
        1,
        studied: true,
        subject: 'Science',
        topic: 'Cell Structure Basics',
      );
      await services.memory.capture(
        const StudyMemory(
          id: 'prior-1',
          subject: 'Science',
          title: 'Plant Cells',
          kind: 'lesson_chat',
          content: 'PRIVATE PRIOR MEMORY ABOUT CELL WALLS',
          createdAtIso: '2026-11-28T10:00:00Z',
        ),
      );

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: ChatStudioScreen(
              initialSubject: 'Science',
              sourcePage: HubSourcePage(
                pageText: 'Current page text',
                pageNumber: 2,
                shelfBookId: book.id,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Opening page prepares context ONLY (0 upfront chat calls).
      expect(ai.texts, isEmpty);
      await tester.tap(find.byKey(const ValueKey('quick-explain-page')));
      await tester.pumpAndSettle();

      // Default first question MUST NOT receive prior memory or book continuity.
      expect(ai.texts.single, 'Current page text');
      expect(ai.studentContexts.single ?? '',
          isNot(contains('PRIVATE PRIOR MEMORY')));
      expect(
          ai.studentContexts.single ?? '', isNot(contains('Biology_Ch3.pdf')));

      // Toggle opt-in "Prior context" chip ON.
      final linkChip = find.byKey(const ValueKey('chat-link-context'));
      expect(linkChip, findsOneWidget);
      expect(find.text('Prior context'), findsOneWidget);
      await tester.tap(linkChip);
      await tester.pumpAndSettle();

      // Send a follow-up question and verify both bookContextSummary and recentContinuitySummary are attached.
      await tester.enterText(
        find.byKey(const ValueKey<String>('studio-composer-input')),
        'How does this connect to earlier pages?',
      );
      await tester.tap(find.byKey(const ValueKey<String>('studio-send-btn')));
      await tester.pumpAndSettle();

      expect(ai.studentContexts.length, 2);
      final followUpContext = ai.studentContexts.last ?? '';
      expect(followUpContext, contains('Biology_Ch3.pdf'));
      expect(followUpContext, contains('Cell Structure Basics'));
      expect(
          followUpContext, contains('PRIVATE PRIOR MEMORY ABOUT CELL WALLS'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'StudyMemoryScreen renders memory-context-summary with book page count and zero overflow at 360x740 @ 1.3x Bangla',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(720, 1480); // 360x740 @ 2x DPR
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ai = _ContinuitySpyTeacher();
      final services = await _buildServices(ai: ai, isBangla: true);
      final book = await services.shelf.saveBook(
        const ImportedPdf(
          fileName: 'Biggan_Class7.pdf',
          pageCount: 6,
          pages: <PdfPageText>[
            PdfPageText(pageNumber: 1, text: 'পাতা ১'),
            PdfPageText(pageNumber: 2, text: 'পাতা ২'),
            PdfPageText(pageNumber: 3, text: 'পাতা ৩'),
            PdfPageText(pageNumber: 4, text: 'পাতা ৪'),
            PdfPageText(pageNumber: 5, text: 'পাতা ৫'),
            PdfPageText(pageNumber: 6, text: 'পাতা ৬'),
          ],
        ),
        subject: 'Science',
      );
      await services.shelf.markBookPageStudied(
        book.id,
        1,
        studied: true,
        subject: 'Science',
        topic: 'সালোকসংশ্লেষ',
      );
      await services.shelf.markBookPageStudied(
        book.id,
        2,
        studied: true,
        subject: 'Science',
        topic: 'ক্লোরোফিলের ভূমিকা',
      );
      await services.memory.capture(
        const StudyMemory(
          id: 'bn-mem-1',
          subject: 'Science',
          title: 'সালোকসংশ্লেষ পাঠ',
          kind: 'lesson_chat',
          content: 'গাছ সূর্যালোক ব্যবহার করে খাদ্য তৈরি করে।',
          createdAtIso: '2026-11-29T10:00:00Z',
        ),
      );

      for (final dark in <bool>[false, true]) {
        await tester.pumpWidget(
          TeacherScope(
            services: services,
            child: MaterialApp(
              theme: dark ? AppTheme.dark() : AppTheme.light(),
              builder: (BuildContext context, Widget? child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: child!,
              ),
              home: const StudyMemoryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final summaryCard =
            find.byKey(const ValueKey('memory-context-summary'));
        await tester.scrollUntilVisible(
          summaryCard,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(summaryCard, findsOneWidget);
        expect(find.text('পড়ার কনটেক্সট সারাংশ'), findsOneWidget);
        expect(find.text('বইয়ের পড়া পাতা'), findsOneWidget);
        expect(find.text('2'), findsWidgets);
        expect(
          find.textContaining('সালোকসংশ্লেষ পাঠ'),
          findsWidgets,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
}
