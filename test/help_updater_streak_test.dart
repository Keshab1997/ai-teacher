import 'package:ai_teacher/screens/home_screen.dart';
import 'package:ai_teacher/screens/settings_screen.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/teacher_faq_catalog.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_app_updater_kit/smart_app_updater_kit.dart';
import 'package:smart_help_faq_kit/smart_help_faq_kit.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_streaks_gamify_kit/smart_streaks_gamify_kit.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

Future<TeacherServices> _buildServices({
  bool bangla = false,
  HelpFaqController? help,
  SmartAppUpdaterController? updater,
  StreakController? streak,
  SharedPreferences? prefs,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final resolvedPrefs = prefs ?? await SharedPreferences.getInstance();

  final pulse = AppPulseController(
    source: MemoryPulseSource(
      const PulseConfig(flags: <String, dynamic>{}),
    ),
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

  final entitlement = await EntitlementService.init(
    prefs: resolvedPrefs,
    billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
  );

  return TeacherServices(
    preferences: AppPreferences.inMemory(isBangla: bangla),
    entitlement: entitlement,
    ai: AiTeacherService(),
    scans: ScanStore(prefs: resolvedPrefs),
    pdf: PdfImportService(),
    voice: await SmartVoiceController.init(prefs: resolvedPrefs),
    admin: await AdminService.init(prefs: resolvedPrefs),
    remoteConfig: await RemoteConfigService.init(prefs: resolvedPrefs),
    pulseController: pulse,
    reviewController: review,
    helpController: help ?? await _helpWithPrefs(resolvedPrefs),
    updaterController: updater,
    streakController:
        streak ?? await StreakController.init(prefs: resolvedPrefs),
  );
}

Future<HelpFaqController> _helpWithPrefs(SharedPreferences prefs) async {
  final controller = HelpFaqController(items: buildTeacherFaqItems());
  await controller.init(prefs: prefs);
  return controller;
}

Widget _homeApp(TeacherServices services) => TeacherScope(
      services: services,
      child: MaterialApp(home: HomeScreen(onOpenTab: (_) {})),
    );

Widget _settingsApp(TeacherServices services) => TeacherScope(
      services: services,
      child: MaterialApp(
        home: SettingsScreen(
          pulseController: services.pulseController,
          preferences: services.preferences,
          reviewController: services.reviewController,
        ),
      ),
    );

void main() {
  testWidgets('update banner appears after check, opens center, dismisses',
      (WidgetTester tester) async {
    final prefs = await () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      return SharedPreferences.getInstance();
    }();
    final updater = SmartAppUpdaterController(
      androidPackageId: 'com.keshabstudios.aiteacher',
      mode: UpdateSourceMode.playOnly,
      playAdapter: FakePlayStoreUpdateAdapter(
        availability: const PlayUpdateAvailability(
          updateAvailable: true,
          flexibleAllowed: true,
          availableVersionCode: 2,
        ),
      ),
      installedVersionOverride: '1.0.0',
      installedBuildOverride: 1,
    );
    addTearDown(updater.dispose);
    await updater.checkForUpdates(prefs: prefs);
    expect(updater.bannerMode, UpdateBannerMode.availableUpdate);

    final services = await _buildServices(updater: updater, prefs: prefs);
    await tester.pumpWidget(_homeApp(services));
    await tester.pumpAndSettle();

    expect(find.byType(SmartUpdateBanner), findsOneWidget);
    expect(find.textContaining('New update available'), findsWidgets);

    // Tapping the banner opens the Update Center.
    await tester.tap(find
        .descendant(
          of: find.byType(SmartUpdateBanner),
          matching: find.byType(InkWell),
        )
        .first);
    await tester.pumpAndSettle();
    expect(find.byType(SmartUpdateCenterScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Dismissing hides the banner content cleanly.
    await tester.tap(find.descendant(
      of: find.byType(SmartUpdateBanner),
      matching: find.byIcon(Icons.close_rounded),
    ));
    await tester.pumpAndSettle();
    expect(updater.bannerMode, UpdateBannerMode.none);
    expect(find.textContaining('New update available'), findsNothing);
  });

  testWidgets('streak chip shows activity in EN and Bangla digits',
      (WidgetTester tester) async {
    final prefs = await () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      return SharedPreferences.getInstance();
    }();
    final streak = await StreakController.init(prefs: prefs);
    addTearDown(streak.dispose);

    final en = await _buildServices(streak: streak, prefs: prefs);
    await tester.pumpWidget(_homeApp(en));
    await tester.pumpAndSettle();
    expect(find.byType(StreakCompactChip), findsOneWidget);
    expect(find.text('0'), findsOneWidget);

    await streak.recordActivity(xp: 10);
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);

    final bn = await _buildServices(bangla: true, streak: streak, prefs: prefs);
    await tester.pumpWidget(_homeApp(bn));
    await tester.pumpAndSettle();
    expect(find.text('১'), findsOneWidget);
  });

  testWidgets('narrow Bangla enlarged home renders with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final prefs = await () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      return SharedPreferences.getInstance();
    }();
    final updater = SmartAppUpdaterController(
      androidPackageId: 'com.keshabstudios.aiteacher',
      mode: UpdateSourceMode.playOnly,
      playAdapter: FakePlayStoreUpdateAdapter(
        availability: const PlayUpdateAvailability(
          updateAvailable: true,
          flexibleAllowed: true,
          availableVersionCode: 2,
        ),
      ),
      installedVersionOverride: '1.0.0',
      installedBuildOverride: 1,
    );
    addTearDown(updater.dispose);
    await updater.checkForUpdates(prefs: prefs);
    final services = await _buildServices(
      bangla: true,
      updater: updater,
      streak: await StreakController.init(prefs: prefs),
      prefs: prefs,
    );
    await tester.pumpWidget(_homeApp(services));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byType(StreakCompactChip, skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byType(SmartUpdateBanner, skipOffstage: false),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('home-scan-page')),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
        find.byKey(const ValueKey<String>('home-scan-page')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('home-upload-pdf')), findsOneWidget);
  });

  testWidgets('quick tip dismissal persists across HelpFaqController reload',
      (WidgetTester tester) async {
    final prefs = await () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      return SharedPreferences.getInstance();
    }();
    final help = await _helpWithPrefs(prefs);
    addTearDown(help.dispose);
    final services = await _buildServices(help: help, prefs: prefs);
    await tester.pumpWidget(_homeApp(services));
    await tester.pumpAndSettle();

    expect(find.byType(QuickTipBanner), findsOneWidget);
    expect(find.textContaining('well-lit page'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byType(QuickTipBanner),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(QuickTipBanner),
      matching: find.byIcon(Icons.close_rounded),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('well-lit page'), findsNothing);
    expect(help.shouldShowTip('home_first_scan_tip'), isFalse);

    // A fresh controller over the same storage must stay dismissed.
    final reloaded = await _helpWithPrefs(prefs);
    addTearDown(reloaded.dispose);
    expect(reloaded.shouldShowTip('home_first_scan_tip'), isFalse);
  });

  testWidgets('settings opens searchable help center with support email',
      (WidgetTester tester) async {
    final prefs = await () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      return SharedPreferences.getInstance();
    }();
    final help = await _helpWithPrefs(prefs);
    addTearDown(help.dispose);
    final updater = SmartAppUpdaterController(
      androidPackageId: 'com.keshabstudios.aiteacher',
      mode: UpdateSourceMode.playOnly,
      playAdapter: FakePlayStoreUpdateAdapter(),
      installedVersionOverride: '1.0.0',
      installedBuildOverride: 1,
    );
    addTearDown(updater.dispose);
    final services =
        await _buildServices(help: help, updater: updater, prefs: prefs);
    await tester.pumpWidget(_settingsApp(services));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byType(HelpSettingsTile, skipOffstage: false),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.byType(HelpSettingsTile, skipOffstage: false),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.byType(UpdateSettingsTile, skipOffstage: false),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.byType(UpdateSettingsTile, skipOffstage: false),
      findsOneWidget,
    );

    await tester.tap(find.byType(HelpSettingsTile, skipOffstage: false));
    await tester.pumpAndSettle();
    expect(find.byType(HelpCenterScreen, skipOffstage: false), findsOneWidget);
    expect(help.filteredItems(), isNotEmpty);

    // Search filters the FAQ list by query.
    await tester.enterText(
        find.byType(TextField, skipOffstage: false).first, 'zzzzqq');
    await tester.pumpAndSettle();
    expect(help.query, 'zzzzqq');
    expect(help.filteredItems(), isEmpty);

    await tester.enterText(
        find.byType(TextField, skipOffstage: false).first, 'scan');
    await tester.pumpAndSettle();
    expect(help.filteredItems(), isNotEmpty);

    // The support contact card carries the production support email.
    await tester.scrollUntilVisible(
      find.byType(SupportContactCard, skipOffstage: false),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    final card = tester.widget<SupportContactCard>(
      find.byType(SupportContactCard, skipOffstage: false),
    );
    expect(card.config.supportEmail, 'keshabsarkar2018@gmail.com');
  });
}
