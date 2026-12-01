import 'package:ai_teacher/screens/profile_screen.dart';
import 'package:ai_teacher/services/student_profile_service.dart';
import 'package:ai_teacher/models/scan_record.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/screens/admin/admin_gate_screen.dart';
import 'package:ai_teacher/screens/admin/admin_home_screen.dart';
import 'package:ai_teacher/screens/auth_screen.dart';
import 'package:ai_teacher/screens/history_screen.dart';
import 'package:ai_teacher/screens/app_shell.dart';
import 'package:ai_teacher/screens/premium_screen.dart';
import 'package:ai_teacher/screens/settings_screen.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';

import 'shot_framework.dart';

final AppPulseController _shotPulse = AppPulseController(
  source: MemoryPulseSource(
    const PulseConfig(flags: <String, dynamic>{'show_welcome_card': true}),
  ),
  storage: InMemoryPulseStorage(),
  appVersion: '1.0.0',
  buildNumber: 1,
);

final SmartReviewController _shotReview = SmartReviewController(
  feedbackSink: MemoryFeedbackSink(),
  storage: InMemoryReviewStorage(),
  storeAdapter: FakeStoreReviewAdapter(),
  appName: 'AI Teacher',
  appVersion: '1.0.0',
  buildNumber: '1',
);

final AppPreferences _shotPrefs = AppPreferences.inMemory(
  themeMode: ThemeMode.light,
  isBangla: false,
);

final ShotEnv env = ShotEnv(
  app: (Shot shot, Widget home) => TeacherScope(
    // A Bangla shot gets the Bangla preferences scope; everything else uses the
    // shared English one, so a shot never lies about the language it renders.
    services: (shot.name == 'home_returning' ||
            shot.name == 'profile_demo' ||
            shot.name == 'subject_picker' ||
            shot.name.startsWith('saved_'))
        ? _returningServices!
        // The gate itself renders on the plain scope (the demo scope would
        // walk straight through it); every console tab renders on sample data.
        : (shot.name == 'admin_gate'
            ? _services!
            : (shot.name.startsWith('admin')
                ? _servicesAdmin!
                : (shot.name.endsWith('_bangla') ? _servicesBn! : _services!))),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: shot.dark ? AppTheme.dark() : AppTheme.light(),
      home: home,
    ),
  ),
  setUpAll: () async {
    await _shotPulse.init();
    await _shotReview.init();
    _services = await buildShotServices(
      prefs: _shotPrefs,
      pulseController: _shotPulse,
      reviewController: _shotReview,
    );
    _returningServices = await TeacherServices.forShots(
      preferences: _shotPrefs,
      pulseController: _shotPulse,
      reviewController: _shotReview,
      scans: ScanStore(seeded: const <ScanRecord>[
        ScanRecord(
            id: 'demo-environment',
            title: 'Our Environment',
            subject: 'Science',
            source: 'pdf',
            extractedText: 'Plants use sunlight to make food.',
            explanation: 'Plants turn sunlight into food.',
            createdAtIso: '2026-11-29T12:00:00Z',
            pageNumber: 24,
            messages: <Map<String, String>>[
              <String, String>{
                'role': 'user',
                'text': 'Why do plants need sunlight?'
              },
              <String, String>{
                'role': 'assistant',
                'text':
                    'Plants use sunlight as energy to turn water and carbon dioxide into food. This process is called photosynthesis.'
              },
              <String, String>{
                'role': 'user',
                'text': 'Can you give me an easy example?'
              },
              <String, String>{
                'role': 'assistant',
                'text':
                    'Think of a leaf as a tiny kitchen. Sunlight powers that kitchen, helping the plant prepare its own food.'
              },
            ]),
        ScanRecord(
            id: 'demo-fractions',
            title: 'Understanding Fractions',
            subject: 'Maths',
            source: 'scan',
            extractedText: 'A fraction is a part of a whole.',
            explanation: 'Fractions describe equal parts.',
            createdAtIso: '2026-11-28T12:00:00Z',
            pageNumber: 12),
      ]),
    );
    // In-memory example student for the profile design preview, never synced.
    _returningServices!.studentProfile.profile = const StudentProfile(
        name: 'Riya Das',
        classLevel: '8',
        board: 'WBBSE',
        subjects: <String>['Mathematics', 'Science', 'Bengali', 'English']);
    final demoNow = StudentProfileService.indiaNow();
    _returningServices!.studentProfile.attendance = <String>{
      for (final day in <int>[
        1,
        3,
        5,
        7,
        9,
        12,
        14,
        17,
        19,
        21,
        24,
        26,
        demoNow.day
      ])
        if (day <= demoNow.day)
          StudentProfileService.dayKey(
              DateTime(demoNow.year, demoNow.month, day)),
    };
    _servicesBn = await buildShotServices(
      prefs: _shotPrefsBn,
      pulseController: _shotPulse,
      reviewController: _shotReview,
    );
    // The admin console renders on sample data: no Supabase project, no admin
    // account, and every tab (Students, Plans, Usage, Promos) filled as it
    // would be in production.
    _servicesAdmin = await buildShotServices(
      prefs: _shotPrefs,
      pulseController: _shotPulse,
      reviewController: _shotReview,
    );
    _servicesAdmin!.admin.enableDemoMode();
    // Show the gate's "sample-data preview" card in the shot, as it appears
    // on the web build.
    // ignore: invalid_use_of_visible_for_testing_member
    AdminService.debugDemoAvailable = true;
  },
);

TeacherServices? _services;
TeacherServices? _servicesBn;
TeacherServices? _returningServices;
TeacherServices? _servicesAdmin;

final List<Shot> shots = <Shot>[
  Shot(
      name: 'subject_picker',
      dark: false,
      logicalSize: const Size(390, 1250),
      build: () => Scaffold(
          body: SafeArea(
              child: StudentProfileEditor(
                  service: _returningServices!.studentProfile, bn: false)))),
  Shot(
      name: 'saved_lessons',
      dark: false,
      build: () => const AppShell(initialIndex: 1)),
  Shot(
      name: 'saved_lesson',
      dark: false,
      build: () =>
          SavedLessonScreen(record: _returningServices!.scans.records.first)),
  Shot(
      name: 'profile_demo',
      dark: false,
      logicalSize: const Size(390, 1440),
      build: () => const AppShell(initialIndex: 2)),
  Shot(
      name: 'profile',
      dark: false,
      build: () => const AppShell(initialIndex: 2)),
  Shot(name: 'home', dark: false, build: () => const AppShell()),
  Shot(name: 'home_returning', dark: false, build: () => const AppShell()),
  Shot(name: 'login', build: () => const AuthScreen(onFinished: null)),
  Shot(
      name: 'login_bangla', build: () => _BanglaLoginShot(prefs: _shotPrefsBn)),
  Shot(name: 'premium', build: () => const PremiumScreen(embedded: true)),
  Shot(name: 'history', build: () => const HistoryScreen()),
  Shot(name: 'admin', build: () => const AdminHomeScreen()),
  Shot(
      name: 'admin_students',
      logicalSize: const Size(390, 1250),
      build: () => const AdminHomeScreen(initialTabIndex: 1)),
  Shot(
      name: 'admin_plans',
      logicalSize: const Size(390, 1250),
      build: () => const AdminHomeScreen(initialTabIndex: 2)),
  Shot(
      name: 'admin_usage',
      logicalSize: const Size(390, 1400),
      build: () => const AdminHomeScreen(initialTabIndex: 3)),
  Shot(
      name: 'admin_config',
      logicalSize: const Size(390, 1400),
      build: () => const AdminHomeScreen(initialTabIndex: 5)),
  Shot(
      name: 'admin_promos',
      logicalSize: const Size(390, 1100),
      build: () => const AdminHomeScreen(initialTabIndex: 6)),
  Shot(
      name: 'admin_audit',
      logicalSize: const Size(390, 1100),
      build: () => const AdminHomeScreen(initialTabIndex: 7)),
  Shot(
      name: 'admin_server',
      logicalSize: const Size(390, 1100),
      build: () => const AdminHomeScreen(initialTabIndex: 8)),
  Shot(name: 'admin_gate', build: () => const AdminGateScreen()),
  Shot(
    name: 'settings',
    build: () => SettingsScreen(
      pulseController: _shotPulse,
      preferences: _shotPrefs,
      reviewController: _shotReview,
    ),
  ),
];

/// In-memory services for offline screenshot rendering.
/// The login screen in Bangla, which is the default for the home market and the
/// layout most likely to overflow: Bangla strings run longer than English.
class _BanglaLoginShot extends StatelessWidget {
  const _BanglaLoginShot({required this.prefs});

  final AppPreferences prefs;

  @override
  Widget build(BuildContext context) => AuthScreen(
        onFinished: null,
        key: ValueKey<String>('login-${prefs.isBangla}'),
      );
}

/// A Bangla copy of the shared preferences, so the Bangla shot really renders
/// Bangla instead of re-using the English scope.
final AppPreferences _shotPrefsBn = AppPreferences.inMemory(
  themeMode: ThemeMode.light,
  isBangla: true,
);

Future<TeacherServices> buildShotServices({
  required AppPreferences prefs,
  required AppPulseController pulseController,
  required SmartReviewController reviewController,
}) {
  return TeacherServices.forShots(
    preferences: prefs,
    pulseController: pulseController,
    reviewController: reviewController,
  );
}
