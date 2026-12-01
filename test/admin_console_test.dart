import 'dart:convert';

import 'package:ai_teacher/services/admin_console_service.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Builds a console service whose HTTP client answers with `body` for every RPC.
AdminConsoleService consoleWith(
  Future<http.Response> Function(http.Request request) handler,
) {
  return AdminConsoleService(
    supabaseUrl: 'https://demo.supabase.co',
    anonKey: 'anon',
    accessToken: 'jwt-admin',
    client: MockClient(handler),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('dashboard parses the admin_dashboard jsonb payload', () async {
    late http.Request captured;
    final AdminConsoleService console =
        consoleWith((http.Request request) async {
      captured = request;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'users_total': 42,
          'users_new_7d': 7,
          'premium_total': 21,
          'promo_total': 3,
          'pages_total': 640,
          'scans_today': 55,
          'doubts_today': 12,
          'tokens_today': 123456,
          'tokens_7d': 900000,
          'active_users_7d': 30,
        }),
        200,
      );
    });

    final AdminDashboardStats stats = await console.dashboard();
    expect(captured.url.path, '/rest/v1/rpc/admin_dashboard');
    expect(captured.headers['Authorization'], 'Bearer jwt-admin');
    expect(stats.usersTotal, 42);
    expect(stats.premiumTotal, 21);
    expect(stats.tokensToday, 123456);
    expect(stats.premiumShare, closeTo(0.5, 1e-9));
  });

  test('users list sends the search term and maps every column', () async {
    late Map<String, dynamic> body;
    final AdminConsoleService console =
        consoleWith((http.Request request) async {
      body = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': '11111111-2222-3333-4444-555555555555',
            'display_name': 'Riya',
            'class_level': 'Class 9',
            'language': 'bn',
            'created_at': '2026-11-01T10:00:00+00:00',
            'is_premium': true,
            'plan_id': 'ai_teacher_premium_yearly',
            'plan_platform': 'play',
            'expires_at': '2027-11-01T10:00:00+00:00',
            'pages_count': 128,
            'scans_30d': 40,
            'doubts_30d': 12,
            'tokens_30d': 52000,
            'last_active': '2026-11-27T18:30:00+00:00',
          },
        ]),
        200,
      );
    });

    final List<AdminUserRow> users = await console.users(query: 'riya');
    expect(body['p_query'], 'riya');
    expect(users, hasLength(1));
    final AdminUserRow user = users.first;
    expect(user.label, 'Riya');
    expect(user.isPremium, isTrue);
    expect(user.pagesCount, 128);
    expect(user.aiCalls30d, 52);
    expect(user.tokens30d, 52000);
    expect(user.createdAt, isNotNull);
  });

  test('usage day rows fill in both token counters', () async {
    final AdminConsoleService console = consoleWith((http.Request _) async {
      return http.Response(
        jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'day': '2026-11-27',
            'scans': 10,
            'doubts': 4,
            'tokens_prompt': 900,
            'tokens_output': 600,
            'users': 7,
          },
        ]),
        200,
      );
    });
    final List<AdminUsageDay> days = await console.usageDaily(days: 7);
    expect(days, hasLength(1));
    expect(days.first.calls, 14);
    expect(days.first.tokens, 1500);
    expect(days.first.day.day, 27);
  });

  test('setSubscription posts an ISO-8601 expiry in UTC', () async {
    late Map<String, dynamic> body;
    final AdminConsoleService console =
        consoleWith((http.Request request) async {
      body = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response('null', 200);
    });
    await console.setSubscription(
      userId: 'abc',
      active: true,
      expiresAt: DateTime.utc(2027, 1, 2, 3, 4, 5),
    );
    expect(body['p_user'], 'abc');
    expect(body['p_active'], isTrue);
    expect(body['p_expires_at'], '2027-01-02T03:04:05.000Z');
  });

  test('serverInfo maps the admin_server_info payload and its verdicts',
      () async {
    late http.Request captured;
    String newest = 'admin_console_v2';
    final AdminConsoleService console =
        consoleWith((http.Request request) async {
      captured = request;
      return http.Response(
        jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'server_time': '2026-12-01T09:30:48.123Z',
            'latest_migration_version': '20261201093048',
            'latest_migration_name': newest,
            'migrations_applied': 17,
            'postgres_major': 17,
            'console_bundle': 'v2',
          },
        ]),
        200,
      );
    });

    final AdminServerInfo behind = await console.serverInfo();
    expect(captured.url.path, '/rest/v1/rpc/admin_server_info');
    expect(captured.headers['Authorization'], 'Bearer jwt-admin');
    // `readDate` converts to local time; compare the instant, not the flag.
    expect(
      behind.serverTime
          ?.isAtSameMomentAs(DateTime.utc(2026, 12, 1, 9, 30, 48, 123)),
      isTrue,
    );
    expect(behind.latestMigrationVersion, '20261201093048');
    expect(behind.latestMigrationName, 'admin_console_v2');
    expect(behind.migrationsApplied, 17);
    expect(behind.postgresMajor, 17);
    expect(behind.consoleBundle, 'v2');
    // The RPC answered, so 0021 is applied; a different newest name only
    // means the database is ahead of this build.
    expect(behind.isInStep, isFalse);
    expect(behind.isAhead, isTrue);

    newest = AdminConsoleService.requiredMigrationName;
    final AdminServerInfo inStep = await console.serverInfo();
    expect(inStep.isInStep, isTrue);
    expect(inStep.isAhead, isFalse);
  });

  test('serverInfo on a project without 0021 is unavailable, not an error',
      () async {
    final AdminConsoleService console = consoleWith((http.Request _) async {
      return http.Response(
          '{"code":"PGRST202","message":"Could not find the function '
          'public.admin_server_info() in the schema cache"}',
          404);
    });
    await expectLater(
      console.serverInfo(),
      throwsA(isA<AdminConsoleException>().having(
          (AdminConsoleException e) => e.unavailable, 'unavailable', isTrue)),
    );
  });

  test('not_admin from the server becomes a friendly, flagged error', () async {
    final AdminConsoleService console = consoleWith((http.Request _) async {
      return http.Response('{"message":"not_admin"}', 403);
    });
    await expectLater(
      console.users(),
      throwsA(
        isA<AdminConsoleException>().having(
            (AdminConsoleException e) => e.notAdmin, 'notAdmin', isTrue),
      ),
    );
  });

  test('a console without an access token refuses to call the server', () {
    final AdminConsoleService console = AdminConsoleService(
      supabaseUrl: 'https://demo.supabase.co',
      anonKey: 'anon',
      accessToken: '',
    );
    expect(console.isConfigured, isFalse);
    expect(console.dashboard(), throwsA(isA<AdminConsoleException>()));
  });

  test('AdminService only hands out a console once a session is attached',
      () async {
    final AdminService service = await AdminService.init();
    expect(service.console(), isNull, reason: 'no Supabase url in tests');

    service.attachSession(accessToken: 'jwt');
    expect(service.hasServerSession, isTrue);
    expect(service.isUnlocked, isTrue);
    // Still null: the test build has no SUPABASE_URL dart-define.
    expect(service.console(), isNull);

    service.lock();
    expect(service.hasServerSession, isFalse);
    expect(service.isUnlocked, isFalse);
  });
}
