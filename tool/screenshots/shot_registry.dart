import 'package:ai_teacher/screens/admin/admin_home_screen.dart';
import 'package:ai_teacher/screens/history_screen.dart';
import 'package:ai_teacher/screens/home_screen.dart';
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
    services: _services!,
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
  },
);

TeacherServices? _services;

final List<Shot> shots = <Shot>[
  Shot(name: 'home', build: () => const HomeScreen()),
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
