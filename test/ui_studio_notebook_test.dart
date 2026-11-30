import 'package:ai_teacher/models/homework_task.dart';
import 'package:ai_teacher/models/scan_record.dart';
import 'package:ai_teacher/screens/history_screen.dart';
import 'package:ai_teacher/screens/homework_screen.dart';
import 'package:ai_teacher/screens/revision_deck_screen.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:ai_teacher/widgets/study_surfaces.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_quiz_flashcard_kit/smart_quiz_flashcard_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_state_views_kit/smart_state_views_kit.dart';

import 'page_study_test.dart' show LocalPdf, PageTeacher;

List<ScanRecord> _sampleScans() => const <ScanRecord>[
      ScanRecord(
        id: '11111111-1111-4111-8111-111111111111',
        title: 'Photosynthesis & Leaf Structure',
        subject: 'Science',
        source: 'pdf',
        extractedText: 'Chlorophyll captures sunlight to produce glucose.',
        explanation: 'Plants convert sunlight, water and carbon dioxide.',
        createdAtIso: '2026-11-28T10:00:00Z',
        pageNumber: 24,
        messages: <Map<String, String>>[
          <String, String>{
            'role': 'user',
            'text': 'Why are leaves usually green?',
          },
          <String, String>{
            'role': 'assistant',
            'text': 'Green chlorophyll absorbs light for photosynthesis.',
          },
        ],
      ),
      ScanRecord(
        id: '22222222-2222-4222-8222-222222222222',
        title: 'অধ্যায় ২৪ আলোর প্রতিফলন অনুশীলন',
        subject: 'ভৌত বিজ্ঞান',
        source: 'scan',
        extractedText: 'আলোর প্রতিফলন ও প্রতিসরণের সূত্র।',
        explanation: 'আপতন কোণ ও প্রতিফলন কোণ সমান থাকে।',
        createdAtIso: '2026-11-29T12:00:00Z',
        pageNumber: 9,
      ),
    ];

List<HomeworkTask> _sampleHomework() {
  const questions = <HomeworkQuestion>[
    HomeworkQuestion(
      id: 1,
      prompt: 'Which pigment captures sunlight in leaves?',
      hint: 'Think of green leaves.',
      options: <String>['Chlorophyll', 'Starch', 'Oxygen', 'Soil'],
      correctIndex: 0,
      explanation: 'Chlorophyll is the green pigment that absorbs sunlight.',
    ),
    HomeworkQuestion(
      id: 2,
      prompt: 'Which gas do plants take in during photosynthesis?',
      hint: 'Humans breathe it out.',
      options: <String>['Nitrogen', 'Carbon dioxide', 'Argon', 'Helium'],
      correctIndex: 1,
      explanation: 'Plants absorb carbon dioxide from air through stomata.',
    ),
    HomeworkQuestion(
      id: 3,
      prompt: 'Which part of a plant absorbs water from soil?',
      hint: 'It grows underground.',
      options: <String>['Roots', 'Petals', 'Fruit', 'Seed coat'],
      correctIndex: 0,
      explanation: 'Root hairs absorb water and dissolved minerals from soil.',
    ),
    HomeworkQuestion(
      id: 4,
      prompt: 'What food sugar do plants make in sunlight?',
      hint: 'A simple carbohydrate.',
      options: <String>['Iron', 'Glucose', 'Chalk', 'Salt'],
      correctIndex: 1,
      explanation:
          'Photosynthesis converts carbon dioxide and water into glucose.',
    ),
    HomeworkQuestion(
      id: 5,
      prompt: 'Which gas is released by green leaves in sunlight?',
      hint: 'We breathe it in.',
      options: <String>['Oxygen', 'Neon', 'Methane', 'Chlorine'],
      correctIndex: 0,
      explanation: 'Oxygen is released as a byproduct of photosynthesis.',
    ),
  ];
  const suggestions = <StudySuggestion>[
    StudySuggestion(
      question: 'Explain how stomata help a leaf during photosynthesis.',
      keyPoints: <String>[
        'Tiny pores on leaf surface',
        'Allow carbon dioxide entry and oxygen release',
      ],
      revise: 'Draw a labelled diagram of a leaf cross-section.',
    ),
  ];

  const pendingTask = HomeworkTask(
    id: '33333333-3333-4333-8333-333333333333',
    title: 'Optics Quick Practice',
    subject: 'Physical Science',
    questions: questions,
    format: 'mcq',
    suggestions: suggestions,
    lessonContext: 'Light chapter',
    studentContext: 'Class 6',
    createdAtIso: '2026-11-29T09:00:00Z',
  );
  final reviewedTask = const HomeworkTask(
    id: '44444444-4444-4444-8444-444444444444',
    title: 'Plants & Light Practice',
    subject: 'Science',
    questions: questions,
    format: 'mcq',
    suggestions: suggestions,
    lessonContext: 'Photosynthesis',
    studentContext: 'Class 6',
    createdAtIso: '2026-11-28T16:00:00Z',
  ).grade(
    const <int, int>{1: 0, 2: 0, 3: 0, 4: 1, 5: 0},
    bangla: false,
  );

  return <HomeworkTask>[pendingTask, reviewedTask];
}

Future<TeacherServices> _buildStudioServices({required bool bangla}) async {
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
  final scans = ScanStore(seeded: _sampleScans());
  final services = await TeacherServices.forShots(
    preferences: AppPreferences.inMemory(isBangla: bangla),
    pulseController: pulse,
    reviewController: review,
    ai: PageTeacher(),
    pdf: LocalPdf(),
    scans: scans,
  );
  for (final task in _sampleHomework()) {
    await services.homework.add(task);
  }
  return services;
}

Future<void> _pumpStudioScreen(
  WidgetTester tester, {
  required TeacherServices services,
  required bool darkMode,
  required Widget home,
}) async {
  tester.view.physicalSize = const Size(720, 1480); // 360x740 @ 2.0x DPR
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    TeacherScope(
      services: services,
      child: MaterialApp(
        theme: darkMode ? AppTheme.dark() : AppTheme.light(),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.3),
          ),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final configs = <(bool bangla, bool darkMode, String label)>[
    (false, false, 'English Light'),
    (false, true, 'English Dark'),
    (true, false, 'Bangla Light'),
    (true, true, 'Bangla Dark'),
  ];

  for (final (bangla, darkMode, label) in configs) {
    testWidgets(
      'HistoryScreen renders Warm Study Studio + no-results empty state ($label, 360x740 @ 1.3x)',
      (WidgetTester tester) async {
        final services = await _buildStudioServices(bangla: bangla);
        await _pumpStudioScreen(
          tester,
          services: services,
          darkMode: darkMode,
          home: const HistoryScreen(),
        );

        expect(find.byType(StudyPageBackground), findsOneWidget);
        expect(find.byType(StudyHeroBanner), findsOneWidget);
        expect(find.byType(StudyStatPill), findsNWidgets(2));
        expect(find.byType(StudySurfaceCard), findsWidgets);
        expect(find.byType(SubjectAccentBadge), findsWidgets);
        expect(
          find.byKey(const ValueKey<String>('saved-lesson-search')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('saved-lesson-sort')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Trigger SmartEmptyStateView.noSearchResults and clear via 1-tap CTA.
        await tester.enterText(
          find.byKey(const ValueKey<String>('saved-lesson-search')),
          'zzz-no-match-xyz',
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byType(SmartEmptyStateView),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byType(SmartEmptyStateView), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byType(FilledButton).first);
        await tester.pumpAndSettle();
        expect(find.byType(SmartEmptyStateView), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SavedLessonScreen renders Warm Study Studio header & actions ($label, 360x740 @ 1.3x)',
      (WidgetTester tester) async {
        final services = await _buildStudioServices(bangla: bangla);
        final record = services.scans.records.first;
        await _pumpStudioScreen(
          tester,
          services: services,
          darkMode: darkMode,
          home: SavedLessonScreen(record: record),
        );

        expect(find.byType(StudyPageBackground), findsOneWidget);
        expect(find.byType(StudySurfaceCard), findsWidgets);
        expect(find.byType(SubjectAccentBadge), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('saved-lesson-copy-notes')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('saved-lesson-export-pdf')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'HomeworkListScreen renders Warm Study Studio hero, Revision CTA, FilterChips & cards ($label, 360x740 @ 1.3x)',
      (WidgetTester tester) async {
        final services = await _buildStudioServices(bangla: bangla);
        await _pumpStudioScreen(
          tester,
          services: services,
          darkMode: darkMode,
          home: const HomeworkListScreen(),
        );

        expect(find.byType(StudyPageBackground), findsOneWidget);
        expect(find.byType(StudyHeroBanner), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('open-revision-deck')),
          findsOneWidget,
        );
        expect(find.byType(FilterChip), findsNWidgets(3));
        expect(tester.takeException(), isNull);

        // Switch to Reviewed tab and verify reviewed card layout.
        await tester.scrollUntilVisible(
          find.byType(FilterChip).last,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FilterChip).last);
        await tester.pumpAndSettle();
        expect(find.text('Plants & Light Practice'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'HomeworkScreen renders MCQ cards, StudyIconBadge & Study Advice tab ($label, 360x740 @ 1.3x)',
      (WidgetTester tester) async {
        final services = await _buildStudioServices(bangla: bangla);
        final reviewedTask =
            services.homework.records.firstWhere((r) => r.status == 'reviewed');
        await _pumpStudioScreen(
          tester,
          services: services,
          darkMode: darkMode,
          home: HomeworkScreen(existingId: reviewedTask.id),
        );

        expect(find.byType(StudyPageBackground), findsOneWidget);
        expect(find.byType(StudyHeroBanner), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('homework-mcq-tab')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('homework-study-tab')),
          findsOneWidget,
        );
        expect(find.byType(StudyIconBadge), findsWidgets);
        expect(tester.takeException(), isNull);

        // Scroll through reviewed MCQ cards.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('mcq-1-option-0')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Switch to Study Suggestions tab and verify zero overflow.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('homework-study-tab')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('homework-study-tab')),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Explain how stomata help'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'RevisionDeckScreen renders studio progress hero & stacked FlashcardFlipCard ($label, 360x740 @ 1.3x)',
      (WidgetTester tester) async {
        final services = await _buildStudioServices(bangla: bangla);
        await _pumpStudioScreen(
          tester,
          services: services,
          darkMode: darkMode,
          home: const RevisionDeckScreen(),
        );

        expect(find.byType(StudyPageBackground), findsOneWidget);
        expect(find.byType(StudyHeroBanner), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('revision-filter-all')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('revision-filter-mistakes')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Scroll down to FlashcardFlipCard on the stacked studio stage and flip it.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('revision-flip-card')),
          140,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byType(FlashcardFlipCard), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('revision-flip-card')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
