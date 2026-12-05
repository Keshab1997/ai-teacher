import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/screens/home_screen.dart';
import 'package:ai_teacher/screens/pdf_reader_screen.dart';
import 'package:ai_teacher/screens/scan_screen.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'page_study_test.dart' show PageTeacher, LocalImagePicker, studyServices;

SupabaseSessionService _sessionFor(String userId) => SupabaseSessionService(
    supabaseUrl: 'https://example.supabase.co', anonKey: 'public-test-key')
  ..adoptSession(SupabaseSession(
    accessToken: 'test-token',
    refreshToken: 'refresh',
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    userId: userId,
  ));

const ImportedPdf _bookPdf = ImportedPdf(
  fileName: 'Science book.pdf',
  pageCount: 4,
  pages: <PdfPageText>[
    PdfPageText(pageNumber: 1, text: 'First page: plants and sunlight.'),
    PdfPageText(pageNumber: 2, text: 'Second page: leaves make food.'),
    PdfPageText(pageNumber: 3, text: 'Third page: water and roots.'),
    PdfPageText(pageNumber: 4, text: 'Premium page.'),
  ],
);

Future<void> _pickGalleryPage(
    WidgetTester tester, TeacherServices services) async {
  await tester.scrollUntilVisible(find.text(services.strings.gallery), 200,
      scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.text(services.strings.gallery));
  await tester.pumpAndSettle();
  await tester.tap(find.text(services.strings.gallery));
  await tester.pumpAndSettle();
}

Future<void> _pumpAt(
  WidgetTester tester, {
  required TeacherServices services,
  required Widget child,
  bool bangla = false,
  Size viewport = const Size(800, 600),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  if (bangla) await services.preferences.setBangla(true);
  await tester.pumpWidget(TeacherScope(
    services: services,
    child: MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
            size: viewport, textScaler: TextScaler.linear(textScale)),
        child: child,
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('scan-study-photo saves the photographed page on the shelf',
      (tester) async {
    final ai = PageTeacher();
    final services = await studyServices(ai);
    final picker = LocalImagePicker();
    await _pumpAt(tester,
        services: services,
        child: ScanScreen(subject: 'Science', picker: picker));
    expect(services.shelf.scanImages, isEmpty);
    await _pickGalleryPage(tester, services);
    expect(find.byKey(const ValueKey<String>('scan-page-preview')),
        findsOneWidget);
    expect(ai.inspections, 0);
    await tester.enterText(find.byType(TextField), 'Chapter 4 Q2');
    await tester.tap(find.byKey(const ValueKey<String>('scan-study-photo')));
    await tester.pumpAndSettle();
    expect(ai.inspections, 0);
    expect(find.byType(ChatStudioScreen), findsOneWidget);
    expect(services.shelf.scanImages, hasLength(1));
    final entry = services.shelf.scanImages.single;
    expect(entry.subject, 'Science');
    expect(entry.title, 'Chapter 4 Q2');
    expect(entry.studied, isTrue);
    expect(await services.shelf.readScanImageBytes(entry), picker.bytes);
    await tester.tap(find.byKey(const ValueKey('quick-explain-page')));
    await tester.pumpAndSettle();
    expect(ai.images.single, picker.bytes);
  });

  testWidgets('saved pages shelf appears on revisit and reloads in one tap',
      (tester) async {
    final ai = PageTeacher();
    final services = await studyServices(ai);
    final picker = LocalImagePicker();
    await _pumpAt(tester,
        services: services,
        child: ScanScreen(subject: 'Science', picker: picker));
    await _pickGalleryPage(tester, services);
    await tester.tap(find.byKey(const ValueKey<String>('scan-study-photo')));
    await tester.pumpAndSettle();
    expect(find.byType(ChatStudioScreen), findsOneWidget);
    final id = services.shelf.scanImages.single.id;

    // Back on ScanScreen the shelf section lists the saved page.
    await tester.pageBack();
    await tester.pumpAndSettle();
    final section = find.byKey(const ValueKey<String>('scan-saved-pages'));
    await tester.scrollUntilVisible(section, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(section, findsOneWidget);
    final card = find.byKey(ValueKey<String>('saved-scan-$id'));
    await tester.scrollUntilVisible(card, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);

    // One tap reloads the saved bytes into the preview without any picker.
    await tester.tap(card);
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey<String>('scan-page-preview'));
    await tester.scrollUntilVisible(preview, -300,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(preview, findsOneWidget);
    expect(ai.inspections, 0);
    await tester.tap(find.byKey(const ValueKey<String>('scan-study-photo')));
    await tester.pumpAndSettle();
    expect(ai.inspections, 0);
    await tester.tap(find.byKey(const ValueKey('quick-explain-page')));
    await tester.pumpAndSettle();
    expect(ai.images.last, picker.bytes);
    // Reused the same shelf entry instead of saving a duplicate.
    expect(services.shelf.scanImages, hasLength(1));
    expect(services.shelf.scanImages.single.id, id);
    expect(find.byType(ChatStudioScreen), findsOneWidget);
  });

  testWidgets('studied toggle and delete work from the shelf cards',
      (tester) async {
    final services = await studyServices(PageTeacher());
    final saved = await services.shelf.saveScanImage(
      LocalImagePicker().bytes,
      subject: 'Physical Science',
      title: 'Light Reflection',
    );
    await _pumpAt(tester,
        services: services, child: ScanScreen(picker: LocalImagePicker()));
    final card = find.byKey(ValueKey<String>('saved-scan-${saved.id}'));
    await tester.scrollUntilVisible(card, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();

    final toggle =
        find.byKey(ValueKey<String>('scan-mark-studied-${saved.id}'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(services.shelf.findScanImage(saved.id)?.studied, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(services.shelf.findScanImage(saved.id)?.studied, isFalse);

    final delete =
        find.byKey(ValueKey<String>('scan-remove-saved-${saved.id}'));
    await tester.ensureVisible(delete);
    await tester.pumpAndSettle();
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(services.shelf.scanImages, isEmpty);
    expect(
        find.byKey(const ValueKey<String>('scan-saved-pages')), findsNothing);
  });

  test('shelf scan images are isolated per account scope', () async {
    final services = await studyServices(PageTeacher());
    final sessionA = _sessionFor('student-a');
    final sessionB = _sessionFor('student-b');
    addTearDown(sessionA.dispose);
    addTearDown(sessionB.dispose);
    services.shelf.bindSession(sessionA);
    await services.shelf.saveScanImage(LocalImagePicker().bytes,
        subject: 'Science', title: 'Mine');
    expect(services.shelf.scanImages, hasLength(1));
    expect(services.shelf.activeOwnerScope, 'student-a');

    // Switching account shows an empty shelf and never leaks student-a data.
    services.shelf.bindSession(sessionB);
    expect(services.shelf.activeOwnerScope, 'student-b');
    expect(services.shelf.scanImages, isEmpty);

    // Switching back restores the saved page.
    services.shelf.bindSession(sessionA);
    expect(services.shelf.scanImages, hasLength(1));
    expect(services.shelf.scanImages.single.title, 'Mine');

    // Purging another account never touches student-a's shelf.
    await services.shelf.purgeAccount('student-b');
    expect(services.shelf.scanImages, hasLength(1));
  });

  testWidgets(
      'home shows bookshelf resume card with progress and opens the book',
      (tester) async {
    final services = await studyServices(PageTeacher());
    await _pumpAt(tester, services: services, child: const HomeScreen());
    expect(find.byKey(const ValueKey<String>('home-bookshelf-resume')),
        findsNothing);

    final book = await services.shelf.saveBook(_bookPdf, subject: 'Science');
    await services.shelf.markBookPageStudied(book.id, 1);
    await services.shelf.markBookPageStudied(book.id, 2);
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey<String>('home-bookshelf-resume'));
    await tester.scrollUntilVisible(card, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    expect(find.text('Science book.pdf'), findsOneWidget);
    expect(find.text('2/4 studied \u2713'), findsOneWidget);
    final progress = tester.widget<LinearProgressIndicator>(find.descendant(
        of: card, matching: find.byType(LinearProgressIndicator)));
    expect(progress.value, closeTo(0.5, 0.001));

    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byType(PdfReaderScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scan shelf + home resume fit 320x640 at 1.3x in Bangla',
      (tester) async {
    final services = await studyServices(PageTeacher());
    await services.shelf.saveScanImage(LocalImagePicker().bytes,
        subject: 'Science', title: 'Algebra page');
    await services.shelf.saveScanImage(LocalImagePicker().bytes,
        subject: 'Bengali', title: ' Kobita', studied: true);
    final book = await services.shelf.saveBook(_bookPdf, subject: 'Science');
    await services.shelf.markBookPageStudied(book.id, 3);

    await _pumpAt(tester,
        services: services,
        bangla: true,
        viewport: const Size(320, 640),
        textScale: 1.3,
        child: ScanScreen(picker: LocalImagePicker()));
    await tester.pumpAndSettle();
    final section = find.byKey(const ValueKey<String>('scan-saved-pages'));
    await tester.scrollUntilVisible(section, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(section, findsOneWidget);
    expect(tester.takeException(), isNull);

    await _pumpAt(tester,
        services: services,
        bangla: true,
        viewport: const Size(320, 640),
        textScale: 1.3,
        child: const HomeScreen());
    await tester.pumpAndSettle();
    final resume = find.byKey(const ValueKey<String>('home-bookshelf-resume'));
    await tester.scrollUntilVisible(resume, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(resume, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
