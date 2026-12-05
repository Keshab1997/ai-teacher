import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/screens/lesson_reading_screen.dart';
import 'package:ai_teacher/screens/study_memory_screen.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/subject_catalog.dart';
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
  testWidgets('the page chat fits 360x740 at 1.3x text in all themes/languages',
      (tester) async {
    _studioView(tester);
    for (final dark in <bool>[false, true]) {
      for (final bn in <bool>[false, true]) {
        final services = await _services(bn);
        await _pumpStudio(
          tester,
          services,
          const ChatStudioScreen(
            initialSubject: 'Science',
            sourcePage: HubSourcePage(
              pageText: 'Plants use sunlight to make food.',
              pageNumber: 2,
            ),
          ),
          dark: dark,
        );
        // The same Deepa chat surface, with the page as its source.
        expect(find.byType(StudyPageBackground), findsOneWidget);
        expect(find.byType(StudySurfaceCard), findsWidgets);
        expect(
          find.byKey(const ValueKey<String>('madam-context-ready-card')),
          findsOneWidget,
        );
        expect(find.text(bn ? 'দীপা ম্যাডাম' : 'Deepa Madam'), findsOneWidget);
        // The disclaimer stays inside the scrollable chat area (the first
        // vertical scroller — the context bar's pills scroll sideways).
        final chatScroll = find.byWidgetPredicate((w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.vertical);
        expect(
          find.descendant(
            of: chatScroll.first,
            matching: find.byType(DomainDisclaimerBanner),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('studio-subject-chip')),
            matching: find.text(SubjectCatalog.label('Science', bn)),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('chat-view-source-page')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('chat-homework')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('studio-memory-btn')),
          findsOneWidget,
        );
        // Scroll the chat to the bottom and check for overflow.
        await tester.drag(chatScroll.first, const Offset(0, -600));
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
      'the page strip names the page, toggles studied, links prior context and can put the page aside',
      (tester) async {
    _studioView(tester);
    final services = await _services(true);
    await _pumpStudio(
      tester,
      services,
      const ChatStudioScreen(
        initialSubject: 'Science',
        sourcePage: HubSourcePage(
          pageText: 'আমাদের পারিপার্শ্বিক পদার্থ',
          pageNumber: 1,
          title: 'বিজ্ঞান বই · পৃষ্ঠা ১',
        ),
      ),
      dark: false,
    );

    // Header subtitle and the strip both name the page; the composer asks
    // about it.
    expect(find.text('বিজ্ঞান বই · পৃষ্ঠা ১'), findsOneWidget);
    expect(find.textContaining('বিজ্ঞান বই · পৃষ্ঠা ১ · '), findsOneWidget);
    expect(find.text('এই পাতা নিয়ে প্রশ্ন লেখো…'), findsOneWidget);

    // No shelf entry → nothing studied yet; the toggle is a plain mark.
    final toggle =
        find.byKey(const ValueKey<String>('chat-toggle-page-studied'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    const String markLabel = 'মার্ক করো';
    const String studiedLabel = 'পড়া হয়েছে ✓';
    expect(find.text(markLabel), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text(studiedLabel), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text(markLabel), findsOneWidget);

    // Linking prior context is a toggle, never silent.
    final link = find.byKey(const ValueKey<String>('chat-link-context'));
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.text('আগের কনটেক্সট'), findsOneWidget);

    // Putting the page aside turns this into an ordinary Deepa chat.
    await tester
        .tap(find.byKey(const ValueKey<String>('studio-source-detach')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey<String>('studio-source-page')), findsNothing);
    expect(find.text('বিজ্ঞান বই · পৃষ্ঠা ১'), findsNothing);
    expect(find.textContaining('বিজ্ঞান বই · পৃষ্ঠা ১ · '), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
