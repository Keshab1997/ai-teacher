import 'dart:convert';

import 'package:ai_teacher/screens/admin/admin_console_widgets.dart';
import 'package:ai_teacher/screens/admin/admin_gate_screen.dart';
import 'package:ai_teacher/screens/admin/admin_home_screen.dart';
import 'package:ai_teacher/services/admin_console_service.dart';
import 'package:ai_teacher/services/admin_demo_data.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';

/// The sample-data preview (`?admin=demo` / `ADMIN_DEMO=true`): the whole
/// console must open and render without a Supabase project, an admin account
/// or a single network call, and every list must show the student id next to
/// the name.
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

  /// A phone-tall viewport: the console lists are long and a ListView only
  /// builds what is on screen.
  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  group('AdminDemoConsole', () {
    test('hands out students with a name, an email and a short id', () async {
      final AdminDemoConsole console = AdminDemoConsole(latency: Duration.zero);
      final List<AdminUserRow> users = await console.users();
      expect(users, isNotEmpty);
      final AdminUserRow riya =
          users.firstWhere((AdminUserRow u) => u.displayName == 'Riya Das');
      expect(riya.studentId, '3F9C1E2A');
      expect(riya.studentId.length, 8);
      expect(riya.email, 'riya.das@example.com');
      expect(riya.isPremium, isTrue);
      expect(riya.planId, isNotEmpty);
      expect(riya.planPlatform, 'play');
      // Every id renders the same way: eight upper-case hex digits.
      for (final AdminUserRow u in users) {
        expect(RegExp(r'^[0-9A-F]{8}$').hasMatch(u.studentId), isTrue,
            reason: '${u.displayName} → ${u.studentId}');
      }
    });

    test('search matches a name, an email and an id prefix', () async {
      final AdminDemoConsole console = AdminDemoConsole(latency: Duration.zero);
      expect(
          (await console.users(query: 'riya'))
              .map((AdminUserRow u) => u.displayName),
          contains('Riya Das'));
      expect(await console.users(query: 'mimi.sen@'), hasLength(1));
      // `3f9c` is a prefix of Riya's uuid, typed without dashes.
      final List<AdminUserRow> byId = await console.users(query: '3f9c');
      expect(byId.map((AdminUserRow u) => u.displayName), contains('Riya Das'));
      expect(await console.users(query: 'zzz-no-such-student'), isEmpty);
    });

    test('a nameless student still gets a readable label (no crash)', () {
      const AdminUserRow anon = AdminUserRow(id: 'ab');
      expect(anon.label, 'Student AB');
      const AdminUserRow short = AdminUserRow(id: '1f2e3d4c-5b6a');
      expect(short.label, 'Student 1F2E3D4C');
    });

    test('dashboard, usage and subscriptions answer with coherent numbers',
        () async {
      final AdminDemoConsole console = AdminDemoConsole(latency: Duration.zero);
      final AdminDashboardStats stats = await console.dashboard();
      expect(stats.usersTotal, AdminDemoData.people.length);
      expect(stats.premiumTotal, greaterThan(0));
      expect(stats.usersNew7d, greaterThan(0));
      expect(stats.tokens7d, greaterThan(stats.tokensToday));

      final List<AdminUsageDay> days = await console.usageDaily(days: 7);
      expect(days, hasLength(7));
      // The last bucket is today's UTC calendar day (the `ai_usage.day` key).
      expect(days.last.day.day, DateTime.now().toUtc().day);
      expect(days.last.day.month, DateTime.now().toUtc().month);

      final List<AdminSubscriptionRow> subs = await console.subscriptions();
      expect(subs.map((AdminSubscriptionRow s) => s.platform),
          containsAll(<String>['play', 'promo']));
      expect(subs.first.studentId, hasLength(8));

      final List<AdminUsageUser> top = await console.usageTopUsers(limit: 3);
      expect(top, hasLength(3));
      expect(top.first.tokens, greaterThanOrEqualTo(top.last.tokens));
      expect(top.first.studentId, hasLength(8));
    });

    test('grant and revoke stick across reloads within the preview', () async {
      final AdminDemoConsole console = AdminDemoConsole(latency: Duration.zero);
      const String tanvir = 'e15c9a73-6f8d-4b2e-a094-7c3d5e6f8b04';
      AdminUserRow row() => AdminUserRow.fromJson(console.demoData
          .usersPage()
          .firstWhere((Map<String, dynamic> r) => r['id'] == tanvir));
      expect(row().isPremium, isFalse);
      await console.setSubscription(userId: tanvir, active: true);
      expect(row().isPremium, isTrue);
      expect(row().planPlatform, '');
      await console.setSubscription(userId: tanvir, active: false);
      expect(row().isPremium, isFalse);
      final List<AdminAuditRow> audit = await console.auditLog();
      expect(audit.first.action, 'premium.revoke');
      expect(audit.first.targetStudentId, 'E15C9A73');
    });

    test('promo codes list, create and revoke in memory', () async {
      final AdminDemoConsole console = AdminDemoConsole(latency: Duration.zero);
      final int before = (await console.promoCodes()).length;
      await console
          .createPromoCodes(codes: <String>['AIT-TEST-0001'], note: 't');
      final List<AdminPromoCodeRow> after = await console.promoCodes();
      expect(after, hasLength(before + 1));
      expect(after.first.code, 'AIT-TEST-0001');
      expect(after.first.sha256, hasLength(64));
      expect(after.first.isRedeemed, isFalse);
      await console.revokePromoCode(sha256: after.first.sha256);
      expect(await console.promoCodes(), hasLength(before));
      expect(
          (await console.promoCodes())
              .any((AdminPromoCodeRow p) => p.isRedeemed),
          isTrue);
    });

    test('the activity feed names students and marks sign-ups', () async {
      final AdminDemoConsole console = AdminDemoConsole(latency: Duration.zero);
      final List<AdminActivityRow> feed =
          await console.recentActivity(limit: 30);
      expect(feed, isNotEmpty);
      expect(feed.any((AdminActivityRow a) => a.isSignup), isTrue);
      expect(feed.first.studentId, hasLength(8));
      expect(feed.first.label, isNotEmpty);
    });

    test('ping answers with a server clock and a latency', () async {
      final AdminDemoConsole console = AdminDemoConsole(latency: Duration.zero);
      final DateTime server = await console.ping();
      expect(server, isNotNull);
      expect(console.lastPingMillis, isNotNull);
    });

    test('serverInfo presents the preview as a fully migrated project',
        () async {
      final AdminDemoConsole console = AdminDemoConsole(latency: Duration.zero);
      final AdminServerInfo info = await console.serverInfo();
      expect(info.serverTime, isNotNull);
      expect(
          info.latestMigrationName, AdminConsoleService.requiredMigrationName);
      expect(info.latestMigrationVersion, isNotEmpty);
      expect(info.migrationsApplied, greaterThan(0));
      expect(info.postgresMajor, greaterThan(0));
      expect(info.consoleBundle, 'v2');
      expect(info.isInStep, isTrue);
      expect(info.isAhead, isFalse);
    });
  });

  group('AdminService preview mode', () {
    test('demo mode unlocks the console without Supabase and without network',
        () async {
      int calls = 0;
      final AdminService service = AdminService(
        client: MockClient((http.Request request) async {
          calls++;
          return http.Response('should not be called', 500);
        }),
      );
      expect(service.console(), isNull);
      expect(service.isDemo, isFalse);

      service.enableDemoMode();
      expect(service.isDemo, isTrue);
      expect(service.isUnlocked, isTrue);
      expect(service.adminIdentity, 'demo-preview');
      final AdminConsoleService? console = service.console();
      expect(console, isNotNull);
      expect(console!.isDemo, isTrue);
      // One instance for the whole preview: a grant survives a list reload.
      expect(identical(console, service.console()), isTrue);
      final List<AdminUserRow> users = await console.users();
      expect(users, isNotEmpty);
      expect(calls, 0, reason: 'the preview never performs a network call');

      final bool saved = await service
          .saveSettings(service.settings.copyWith(maintenanceMode: true));
      expect(saved, isTrue);
      expect(service.lastSyncError, isNull);
      expect(calls, 0);

      service.lock();
      expect(service.isDemo, isFalse);
      expect(service.isUnlocked, isFalse);
      expect(service.console(), isNull);
    });

    test('the preview flag is off by default and the web link is the opt-in',
        () {
      expect(AdminService.demoBuild, isFalse);
      expect(AdminService.webDemoRequested(), isFalse, reason: 'not web');
    });

    test('an unavailable RPC is reported as such, not as a generic error',
        () async {
      final AdminConsoleService console = AdminConsoleService(
        supabaseUrl: 'https://demo.supabase.co',
        anonKey: 'anon',
        accessToken: 'jwt-admin',
        client: MockClient((http.Request request) async {
          return http.Response(
              '{"code":"PGRST202","message":"Could not find the function '
              'public.admin_recent_activity in the schema cache"}',
              404);
        }),
      );
      expect(
        console.recentActivity(),
        throwsA(isA<AdminConsoleException>()
            .having((AdminConsoleException e) => e.unavailable, 'unavailable',
                isTrue)
            .having(
                (AdminConsoleException e) => e.notAdmin, 'notAdmin', isFalse)),
      );
    });

    test('p_sort is only sent when it differs from the server default',
        () async {
      final List<Map<String, dynamic>> bodies = <Map<String, dynamic>>[];
      final AdminConsoleService console = AdminConsoleService(
        supabaseUrl: 'https://demo.supabase.co',
        anonKey: 'anon',
        accessToken: 'jwt-admin',
        client: MockClient((http.Request request) async {
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response('[]', 200);
        }),
      );
      await console.users(query: '', limit: 20, offset: 40);
      await console.users(sort: AdminUserSort.name);
      expect(bodies, hasLength(2));
      expect(bodies[0]['p_offset'], 40);
      expect(bodies[0].containsKey('p_sort'), isFalse);
      expect(bodies[1]['p_sort'], 'name');
    });
  });

  group('Admin console screens on sample data', () {
    testWidgets('the gate walks straight into the preview when demo is on',
        (WidgetTester tester) async {
      final TeacherServices s = await services();
      await tester.pumpWidget(TeacherScope(
          services: s,
          child: MaterialApp(
              theme: AppTheme.light(), home: const AdminGateScreen())));
      await tester.pumpAndSettle();
      expect(find.text('Admin console'), findsOneWidget);
      expect(find.textContaining('Sample-data preview'), findsOneWidget);
      expect(find.textContaining('made up'), findsOneWidget);
    });

    testWidgets('the Students tab shows the id chip next to every name',
        (WidgetTester tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(TeacherScope(
          services: s,
          child: MaterialApp(
              theme: AppTheme.light(),
              home: const AdminHomeScreen(initialTabIndex: 1))));
      await tester.pumpAndSettle();
      expect(find.text('Riya Das'), findsOneWidget);
      expect(find.text('ID 3F9C1E2A'), findsOneWidget);
      expect(find.textContaining('riya.das@example.com'), findsOneWidget);
      // No "Server session needed": the preview fills the tab.
      expect(find.textContaining('Server session needed'), findsNothing);
    });

    testWidgets('Plans and Usage tabs render on sample data too',
        (WidgetTester tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(TeacherScope(
          services: s,
          child: MaterialApp(
              theme: AppTheme.light(),
              home: const AdminHomeScreen(initialTabIndex: 2))));
      await tester.pumpAndSettle();
      expect(find.textContaining('Server session needed'), findsNothing);
      expect(find.textContaining('Riya Das'), findsWidgets);

      // A fresh key: DefaultTabController keeps its index across pumpWidget
      // calls when the widget type at the root is unchanged.
      await tester.pumpWidget(TeacherScope(
          services: s,
          child: MaterialApp(
              theme: AppTheme.light(),
              home: const AdminHomeScreen(
                  key: ValueKey<String>('usage'), initialTabIndex: 3))));
      await tester.pumpAndSettle();
      expect(find.textContaining('Server session needed'), findsNothing);
      // The bars really lay out (they size themselves as a fraction of the
      // chart height — a bare Row inside the Column used to hand them
      // infinity).
      expect(find.byType(AdminBarChart), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the chart lays out at 360 px and 1.3× text', (tester) async {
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
              home: const AdminHomeScreen(initialTabIndex: 3))));
      await tester.pumpAndSettle();
      expect(find.byType(AdminBarChart), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the gate offers a preview button and it opens the console',
        (WidgetTester tester) async {
      AdminService.debugDemoAvailable = true;
      addTearDown(() => AdminService.debugDemoAvailable = false);
      // The preview card sits below the sign-in form.
      tall(tester);
      final TeacherServices s = await services();
      s.admin.lock();
      expect(s.admin.isDemo, isFalse);
      await tester.pumpWidget(TeacherScope(
          services: s,
          child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: AdminGateScreen()))));
      await tester.pumpAndSettle();
      expect(find.text('Open sample-data preview'), findsOneWidget);
      await tester.tap(find.text('Open sample-data preview'));
      await tester.pumpAndSettle();
      expect(find.text('Admin console'), findsOneWidget);
      expect(s.admin.isDemo, isTrue);
    });

    testWidgets('locking the console at the root route calls onLocked',
        (WidgetTester tester) async {
      final TeacherServices s = await services();
      int locked = 0;
      await tester.pumpWidget(TeacherScope(
          services: s,
          child: MaterialApp(
              theme: AppTheme.light(),
              home: AdminHomeScreen(onLocked: () => locked++))));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Lock'));
      await tester.pumpAndSettle();
      expect(locked, 1);
      expect(s.admin.isDemo, isFalse);
    });
  });
}
