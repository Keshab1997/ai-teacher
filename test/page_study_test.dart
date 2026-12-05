import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/screens/pdf_reader_screen.dart';
import 'package:ai_teacher/screens/scan_screen.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';

import 'support/studio_request.dart';

class PageTeacher extends AiTeacherService {
  PageTeacher({this.confidence = .95});
  final double confidence;
  int inspections = 0;
  final List<String> subjects = <String>[];
  final List<String?> texts = <String?>[];
  final List<Uint8List?> images = <Uint8List?>[];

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
    subjects.add(subject);
    if (imageBytes != null) {
      images.add(imageBytes);
    }
    texts.add(pageText);
    return 'Plants use sunlight to make food.';
  }

  /// The chat studio's path: the page rides along inside the request.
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
    subjects.add(req.subject ?? '');
    if (hasVisionImage) images.add(req.image);
    texts.add(req.pageText);
    return studioFakeStream('Plants use sunlight to make food.');
  }
}

class LocalPdf extends PdfImportService {
  @override
  Future<ImportedPdf?> pickAndExtract({int maxPages = 500}) async =>
      const ImportedPdf(
        fileName: 'Science book.pdf',
        pageCount: 4,
        pages: <PdfPageText>[
          PdfPageText(pageNumber: 1, text: 'First page: plants and sunlight.'),
          PdfPageText(pageNumber: 2, text: 'Second page: leaves make food.'),
          PdfPageText(pageNumber: 3, text: 'Third page: water and roots.'),
          PdfPageText(pageNumber: 4, text: 'Premium page.'),
        ],
      );
}

Future<TeacherServices> studyServices(PageTeacher ai) async {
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
    preferences: AppPreferences.inMemory(isBangla: false),
    pulseController: pulse,
    reviewController: review,
    ai: ai,
    pdf: LocalPdf(),
  );
}

class LocalImagePicker extends ImagePicker {
  final Uint8List bytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async =>
      XFile.fromData(bytes, name: 'page.png', mimeType: 'image/png');
}

void main() {
  testWidgets(
    'PDF import and selection send nothing; opening page spends 0 AI calls until student asks',
    (tester) async {
      final ai = PageTeacher();
      final services = await studyServices(ai);
      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: const MaterialApp(home: PdfReaderScreen()),
        ),
      );
      await tester.tap(find.byTooltip(services.strings.pickPdf));
      await tester.pumpAndSettle();
      final button = find.byKey(const ValueKey<String>('pdf-study-selected'));
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(ai.inspections, 0);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('pdf-page-2')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('pdf-page-2')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('pdf-page-2')));
      await tester.pumpAndSettle();
      expect(ai.inspections, 0);
      expect(ai.subjects, isEmpty);
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      await tester.tap(button);
      await tester.pumpAndSettle();
      // Zero upfront AI chapter-name inspection calls!
      expect(ai.inspections, 0);
      expect(ai.subjects, isEmpty);
      expect(
        find.byKey(const ValueKey('madam-context-ready-card')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('quick-explain-page')));
      await tester.pumpAndSettle();
      expect(ai.texts, <String?>['Second page: leaves make food.']);
      expect(ai.subjects, <String>['Science']);
      expect(ai.images, isEmpty);
      // Same Deepa chat: the question shows as typed, the page strip is up.
      expect(find.byType(ChatStudioScreen), findsOneWidget);
      expect(find.text('Explain this page.'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('studio-source-page')),
        findsOneWidget,
      );
      // Kept for "Continue learning" (page 2 of the book), nothing before.
      expect(services.scans.records.single.pageNumber, 2);
      expect(services.scans.records.single.subject, 'Science');
    },
  );

  testWidgets('book corner fits a narrow screen with larger text',
      (tester) async {
    tester.view.physicalSize = const Size(640, 1400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final services = await studyServices(PageTeacher());
    await tester.pumpWidget(
      TeacherScope(
        services: services,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const PdfReaderScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byTooltip(services.strings.pickPdf));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(services.strings.pickPdf));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('pdf-study-selected')),
      findsOneWidget,
    );
  });

  testWidgets(
    'photo preview is local; explicit button starts an inline-MemoryImage-free chat with 0 upfront AI calls',
    (tester) async {
      final ai = PageTeacher();
      final services = await studyServices(ai);
      final picker = LocalImagePicker();
      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(home: ScanScreen(picker: picker)),
        ),
      );
      final action = find.byKey(const ValueKey('scan-study-photo'));
      expect(tester.widget<FilledButton>(action).onPressed, isNull);
      await tester.scrollUntilVisible(
        find.text(services.strings.gallery),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text(services.strings.gallery));
      await tester.pumpAndSettle();
      await tester.tap(find.text(services.strings.gallery));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('scan-page-preview')), findsOneWidget);
      expect(ai.inspections, 0);
      expect(ai.subjects, isEmpty);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(ai.inspections, 0);
      expect(ai.images, isEmpty);
      expect(ai.subjects, isEmpty);
      expect(find.byType(ChatStudioScreen), findsOneWidget);
      // The chat never decodes the page photo inline; the peek sheet does.
      expect(
        find.byWidgetPredicate((w) => w is Image && w.image is MemoryImage),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('madam-context-ready-card')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('quick-explain-page')));
      await tester.pumpAndSettle();
      expect(ai.images, hasLength(1));
      expect(ai.images.single, picker.bytes);
      expect(find.text('Plants use sunlight to make food.'), findsOneWidget);
      // Kept for "Continue learning" by itself — no save step.
      expect(services.scans.records.single.source, 'scan');
      expect(services.scans.records.single.messages.length, 2);
    },
  );

  testWidgets('photo entry fits a narrow screen and larger text',
      (tester) async {
    tester.view.physicalSize = const Size(640, 1400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final services = await studyServices(PageTeacher());

    await tester.pumpWidget(
      TeacherScope(
        services: services,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: ScanScreen(picker: LocalImagePicker()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'follow-up chips under the answer send at once, keeping one lesson',
      (tester) async {
    final ai = PageTeacher();
    final services = await studyServices(ai);
    await tester.pumpWidget(
      TeacherScope(
        services: services,
        child: MaterialApp(
          home: ChatStudioScreen(
            sourcePage: HubSourcePage(imageBytes: LocalImagePicker().bytes),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Give an example'), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('quick-explain-page')));
    await tester.pumpAndSettle();
    final chip = find.text('Give an example');
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    final recordCount = services.scans.records.length;
    await tester.tap(chip);
    await tester.pumpAndSettle();
    // Sent, not just typed into the composer, and the same lesson grows.
    expect(ai.texts, hasLength(2));
    expect(services.scans.records.length, recordCount);
    expect(find.text('Give an example'), findsOneWidget);
    expect(services.scans.records.single.messages.length, 4);
  });

  testWidgets(
    'page chat at 1.2x text with the keyboard up never overflows',
    (tester) async {
      final ai = PageTeacher();
      final services = await studyServices(ai);
      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            builder: (BuildContext context, Widget? child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.2)),
              child: child!,
            ),
            home: const ChatStudioScreen(
              sourcePage: HubSourcePage(
                pageText: 'Plants make food.',
                pageNumber: 2,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.viewInsets = const FakeViewPadding(bottom: 480);
      addTearDown(tester.view.resetViewInsets);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'student can change subject manually before asking without upfront AI calls',
    (tester) async {
      final ai = PageTeacher(confidence: .3);
      final services = await studyServices(ai);
      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: const MaterialApp(
            home: ChatStudioScreen(
              initialSubject: 'History',
              sourcePage: HubSourcePage(pageText: 'A mixed page'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(ai.inspections, 0);
      expect(ai.subjects, isEmpty);
      await tester
          .tap(find.byKey(const ValueKey<String>('studio-subject-chip')));
      await tester.pumpAndSettle();
      const picked = 'English';
      await tester.tap(
          find.byKey(const ValueKey<String>('studio-subject-pick-$picked')));
      await tester.pumpAndSettle();
      expect(ai.subjects, isEmpty);
      expect(
        find.byKey(const ValueKey('madam-context-ready-card')),
        findsOneWidget,
      );
      // The subject chip (and so the next request) names the picked subject.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('studio-subject-chip')),
          matching: find.text('English'),
        ),
        findsOneWidget,
      );
      final quickExplain = find.byKey(const ValueKey('quick-explain-page'));
      await Scrollable.ensureVisible(
        tester.element(quickExplain),
        alignment: 0.4,
      );
      await tester.pumpAndSettle();
      await tester.tap(quickExplain);
      await tester.pumpAndSettle();
      expect(ai.subjects, <String>[picked]);
      // The lesson is kept for "Continue learning" under the new subject.
      await tester.pump(const Duration(milliseconds: 500));
      expect(services.scans.records.single.subject, picked);
    },
  );
}
