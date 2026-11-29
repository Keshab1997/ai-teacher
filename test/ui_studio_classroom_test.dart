import 'package:ai_teacher/screens/explain_screen.dart';
import 'package:ai_teacher/screens/lesson_reading_screen.dart';
import 'package:ai_teacher/screens/study_memory_screen.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:ai_teacher/widgets/study_surfaces.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_state_views_kit/smart_state_views_kit.dart';

import 'page_study_test.dart' show PageTeacher;
import 'study_memory_test.dart' show memory;

Future<TeacherServices> _services(bool bn) async {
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
    preferences: AppPreferences.inMemory(isBangla: bn),
    pulseController: pulse,
    reviewController: review,
    ai: PageTeacher(),
  );
}

Future<void> _pumpStudio(
  WidgetTester tester,
  TeacherServices services,
  Widget home, {
  required bool dark,
}) async {
  await tester.pumpWidget(
    TeacherScope(
      services: services,
      child: MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _studioView(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  testWidgets(
      'ExplainScreen studio surface fits 360x740 at 1.3x text in all themes/languages',
      (WidgetTester tester) async {
    _studioView(tester);
    for (final dark in <bool>[false, true]) {
      for (final bn in <bool>[false, true]) {
        final services = await _services(bn);
        await _pumpStudio(
          tester,
          services,
          const ExplainScreen(
            subject: 'Science',
            pageText: 'Plants use sunlight to make food.',
            pageNumber: 2,
          ),
          dark: dark,
        );
        expect(find.byType(StudyPageBackground), findsOneWidget);
        expect(find.byType(StudySurfaceCard), findsWidgets);
        expect(find.byType(SubjectAccentBadge), findsOneWidget);
        // The disclaimer stays inside the scrollable chat list.
        expect(
          find.descendant(
            of: find.byType(ListView),
            matching: find.byType(DomainDisclaimerBanner),
          ),
          findsOneWidget,
        );
        expect(
          find.text(bn ? 'বিষয়: Science' : 'Subject: Science'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('chat-preview-chip')), findsWidgets);
        expect(find.byKey(const ValueKey('chat-homework')), findsWidgets);
        expect(find.byKey(const ValueKey('chat-memory')), findsWidgets);
        // Scroll the chat to the bottom and check for overflow.
        await tester.drag(find.byType(ListView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    }
  });

  testWidgets(
      'LessonReadingScreen vellum sheet fits 360x740 at 1.3x text in all themes/languages',
      (WidgetTester tester) async {
    _studioView(tester);
    for (final dark in <bool>[false, true]) {
      for (final bn in <bool>[false, true]) {
        final services = await _services(bn);
        await _pumpStudio(
          tester,
          services,
          LessonReadingScreen(
            subject: 'Science',
            topic: 'Photosynthesis',
            owner: services.supabase?.userId,
            messages: const <Map<String, String>>[
              <String, String>{'role': 'user', 'text': 'Why are leaves green?'},
              <String, String>{
                'role': 'assistant',
                'text':
                    'Chlorophyll captures sunlight and reflects green light.'
              },
            ],
          ),
          dark: dark,
        );
        expect(find.byType(StudyPageBackground), findsOneWidget);
        expect(find.byType(SubjectAccentBadge), findsOneWidget);
        expect(find.byKey(const ValueKey('reading-smaller')), findsOneWidget);
        expect(find.byKey(const ValueKey('reading-larger')), findsOneWidget);
        expect(
            find.byKey(const ValueKey('reading-copy-notes')), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('reading-export-pdf')),
          findsOneWidget,
        );
        // Font toolbar still works inside the grouped card.
        await tester.tap(find.byKey(const ValueKey('reading-larger')));
        await tester.pumpAndSettle();
        expect(find.text('18'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('reading-smaller')));
        await tester.pumpAndSettle();
        expect(find.text('17'), findsOneWidget);
        // Scroll the whole sheet.
        await tester.drag(find.byType(ListView).first, const Offset(0, -800));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    }
  });

  testWidgets(
      'StudyMemoryScreen notebook fits 360x740 at 1.3x text in all themes/languages',
      (WidgetTester tester) async {
    _studioView(tester);
    for (final dark in <bool>[false, true]) {
      for (final bn in <bool>[false, true]) {
        // Empty notebook: hero + composer card + smart empty state.
        final emptyServices = await _services(bn);
        await _pumpStudio(
          tester,
          emptyServices,
          const StudyMemoryScreen(),
          dark: dark,
        );
        expect(find.byType(StudyPageBackground), findsOneWidget);
        expect(find.byType(StudyHeroBanner), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('memory-question')),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byType(StudySurfaceCard), findsWidgets);
        expect(find.byKey(const ValueKey('memory-question')), findsOneWidget);
        expect(find.byKey(const ValueKey('ask-memory')), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byType(SmartEmptyStateView),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byType(SmartEmptyStateView), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        // Filled notebook: styled memory cards with subject badge.
        final services = await _services(bn);
        await services.memory.capture(memory(id: 'm1'));
        await _pumpStudio(
          tester,
          services,
          const StudyMemoryScreen(),
          dark: dark,
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('memory-m1')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.byType(SmartEmptyStateView), findsNothing);
        expect(find.byKey(const ValueKey('memory-m1')), findsOneWidget);
        expect(find.byType(SubjectAccentBadge), findsWidgets);
        await tester.drag(find.byType(ListView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    }
  });

  testWidgets(
      'ExplainScreen subject header auto-collapses on chat arrival and toggles on tap',
      (WidgetTester tester) async {
    _studioView(tester);
    final services = await _services(true);
    await _pumpStudio(
      tester,
      services,
      const ExplainScreen(
        subject: 'Science',
        pageText: 'আমাদের পারিপার্শ্বিক পদার্থ',
        pageNumber: 1,
      ),
      dark: false,
    );

    // Auto-collapsed once initial AI explanation arrives:
    expect(find.byKey(const ValueKey('compact-subject-pill')), findsOneWidget);
    expect(find.text('বদলাও'), findsNothing);

    // Tapping the compact pill reveals the full subject card + Change button:
    await tester.tap(find.byKey(const ValueKey('compact-subject-pill')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('compact-subject-pill')), findsNothing);
    expect(find.text('বদলাও'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('collapse-subject-header')),
      findsOneWidget,
    );

    // Tapping collapse folds it right back for full-screen reading:
    await tester.tap(find.byKey(const ValueKey('collapse-subject-header')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('compact-subject-pill')), findsOneWidget);
    expect(find.text('বদলাও'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
