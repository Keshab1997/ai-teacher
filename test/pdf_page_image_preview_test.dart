import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_teacher/models/page_understanding.dart';
import 'package:ai_teacher/screens/pdf_reader_screen.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';

final Uint8List _validPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _SpyAiTeacher extends AiTeacherService {
  int inspections = 0;

  @override
  Future<PageUnderstanding> inspectPage({
    Uint8List? imageBytes,
    String? pageText,
    required String language,
    String? studentContext,
    String? studySessionId,
  }) async {
    inspections++;
    return const PageUnderstanding(
      subject: 'Science',
      topic: 'Light',
      confidence: 0.96,
      readable: true,
    );
  }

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
    return 'Light travels in straight lines.';
  }
}

class _VisualScannedPdfService extends PdfImportService {
  _VisualScannedPdfService({
    required this.pageCount,
    required List<int> renderedPagesLog,
  }) : super(
          previewRenderer: (ImportedPdf pdf, int pageNumber) async {
            renderedPagesLog.add(pageNumber);
            return _validPng;
          },
        );

  final int pageCount;

  @override
  Future<ImportedPdf?> pickAndExtract({
    int maxPages = PdfImportService.kDefaultMaxPages,
  }) async {
    return ImportedPdf(
      fileName: 'ভৌতবিজ্ঞান দশম শ্রেণী.pdf',
      pageCount: pageCount,
      pages: List<PdfPageText>.generate(
        pageCount,
        (int i) => PdfPageText(pageNumber: i + 1, text: ''),
        growable: false,
      ),
    );
  }
}

Future<TeacherServices> _buildServices({
  required PdfImportService pdf,
  required _SpyAiTeacher ai,
  bool isBangla = true,
}) async {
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
    pdf: pdf,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'page-number-only scanned PDF renders large clear page images and full-screen zoom without calling AI',
    (WidgetTester tester) async {
      final renderedPages = <int>[];
      final ai = _SpyAiTeacher();
      final pdf = _VisualScannedPdfService(
        pageCount: 6,
        renderedPagesLog: renderedPages,
      );
      final services = await _buildServices(pdf: pdf, ai: ai, isBangla: false);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const PdfReaderScreen(subject: 'Science'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(services.strings.pickPdf));
      await tester.pumpAndSettle();

      final page1Card = find.byKey(const ValueKey<String>('pdf-page-1'));
      await tester.scrollUntilVisible(
        page1Card,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      final page1Img = find.byKey(const ValueKey<String>('pdf-page-image-1'));
      expect(page1Img, findsOneWidget);
      expect(renderedPages, contains(1));
      expect(ai.inspections, 0);

      // Verify the preview frame is rendered large and readable (>= 220px tall).
      final boxSize = tester.getSize(
        find
            .ancestor(of: page1Img, matching: find.byType(ConstrainedBox))
            .first,
      );
      expect(boxSize.height, greaterThanOrEqualTo(220));

      // Open full-screen pinch-to-zoom viewer from page 1, flip to page 2, and select it.
      final zoomBtn = find.byKey(const ValueKey<String>('pdf-zoom-page-1'));
      await tester.ensureVisible(zoomBtn);
      await tester.pumpAndSettle();
      await tester.tap(zoomBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('pdf-fullpage-viewer')),
        findsOneWidget,
      );
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('Page 1 of 6'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('pdf-fullpage-next')));
      await tester.pumpAndSettle();
      expect(find.text('Page 2 of 6'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('pdf-fullpage-image-2')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('pdf-fullpage-select')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Study page 2'), findsOneWidget);
      expect(ai.inspections, 0);
    },
  );

  testWidgets(
    'Go-to-page accepts Bangla digits on a 120-page scanned book and renders narrow Bangla dark mode cleanly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final renderedPages = <int>[];
      final ai = _SpyAiTeacher();
      final pdf = _VisualScannedPdfService(
        pageCount: 120,
        renderedPagesLog: renderedPages,
      );
      final services = await _buildServices(pdf: pdf, ai: ai, isBangla: true);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(360, 740),
                textScaler: TextScaler.linear(1.3),
              ),
              child: PdfReaderScreen(subject: 'Science'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip(services.strings.pickPdf));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final goToPageChip = find.byKey(const ValueKey<String>('pdf-go-to-page'));
      await tester.scrollUntilVisible(
        goToPageChip,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(goToPageChip);
      await tester.pumpAndSettle();
      await tester.tap(goToPageChip);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('pdf-go-to-page-dialog')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('pdf-go-to-page-input')),
        '৩৫',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('pdf-go-to-page-confirm')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Bottom CTA immediately reflects selected page 35.
      expect(find.text('পাতা 35 পড়ো'), findsOneWidget);

      final page35Card = find.byKey(const ValueKey<String>('pdf-page-35'));
      await tester.scrollUntilVisible(
        page35Card,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      final page35Img = find.byKey(const ValueKey<String>('pdf-page-image-35'));
      expect(page35Img, findsOneWidget);
      expect(renderedPages, contains(35));
      expect(tester.takeException(), isNull);
      expect(ai.inspections, 0);
    },
  );
}
