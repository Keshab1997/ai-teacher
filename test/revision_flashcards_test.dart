import 'package:ai_teacher/models/homework_task.dart';
import 'package:ai_teacher/screens/homework_screen.dart';
import 'package:ai_teacher/screens/revision_deck_screen.dart';
import 'package:ai_teacher/services/homework_store.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/study_memory_store.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_quiz_flashcard_kit/smart_quiz_flashcard_kit.dart';

import 'homework_test.dart'
    show
        HomeworkTeacher,
        authSession,
        correctChoices,
        mcqQuestions,
        mcqTask,
        studySuggestions;
import 'page_study_test.dart' show studyServices;

HomeworkTask _reviewedScienceWithTwoMistakes({String id = 'sci-task-1'}) {
  final choices = correctChoices()
    ..[1] = 2 // wrong (correct is 0)
    ..[3] = 0; // wrong (correct is 2)
  return HomeworkTask(
    id: id,
    title: 'Plants practice',
    subject: 'Science',
    questions: mcqQuestions,
    format: 'mcq',
    suggestions: studySuggestions,
    lessonContext: 'Plants use sunlight.',
    studentContext: 'Class 8; WBBSE',
    createdAtIso: '2026-11-29T12:00:00Z',
  ).grade(choices, bangla: false);
}

HomeworkTask _reviewedHistoryTask() {
  const historyQuestions = [
    HomeworkQuestion(
      id: 1,
      prompt: 'When did the Battle of Plassey take place?',
      hint: '',
      options: ['1757', '1857', '1947', '1764'],
      correctIndex: 0,
      explanation: 'The Battle of Plassey was fought in 1757.',
    ),
    HomeworkQuestion(
      id: 2,
      prompt: 'Who was the Nawab of Bengal at Plassey?',
      hint: '',
      options: ['Mir Qasim', 'Siraj-ud-Daulah', 'Alivardi Khan', 'Tipu Sultan'],
      correctIndex: 1,
      explanation: 'Siraj-ud-Daulah led Bengal in 1757.',
    ),
    HomeworkQuestion(
      id: 3,
      prompt: 'Where is Plassey located?',
      hint: '',
      options: ['Punjab', 'Gujarat', 'Bengal', 'Kerala'],
      correctIndex: 2,
      explanation: 'Plassey (Palashi) is in present-day West Bengal.',
    ),
    HomeworkQuestion(
      id: 4,
      prompt: 'Which river flows near Palashi?',
      hint: '',
      options: ['Yamuna', 'Godavari', 'Kaveri', 'Bhagirathi'],
      correctIndex: 3,
      explanation: 'Palashi lies beside the Bhagirathi river.',
    ),
    HomeworkQuestion(
      id: 5,
      prompt: 'Which company gained major influence after 1757?',
      hint: '',
      options: [
        'Dutch VOC',
        'British East India Company',
        'French Company',
        'Danish Company',
      ],
      correctIndex: 1,
      explanation:
          'The British East India Company gained political control in Bengal.',
    ),
  ];
  const historySuggestions = [
    StudySuggestion(
      question: 'Discuss the causes of the Battle of Plassey.',
      keyPoints: ['Trade disputes', 'Fortification of Calcutta'],
      revise: 'Revise chapter 2 timeline.',
    ),
  ];
  return const HomeworkTask(
    id: 'hist-task-1',
    title: 'Plassey practice',
    subject: 'History',
    questions: historyQuestions,
    format: 'mcq',
    suggestions: historySuggestions,
    lessonContext: 'Battle of Plassey.',
    studentContext: 'Class 8; WBBSE',
    createdAtIso: '2026-11-29T13:00:00Z',
  ).grade(const {1: 0, 2: 1, 3: 2, 4: 3, 5: 1}, bangla: false);
}

void main() {
  testWidgets(
    'HomeworkListScreen and HomeworkScreen open RevisionDeckScreen for reviewed tasks only, with zero AI calls',
    (WidgetTester tester) async {
      final ai = HomeworkTeacher();
      final services = await studyServices(ai);

      // Pending task alone: no revision buttons shown.
      await services.homework.add(mcqTask());
      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const HomeworkListScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('open-revision-deck')),
        findsNothing,
      );

      // Add a reviewed task: HomeworkListScreen exposes open-revision-deck.
      final reviewed = _reviewedScienceWithTwoMistakes();
      await services.homework.add(reviewed);
      await tester.pumpAndSettle();

      final openDeckBtn = find.byKey(
        const ValueKey<String>('open-revision-deck'),
      );
      expect(openDeckBtn, findsOneWidget);
      await tester.tap(openDeckBtn);
      await tester.pumpAndSettle();

      expect(find.byType(RevisionDeckScreen), findsOneWidget);
      expect(find.byType(DomainDisclaimerBanner), findsOneWidget);
      expect(find.byType(FlashcardFlipCard), findsOneWidget);
      // 5 MCQs + 2 suggestions = 7 cards from reviewed task; pending task excluded.
      expect(find.text('Due cards (7)'), findsOneWidget);
      expect(find.text('Mistakes only (2)'), findsOneWidget);

      // Navigate back and open HomeworkScreen directly for the reviewed task.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: HomeworkScreen(existingId: reviewed.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final practiceBtn = find.byKey(
        const ValueKey<String>('practice-task-flashcards'),
      );
      await tester.scrollUntilVisible(
        practiceBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(practiceBtn);
      await tester.pumpAndSettle();
      await tester.tap(practiceBtn);
      await tester.pumpAndSettle();

      expect(find.byType(RevisionDeckScreen), findsOneWidget);
      expect(find.text(mcqQuestions.first.prompt), findsOneWidget);

      expect(ai.creations, 0);
      expect(ai.checks, 0);
      expect(services.entitlement.doubtsUsedToday, 0);
    },
  );

  testWidgets(
    'flipping FlashcardFlipCard and rating Hard/Good/Easy updates SM-2 due cards, rewards streak XP, and supports practice-all',
    (WidgetTester tester) async {
      final ai = HomeworkTeacher();
      final services = await studyServices(ai);
      final reviewed = _reviewedScienceWithTwoMistakes();
      await services.homework.add(reviewed);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: RevisionDeckScreen(
              singleTask: reviewed,
              initialMistakesOnly: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final initialXp = services.streakController!.totalXp;

      // Mistakes only: Q1 and Q3 (2 cards).
      expect(find.text('Mistakes only (2)'), findsOneWidget);
      expect(find.text(mcqQuestions[0].prompt), findsOneWidget);
      expect(find.text(mcqQuestions[0].options[0]), findsNothing);

      // Flip card 1 (Q1) and rate Hard (2).
      await tester.tap(find.byType(FlashcardFlipCard));
      await tester.pumpAndSettle();
      expect(find.text(mcqQuestions[0].options[0]), findsOneWidget);
      expect(find.text(mcqQuestions[0].explanation), findsOneWidget);
      await tester.tap(find.text('Hard'));
      await tester.pumpAndSettle();

      // Advances to card 2 (Q3); due count updates to 1.
      expect(find.text('Mistakes only (1)'), findsOneWidget);
      expect(find.text(mcqQuestions[2].prompt), findsOneWidget);

      // Flip card 2 (Q3) and rate Easy (5).
      await tester.tap(find.byType(FlashcardFlipCard));
      await tester.pumpAndSettle();
      expect(find.text(mcqQuestions[2].options[2]), findsOneWidget);
      await tester.tap(find.text('Easy'));
      await tester.pumpAndSettle();

      // All due mistakes complete -> calm caught-up view + streak XP (+5).
      expect(
        find.byKey(const ValueKey<String>('revision-caught-up')),
        findsOneWidget,
      );
      expect(find.text('All caught up!'), findsOneWidget);
      expect(services.streakController!.totalXp, initialXp + 5);

      // Verify SM-2 controller persisted owner-scoped progress.
      final deck = await FlashcardDeckController.create();
      expect(
        deck.progressFor('device:${reviewed.id}:mcq:1')?.repetitions,
        0, // Hard (<3) resets reps to 0, interval 1 day
      );
      expect(
        deck.progressFor('device:${reviewed.id}:mcq:3')?.repetitions,
        1, // Easy (>=3) increments reps to 1
      );

      // Practice all cards again lets the learner revisit rated cards and rate Good (4).
      await tester.tap(
        find.byKey(const ValueKey<String>('revision-practice-all')),
      );
      await tester.pumpAndSettle();
      expect(find.text(mcqQuestions[0].prompt), findsOneWidget);
      await tester.tap(find.byType(FlashcardFlipCard));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Good'));
      await tester.pumpAndSettle();
      expect(find.text(mcqQuestions[2].prompt), findsOneWidget);

      // Switch to Due cards (all): 5 remaining due (Q2, Q4, Q5 + 2 study suggestions).
      await tester.tap(
        find.byKey(const ValueKey<String>('revision-filter-all')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Due cards (5)'), findsOneWidget);
      expect(find.text(mcqQuestions[1].prompt), findsOneWidget);

      expect(ai.creations, 0);
      expect(ai.checks, 0);
    },
  );

  testWidgets(
    'multi-subject filter chips filter cards and suggestions accurately',
    (WidgetTester tester) async {
      final ai = HomeworkTeacher();
      final services = await studyServices(ai);
      await services.homework.add(_reviewedScienceWithTwoMistakes());
      await services.homework.add(_reviewedHistoryTask());

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const RevisionDeckScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 7 Science + 6 History = 13 due cards total.
      expect(find.text('Due cards (13)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('revision-subject-Science')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('revision-subject-History')),
        findsOneWidget,
      );

      // Filter to History: 6 due cards, 0 mistakes.
      await tester.tap(
        find.byKey(const ValueKey<String>('revision-subject-History')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Due cards (6)'), findsOneWidget);
      expect(find.text('Mistakes only (0)'), findsOneWidget);
      expect(
        find.text('When did the Battle of Plassey take place?'),
        findsOneWidget,
      );

      // Mistakes only for History shows zero-mistakes empty card.
      await tester.tap(
        find.byKey(const ValueKey<String>('revision-filter-mistakes')),
      );
      await tester.pumpAndSettle();
      expect(find.text('No mistakes to revise!'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('revision-show-all-cards')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'account switch clears stale singleTask content immediately and scopes SM-2 IDs per owner',
    (WidgetTester tester) async {
      final ai = HomeworkTeacher();
      final services = await studyServices(ai);
      final session = SupabaseSessionService(
        supabaseUrl: 'https://example.supabase.co',
        anonKey: 'public',
      )..adoptSession(authSession('student-a'));
      addTearDown(session.dispose);
      http.Client okClient() => MockClient(
            (req) async => http.Response(req.method == 'GET' ? '[]' : '', 200),
          );
      final scans = ScanStore(client: okClient());
      final homework = HomeworkStore(client: okClient());
      final memory = StudyMemoryStore(client: okClient());
      addTearDown(scans.dispose);
      addTearDown(homework.dispose);
      addTearDown(memory.dispose);

      final scopedServices = TeacherServices(
        preferences: services.preferences,
        entitlement: services.entitlement,
        ai: ai,
        scans: scans,
        homework: homework,
        memory: memory,
        pdf: services.pdf,
        voice: services.voice,
        admin: services.admin,
        remoteConfig: services.remoteConfig,
        supabase: session,
        pulseController: services.pulseController,
        reviewController: services.reviewController,
        legalController: services.legalController,
        streakController: services.streakController,
      );

      final taskA = _reviewedScienceWithTwoMistakes(id: 'shared-task-id');
      await scopedServices.homework.add(taskA);

      await tester.pumpWidget(
        TeacherScope(
          services: scopedServices,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: RevisionDeckScreen(singleTask: taskA),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Rate Q1 under student-a.
      expect(find.text(mcqQuestions[0].prompt), findsOneWidget);
      await tester.tap(find.byType(FlashcardFlipCard));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Good'));
      await tester.pumpAndSettle();

      final deck = await FlashcardDeckController.create();
      expect(deck.progressFor('student-a:shared-task-id:mcq:1'), isNotNull);
      expect(deck.progressFor('student-b:shared-task-id:mcq:1'), isNull);

      // Switch to student-b: stale content from student-a must disappear immediately!
      session.adoptSession(authSession('student-b'));
      await tester.pumpAndSettle();

      expect(find.text(mcqQuestions[0].prompt), findsNothing);
      expect(find.text(mcqQuestions[1].prompt), findsNothing);
      expect(find.text('No revision cards yet'), findsOneWidget);

      // Even if student-b later has a task with the same ID, Q1 is still due (no SM-2 collision).
      await scopedServices.homework.add(taskA);
      await tester.pumpAndSettle();
      expect(find.text(mcqQuestions[0].prompt), findsOneWidget);
    },
  );

  testWidgets(
    'fits narrow 360x740 Bangla enlarged-text (1.3x) screen without overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(720, 1480);
      tester.view.devicePixelRatio = 2.0; // 360x740 logical pixels
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ai = HomeworkTeacher();
      final services = await studyServices(ai);
      await services.preferences.setBangla(true);
      await services.homework.add(_reviewedScienceWithTwoMistakes());
      await services.homework.add(_reviewedHistoryTask());

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.3),
              ),
              child: child!,
            ),
            home: const RevisionDeckScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('রিভিশন ফ্ল্যাশকার্ড'), findsOneWidget);
      expect(find.text('সব কার্ড (13)'), findsOneWidget);
      expect(find.text('শুধু ভুলগুলো (2)'), findsOneWidget);

      // Flip the card in Bangla mode with 1.3x scaling and check Hard/Good/Easy fit cleanly.
      final cardFinder = find.byType(FlashcardFlipCard);
      await tester.scrollUntilVisible(
        cardFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(cardFinder);
      await tester.pumpAndSettle();
      await tester.tap(cardFinder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('কঠিন'), findsOneWidget);
      expect(find.text('মাঝারি'), findsOneWidget);
      expect(find.text('সহজ'), findsOneWidget);

      expect(ai.creations, 0);
      expect(ai.checks, 0);
    },
  );
}
