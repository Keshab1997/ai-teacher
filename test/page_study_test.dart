import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_teacher/screens/explain_screen.dart';
import 'package:ai_teacher/screens/pdf_reader_screen.dart';
import 'package:ai_teacher/screens/scan_screen.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';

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
      expect(services.scans.records, isEmpty);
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
      expect(find.byType(ExplainScreen), findsOneWidget);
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
      expect(services.scans.records, isEmpty);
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

  testWidgets('chat suggestions fill input without sending or saving',
      (tester) async {
    final ai = PageTeacher();
    final services = await studyServices(ai);
    await tester.pumpWidget(
      TeacherScope(
        services: services,
        child: MaterialApp(
          home: ExplainScreen(
            subject: '',
            imageBytes: LocalImagePicker().bytes,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Give an example'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Give an example'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Give an example',
    );
    expect(ai.subjects, isEmpty);
    expect(services.scans.records, isEmpty);
    expect(
      find.byWidgetPredicate((w) => w is Image && w.image is MemoryImage),
      findsNothing,
    );
  });

  testWidgets('illustrated chat fits narrow Bangla dark mode with keyboard',
      (tester) async {
    tester.view.physicalSize = const Size(640, 1480);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final services = await studyServices(PageTeacher());
    await services.preferences.setBangla(true);
    await tester.pumpWidget(
      TeacherScope(
        services: services,
        child: MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.2)),
            child: child!,
          ),
          home: const ExplainScreen(
            subject: '',
            pageText: 'Plants make food.',
            pageNumber: 2,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.viewInsets = const FakeViewPadding(bottom: 480);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'student can change subject manually before asking without upfront AI calls',
    (tester) async {
      final ai = PageTeacher(confidence: .3);
      final services = await studyServices(ai);
      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: const MaterialApp(
            home: ExplainScreen(
              subject: 'History',
              pageText: 'A mixed page',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(ai.inspections, 0);
      expect(ai.subjects, isEmpty);
      await tester.tap(find.byKey(const ValueKey('compact-subject-pill')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Astronomy');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(ai.subjects, isEmpty);
      expect(
        find.byKey(const ValueKey('madam-context-ready-card')),
        findsOneWidget,
      );
      expect(find.textContaining('Astronomy'), findsWidgets);
      final quickExplain = find.byKey(const ValueKey('quick-explain-page'));
      await Scrollable.ensureVisible(
        tester.element(quickExplain),
        alignment: 0.4,
      );
      await tester.pumpAndSettle();
      await tester.tap(quickExplain);
      await tester.pumpAndSettle();
      expect(ai.subjects, <String>['Astronomy']);
      expect(services.scans.records, isEmpty);
      await tester.pump(const Duration(milliseconds: 500));
    },
  );
}
