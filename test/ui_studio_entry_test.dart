import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:ai_teacher/models/scan_record.dart';
import 'package:ai_teacher/screens/home_screen.dart';
import 'package:ai_teacher/screens/pdf_reader_screen.dart';
import 'package:ai_teacher/screens/scan_screen.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:ai_teacher/widgets/study_surfaces.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smart_help_faq_kit/smart_help_faq_kit.dart';
import 'package:smart_image_prep_kit/smart_image_prep_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_state_views_kit/smart_state_views_kit.dart';
import 'package:smart_streaks_gamify_kit/smart_streaks_gamify_kit.dart';

int _crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      if ((crc & 1) != 0) {
        crc = (crc >>> 1) ^ 0xEDB88320;
      } else {
        crc = crc >>> 1;
      }
    }
  }
  return crc ^ 0xFFFFFFFF;
}

List<int> _pngChunk(String type, List<int> data) {
  final body = <int>[...type.codeUnits, ...data];
  final header = ByteData(4)..setUint32(0, data.length);
  final crc = ByteData(4)..setUint32(0, _crc32(body));
  return <int>[
    ...header.buffer.asUint8List(),
    ...body,
    ...crc.buffer.asUint8List(),
  ];
}

Uint8List _makePng(int width, int height) {
  final rawScanlines = BytesBuilder();
  for (var y = 0; y < height; y++) {
    rawScanlines.addByte(0);
    for (var x = 0; x < width; x++) {
      final isInk = (x % 6 < 2) && (y % 5 < 2);
      rawScanlines.addByte(isInk ? 24 : 240);
      rawScanlines.addByte(isInk ? 28 : 235);
      rawScanlines.addByte(isInk ? 44 : 225);
    }
  }
  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 2)
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  final idat = zlib.encode(rawScanlines.toBytes());
  return Uint8List.fromList(<int>[
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    ..._pngChunk('IHDR', ihdr.buffer.asUint8List()),
    ..._pngChunk('IDAT', idat),
    ..._pngChunk('IEND', const <int>[]),
  ]);
}

class FakeStudioPicker extends ImagePicker {
  FakeStudioPicker(this.bytes);

  final Uint8List bytes;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    return XFile.fromData(bytes,
        name: 'chapter_page.png', mimeType: 'image/png');
  }
}

class FakeStudioPdf extends PdfImportService {
  @override
  Future<ImportedPdf?> pickAndExtract({int maxPages = 500}) async {
    return const ImportedPdf(
      fileName: 'Class 8 Science.pdf',
      pageCount: 4,
      pages: <PdfPageText>[
        PdfPageText(
          pageNumber: 1,
          text:
              'Chapter 1: Photosynthesis converts sunlight into chemical energy.',
        ),
        PdfPageText(
          pageNumber: 2,
          text:
              'Chapter 2: Leaves take in carbon dioxide through tiny stomata.',
        ),
        PdfPageText(
          pageNumber: 3,
          text: '',
        ),
        PdfPageText(
          pageNumber: 4,
          text: 'Chapter 4: Practice review questions for Deepa Pro.',
        ),
      ],
    );
  }
}

Future<TeacherServices> _makeStudioServices({
  required bool isBangla,
  bool withSavedLesson = false,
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
  final services = await TeacherServices.forShots(
    preferences: AppPreferences.inMemory(isBangla: isBangla),
    pulseController: pulse,
    reviewController: review,
    pdf: FakeStudioPdf(),
  );
  if (withSavedLesson) {
    await services.scans.add(
      const ScanRecord(
        id: 'studio-rec-1',
        title: 'Photosynthesis Basics',
        subject: 'Science',
        source: 'pdf',
        extractedText: 'Plants make food using sunlight and water.',
        explanation: 'Sunlight powers glucose formation inside leaves.',
        createdAtIso: '2026-06-01T10:00:00Z',
        pageNumber: 4,
      ),
    );
  }
  return services;
}

Future<void> _pumpStudioScreen(
  WidgetTester tester, {
  required TeacherServices services,
  required Widget child,
  required ThemeData theme,
  required Size viewportSize,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = viewportSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    TeacherScope(
      services: services,
      child: MaterialApp(
        theme: theme,
        home: MediaQuery(
          data: MediaQueryData(
            size: viewportSize,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  expect(tester.takeException(), isNull);
}

void main() {
  group('Warm Study Studio — HomeScreen', () {
    for (final dark in const <bool>[false, true]) {
      for (final bn in const <bool>[false, true]) {
        testWidgets(
          'renders cleanly in ${dark ? 'dark' : 'light'} ${bn ? 'BN' : 'EN'} at 320x640 (1.3x)',
          (WidgetTester tester) async {
            final services = await _makeStudioServices(isBangla: bn);
            await _pumpStudioScreen(
              tester,
              services: services,
              child: const HomeScreen(),
              theme: dark ? AppTheme.dark() : AppTheme.light(),
              viewportSize: const Size(320, 640),
              textScale: 1.3,
            );

            expect(find.byType(StudyPageBackground), findsOneWidget);
            expect(find.byType(StudyHeroBanner), findsOneWidget);
            expect(find.byType(StreakCompactChip), findsOneWidget);
            expect(
              find.byKey(const ValueKey<String>('home-language-toggle')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey<String>('home-quota-pill')),
              findsOneWidget,
            );

            await tester.scrollUntilVisible(
              find.byKey(const ValueKey<String>('home-upload-pdf')),
              160,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.byType(StudySurfaceCard), findsWidgets);
            expect(
              find.byKey(const ValueKey<String>('home-upload-pdf')),
              findsOneWidget,
            );
            await tester.scrollUntilVisible(
              find.byKey(const ValueKey<String>('home-scan-page')),
              160,
              scrollable: find.byType(Scrollable).first,
            );
            expect(
              find.byKey(const ValueKey<String>('home-scan-page')),
              findsOneWidget,
            );

            await tester.scrollUntilVisible(
              find.byType(QuickTipBanner),
              160,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.byType(QuickTipBanner), findsOneWidget);

            await tester.scrollUntilVisible(
              find.byType(SmartEmptyStateView),
              180,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.byType(SmartEmptyStateView), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets(
      'shows Continue Lesson card with SubjectAccentBadge and live language toggle',
      (WidgetTester tester) async {
        final services = await _makeStudioServices(
          isBangla: false,
          withSavedLesson: true,
        );
        await _pumpStudioScreen(
          tester,
          services: services,
          child: const HomeScreen(),
          theme: AppTheme.light(),
          viewportSize: const Size(360, 740),
          textScale: 1.3,
        );

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('continue-lesson')),
          140,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.byKey(const ValueKey<String>('continue-lesson')),
          findsOneWidget,
        );
        expect(find.byType(SubjectAccentBadge), findsOneWidget);
        expect(find.text('Continue learning'), findsOneWidget);

        final langToggle = find.byKey(
          const ValueKey<String>('home-language-toggle'),
        );
        await tester.scrollUntilVisible(
          langToggle,
          -180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(langToggle);
        await tester.pumpAndSettle();
        await tester.tap(langToggle);
        await tester.pumpAndSettle();

        expect(services.isBangla, isTrue);
        await tester.scrollUntilVisible(
          find.text('আবার পড়ো'),
          140,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('আবার পড়ো'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('PDF আপলোড করো'),
          140,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('PDF আপলোড করো'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Warm Study Studio — ScanScreen', () {
    final testPng = _makePng(40, 40);

    for (final dark in const <bool>[false, true]) {
      for (final bn in const <bool>[false, true]) {
        testWidgets(
          'renders empty viewfinder & captured preview cleanly in ${dark ? 'dark' : 'light'} ${bn ? 'BN' : 'EN'} at 360x740 (1.3x)',
          (WidgetTester tester) async {
            final services = await _makeStudioServices(isBangla: bn);
            final picker = FakeStudioPicker(testPng);
            await _pumpStudioScreen(
              tester,
              services: services,
              child: ScanScreen(picker: picker),
              theme: dark ? AppTheme.dark() : AppTheme.light(),
              viewportSize: const Size(360, 740),
              textScale: 1.3,
            );

            expect(find.byType(StudyPageBackground), findsOneWidget);
            expect(find.byType(StudyHeroBanner), findsOneWidget);
            expect(find.byType(StudySurfaceCard), findsWidgets);

            final studyBtn =
                find.byKey(const ValueKey<String>('scan-study-photo'));
            expect(tester.widget<FilledButton>(studyBtn).onPressed, isNull);

            final galleryBtn = find.text(services.strings.gallery);
            await tester.ensureVisible(galleryBtn);
            await tester.pumpAndSettle();
            await tester.tap(galleryBtn);
            await tester.pumpAndSettle();

            expect(
              find.byKey(const ValueKey<String>('scan-page-preview')),
              findsOneWidget,
            );
            expect(find.byType(ImagePrepModeSelector), findsOneWidget);
            expect(find.byType(ImagePrepStatsBadge), findsOneWidget);
            expect(tester.widget<FilledButton>(studyBtn).onPressed, isNotNull);

            final scienceChip = find.widgetWithText(FilterChip, 'Science');
            await tester.scrollUntilVisible(
              scienceChip,
              140,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.ensureVisible(scienceChip);
            await tester.pumpAndSettle();
            expect(find.byType(FilterChip), findsWidgets);
            await tester.tap(scienceChip);
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets(
      'empty ScanScreen fits 320x640 with 1.3x Bangla without overflow',
      (WidgetTester tester) async {
        final services = await _makeStudioServices(isBangla: true);
        await _pumpStudioScreen(
          tester,
          services: services,
          child: ScanScreen(picker: FakeStudioPicker(testPng)),
          theme: AppTheme.dark(),
          viewportSize: const Size(320, 640),
          textScale: 1.3,
        );

        expect(find.byType(StudySurfaceCard), findsWidgets);
        expect(
          find.byKey(const ValueKey<String>('scan-study-photo')),
          findsOneWidget,
        );
      },
    );
  });

  group('Warm Study Studio — PdfReaderScreen', () {
    for (final dark in const <bool>[false, true]) {
      for (final bn in const <bool>[false, true]) {
        testWidgets(
          'renders empty book corner and loaded PDF cards in ${dark ? 'dark' : 'light'} ${bn ? 'BN' : 'EN'} at 320x640 (1.3x)',
          (WidgetTester tester) async {
            final services = await _makeStudioServices(isBangla: bn);
            await _pumpStudioScreen(
              tester,
              services: services,
              child: const PdfReaderScreen(),
              theme: dark ? AppTheme.dark() : AppTheme.light(),
              viewportSize: const Size(320, 640),
              textScale: 1.3,
            );

            expect(find.byType(StudyPageBackground), findsOneWidget);
            expect(find.byType(StudyHeroBanner), findsOneWidget);
            expect(find.byType(StudySurfaceCard), findsWidgets);

            await tester.scrollUntilVisible(
              find.byType(SmartEmptyStateView),
              160,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.byType(SmartEmptyStateView), findsOneWidget);

            final pickButton = find.byTooltip(services.strings.pickPdf);
            await tester.scrollUntilVisible(
              pickButton,
              -180,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.ensureVisible(pickButton);
            await tester.pumpAndSettle();
            await tester.tap(pickButton);
            await tester.pumpAndSettle();

            final studyBtn = find.byKey(
              const ValueKey<String>('pdf-study-selected'),
            );
            expect(studyBtn, findsOneWidget);
            expect(tester.widget<FilledButton>(studyBtn).onPressed, isNull);

            final pageTwo = find.byKey(const ValueKey<String>('pdf-page-2'));
            await tester.scrollUntilVisible(
              pageTwo,
              140,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.ensureVisible(pageTwo);
            await tester.pumpAndSettle();
            expect(pageTwo, findsOneWidget);
            expect(find.byType(StudyIconBadge), findsWidgets);

            await tester.tap(pageTwo);
            await tester.pumpAndSettle();

            expect(find.byIcon(Icons.check_circle_rounded), findsWidgets);
            expect(tester.widget<FilledButton>(studyBtn).onPressed, isNotNull);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}
