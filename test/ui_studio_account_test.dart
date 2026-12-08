import 'package:ai_teacher/models/homework_task.dart';
import 'package:ai_teacher/models/scan_record.dart';
import 'package:ai_teacher/screens/auth_screen.dart';
import 'package:ai_teacher/screens/premium_screen.dart';
import 'package:ai_teacher/screens/profile_screen.dart';
import 'package:ai_teacher/screens/settings_screen.dart';
import 'package:ai_teacher/screens/syllabus_screen.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/student_profile_service.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:ai_teacher/services/teacher_faq_catalog.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:ai_teacher/widgets/madam_art.dart';
import 'package:ai_teacher/widgets/study_surfaces.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_app_updater_kit/smart_app_updater_kit.dart';
import 'package:smart_charts_stats_kit/smart_charts_stats_kit.dart';
import 'package:smart_crash_diagnostics_kit/smart_crash_diagnostics_kit.dart';
import 'package:smart_help_faq_kit/smart_help_faq_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_streaks_gamify_kit/smart_streaks_gamify_kit.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

Future<TeacherServices> _buildStudioServices({
  required bool bangla,
  bool signedIn = false,
  bool seedStudyData = false,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();

  final pulse = AppPulseController(
    source: MemoryPulseSource(const PulseConfig()),
    storage: InMemoryPulseStorage(),
    appVersion: '1.2.0',
    buildNumber: 12,
  );
  await pulse.init();

  final review = SmartReviewController(
    feedbackSink: MemoryFeedbackSink(),
    storage: InMemoryReviewStorage(),
    storeAdapter: FakeStoreReviewAdapter(),
    appName: 'AI Teacher',
    appVersion: '1.2.0',
    buildNumber: '12',
  );
  await review.init();

  final help = HelpFaqController(items: buildTeacherFaqItems());
  await help.init(prefs: prefs);
  addTearDown(help.dispose);

  final updater = SmartAppUpdaterController(
    androidPackageId: 'com.keshabstudios.aiteacher',
    mode: UpdateSourceMode.playOnly,
    playAdapter: FakePlayStoreUpdateAdapter(),
    installedVersionOverride: '1.2.0',
    installedBuildOverride: 12,
  );
  addTearDown(updater.dispose);

  final streak = await StreakController.init(prefs: prefs);
  addTearDown(streak.dispose);
  if (seedStudyData) {
    await streak.recordActivity(xp: 30);
  }

  SupabaseSessionService? session;
  if (signedIn) {
    session = SupabaseSessionService(
      supabaseUrl: '',
      anonKey: '',
      prefs: prefs,
    );
    session.adoptSession(
      SupabaseSession(
        accessToken: 'jwt',
        refreshToken: 'refresh',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        userId: 'student-1',
        email: 'riya@example.com',
        isAnonymous: false,
      ),
    );
    addTearDown(session.dispose);
  }

  final seededScans = seedStudyData
      ? <ScanRecord>[
          ScanRecord(
            id: ScanStore.newId(),
            title: 'Photosynthesis Notes',
            subject: 'Science',
            source: 'scan',
            extractedText: 'Plants make food using sunlight.',
            explanation: 'Chlorophyll captures sunlight.',
            createdAtIso: '2026-11-28T10:00:00Z',
            pageNumber: 14,
          ),
          ScanRecord(
            id: ScanStore.newId(),
            title: 'Light & Lenses Revision',
            subject: 'Physical Science',
            source: 'pdf',
            extractedText: 'Convex and concave lenses.',
            explanation: 'Step-by-step optics guide.',
            createdAtIso: '2026-11-29T10:00:00Z',
            pageNumber: 22,
          ),
        ]
      : const <ScanRecord>[];

  final scans = ScanStore(seeded: seededScans);
  addTearDown(scans.dispose);

  final services = TeacherServices(
    preferences: AppPreferences.inMemory(isBangla: bangla),
    entitlement: await EntitlementService.init(
      prefs: prefs,
      billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
    ),
    ai: AiTeacherService(),
    scans: scans,
    pdf: PdfImportService(),
    voice: await SmartVoiceController.init(prefs: prefs),
    admin: await AdminService.init(prefs: prefs),
    remoteConfig: await RemoteConfigService.init(prefs: prefs),
    supabase: session,
    pulseController: pulse,
    reviewController: review,
    diagnosticsController: await CrashDiagnosticsController.init(
      appName: 'AI Teacher',
      installErrorHooks: false,
    ),
    onboardingController: OnboardingController(),
    legalController: await LegalConsentController.create(),
    helpController: help,
    updaterController: updater,
    streakController: streak,
  );

  if (seedStudyData) {
    await services.homework.add(
      HomeworkTask(
        id: ScanStore.newId(),
        title: 'Plants Quick Quiz',
        subject: 'Science',
        questions: const <HomeworkQuestion>[
          HomeworkQuestion(
            id: 1,
            prompt: 'What gives leaves their green colour?',
            hint: 'Starts with C',
          ),
        ],
        lessonContext: 'Photosynthesis',
        studentContext: 'Class 8',
        createdAtIso: '2026-11-29T11:00:00Z',
      ),
    );
  }
  return services;
}

void _configurePhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _studioApp({
  required TeacherServices services,
  required bool dark,
  required Widget home,
}) {
  return TeacherScope(
    services: services,
    child: MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(1.3),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

Future<void> _scrollThroughList(WidgetTester tester, {int steps = 6}) async {
  final scrollable = find.byType(Scrollable).first;
  for (int i = 0; i < steps; i++) {
    await tester.drag(scrollable, const Offset(0, -320));
    await tester.pumpAndSettle();
  }
}

void main() {
  for (final bool dark in <bool>[false, true]) {
    for (final bool bangla in <bool>[false, true]) {
      final modeLabel =
          '${dark ? 'Dark' : 'Light'} / ${bangla ? 'বাংলা' : 'EN'}';

      testWidgets(
        'ProfileScreen renders Warm Study Studio surfaces cleanly ($modeLabel) at 360x740 @ 1.3x',
        (WidgetTester tester) async {
          _configurePhoneViewport(tester);
          final services = await _buildStudioServices(
            bangla: bangla,
            signedIn: true,
            seedStudyData: true,
          );

          await tester.pumpWidget(
            _studioApp(
              services: services,
              dark: dark,
              home: const ProfileScreen(),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(StudyPageBackground), findsOneWidget);
          expect(find.byType(StudyHeroBanner), findsOneWidget);
          // One identity card, one streak, two numbers — then the sections.
          expect(find.byType(StudySectionHeader), findsNothing);
          expect(tester.takeException(), isNull);

          // Top of the page in order: streak banner, then the two stat pills.
          await tester.scrollUntilVisible(
            find.byType(StreakBannerCard),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.byType(StreakBannerCard), findsOneWidget);

          await tester.scrollUntilVisible(
            find.byType(StudyStatPill).first,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.byType(StudyStatPill), findsNWidgets(2));

          // Shortcuts: one card, two rows (memory + homework), no buttons.
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey<String>('profile-memory')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('profile-memory')), findsOneWidget);
          expect(
            find.byKey(const ValueKey<String>('profile-homework')),
            findsOneWidget,
          );
          expect(find.byType(FilledButton), findsNothing);

          // Madam's language card keeps its quick chips and the globe button.
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey<String>('profile-ai-language-card')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey<String>('open-ai-language-sheet')),
            findsOneWidget,
          );
          expect(find.byType(OutlinedButton), findsNothing);

          await tester.scrollUntilVisible(
            find.byKey(const ValueKey<String>('profile-subject-breakdown')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.byType(SmartDonutChart), findsOneWidget);

          // The register is the last card; the old privacy note is gone.
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey<String>('profile-attendance')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey<String>('profile-attendance')),
            findsOneWidget,
          );
          final headers = tester
              .widgetList<StudySectionHeader>(find.byType(StudySectionHeader))
              .map((h) => h.title)
              .toList();
          expect(headers,
              contains(bangla ? 'হাজিরা খাতা' : 'Attendance register'));
          expect(headers.last, bangla ? 'হাজিরা খাতা' : 'Attendance register');

          await _scrollThroughList(tester, steps: 5);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'SettingsScreen renders grouped Studio cards cleanly ($modeLabel) at 360x740 @ 1.3x',
        (WidgetTester tester) async {
          _configurePhoneViewport(tester);
          final services = await _buildStudioServices(
            bangla: bangla,
            signedIn: true,
          );

          await tester.pumpWidget(
            _studioApp(
              services: services,
              dark: dark,
              home: SettingsScreen(
                pulseController: services.pulseController,
                preferences: services.preferences,
                reviewController: services.reviewController,
                diagnosticsController: services.diagnosticsController,
                onboardingController: services.onboardingController,
                legalController: services.legalController,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(StudyPageBackground), findsOneWidget);
          expect(find.byType(StudySectionHeader), findsWidgets);
          expect(find.byType(StudySurfaceCard), findsWidgets);
          expect(find.byType(StudyIconBadge), findsWidgets);
          expect(find.byType(SegmentedButton<ThemeMode>), findsOneWidget);
          expect(
            find.byType(SegmentedButton<VoiceSpeedPreset>),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          await tester.scrollUntilVisible(
            find.byType(HelpSettingsTile, skipOffstage: false),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.byType(HelpSettingsTile), findsOneWidget);

          await tester.scrollUntilVisible(
            find.byType(UpdateSettingsTile, skipOffstage: false),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.byType(UpdateSettingsTile), findsOneWidget);

          await _scrollThroughList(tester, steps: 6);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'PremiumScreen renders Studio hero, plans, benefits, and actions cleanly ($modeLabel) at 360x740 @ 1.3x',
        (WidgetTester tester) async {
          _configurePhoneViewport(tester);
          final services = await _buildStudioServices(bangla: bangla);

          await tester.pumpWidget(
            _studioApp(
              services: services,
              dark: dark,
              home: const PremiumScreen(),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(StudyPageBackground), findsOneWidget);
          expect(find.byType(StudyHeroBanner), findsOneWidget);
          expect(find.byType(MadamImage), findsOneWidget);
          expect(tester.takeException(), isNull);

          await _scrollThroughList(tester, steps: 5);
          expect(find.byType(StudySurfaceCard), findsWidgets);
          expect(find.byType(StudyIconBadge), findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'AuthScreen renders Studio hero & open sign-in form cleanly ($modeLabel) at 360x740 @ 1.3x',
        (WidgetTester tester) async {
          _configurePhoneViewport(tester);
          final services = await _buildStudioServices(bangla: bangla);

          await tester.pumpWidget(
            _studioApp(
              services: services,
              dark: dark,
              home: const AuthScreen(),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(StudyPageBackground), findsOneWidget);
          expect(find.byType(StudyHeroBanner), findsOneWidget);
          expect(find.byType(MadamImage), findsOneWidget);
          expect(find.byType(StudySurfaceCard), findsWidgets);
          // Login-first: the form is open and reachable without any toggle.
          final googleLabel = services.strings.continueWithGoogle;
          expect(find.text(googleLabel), findsOneWidget);
          expect(find.byType(TextField), findsNWidgets(2));
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(
            find.text(googleLabel),
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.text(googleLabel).hitTestable(), findsOneWidget);
          expect(find.byType(TextField).first.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);

          // The guest door is below the form and scrolls into view cleanly.
          final guestLabel = services.strings.guestLink;
          await tester.scrollUntilVisible(
            find.text(guestLabel),
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(find.text(guestLabel));
          await tester.pumpAndSettle();
          expect(find.text(guestLabel).hitTestable(), findsOneWidget);

          await _scrollThroughList(tester, steps: 4);
          expect(find.byType(TextField), findsNWidgets(2));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'the hero carries the whole identity — name, class, board, subjects — in Bangla at 360x740 @ 1.3x',
    (WidgetTester tester) async {
      _configurePhoneViewport(tester);
      final services = await _buildStudioServices(bangla: true, signedIn: true);
      services.studentProfile.profile = const StudentProfile(
        name: 'রিয়া দাস',
        classLevel: '৯',
        board: 'NCTB',
        subjects: <String>[
          'Bangla',
          'English',
          'Mathematics',
          'Science',
          'Bangladesh & Global Studies',
          'Digital Technology',
          'Religion',
          'Agriculture',
        ],
      );

      await tester.pumpWidget(
        _studioApp(
          services: services,
          dark: false,
          home: const ProfileScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('আমার প্রোফাইল'), findsOneWidget);
      expect(find.text('রিয়া দাস'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('profile-hero')),
          matching: find.byType(Text),
        ),
        findsWidgets,
      );
      expect(find.text('ক্লাস ৯'), findsOneWidget);
      expect(find.text('NCTB'), findsOneWidget);
      // Four subjects as pills, the rest counted — the old details card is gone.
      expect(find.text('গণিত'), findsOneWidget);
      expect(find.text('+৪'), findsOneWidget);
      expect(find.byType(SubjectAccentBadge), findsNothing);
      // Signed in: no guest card, no set-up button; the register is kept.
      expect(
          find.byKey(const ValueKey<String>('profile-sign-in')), findsNothing);
      expect(
          find.byKey(const ValueKey<String>('profile-set-up')), findsNothing);
      expect(find.text('বদলাও'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Guest with the same profile: one sign-in card under the hero instead
      // of a "Guest mode" pill and a privacy note at the bottom.
      final guest = await _buildStudioServices(bangla: true, signedIn: false);
      guest.studentProfile.profile = services.studentProfile.profile;
      await tester.pumpWidget(
        _studioApp(services: guest, dark: false, home: const ProfileScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('profile-sign-in')),
          findsOneWidget);
      expect(find.text('সাইন ইন'), findsOneWidget);
      expect(find.byType(StudySectionHeader), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'StudentProfileEditor opens cleanly at 360x740 @ 1.3x with required keys',
    (WidgetTester tester) async {
      _configurePhoneViewport(tester);
      final services = await _buildStudioServices(bangla: true, signedIn: true);

      await tester.pumpWidget(
        _studioApp(
          services: services,
          dark: true,
          home: Scaffold(
            body: StudentProfileEditor(
              service: services.studentProfile,
              bn: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(StudyHeroBanner), findsOneWidget);
      expect(
          find.byKey(const ValueKey<String>('profile-class')), findsOneWidget);
      expect(
          find.byKey(const ValueKey<String>('profile-board')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('custom-subject')),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('custom-subject')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
      'a profile subject chip opens the textbook contents of that subject',
      (WidgetTester tester) async {
    _configurePhoneViewport(tester);
    final services = await _buildStudioServices(bangla: true, signedIn: true);
    services.studentProfile.profile = const StudentProfile(
      name: 'রিয়া দাস',
      classLevel: '৯',
      board: 'NCTB',
      subjects: <String>['Mathematics', 'Science'],
    );

    await tester.pumpWidget(
      _studioApp(services: services, dark: false, home: const ProfileScreen()),
    );
    await tester.pumpAndSettle();

    // The hero carries a tappable pill per subject…
    expect(
      find.byKey(const ValueKey<String>('profile-subject-toc-Mathematics')),
      findsOneWidget,
    );
    // …and the "Study by subject" card lists every subject as a chip.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('profile-subject-index-Mathematics')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('profile-subject-index-Mathematics')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SyllabusScreen), findsOneWidget);
    expect(find.text('গণিত সূচিপত্র'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('syllabus-chapter-nctb-9-10-math-1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
