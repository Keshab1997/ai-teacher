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

/// Worker C — Config tab: the save-propagation hint and the
/// "Recent Deepa answers" section (`admin_recent_ai_requests`, migration
/// 0025): who asked, whether the answer was grounded and how fast.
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
  Future<TeacherServices> servicesWithConsole(
      AdminConsoleService console) async {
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
      admin: _InjectedAdminService(prefs: prefs, console: console),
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

  @override
  String get adminIdentity => 'demo-preview';
}
