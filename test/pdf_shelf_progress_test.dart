import 'dart:io';
import 'dart:typed_data';

import 'package:ai_teacher/models/page_understanding.dart';
import 'package:ai_teacher/screens/explain_screen.dart';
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

class CountingAiTeacher extends AiTeacherService {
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
      topic: 'Photosynthesis',
      confidence: 0.95,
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
    return 'Plants convert sunlight into food.';
  }
}

class CountingPdfService extends PdfImportService {
  CountingPdfService({
    super.fileRenderer,
    super.filePageCounter,
  });

  int pickCalls = 0;

  static const ImportedPdf sampleBook = ImportedPdf(
    fileName: 'Class 10 Biology Textbook.pdf',
    pageCount: 4,
    pages: <PdfPageText>[
      PdfPageText(
        pageNumber: 1,
        text: 'Chapter 1: Photosynthesis uses sunlight to create glucose.',
      ),
      PdfPageText(
        pageNumber: 2,
        text: 'Chapter 2: Stomata regulate gas exchange on leaf surfaces.',
      ),
      PdfPageText(
        pageNumber: 3,
        text: 'Chapter 3: Roots absorb water and minerals from soil.',
      ),
      PdfPageText(
        pageNumber: 4,
        text: 'Chapter 4: Practice questions and revision summary.',
      ),
    ],
  );

  @override
  Future<ImportedPdf?> pickAndExtract({
    int maxPages = PdfImportService.kDefaultMaxPages,
  }) async {
    pickCalls++;
    return sampleBook;
  }
}

Future<TeacherServices> _makeServices({
  required CountingPdfService pdf,
  required CountingAiTeacher ai,
  bool isBangla = false,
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

  test(
    'openFromFile streams >30 MB textbook PDF without 30 MB error and renders on demand',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('pdf_stream_test_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final bigFile = File('${tempDir.path}/huge_textbook.pdf');
      final raf = bigFile.openSync(mode: FileMode.write);
      try {
        raf.truncateSync(32 * 1024 * 1024); // 32 MB sparse file
      } finally {
        raf.closeSync();
      }
      expect(bigFile.lengthSync(), greaterThan(30 * 1024 * 1024));

      String? countedPath;
      String? renderedPath;
      int? renderedPage;
      final service = PdfImportService(
        filePageCounter: (String path) async {
          countedPath = path;
          return 1200;
        },
        fileRenderer: (String path, int page) async {
          renderedPath = path;
          renderedPage = page;
          return Uint8List.fromList(<int>[137, 80, 78, 71]);
        },
      );

      final imported = await service.openFromFile(
        bigFile.path,
        fileName: 'Huge NCERT Biology.pdf',
      );
      expect(countedPath, bigFile.path);
      expect(imported.fileName, 'Huge NCERT Biology.pdf');
      expect(imported.pageCount, 1200);
      expect(imported.pages.length, 1200);
      expect(imported.bytes, isNull);
      expect(imported.filePath, bigFile.path);

      final png = await service.renderPage(imported, 742);
      expect(renderedPath, bigFile.path);
      expect(renderedPage, 742);
      expect(png, <int>[137, 80, 78, 71]);
    },
  );

  testWidgets(
    'import saves to shelf, reopens from bookshelf in 1 tap without picker or AI, and supports remove',
    (WidgetTester tester) async {
      final pdf = CountingPdfService();
      final ai = CountingAiTeacher();
      final services = await _makeServices(pdf: pdf, ai: ai);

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

      // Old 30 MB / 500 pages cap copy is completely gone.
      expect(find.textContaining('30 MB'), findsNothing);
      expect(find.textContaining('/ 500 pages'), findsNothing);
      expect(find.textContaining('2,500 pages'), findsOneWidget);

      // Import once via picker.
      await tester.tap(find.byTooltip(services.strings.pickPdf));
      await tester.pumpAndSettle();

      expect(pdf.pickCalls, 1);
      expect(ai.inspections, 0);
      expect(services.shelf.books.length, 1);
      final savedBook = services.shelf.books.single;
      expect(savedBook.fileName, 'Class 10 Biology Textbook.pdf');

      // Switch back to Bookshelf via AppBar action.
      final switchBtn = find.byKey(const ValueKey<String>('pdf-switch-book'));
      expect(switchBtn, findsOneWidget);
      await tester.tap(switchBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('pdf-saved-bookshelf')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey<String>('shelf-book-${savedBook.id}')),
        findsOneWidget,
      );

      // Remount fresh PdfReaderScreen to confirm bookshelf persists across visits.
      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const PdfReaderScreen(key: ValueKey<String>('reopened')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bookCard =
          find.byKey(ValueKey<String>('shelf-book-${savedBook.id}'));
      await tester.scrollUntilVisible(
        bookCard,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(bookCard);
      await tester.pumpAndSettle();
      await tester.tap(bookCard);
      await tester.pumpAndSettle();

      // Reopened directly from shelf — zero picker calls, zero AI calls.
      expect(pdf.pickCalls, 1);
      expect(ai.inspections, 0);
      expect(
        find.byKey(const ValueKey<String>('pdf-study-selected')),
        findsOneWidget,
      );

      // Return to shelf and delete the saved book.
      await tester.tap(find.byKey(const ValueKey<String>('pdf-switch-book')));
      await tester.pumpAndSettle();
      final deleteBtn = find.byKey(
        ValueKey<String>('shelf-remove-book-${savedBook.id}'),
      );
      await tester.scrollUntilVisible(
        deleteBtn,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(deleteBtn);
      await tester.pumpAndSettle();
      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();

      expect(services.shelf.books, isEmpty);
      expect(
        find.byKey(const ValueKey<String>('pdf-saved-bookshelf')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'toggling pdf-mark-page-1 updates progress, topic pill, and filter chips',
    (WidgetTester tester) async {
      final pdf = CountingPdfService();
      final ai = CountingAiTeacher();
      final services = await _makeServices(pdf: pdf, ai: ai);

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

      final savedBookId = services.shelf.books.single.id;
      expect(find.text('0 / 4 pages studied'), findsOneWidget);

      final markPage1 = find.byKey(const ValueKey<String>('pdf-mark-page-1'));
      await tester.scrollUntilVisible(
        markPage1,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(markPage1);
      await tester.pumpAndSettle();
      await tester.tap(markPage1);
      await tester.pumpAndSettle();

      expect(services.shelf.isBookPageStudied(savedBookId, 1), isTrue);

      // Add a stored topic on page 1 and confirm it renders on the card.
      await services.shelf.markBookPageStudied(
        savedBookId,
        1,
        studied: true,
        topic: 'Light Reactions',
      );
      await tester.pumpAndSettle();
      expect(find.text('Light Reactions'), findsOneWidget);

      // Scroll back to progress card & test filter chips.
      final studiedFilter =
          find.byKey(const ValueKey<String>('pdf-filter-studied'));
      await tester.scrollUntilVisible(
        studiedFilter,
        -160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(studiedFilter);
      await tester.pumpAndSettle();
      expect(find.text('1 / 4 pages studied'), findsOneWidget);

      await tester.tap(studiedFilter);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('pdf-page-1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('pdf-page-2')), findsNothing);

      final unstudiedFilter =
          find.byKey(const ValueKey<String>('pdf-filter-unstudied'));
      await tester.ensureVisible(unstudiedFilter);
      await tester.pumpAndSettle();
      await tester.tap(unstudiedFilter);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('pdf-page-1')), findsNothing);
      expect(find.byKey(const ValueKey<String>('pdf-page-2')), findsOneWidget);

      final allFilter = find.byKey(const ValueKey<String>('pdf-filter-all'));
      await tester.ensureVisible(allFilter);
      await tester.pumpAndSettle();
      await tester.tap(allFilter);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('pdf-page-1')), findsOneWidget);

      expect(ai.inspections, 0);
    },
  );

  testWidgets(
    'initialBookId opens directly, pre-selects lastStudiedPage without AI, and forwards shelfBookId to ExplainScreen',
    (WidgetTester tester) async {
      final pdf = CountingPdfService();
      final ai = CountingAiTeacher();
      final services = await _makeServices(pdf: pdf, ai: ai);

      final saved = await services.shelf.saveBook(
        CountingPdfService.sampleBook,
        subject: 'Science',
      );
      await services.shelf.markBookPageStudied(
        saved.id,
        2,
        studied: true,
        topic: 'Leaf Stomata',
      );

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: PdfReaderScreen(
              subject: 'Science',
              initialBookId: saved.id,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(pdf.pickCalls, 0);
      expect(ai.inspections, 0);
      final studyBtn = find.byKey(const ValueKey<String>('pdf-study-selected'));
      expect(studyBtn, findsOneWidget);
      expect(tester.widget<FilledButton>(studyBtn).onPressed, isNotNull);
      expect(find.text('Study page 2'), findsOneWidget);

      // Tap explicit study CTA -> opens ExplainScreen carrying shelfBookId.
      await tester.tap(studyBtn);
      await tester.pumpAndSettle();
      expect(find.byType(ExplainScreen), findsOneWidget);
      final explain = tester.widget<ExplainScreen>(find.byType(ExplainScreen));
      expect(explain.shelfBookId, saved.id);
      expect(explain.pageNumber, 2);
      expect(ai.inspections, 1);
    },
  );

  testWidgets(
    'narrow 360x740 at 1.3x Bangla renders Bookshelf and Studied progress with zero overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final pdf = CountingPdfService();
      final ai = CountingAiTeacher();
      final services = await _makeServices(pdf: pdf, ai: ai, isBangla: true);
      final saved = await services.shelf.saveBook(
        CountingPdfService.sampleBook,
        subject: 'Science',
      );
      await services.shelf.markBookPageStudied(
        saved.id,
        1,
        studied: true,
        topic: 'সালোকসংশ্লেষ',
      );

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
      expect(find.textContaining('৩০ MB'), findsNothing);

      final shelf = find.byKey(const ValueKey<String>('pdf-saved-bookshelf'));
      await tester.scrollUntilVisible(
        shelf,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(shelf, findsOneWidget);

      final bookCard = find.byKey(ValueKey<String>('shelf-book-${saved.id}'));
      await tester.scrollUntilVisible(
        bookCard,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(bookCard);
      await tester.pumpAndSettle();
      await tester.tap(bookCard);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final filterStudied =
          find.byKey(const ValueKey<String>('pdf-filter-studied'));
      await tester.scrollUntilVisible(
        filterStudied,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      expect(filterStudied, findsOneWidget);

      final markPage1 = find.byKey(const ValueKey<String>('pdf-mark-page-1'));
      await tester.scrollUntilVisible(
        markPage1,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      expect(markPage1, findsOneWidget);
      expect(find.text('সালোকসংশ্লেষ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
