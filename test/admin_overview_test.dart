import 'package:ai_teacher/models/remote_settings.dart';
import 'package:ai_teacher/screens/admin/admin_console_widgets.dart';
import 'package:ai_teacher/screens/admin/admin_home_screen.dart';
import 'package:ai_teacher/services/admin_console_service.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

/// Worker C — Overview / Promos / Server tabs on the preview scope: the server
/// dashboard, the activity feed, the stored promo codes and the live ping.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<TeacherServices> services() async {
    final AppPulseController pulse = AppPulseController(
        source: MemoryPulseSource(const PulseConfig()),
        storage: InMemoryPulseStorage(),
        appVersion: '1',
        buildNumber: 1);
    final SmartReviewController review = SmartReviewController(
        feedbackSink: MemoryFeedbackSink(),
        storage: InMemoryReviewStorage(),
        storeAdapter: FakeStoreReviewAdapter(),
        appName: 'Test',
        appVersion: '1',
        buildNumber: '1');
    final TeacherServices s = await TeacherServices.forShots(
        preferences: AppPreferences.inMemory(isBangla: false),
        pulseController: pulse,
        reviewController: review);
    s.admin.enableDemoMode();
    return s;
  }

  /// Same shape as `TeacherServices.forShots` but with the admin service
  /// swapped out, so the activity RPC can be made to fail.
  Future<TeacherServices> servicesWithUnavailableActivity() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final AppPulseController pulse = AppPulseController(
        source: MemoryPulseSource(const PulseConfig()),
        storage: InMemoryPulseStorage(),
        appVersion: '1',
        buildNumber: 1);
    final SmartReviewController review = SmartReviewController(
        feedbackSink: MemoryFeedbackSink(),
        storage: InMemoryReviewStorage(),
        storeAdapter: FakeStoreReviewAdapter(),
        appName: 'Test',
        appVersion: '1',
        buildNumber: '1');
    return TeacherServices(
      preferences: AppPreferences.inMemory(isBangla: false),
      entitlement: await EntitlementService.init(
        prefs: prefs,
        billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
      ),
      ai: AiTeacherService(),
      scans: ScanStore(prefs: prefs),
      pdf: PdfImportService(),
      voice: await SmartVoiceController.init(prefs: prefs),
      admin: _UnavailableActivityAdminService(prefs: prefs),
      remoteConfig: await RemoteConfigService.init(prefs: prefs),
      pulseController: pulse,
      reviewController: review,
    );
  }

  /// Same shape as [services] but with a recording admin service, so the App
  /// config tab's saves can be observed.
  Future<TeacherServices> servicesWithRecordingAdmin() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final AppPulseController pulse = AppPulseController(
        source: MemoryPulseSource(const PulseConfig()),
        storage: InMemoryPulseStorage(),
        appVersion: '1',
        buildNumber: 1);
    final SmartReviewController review = SmartReviewController(
        feedbackSink: MemoryFeedbackSink(),
        storage: InMemoryReviewStorage(),
        storeAdapter: FakeStoreReviewAdapter(),
        appName: 'Test',
        appVersion: '1',
        buildNumber: '1');
    return TeacherServices(
      preferences: AppPreferences.inMemory(isBangla: false),
      entitlement: await EntitlementService.init(
        prefs: prefs,
        billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
      ),
      ai: AiTeacherService(),
      scans: ScanStore(prefs: prefs),
      pdf: PdfImportService(),
      voice: await SmartVoiceController.init(prefs: prefs),
      admin: _RecordingSaveAdminService(prefs: prefs),
      remoteConfig: await RemoteConfigService.init(prefs: prefs),
      pulseController: pulse,
      reviewController: review,
    );
  }

  /// A phone-tall viewport: the console lists are long and a ListView only
  /// builds what is on screen.
  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Widget app(TeacherServices s, String key, int tab) => TeacherScope(
        services: s,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: AdminHomeScreen(
            key: ValueKey<String>(key),
            initialTabIndex: tab,
          ),
        ),
      );

  group('Overview tab (preview scope)', () {
    testWidgets('shows the server dashboard numbers', (tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(app(s, 'overview-stats', 0));
      await tester.pumpAndSettle();

      // 12 sample students, 2 joined this week (Sneha Roy, Ankit Das).
      // ('Students' matches the tab label too, hence findsNWidgets.)
      expect(find.text('Students'), findsNWidgets(2));
      expect(find.text('12'), findsWidgets);
      expect(find.text('New 7d'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);
      expect(find.text('Premium'), findsWidgets); // server + device rows
      expect(find.textContaining('% of users'), findsOneWidget);
      expect(find.text('Pages'), findsOneWidget);
      // The device cards stay too — as a smaller second row.
      expect(find.text('Saved pages'), findsOneWidget);
      expect(find.text('Scans today'), findsNWidgets(2));
      // 7-day chart from usageDaily(7).
      expect(find.byType(AdminBarChart), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the activity feed shows name + id chips', (tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(app(s, 'overview-feed', 0));
      await tester.pumpAndSettle();

      expect(find.textContaining('Recent activity'), findsOneWidget);
      // Newest rows first: Riya Das (id 3F9C1E2A) is the first sample row
      // and the newest sign-up (Sneha Roy) closes the feed.
      expect(find.text('Riya Das'), findsWidgets);
      expect(find.text('ID 3F9C1E2A'), findsWidgets);
      expect(find.textContaining('tokens'), findsWidgets);
      expect(find.textContaining('Signed up'), findsOneWidget);
      expect(find.byType(AdminStudentIdChip), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hides Recent activity when the RPC is unavailable',
        (tester) async {
      tall(tester);
      final TeacherServices s = await servicesWithUnavailableActivity();
      await tester.pumpWidget(app(s, 'overview-unavailable', 0));
      await tester.pumpAndSettle();

      // The dashboard still renders; only the feed is hidden.
      // ('Students' also matches the tab label.)
      expect(find.text('Students'), findsNWidgets(2));
      expect(find.byType(AdminBarChart), findsOneWidget);
      expect(find.textContaining('Recent activity'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a console the old device content stays',
        (tester) async {
      tall(tester);
      // No enableDemoMode(): console() == null, like a signed-out build.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final AppPulseController pulse = AppPulseController(
          source: MemoryPulseSource(const PulseConfig()),
          storage: InMemoryPulseStorage(),
          appVersion: '1',
          buildNumber: 1);
      final SmartReviewController review = SmartReviewController(
          feedbackSink: MemoryFeedbackSink(),
          storage: InMemoryReviewStorage(),
          storeAdapter: FakeStoreReviewAdapter(),
          appName: 'Test',
          appVersion: '1',
          buildNumber: '1');
      final TeacherServices s = await TeacherServices.forShots(
          preferences: AppPreferences.inMemory(isBangla: false),
          pulseController: pulse,
          reviewController: review);
      await tester.pumpWidget(app(s, 'overview-no-console', 0));
      await tester.pumpAndSettle();

      expect(find.text('Saved pages'), findsOneWidget);
      expect(find.text('Central provider routing'), findsOneWidget);
      // No server dashboard cards ('Students' alone would match the tab).
      expect(find.text('New 7d'), findsNothing);
      expect(find.text('Active 7d'), findsNothing);
      expect(find.textContaining('Recent activity'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Promos tab (preview scope)', () {
    testWidgets('lists stored codes with redeemed-by name + id',
        (tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(app(s, 'promos-list', 6));
      await tester.pumpAndSettle();

      // Seeded codes from the sample data.
      expect(find.textContaining('AIT-7K2M'), findsOneWidget);
      expect(find.textContaining('AIT-3P8D'), findsOneWidget);
      // Redeemed rows show name + id; unused rows say so.
      expect(find.text('Redeemed by Sadia Islam'), findsOneWidget);
      expect(find.text('ID C47D0B58'), findsOneWidget);
      expect(find.text('Redeemed by Priya Chatterjee'), findsOneWidget);
      expect(find.text('ID 7A1D0C6E'), findsOneWidget);
      expect(find.text('Redeemed by Mimi Sen'), findsOneWidget);
      expect(find.text('ID 9B7F4E2D'), findsOneWidget);
      expect(find.text('unused'), findsNWidgets(2));
      expect(find.textContaining('Facebook study group'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Generate creates codes and the stored list grows',
        (tester) async {
      tall(tester);
      final TeacherServices s = await services();
      final AdminConsoleService console = s.admin.console()!;
      final int before =
          (await tester.runAsync(() => console.promoCodes()))!.length;

      await tester.pumpWidget(app(s, 'promos-generate', 6));
      await tester.pumpAndSettle();
      expect(find.text('Copy code,hash list'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Generate'));
      await tester.pumpAndSettle();

      // The clear codes are shown once, with the copy button.
      expect(find.text('Copy code,hash list'), findsOneWidget);
      expect(find.textContaining('Shown once'), findsOneWidget);

      final List<AdminPromoCodeRow> rows =
          (await tester.runAsync(() => console.promoCodes()))!;
      expect(rows.length, before + 5);
      // The newest codes lead the list.
      expect(rows.first.code, startsWith('AIT-'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('revoking a code removes it from the stored list',
        (tester) async {
      tall(tester);
      final TeacherServices s = await services();
      final AdminConsoleService console = s.admin.console()!;
      final int before =
          (await tester.runAsync(() => console.promoCodes()))!.length;

      await tester.pumpWidget(app(s, 'promos-revoke', 6));
      await tester.pumpAndSettle();

      // Revoke the first stored code via its row's Revoke button.
      await tester.tap(find.byTooltip('Revoke').first);
      await tester.pumpAndSettle();
      // Confirm in the dialog.
      await tester.tap(find.widgetWithText(FilledButton, 'Revoke'));
      await tester.pumpAndSettle();

      final List<AdminPromoCodeRow> rows =
          (await tester.runAsync(() => console.promoCodes()))!;
      expect(rows.length, before - 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('Server tab (preview scope)', () {
    testWidgets('shows the live ping row above the static checks',
        (tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(app(s, 'server-ping', 8));
      await tester.pumpAndSettle();

      expect(find.textContaining('Supabase reachable'), findsOneWidget);
      expect(find.textContaining('ms'), findsWidgets);
      // The ping row's Retry plus the new schema card's Retry.
      expect(find.byTooltip('Retry'), findsNWidgets(2));
      // The schema card renders above the ping row (demo = in step).
      expect(find.textContaining('Database up to date'), findsOneWidget);
      // The four static rows stay below.
      expect(find.text('AI Key Hub'), findsOneWidget);
      expect(find.text('Supabase (app backend)'), findsOneWidget);
      expect(find.text('Server-gated AI'), findsOneWidget);
      expect(find.text('Play Billing products'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('App config tab (preview scope)', () {
    testWidgets('renders the real-time answers section and saves it',
        (tester) async {
      tall(tester);
      final TeacherServices s = await servicesWithRecordingAdmin();
      await tester.pumpWidget(app(s, 'config-realtime', 5));
      await tester.pumpAndSettle();

      // The new section renders on the default settings (switch on,
      // both calendar fields empty).
      expect(find.text('REAL-TIME ANSWERS (DEEPA)'), findsOneWidget);
      expect(find.text('Live news lookup for time-sensitive questions'),
          findsOneWidget);
      expect(find.text('EXAM CALENDAR / ROUTINE'), findsOneWidget);
      expect(find.text('Deepa-র লাইভ সার্চ (Hub)'), findsOneWidget);

      // Toggle live lookup off and enter a structured Bangla routine.
      final Finder tile = find.widgetWithText(
          SwitchListTile, 'Live news lookup for time-sensitive questions');
      await tester.ensureVisible(tile);
      await tester
          .tap(find.descendant(of: tile, matching: find.byType(Switch)));
      await tester.pumpAndSettle();
      final Finder add = find.text('+ লাইন যোগ করুন');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      final Finder name = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'নাম');
      final Finder date = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'তারিখ');
      await tester.enterText(name, 'মাধ্যমিক ২০২৭');
      await tester.enterText(date, 'বাংলা ১২ ফেব্রুয়ারি');
      await tester.pumpAndSettle();

      // Save and observe what the tab hands to the admin service.
      final Finder saveButton =
          find.widgetWithText(FilledButton, 'Save configuration');
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      final _RecordingSaveAdminService adminService =
          s.admin as _RecordingSaveAdminService;
      expect(adminService.saveCalls, greaterThanOrEqualTo(1));
      final RemoteAppSettings? saved = adminService.lastSaved;
      expect(saved, isNotNull);
      expect(saved!.realtimeSearchEnabled, isFalse);
      expect(saved.boardCalendarBn, 'মাধ্যমিক ২০২৭ — বাংলা ১২ ফেব্রুয়ারি');
      expect(saved.boardCalendarEn, ''); // untouched
      // The save also stamps the audit trail fields locally.
      expect(saved.updatedAtIso, isNotEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('no overflow at 360 px with 1.3× text on all five tabs',
      (tester) async {
    tester.view.physicalSize = const Size(360, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final TeacherServices s = await services();

    await tester.pumpWidget(TeacherScope(
        services: s,
        child: MaterialApp(
            theme: AppTheme.light(),
            builder: (BuildContext context, Widget? child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
            home: const AdminHomeScreen(
                key: ValueKey<String>('overflow-0'), initialTabIndex: 0))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // A fresh key: DefaultTabController keeps its index across pumpWidget
    // calls when the widget type at the root is unchanged.
    await tester.pumpWidget(TeacherScope(
        services: s,
        child: MaterialApp(
            theme: AppTheme.light(),
            builder: (BuildContext context, Widget? child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
            home: const AdminHomeScreen(
                key: ValueKey<String>('overflow-6'), initialTabIndex: 6))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(TeacherScope(
        services: s,
        child: MaterialApp(
            theme: AppTheme.light(),
            builder: (BuildContext context, Widget? child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
            home: const AdminHomeScreen(
                key: ValueKey<String>('overflow-7'), initialTabIndex: 7))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(TeacherScope(
        services: s,
        child: MaterialApp(
            theme: AppTheme.light(),
            builder: (BuildContext context, Widget? child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
            home: const AdminHomeScreen(
                key: ValueKey<String>('overflow-8'), initialTabIndex: 8))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 5 = App config — the densest form, including the multiline Bengali
    // calendar editor.
    await tester.pumpWidget(TeacherScope(
        services: s,
        child: MaterialApp(
            theme: AppTheme.light(),
            builder: (BuildContext context, Widget? child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
            home: const AdminHomeScreen(
                key: ValueKey<String>('overflow-5'), initialTabIndex: 5))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

/// `_UnavailableActivityConsole` answers every RPC from the sample data except
/// `admin_recent_activity`, which the server does not have yet.
class _UnavailableActivityConsole extends AdminDemoConsole {
  _UnavailableActivityConsole() : super(latency: Duration.zero);

  @override
  Future<List<AdminActivityRow>> recentActivity({int limit = 20}) async {
    throw const AdminConsoleException(
      'admin_recent_activity does not exist yet',
      unavailable: true,
    );
  }
}

/// Reports the preview as on and hands out [_UnavailableActivityConsole] so
/// the Overview's activity section takes the `unavailable` path.
class _UnavailableActivityAdminService extends AdminService {
  _UnavailableActivityAdminService({super.prefs});

  late final _UnavailableActivityConsole _fake = _UnavailableActivityConsole();

  @override
  AdminConsoleService? console() => _fake;

  @override
  bool get isDemo => true;

  @override
  bool get isUnlocked => true;

  @override
  String get adminIdentity => 'demo-preview';
}

/// Reports the preview as on and records every `saveSettings` call, so the
/// App config tab's save can be asserted. `isDemo` keeps the save local —
/// no server round-trip — exactly like the sample-data preview.
class _RecordingSaveAdminService extends AdminService {
  _RecordingSaveAdminService({super.prefs});

  int saveCalls = 0;
  RemoteAppSettings? lastSaved;

  @override
  AdminConsoleService? console() => null;

  @override
  bool get isDemo => true;

  @override
  bool get isUnlocked => true;

  @override
  String get adminIdentity => 'demo-preview';

  @override
  Future<bool> saveSettings(RemoteAppSettings next) async {
    saveCalls++;
    final bool ok = await super.saveSettings(next);
    // `settings` is the stamped copy the server (or the on-device cache) took.
    lastSaved = settings;
    return ok;
  }
}
