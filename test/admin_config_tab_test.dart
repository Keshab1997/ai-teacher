import 'dart:convert';

import 'package:ai_teacher/models/remote_settings.dart';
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

/// Worker C — Config tab: the save-propagation hint, the
/// "Recent Deepa answers" section and (this batch) the structured exam
/// calendar with the live Deepa preview + the Hub live-search switch.
/// Sentinel settings with one non-default value per group, used to prove
/// copyWith only touches what it must.
const RemoteAppSettings _sentinel = RemoteAppSettings(
  maintenanceMode: false,
  aiEnabled: false,
  premiumEnabled: true,
  freeScansPerDay: 3,
  freeDoubtsPerDay: 9,
  guestLoginEnabled: false,
  realtimeSearchEnabled: false,
  hubWebSearchEnabled: true,
  boardCalendarBn: 'x',
  boardCalendarEn: 'y',
  noticeBn: 'notice-bn',
  noticeEn: 'notice-en',
  homeTitleEn: 'home-en',
  updatedAtIso: '2026-01-01T00:00:00Z',
  updatedBy: 'someone',
);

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

  /// Same shape as [services] but with the admin service handing out
  /// [console] — the pattern for making one RPC unavailable or canned.
  Future<TeacherServices> servicesWithConsole(AdminConsoleService console,
      {String? seedSettingsJson}) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      if (seedSettingsJson != null)
        'ai_teacher_remote_settings_v1': seedSettingsJson,
    });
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
    final admin = _InjectedAdminService(prefs: prefs, console: console);
    await admin.loadSettings();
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
      admin: admin,
      remoteConfig: await RemoteConfigService.init(prefs: prefs),
      pulseController: pulse,
      reviewController: review,
    );
  }

  /// A phone-tall viewport, taller than the whole Config form (multiline
  /// calendar editors + the recent answers list are below the fold of a
  /// normal phone): a ListView only builds what is on screen, so tests that
  /// assert on the section need everything built.
  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 4600);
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

  testWidgets('three rows render, incl. the Student XXXXXXXX name fallback',
      (tester) async {
    tall(tester);
    final TeacherServices s = await servicesWithConsole(_ThreeRowsConsole());
    await tester.pumpWidget(app(s, 'config-recent-three', 5));
    await tester.pumpAndSettle();

    // Student with a name, student without one, and a plain scan row.
    expect(find.textContaining('Riya Das'), findsOneWidget);
    expect(find.textContaining('Student 8A2E6F1C'), findsOneWidget);
    expect(find.textContaining('Sadia Islam'), findsOneWidget);
    // The failed row carries 'failed'; the grounded row its sources.
    expect(find.textContaining('failed'), findsOneWidget);
    expect(find.textContaining('grounded · 6 sources'), findsOneWidget);
    // Two rows carry no grounding info → both say 'plain'.
    expect(find.textContaining('plain'), findsNWidgets(2));
    // Latency rendered as seconds.
    expect(find.textContaining('6.1 s'), findsOneWidget);
    expect(find.textContaining('8.4 s'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a missing migration keeps the tab usable with one muted line',
      (tester) async {
    tall(tester);
    final TeacherServices s =
        await servicesWithConsole(_UnavailableAiConsole());
    await tester.pumpWidget(app(s, 'config-recent-missing', 5));
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
          'Recent answers need migration 0025 (admin_recent_ai_requests).'),
      findsOneWidget,
    );
    // The tab itself is still fully usable — no exception leaked.
    expect(find.textContaining('Save configuration'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the save-propagation hint is shown under the save button',
      (tester) async {
    tall(tester);
    final TeacherServices s = await services();
    await tester.pumpWidget(app(s, 'config-save-hint', 5));
    await tester.pumpAndSettle();

    expect(find.textContaining('Deepa picks up a save within about a minute.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the demo console renders the sample answers offline',
      (tester) async {
    tall(tester);
    final TeacherServices s =
        await servicesWithConsole(AdminDemoConsole(latency: Duration.zero));
    await tester.pumpWidget(app(s, 'config-recent-demo', 5));
    await tester.pumpAndSettle();

    // First sample row: Riya Das, grounded with 6 sources, 6.1 s.
    // (The 6-row sample pattern repeats over the 12 sample students, so the
    // grounded-with-6-sources shape appears twice.)
    expect(find.textContaining('Riya Das'), findsOneWidget);
    expect(find.textContaining('grounded · 6 sources'), findsNWidgets(2));
    expect(find.textContaining('doubt'), findsWidgets);
    expect(find.textContaining('No answers yet.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('hub_web_search_enabled — RemoteAppSettings contract', () {
    test('defaults to true when the key is missing', () {
      expect(
        RemoteAppSettings.fromJson(<String, dynamic>{}).hubWebSearchEnabled,
        isTrue,
      );
    });

    test('an explicit false stays false', () {
      expect(
        RemoteAppSettings.fromJson(
          <String, dynamic>{'hub_web_search_enabled': false},
        ).hubWebSearchEnabled,
        isFalse,
      );
    });

    test('toJson carries the key', () {
      expect(
        RemoteAppSettings.fromJson(<String, dynamic>{})
            .toJson()['hub_web_search_enabled'],
        isTrue,
      );
      expect(
        const RemoteAppSettings(hubWebSearchEnabled: false)
            .toJson()['hub_web_search_enabled'],
        isFalse,
      );
    });

    test('copyWith(hubWebSearchEnabled: false) keeps every other field', () {
      // The sentinel ships with the hub flag ON, so the flip is observable.
      final RemoteAppSettings copied =
          _sentinel.copyWith(hubWebSearchEnabled: false);
      expect(copied.hubWebSearchEnabled, isFalse);
      final Map<String, dynamic> before = _sentinel.toJson()
        ..remove('hub_web_search_enabled');
      final Map<String, dynamic> after = copied.toJson()
        ..remove('hub_web_search_enabled');
      expect(after, before);
    });
  });

  // The brief: a string that appears in both a row field and the preview is
  // only ever located with find.textContaining — never find.text.
  testWidgets('calendar text parses into structured rows on load',
      (tester) async {
    tall(tester);
    const seed = <String, dynamic>{
      'board_calendar_bn': '- মাধ্যমিক — ১২ ফেব্রুয়ারি\nইংরেজি\n\n',
      'board_calendar_en': 'Mid-term exam — 3 March',
    };
    final TeacherServices s = await servicesWithConsole(
      AdminDemoConsole(latency: Duration.zero),
      seedSettingsJson: jsonEncode(seed),
    );
    await tester.pumpWidget(app(s, 'config-calendar-parse', 5));
    await tester.pumpAndSettle();

    bool hasField(String label, String text) => tester
        .widgetList<TextField>(
          find.byType(TextField),
        )
        .any((TextField f) =>
            f.decoration?.labelText == label && f.controller?.text == text);

    // Bangla rows — the bullet marker is stripped, the date is kept.
    expect(hasField('নাম', 'মাধ্যমিক'), isTrue);
    expect(hasField('তারিখ', '১২ ফেব্রুয়ারি'), isTrue);
    // No separator: the whole line is the name, the date stays empty.
    expect(hasField('নাম', 'ইংরেজি'), isTrue);
    // English is a separate list — it is not mixed into the Bangla rows.
    expect(hasField('Name', 'Mid-term exam'), isTrue);
    expect(hasField('Date', '3 March'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Deepa preview shows the serialised lines and stays live',
      (tester) async {
    tall(tester);
    final TeacherServices s = await servicesWithConsole(
      AdminDemoConsole(latency: Duration.zero),
    );
    await tester.pumpWidget(app(s, 'config-calendar-preview', 5));
    await tester.pumpAndSettle();

    // Both lists start empty → both empty notes are shown.
    expect(
      find.textContaining('— খালি: Deepa ক্যালেন্ডার ব্যবহার করবে না —'),
      findsOneWidget,
    );
    expect(
      find.textContaining('— empty: Deepa will not use a calendar —'),
      findsOneWidget,
    );

    // Add a Bangla line — the add button appends an empty row.
    await tester.ensureVisible(find.textContaining('+ লাইন যোগ করুন'));
    await tester.tap(find.textContaining('+ লাইন যোগ করুন'));
    await tester.pumpAndSettle();

    final Finder nameField = find.byWidgetPredicate(
      (Widget w) => w is TextField && w.decoration?.labelText == 'নাম',
    );
    final Finder dateField = find.byWidgetPredicate(
      (Widget w) => w is TextField && w.decoration?.labelText == 'তারিখ',
    );
    expect(nameField, findsOneWidget);
    expect(dateField, findsOneWidget);

    // Typing re-serialises into the preview on every keystroke.
    await tester.enterText(nameField, 'মাধ্যমিক');
    await tester.pump();
    await tester.enterText(dateField, '১২ ফেব্রুয়ারি');
    await tester.pumpAndSettle();

    expect(
      find.textContaining('মাধ্যমিক — ১২ ফেব্রুয়ারি'),
      findsWidgets,
    );
    expect(
      find.textContaining('— খালি: Deepa ক্যালেন্ডার ব্যবহার করবে না —'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('saving serialises the calendar and carries the Hub switch',
      (tester) async {
    tall(tester);
    const seed = <String, dynamic>{
      'board_calendar_bn': '- মাধ্যমিক — ১২ ফেব্রুয়ারি\n\n• ইংরেজি\n',
    };
    final TeacherServices s = await servicesWithConsole(
      AdminDemoConsole(latency: Duration.zero),
      seedSettingsJson: jsonEncode(seed),
    );
    final _InjectedAdminService service = s.admin as _InjectedAdminService;
    await tester.pumpWidget(app(s, 'config-calendar-save', 5));
    await tester.pumpAndSettle();

    // Flip the Hub live-search switch off (it defaults on).
    final Finder hubSwitch = find.widgetWithText(
      SwitchListTile,
      'Deepa-র লাইভ সার্চ (Hub)',
    );
    expect(hubSwitch, findsOneWidget);
    await tester.ensureVisible(hubSwitch);
    await tester.tap(hubSwitch);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.textContaining('Save configuration'));
    await tester.tap(find.textContaining('Save configuration'));
    await tester.pumpAndSettle();

    expect(service.capturedSaves, isNotEmpty);
    final RemoteAppSettings saved = service.capturedSaves.last;
    // Bullets, blank lines and blank dates are normalised away.
    expect(
      saved.boardCalendarBn,
      'মাধ্যমিক — ১২ ফেব্রুয়ারি\nইংরেজি',
    );
    // The Hub switch state was carried into the save.
    expect(saved.hubWebSearchEnabled, isFalse);
    expect(tester.takeException(), isNull);
  });
}

/// Three canned answers: a grounded doubt with a name, a failed scan with no
/// display name (the `Student XXXXXXXX` fallback), and a plain inspect.
class _ThreeRowsConsole extends AdminDemoConsole {
  _ThreeRowsConsole() : super(latency: Duration.zero);

  static final DateTime _now = DateTime.now().toUtc();

  @override
  Future<List<AdminAiRequest>> recentAiRequests({int limit = 20}) async {
    return <AdminAiRequest>[
      AdminAiRequest(
        userId: '3f9c1e2a-7b4d-4c8e-9a10-2e5b8c1d4a01',
        displayName: 'Riya Das',
        createdAt: _now.subtract(const Duration(minutes: 4)),
        action: 'doubt',
        status: 'succeeded',
        provider: 'google',
        grounded: true,
        sources: 6,
        latencyMs: 6120,
      ),
      AdminAiRequest(
        userId: '8a2e6f1c-0d9b-4a7e-8c3f-1b6d2e9f7a02',
        displayName: '',
        createdAt: _now.subtract(const Duration(minutes: 15)),
        action: 'scan',
        status: 'failed',
        provider: 'google',
        latencyMs: 8400,
      ),
      AdminAiRequest(
        userId: 'c47d0b58-3e2a-4f19-b6c7-9d8e0f1a2b03',
        displayName: 'Sadia Islam',
        createdAt: _now.subtract(const Duration(hours: 3)),
        action: 'inspect',
        status: 'succeeded',
        provider: 'google',
      ),
    ];
  }
}

/// The server does not have `admin_recent_ai_requests` yet — migration 0025.
class _UnavailableAiConsole extends AdminDemoConsole {
  _UnavailableAiConsole() : super(latency: Duration.zero);

  @override
  Future<List<AdminAiRequest>> recentAiRequests({int limit = 20}) async {
    throw const AdminConsoleException(
      'admin_recent_ai_requests does not exist yet',
      unavailable: true,
    );
  }
}

/// Reports the preview as on and hands out [console] for the admin screens.
class _InjectedAdminService extends AdminService {
  _InjectedAdminService({super.prefs, required AdminConsoleService console})
      : _fake = console;

  final AdminConsoleService _fake;

  @override
  AdminConsoleService? console() => _fake;

  @override
  bool get isDemo => true;

  @override
  bool get isUnlocked => true;

  /// Every settings object passed to [saveSettings], in order.
  final List<RemoteAppSettings> capturedSaves = <RemoteAppSettings>[];

  @override
  Future<bool> saveSettings(RemoteAppSettings next) async {
    capturedSaves.add(next);
    return super.saveSettings(next);
  }

  @override
  String get adminIdentity => 'demo-preview';
}
