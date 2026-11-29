import 'package:ai_teacher/models/scan_record.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/screens/admin/admin_home_screen.dart';
import 'package:ai_teacher/screens/auth_screen.dart';
import 'package:ai_teacher/screens/history_screen.dart';
import 'package:ai_teacher/screens/app_shell.dart';
import 'package:ai_teacher/screens/premium_screen.dart';
import 'package:ai_teacher/screens/settings_screen.dart';
import 'package:ai_teacher/services/app_preferences.dart';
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
    services: shot.name == 'home_returning'
        ? _returningServices!
        : (shot.name.endsWith('_bangla') ? _servicesBn! : _services!),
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
            pageNumber: 24),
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
    _servicesBn = await buildShotServices(
      prefs: _shotPrefsBn,
      pulseController: _shotPulse,
      reviewController: _shotReview,
    );
  },
);

TeacherServices? _services;
TeacherServices? _servicesBn;
TeacherServices? _returningServices;

final List<Shot> shots = <Shot>[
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
