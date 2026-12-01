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

/// Worker C — Audit tab (`admin_audit_list`) and the Server tab's database
/// schema card (`admin_server_info` / `admin_ping`).
///
/// NOTE on the demo seeds (lib/services/admin_demo_data.dart): the
/// `premium.revoke` sample targets `people[2]` — **Sadia Islam, ID
/// C47D0B58** ('Promo expired', 31 days ago) — not E15C9A73 (Tanvir Ahmed,
/// people[3]). The tests assert what the build actually shows.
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
  /// [console] instead of the shared sample console — the pattern for making
  /// one RPC unavailable / recording the calls the UI makes.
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

  group('Audit tab (preview scope)', () {
    testWidgets('Audit tab is index 7, Server tab is index 8', (tester) async {
      tall(tester);
      final TeacherServices s = await services();

      await tester.pumpWidget(app(s, 'audit-tab-7', 7));
      await tester.pumpAndSettle();

      // The tab labels exist; 7 landed on the audit feed…
      expect(find.text('Audit'), findsOneWidget);
      expect(find.text('Server'), findsOneWidget);
      expect(find.text('500'), findsOneWidget); // the limit chips
      expect(find.text('premium.grant'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // …and a fresh screen at 8 lands on the server tab.
      await tester.pumpWidget(app(s, 'server-tab-8', 8));
      await tester.pumpAndSettle();
      expect(find.text('AI Key Hub'), findsOneWidget); // server static rows
      expect(find.text('premium.grant'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('grant chip, name + id chip for the revoke row',
        (tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(app(s, 'audit-rows', 7));
      await tester.pumpAndSettle();

      // The grant seed: premium.grant for Riya Das (ID 3F9C1E2A).
      expect(find.text('premium.grant'), findsOneWidget);
      expect(find.text('Riya Das'), findsOneWidget);
      expect(find.text('ID 3F9C1E2A'), findsOneWidget);
      // The revoke seed: premium.revoke for Sadia Islam (ID C47D0B58).
      expect(find.text('premium.revoke'), findsOneWidget);
      expect(find.text('Sadia Islam'), findsOneWidget);
      expect(find.text('ID C47D0B58'), findsOneWidget);
      expect(find.byType(AdminStudentIdChip), findsNWidgets(2));
      // Entries without a student show the raw action on the chip only; the
      // title is a plain summary and there is no id chip.
      expect(find.text('promo.create'), findsOneWidget);
      expect(find.text('Promo codes created'), findsOneWidget);
      expect(find.text('config.update'), findsOneWidget);
      expect(find.text('App configuration saved'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("'Promos' filter hides premium rows and keeps promo rows",
        (tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(app(s, 'audit-filter-promos', 7));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Promos'));
      await tester.pumpAndSettle();

      expect(find.text('premium.grant'), findsNothing);
      expect(find.text('premium.revoke'), findsNothing);
      expect(find.text('config.update'), findsNothing);
      expect(find.text('promo.create'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("'Config' filter shows the config row", (tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(app(s, 'audit-filter-config', 7));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Config'));
      await tester.pumpAndSettle();

      expect(find.text('config.update'), findsOneWidget);
      expect(find.text('free_doubts_per_day 2 → 3'), findsOneWidget);
      expect(find.text('premium.grant'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('limit 500 chip asks the server for 500 rows', (tester) async {
      tall(tester);
      final RecordingAuditConsole recording = RecordingAuditConsole();
      final TeacherServices s = await servicesWithConsole(recording);
      await tester.pumpWidget(app(s, 'audit-limit-500', 7));
      await tester.pumpAndSettle();
      expect(recording.auditLogLimit, 30); // the default chip

      await tester.tap(find.widgetWithText(ChoiceChip, '500'));
      await tester.pumpAndSettle();

      expect(recording.auditLogLimit, 500);
      expect(tester.takeException(), isNull);
    });
  });

  group('Server schema card (preview scope)', () {
    testWidgets('demo database reports up to date', (tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(app(s, 'server-schema-demo', 8));
      await tester.pumpAndSettle();

      expect(find.textContaining('Database up to date'), findsOneWidget);
      expect(find.textContaining('Postgres'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('serverInfo unavailable but ping ok → needs 0021',
        (tester) async {
      tall(tester);
      final TeacherServices s =
          await servicesWithConsole(ServerInfoMissingConsole());
      await tester.pumpWidget(app(s, 'server-schema-0021', 8));
      await tester.pumpAndSettle();

      expect(find.textContaining('0025_admin_recent_ai_requests.sql'),
          findsOneWidget);
      expect(find.textContaining('Database up to date'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('both RPCs unavailable → needs 0020 then 0025', (tester) async {
      tall(tester);
      final TeacherServices s =
          await servicesWithConsole(EverythingMissingConsole());
      await tester.pumpWidget(app(s, 'server-schema-0020', 8));
      await tester.pumpAndSettle();

      // One card names both files, 0020 first.
      expect(find.textContaining('0020_admin_console_v2.sql'), findsOneWidget);
      expect(find.textContaining('0025_admin_recent_ai_requests.sql'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Retry re-runs the schema check and the ping', (tester) async {
      tall(tester);
      final RecordingSchemaConsole recording = RecordingSchemaConsole();
      final TeacherServices s = await servicesWithConsole(recording);
      await tester.pumpWidget(app(s, 'server-schema-retry', 8));
      await tester.pumpAndSettle();
      final int serverInfoBefore = recording.serverInfoCalls;
      final int pingBefore = recording.pingCalls;
      expect(serverInfoBefore, greaterThanOrEqualTo(1));
      expect(pingBefore, greaterThanOrEqualTo(1));

      // Both cards carry a Retry; the schema card sits above the ping row.
      await tester.tap(find.byTooltip('Retry').first);
      await tester.pumpAndSettle();

      expect(recording.serverInfoCalls, greaterThan(serverInfoBefore));
      expect(recording.pingCalls, greaterThan(pingBefore));
      expect(tester.takeException(), isNull);
    });
  });
}

/// `RecordingAuditConsole` answers from the sample data and remembers which
/// `limit` the UI asked for, so the limit chips can be verified.
class RecordingAuditConsole extends AdminDemoConsole {
  RecordingAuditConsole() : super(latency: Duration.zero);

  int? auditLogLimit;
  int auditLogCalls = 0;

  @override
  Future<List<AdminAuditRow>> auditLog({int limit = 30}) async {
    auditLogCalls++;
    auditLogLimit = limit;
    return super.auditLog(limit: limit);
  }
}

/// `RecordingSchemaConsole` counts the schema check and the ping so the
/// Retry button can be verified to re-run both.
class RecordingSchemaConsole extends AdminDemoConsole {
  RecordingSchemaConsole() : super(latency: Duration.zero);

  int serverInfoCalls = 0;
  int pingCalls = 0;

  @override
  Future<AdminServerInfo> serverInfo() async {
    serverInfoCalls++;
    return super.serverInfo();
  }

  @override
  Future<DateTime> ping() async {
    pingCalls++;
    return super.ping();
  }
}

/// The schema RPC does not exist yet (0021 not applied); `admin_ping()` works.
class ServerInfoMissingConsole extends AdminDemoConsole {
  ServerInfoMissingConsole() : super(latency: Duration.zero);

  @override
  Future<AdminServerInfo> serverInfo() async {
    throw const AdminConsoleException(
      'admin_server_info does not exist yet',
      unavailable: true,
    );
  }
}

/// Neither the console v2 bundle nor the schema RPC exists — migration 0020
/// has not been applied.
class EverythingMissingConsole extends AdminDemoConsole {
  EverythingMissingConsole() : super(latency: Duration.zero);

  @override
  Future<AdminServerInfo> serverInfo() async {
    throw const AdminConsoleException(
      'admin_server_info does not exist yet',
      unavailable: true,
    );
  }

  @override
  Future<DateTime> ping() async {
    throw const AdminConsoleException(
      'admin_ping does not exist yet',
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
