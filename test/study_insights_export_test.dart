import 'package:ai_teacher/models/homework_task.dart';
import 'package:ai_teacher/models/scan_record.dart';
import 'package:ai_teacher/screens/history_screen.dart';
import 'package:ai_teacher/screens/lesson_reading_screen.dart';
import 'package:ai_teacher/screens/profile_screen.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_charts_stats_kit/smart_charts_stats_kit.dart';
import 'package:smart_pdf_export_kit/smart_pdf_export_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_streaks_gamify_kit/smart_streaks_gamify_kit.dart';

import 'page_study_test.dart' show LocalPdf, PageTeacher;

Future<TeacherServices> _buildServices({
  required PageTeacher ai,
  required bool bangla,
  List<ScanRecord> seededScans = const <ScanRecord>[],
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
    preferences: AppPreferences.inMemory(isBangla: bangla),
    pulseController: pulse,
    reviewController: review,
    ai: ai,
    pdf: LocalPdf(),
    scans: ScanStore(seeded: seededScans),
  );
  return services;
}

List<String> _installClipboardRecorder() {
  final copied = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform,
          (MethodCall call) async {
    if (call.method == 'Clipboard.setData') {
      final args = call.arguments as Map<dynamic, dynamic>?;
      final text = args?['text'] as String?;
      if (text != null) copied.add(text);
    }
    return null;
  });
  addTearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });
  return copied;
}

void main() {
  testWidgets(
      'HistoryScreen matches Bangla & ASCII digits interchangeably and toggles Newest/Oldest',
      (WidgetTester tester) async {
    final ai = PageTeacher();
    final older = ScanRecord(
      id: ScanStore.newId(),
      title: 'Photosynthesis Notes',
      subject: 'Science',
      source: 'pdf',
      extractedText: 'Plants make food using sunlight.',
      explanation: 'Chlorophyll captures sunlight.',
      createdAtIso: '2026-11-20T10:00:00Z',
      pageNumber: 24,
      messages: const <Map<String, String>>[
        <String, String>{'role': 'user', 'text': 'Why do leaves look green?'},
        <String, String>{
          'role': 'assistant',
          'text': 'Because of chlorophyll.'
        },
      ],
    );
    final newer = ScanRecord(
      id: ScanStore.newId(),
      title: 'অধ্যায় ২৪ আলোর প্রতিফলন',
      subject: 'Physical Science',
      source: 'scan',
      extractedText: 'আলোর প্রতিফলন ও প্রতিসরণ অনুশীলন।',
      explanation: 'আপতন কোণ ও প্রতিফলন কোণ সমান।',
      createdAtIso: '2026-11-28T10:00:00Z',
      pageNumber: 9,
    );
    final unrelated = ScanRecord(
      id: ScanStore.newId(),
      title: 'Mughal Architecture',
      subject: 'History',
      source: 'scan',
      extractedText: 'Monuments and trade routes.',
      explanation: 'Key historical landmarks.',
      createdAtIso: '2026-11-25T10:00:00Z',
      pageNumber: 71,
    );

    final services = await _buildServices(
      ai: ai,
      bangla: false,
      seededScans: <ScanRecord>[older, unrelated, newer],
    );

    await tester.pumpWidget(
      TeacherScope(
        services: services,
        child:
            MaterialApp(theme: AppTheme.light(), home: const HistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Default sort is Newest first: newer appears above older.
    expect(find.text('Newest'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('অধ্যায় ২৪ আলোর প্রতিফলন')).dy,
      lessThan(tester.getTopLeft(find.text('Photosynthesis Notes')).dy),
    );

    // Toggle sort to Oldest first: older appears above newer.
    await tester.tap(find.byKey(const ValueKey<String>('saved-lesson-sort')));
    await tester.pumpAndSettle();
    expect(find.text('Oldest'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Photosynthesis Notes')).dy,
      lessThan(tester.getTopLeft(find.text('অধ্যায় ২৪ আলোর প্রতিফলন')).dy),
    );

    // Bangla digits "২৪" match ASCII pageNumber: 24 AND Bangla title "২৪".
    await tester.enterText(
      find.byKey(const ValueKey<String>('saved-lesson-search')),
      '২৪',
    );
    await tester.pumpAndSettle();
    expect(find.text('Photosynthesis Notes'), findsOneWidget);
    expect(find.text('অধ্যায় ২৪ আলোর প্রতিফলন'), findsOneWidget);
    expect(find.text('Mughal Architecture'), findsNothing);

    // ASCII digits "24" also match Bangla title "২৪" AND pageNumber: 24.
    await tester.enterText(
      find.byKey(const ValueKey<String>('saved-lesson-search')),
      '24',
    );
    await tester.pumpAndSettle();
    expect(find.text('Photosynthesis Notes'), findsOneWidget);
    expect(find.text('অধ্যায় ২৪ আলোর প্রতিফলন'), findsOneWidget);
    expect(find.text('Mughal Architecture'), findsNothing);

    // Zero AI calls during searching or sorting.
    expect(ai.inspections, 0);
    expect(ai.subjects, isEmpty);
  });

  testWidgets(
      'SavedLessonScreen copies notes and exports valid %PDF bytes with zero AI calls',
      (WidgetTester tester) async {
    final copied = _installClipboardRecorder();
    final ai = PageTeacher();
    final record = ScanRecord(
      id: ScanStore.newId(),
      title: 'Solar System Overview',
      subject: 'Science',
      source: 'pdf',
      extractedText: 'Eight planets orbit the Sun.',
      explanation: 'Mercury is closest to the Sun.',
      createdAtIso: '2026-11-29T12:00:00Z',
      pageNumber: 12,
      messages: const <Map<String, String>>[
        <String, String>{'role': 'user', 'text': 'Which planet is largest?'},
        <String, String>{
          'role': 'assistant',
          'text': 'Jupiter is the largest.'
        },
      ],
    );
    final services = await _buildServices(
      ai: ai,
      bangla: false,
      seededScans: <ScanRecord>[record],
    );

    Uint8List? exportedBytes;
    String? exportedFileName;

    await tester.pumpWidget(
      TeacherScope(
        services: services,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: SavedLessonScreen(
            record: record,
            onPdfExported: (Uint8List bytes, String fileName) async {
              exportedBytes = bytes;
              exportedFileName = fileName;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Copy formatted notes via AppBar action.
    await tester.tap(
      find.byKey(const ValueKey<String>('saved-lesson-copy-notes')),
    );
    await tester.pumpAndSettle();
    expect(copied, isNotEmpty);
    expect(copied.last, contains('Solar System Overview'));
    expect(copied.last, contains('Jupiter is the largest.'));
    expect(find.text('Study notes copied.'), findsOneWidget);

    // Export offline A4 PDF via PdfExportButton.
    expect(find.byType(PdfExportButton), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('saved-lesson-export-pdf')),
    );
    await tester.pumpAndSettle();

    expect(exportedBytes, isNotNull);
    expect(exportedBytes!.length, greaterThan(100));
    expect(String.fromCharCodes(exportedBytes!.take(4)), '%PDF');
    expect(exportedFileName, endsWith('.pdf'));
    expect(ai.inspections, 0);
    expect(ai.subjects, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'LessonReadingScreen copies notes, exports %PDF bytes and keeps zero-AI read-only guards',
      (WidgetTester tester) async {
    final copied = _installClipboardRecorder();
    final ai = PageTeacher();
    final services = await _buildServices(ai: ai, bangla: true);

    Uint8List? exportedBytes;
    String? exportedFileName;

    await tester.pumpWidget(
      TeacherScope(
        services: services,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: LessonReadingScreen(
            subject: 'বিজ্ঞান',
            topic: 'সালোকসংশ্লেষ',
            owner: services.supabase?.userId,
            messages: const <Map<String, String>>[
              <String, String>{'role': 'user', 'text': 'পাতা সবুজ কেন?'},
              <String, String>{
                'role': 'assistant',
                'text': 'ক্লোরোফিলের কারণে পাতা সবুজ দেখায়।',
              },
            ],
            onPdfExported: (Uint8List bytes, String fileName) async {
              exportedBytes = bytes;
              exportedFileName = fileName;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Font resize buttons still work cleanly.
    await tester.tap(find.byKey(const ValueKey('reading-larger')));
    await tester.pumpAndSettle();
    expect(find.text('18'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reading-smaller')));
    await tester.pumpAndSettle();
    expect(find.text('17'), findsOneWidget);

    // Copy notes via AppBar action.
    await tester.tap(find.byKey(const ValueKey('reading-copy-notes')));
    await tester.pumpAndSettle();
    expect(copied, isNotEmpty);
    expect(copied.last, contains('বিজ্ঞান'));
    expect(copied.last, contains('সালোকসংশ্লেষ'));
    expect(copied.last, contains('ক্লোরোফিলের কারণে পাতা সবুজ দেখায়।'));

    // Export offline PDF via PdfExportButton.
    expect(find.byType(PdfExportButton), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('reading-export-pdf')));
    await tester.pumpAndSettle();

    expect(exportedBytes, isNotNull);
    expect(exportedBytes!.length, greaterThan(100));
    expect(String.fromCharCodes(exportedBytes!.take(4)), '%PDF');
    expect(exportedFileName, endsWith('.pdf'));
    expect(ai.inspections, 0);
    expect(ai.subjects, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final bangla in <bool>[false, true]) {
    testWidgets(
        'ProfileScreen renders StreakBannerCard and SmartDonutChart in ${bangla ? 'Bangla' : 'English'} without narrow overflow',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(640, 1400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ai = PageTeacher();
      final services = await _buildServices(
        ai: ai,
        bangla: bangla,
        seededScans: <ScanRecord>[
          ScanRecord(
            id: ScanStore.newId(),
            title: 'Light Reflection',
            subject: 'Science',
            source: 'scan',
            extractedText: 'Angle of incidence equals angle of reflection.',
            explanation: 'Laws of reflection explained.',
            createdAtIso: '2026-11-28T10:00:00Z',
          ),
          ScanRecord(
            id: ScanStore.newId(),
            title: 'Health Habits',
            subject: 'Health and Physical Education',
            source: 'scan',
            extractedText: 'Daily exercise keeps us healthy.',
            explanation: 'Simple daily habits.',
            createdAtIso: '2026-11-29T10:00:00Z',
          ),
        ],
      );
      await services.streakController!.recordActivity(xp: 25);
      await services.homework.add(
        HomeworkTask(
          id: ScanStore.newId(),
          title: 'Ohm Law Drill',
          subject: 'Physical Science',
          questions: const <HomeworkQuestion>[
            HomeworkQuestion(
              id: 1,
              prompt: 'State V = IR',
              hint: 'Voltage and current',
            ),
            HomeworkQuestion(
              id: 2,
              prompt: 'SI unit of R?',
              hint: 'Ohm',
            ),
            HomeworkQuestion(
              id: 3,
              prompt: '3/5 - 1/5 = ?',
              hint: 'Subtract numerators',
            ),
          ],
          lessonContext: 'Fractions',
          studentContext: 'Class 6',
          createdAtIso: '2026-11-29T11:00:00Z',
        ),
      );

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (BuildContext context, Widget? child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.35),
              ),
              child: child!,
            ),
            home: const ProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll down to ensure StreakBannerCard, heading, and SmartDonutChart lay out cleanly.
      await tester.scrollUntilVisible(
        find.byType(StreakBannerCard),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.byType(StreakBannerCard), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text(bangla ? 'বিষয়ভিত্তিক পড়াশোনা' : 'Study by subject'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.text(bangla ? 'বিষয়ভিত্তিক পড়াশোনা' : 'Study by subject'),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.byType(SmartDonutChart),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.byType(SmartDonutChart), findsOneWidget);
      final donut =
          tester.widget<SmartDonutChart>(find.byType(SmartDonutChart));
      expect(donut.currencySymbol, isEmpty);
      expect(donut.bangla, bangla);
      expect(donut.slices.length, 3);
      expect(find.textContaining('₹'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
