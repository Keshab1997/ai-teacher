import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'admin_demo_data.dart';

/// Server-side admin console calls (users, subscriptions, AI usage).
///
/// All of them hit `POST /rest/v1/rpc/<fn>` on Supabase with the admin's
/// **access token**. The SQL functions are `security definer` and re-check
/// `public.is_admin()`, so nothing here is trusted: the client only renders what
/// the server chose to return.
class AdminConsoleException implements Exception {
  const AdminConsoleException(this.message,
      {this.notAdmin = false, this.unavailable = false});

  final String message;

  /// True when the server answered `not_admin` (HTTP 42501 / 403).
  final bool notAdmin;

  /// True when the server does not have this RPC yet (HTTP 404 / PGRST202) —
  /// the project needs the latest migration. The UI should hide the section
  /// rather than show an error.
  final bool unavailable;

  @override
  String toString() => message;
}

/// Aggregated dashboard numbers (`public.admin_dashboard()`).
class AdminDashboardStats {
  const AdminDashboardStats({
    this.usersTotal = 0,
    this.usersNew7d = 0,
    this.premiumTotal = 0,
    this.promoTotal = 0,
    this.pagesTotal = 0,
    this.scansToday = 0,
    this.doubtsToday = 0,
    this.tokensToday = 0,
    this.tokens7d = 0,
    this.activeUsers7d = 0,
  });

  final int usersTotal;
  final int usersNew7d;
  final int premiumTotal;
  final int promoTotal;
  final int pagesTotal;
  final int scansToday;
  final int doubtsToday;
  final int tokensToday;
  final int tokens7d;
  final int activeUsers7d;

  /// Share of users on a paid plan, 0…1.
  double get premiumShare =>
      usersTotal == 0 ? 0 : (premiumTotal / usersTotal).clamp(0.0, 1.0);

  factory AdminDashboardStats.fromJson(Map<String, dynamic> json) {
    return AdminDashboardStats(
      usersTotal: readInt(json['users_total']),
      usersNew7d: readInt(json['users_new_7d']),
      premiumTotal: readInt(json['premium_total']),
      promoTotal: readInt(json['promo_total']),
      pagesTotal: readInt(json['pages_total']),
      scansToday: readInt(json['scans_today']),
      doubtsToday: readInt(json['doubts_today']),
      tokensToday: readInt(json['tokens_today']),
      tokens7d: readInt(json['tokens_7d']),
      activeUsers7d: readInt(json['active_users_7d']),
    );
  }
}

/// The short, human-friendly form of a student's id.
///
/// Profiles are keyed by a Supabase UUID, which is hopeless to read out or
/// type into a search box. The console therefore shows the first eight hex
/// digits, upper-case, without dashes (`3F9C1E2A`); the full UUID stays one
/// tap away in the student sheet. The server's `admin_users_page` search
/// matches this prefix too, so "what I see is what I can search".
String studentShortId(String id) {
  final String compact = id.replaceAll('-', '').toUpperCase();
  return compact.length <= 8 ? compact : compact.substring(0, 8);
}

/// One student row (`public.admin_users_page()`).
class AdminUserRow {
  const AdminUserRow({
    required this.id,
    this.displayName = '',
    this.email = '',
    this.role = 'student',
    this.classLevel = '',
    this.board = '',
    this.language = 'bn',
    this.isPremium = false,
    this.planId,
    this.planPlatform,
    this.expiresAt,
    this.pagesCount = 0,
    this.scans30d = 0,
    this.doubts30d = 0,
    this.tokens30d = 0,
    this.lastActive,
    this.createdAt,
  });

  final String id;
  final String displayName;

  /// Empty when the student signed in anonymously or has no verified email.
  final String email;

  /// `student` or `admin` (profiles.role).
  final String role;
  final String classLevel;
  final String board;
  final String language;
  final bool isPremium;
  final String? planId;
  final String? planPlatform;
  final DateTime? expiresAt;
  final int pagesCount;
  final int scans30d;
  final int doubts30d;
  final int tokens30d;
  final DateTime? lastActive;
  final DateTime? createdAt;

  /// `3F9C1E2A` — the id the console shows next to every name.
  String get studentId => studentShortId(id);

  bool get hasName => displayName.trim().isNotEmpty;

  String get label => hasName ? displayName : 'Student $studentId';

  int get aiCalls30d => scans30d + doubts30d;

  factory AdminUserRow.fromJson(Map<String, dynamic> json) {
    return AdminUserRow(
      id: '${json['id'] ?? ''}',
      displayName: '${json['display_name'] ?? ''}',
      email: '${json['email'] ?? ''}',
      role: '${json['role'] ?? 'student'}',
      classLevel: '${json['class_level'] ?? ''}',
      board: '${json['board'] ?? ''}',
      language: '${json['language'] ?? 'bn'}',
      isPremium: json['is_premium'] == true,
      planId: json['plan_id'] as String?,
      planPlatform: json['plan_platform'] as String?,
      expiresAt: readDate(json['expires_at']),
      pagesCount: readInt(json['pages_count']),
      scans30d: readInt(json['scans_30d']),
      doubts30d: readInt(json['doubts_30d']),
      tokens30d: readInt(json['tokens_30d']),
      lastActive: readDate(json['last_active']),
      createdAt: readDate(json['created_at']),
    );
  }
}

/// One subscription row (`public.admin_list_subscriptions()`).
class AdminSubscriptionRow {
  const AdminSubscriptionRow({
    required this.userId,
    this.displayName = '',
    this.email = '',
    this.planId = '',
    this.platform = '',
    this.isActive = false,
    this.stillValid = false,
    this.expiresAt,
    this.updatedAt,
    this.hasPurchaseToken = false,
  });

  final String userId;
  final String displayName;
  final String email;
  final String planId;
  final String platform;
  final bool isActive;
  final bool stillValid;
  final DateTime? expiresAt;
  final DateTime? updatedAt;
  final bool hasPurchaseToken;

  String get studentId => studentShortId(userId);

  String get label =>
      displayName.trim().isNotEmpty ? displayName : 'Student $studentId';

  factory AdminSubscriptionRow.fromJson(Map<String, dynamic> json) {
    return AdminSubscriptionRow(
      userId: '${json['user_id'] ?? ''}',
      displayName: '${json['display_name'] ?? ''}',
      email: '${json['email'] ?? ''}',
      planId: '${json['plan_id'] ?? ''}',
      platform: '${json['platform'] ?? ''}',
      isActive: json['is_active'] == true,
      stillValid: json['still_valid'] == true,
      expiresAt: readDate(json['expires_at']),
      updatedAt: readDate(json['updated_at']),
      hasPurchaseToken: json['has_purchase_token'] == true,
    );
  }
}

/// One day of AI usage (`public.admin_usage_daily()`).
class AdminUsageDay {
  const AdminUsageDay({
    required this.day,
    this.scans = 0,
    this.doubts = 0,
    this.tokensPrompt = 0,
    this.tokensOutput = 0,
    this.users = 0,
  });

  final DateTime day;
  final int scans;
  final int doubts;
  final int tokensPrompt;
  final int tokensOutput;
  final int users;

  int get tokens => tokensPrompt + tokensOutput;
  int get calls => scans + doubts;

  factory AdminUsageDay.fromJson(Map<String, dynamic> json) {
    return AdminUsageDay(
      day: readDate(json['day']) ?? DateTime.utc(2000),
      scans: readInt(json['scans']),
      doubts: readInt(json['doubts']),
      tokensPrompt: readInt(json['tokens_prompt']),
      tokensOutput: readInt(json['tokens_output']),
      users: readInt(json['users']),
    );
  }
}

/// One row of the heaviest-user table (`public.admin_usage_top_users()`).
class AdminUsageUser {
  const AdminUsageUser({
    required this.userId,
    this.displayName = '',
    this.email = '',
    this.classLevel = '',
    this.isPremium = false,
    this.scans = 0,
    this.doubts = 0,
    this.tokens = 0,
  });

  final String userId;
  final String displayName;
  final String email;
  final String classLevel;
  final bool isPremium;
  final int scans;
  final int doubts;
  final int tokens;

  String get studentId => studentShortId(userId);

  String get label =>
      displayName.trim().isNotEmpty ? displayName : 'Student $studentId';

  factory AdminUsageUser.fromJson(Map<String, dynamic> json) {
    return AdminUsageUser(
      userId: '${json['user_id'] ?? ''}',
      displayName: '${json['display_name'] ?? ''}',
      email: '${json['email'] ?? ''}',
      classLevel: '${json['class_level'] ?? ''}',
      isPremium: json['is_premium'] == true,
      scans: readInt(json['scans']),
      doubts: readInt(json['doubts']),
      tokens: readInt(json['tokens']),
    );
  }
}

/// One entry of the activity feed (`public.admin_recent_activity()`): a scan,
/// a doubt or a sign-up, newest first.
/// One Deepa answer as the owner sees it on the Config tab: who asked, when,
/// whether the answer was grounded (real date / calendar / news) and how fast.
/// There are no server logs to read, so this list is the only grounding view.
class AdminAiRequest {
  const AdminAiRequest({
    required this.userId,
    required this.displayName,
    required this.createdAt,
    required this.action,
    required this.status,
    required this.provider,
    this.grounded,
    this.sources,
    this.latencyMs,
  });

  final String userId;
  final String displayName;

  /// Local time — [readDate] normalises what PostgREST returns.
  final DateTime createdAt;

  /// `inspect`, `scan` or `doubt`.
  final String action;

  /// `succeeded` or `failed` (reserved rows are never listed).
  final String status;
  final String provider;

  /// `null` when the answer carried no real-time context.
  final bool? grounded;
  final int? sources;
  final int? latencyMs;

  String get studentId => studentShortId(userId);
  bool get hasName => displayName.trim().isNotEmpty;
  String get label => hasName ? displayName : 'Student $studentId';
  bool get isDoubt => action == 'doubt';

  factory AdminAiRequest.fromJson(Map<String, dynamic> json) {
    final Object? grounded = json['grounded'];
    return AdminAiRequest(
      userId: '${json['user_id'] ?? ''}',
      displayName: '${json['display_name'] ?? ''}',
      createdAt: readDate(json['created_at']) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      action: '${json['action'] ?? ''}',
      status: '${json['status'] ?? ''}',
      provider: '${json['provider'] ?? ''}',
      grounded: grounded == null ? null : grounded == true,
      sources: json['sources'] == null ? null : readInt(json['sources']),
      latencyMs:
          json['latency_ms'] == null ? null : readInt(json['latency_ms']),
    );
  }
}

class AdminActivityRow {
  const AdminActivityRow({
    required this.userId,
    this.displayName = '',
    this.email = '',
    this.kind = 'scan',
    this.subject = '',
    this.pagesCount = 0,
    this.tokens = 0,
    this.isPremium = false,
    this.createdAt,
  });

  final String userId;
  final String displayName;
  final String email;

  /// `scan`, `doubt` or `signup`.
  final String kind;
  final String subject;
  final int pagesCount;
  final int tokens;
  final bool isPremium;
  final DateTime? createdAt;

  String get studentId => studentShortId(userId);

  String get label =>
      displayName.trim().isNotEmpty ? displayName : 'Student $studentId';

  bool get isSignup => kind == 'signup';

  factory AdminActivityRow.fromJson(Map<String, dynamic> json) {
    return AdminActivityRow(
      userId: '${json['user_id'] ?? ''}',
      displayName: '${json['display_name'] ?? ''}',
      email: '${json['email'] ?? ''}',
      kind: '${json['kind'] ?? 'scan'}',
      subject: '${json['subject'] ?? ''}',
      pagesCount: readInt(json['pages_count']),
      tokens: readInt(json['tokens']),
      isPremium: json['is_premium'] == true,
      createdAt: readDate(json['created_at']),
    );
  }
}

/// One promo code (`public.admin_promo_list()`). Only the SHA-256 hash and a
/// masked hint of the code are ever listed; the clear code is shown once, at
/// creation time.
class AdminPromoCodeRow {
  const AdminPromoCodeRow({
    required this.sha256,
    this.code = '',
    this.note = '',
    this.createdBy = '',
    this.createdAt,
    this.redeemedBy,
    this.redeemedByName = '',
    this.redeemedAt,
  });

  final String sha256;

  /// The code as stored (clear text in the demo, a masked hint from the server).
  final String code;
  final String note;
  final String createdBy;
  final DateTime? createdAt;
  final String? redeemedBy;
  final String redeemedByName;
  final DateTime? redeemedAt;

  bool get isRedeemed => redeemedAt != null || (redeemedBy ?? '').isNotEmpty;

  String get redeemedStudentId => redeemedBy == null || redeemedBy!.isEmpty
      ? ''
      : studentShortId(redeemedBy!);

  /// `AIT-7K2M-…` when the server only trusts us with a hint.
  String get codeHint {
    final String trimmed = code.trim();
    if (trimmed.length <= 10) return trimmed;
    return '${trimmed.substring(0, 10)}…';
  }

  factory AdminPromoCodeRow.fromJson(Map<String, dynamic> json) {
    return AdminPromoCodeRow(
      sha256: '${json['sha256'] ?? ''}',
      code: '${json['code'] ?? ''}',
      note: '${json['note'] ?? ''}',
      createdBy: '${json['created_by'] ?? ''}',
      createdAt: readDate(json['created_at']),
      redeemedBy: json['redeemed_by'] as String?,
      redeemedByName: '${json['redeemed_by_name'] ?? ''}',
      redeemedAt: readDate(json['redeemed_at']),
    );
  }
}

/// One admin action (`public.admin_audit_list()`): who did what, to whom, when.
class AdminAuditRow {
  const AdminAuditRow({
    required this.id,
    this.actor = '',
    this.action = '',
    this.targetUserId,
    this.targetName = '',
    this.detail = '',
    this.createdAt,
  });

  final String id;
  final String actor;

  /// `premium.grant`, `premium.revoke`, `promo.create`, `promo.revoke`,
  /// `config.update` …
  final String action;
  final String? targetUserId;
  final String targetName;
  final String detail;
  final DateTime? createdAt;

  String get targetStudentId => targetUserId == null || targetUserId!.isEmpty
      ? ''
      : studentShortId(targetUserId!);

  factory AdminAuditRow.fromJson(Map<String, dynamic> json) {
    return AdminAuditRow(
      id: '${json['id'] ?? ''}',
      actor: '${json['actor'] ?? ''}',
      action: '${json['action'] ?? ''}',
      targetUserId: json['target_user_id'] as String?,
      targetName: '${json['target_name'] ?? ''}',
      detail: '${json['detail'] ?? ''}',
      createdAt: readDate(json['created_at']),
    );
  }
}

/// What the database says about itself (`public.admin_server_info()`, migration
/// `0021_admin_server_info.sql`): the newest row of
/// `supabase_migrations.schema_migrations`, how many are applied and the
/// Postgres major — the Server tab's "is the database up to date?" check.
class AdminServerInfo {
  const AdminServerInfo({
    this.serverTime,
    this.latestMigrationVersion = '',
    this.latestMigrationName = '',
    this.migrationsApplied = 0,
    this.postgresMajor = 0,
    this.consoleBundle = '',
  });

  final DateTime? serverTime;

  /// `20261201093048` — empty when the project tracks no migrations.
  final String latestMigrationVersion;

  /// `admin_server_info`, `admin_console_v2` … — empty when unknown.
  final String latestMigrationName;
  final int migrationsApplied;
  final int postgresMajor;

  /// The console RPC bundle the database knows about (`v2` since 0020).
  final String consoleBundle;

  /// The database has every migration this build needs. The RPC itself only
  /// exists once [AdminConsoleService.requiredMigrationName] is applied, so a
  /// successful call already proves the console bundle is complete; a
  /// different newest name means the database is *ahead* of this build.
  bool get isInStep =>
      latestMigrationName == AdminConsoleService.requiredMigrationName;

  /// The database has migrations newer than this build knows about.
  bool get isAhead => latestMigrationName.isNotEmpty && !isInStep;

  factory AdminServerInfo.fromJson(Map<String, dynamic> json) {
    return AdminServerInfo(
      serverTime: readDate(json['server_time']),
      latestMigrationVersion: '${json['latest_migration_version'] ?? ''}',
      latestMigrationName: '${json['latest_migration_name'] ?? ''}',
      migrationsApplied: readInt(json['migrations_applied']),
      postgresMajor: readInt(json['postgres_major']),
      consoleBundle: '${json['console_bundle'] ?? ''}',
    );
  }
}

/// `null`-tolerant int reader: PostgREST sends numbers as ints, sometimes as
/// strings, and `count(*)` values arrive as `int` or `double`.
int readInt(Object? value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is double) return value.round();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

/// `null`-tolerant ISO-8601 reader (Supabase always sends UTC).
DateTime? readDate(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}

/// Sort orders `admin_users_page` understands (`p_sort`).
abstract final class AdminUserSort {
  static const String newest = 'newest';
  static const String ai30d = 'ai30d';
  static const String name = 'name';

  static const List<String> values = <String>[newest, ai30d, name];
}

/// A console that answers from [AdminDemoData] instead of Supabase. Same
/// interface, same models, zero network — see [AdminConsoleService.demo].
class AdminDemoConsole extends AdminConsoleService {
  AdminDemoConsole({
    AdminDemoData? data,
    this.latency = const Duration(milliseconds: 250),
  })  : demoData = data ?? AdminDemoData(),
        super.demo();

  /// The sample data, mutable so grant / revoke inside the preview stick.
  final AdminDemoData demoData;

  /// Simulated round-trip so loading states are visible (and testable).
  final Duration latency;

  @override
  bool get isConfigured => true;

  @override
  Future<T> _rpc<T>(
    String fn,
    Map<String, dynamic> args,
    T Function(Object? data) parse,
  ) async {
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }
    return parse(demoData.call(fn, args));
  }
}

/// Thin Supabase-RPC client used by the admin console screens.
///
/// Two flavours share one interface:
/// * the default constructor talks to `POST /rest/v1/rpc/<fn>` with the
///   admin's access token (production), and
/// * [AdminDemoConsole] answers the same calls from sample data, so the
///   console can be designed, reviewed and screenshotted without a project.
class AdminConsoleService {
  AdminConsoleService({
    required this.supabaseUrl,
    required this.anonKey,
    required this.accessToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// Only for [AdminDemoConsole]: no URL, no key, no HTTP client.
  AdminConsoleService.demo()
      : supabaseUrl = '',
        anonKey = '',
        accessToken = '',
        _client = null;

  final String supabaseUrl;
  final String anonKey;
  final String accessToken;
  final http.Client? _client;

  /// The newest database migration this build expects —
  /// `supabase/migrations/0025_admin_recent_ai_requests.sql`, recorded live as
  /// `admin_recent_ai_requests`. The Server tab compares it with
  /// [AdminServerInfo.latestMigrationName]; while [serverInfo] answers
  /// `unavailable`, the database is behind and that file is the one to apply.
  static const String requiredMigrationName = 'admin_recent_ai_requests';
  static const String requiredMigrationFile =
      '0025_admin_recent_ai_requests.sql';

  /// The migration that shipped the console v2 RPCs (activity, promos, audit,
  /// ping). When even [ping] is `unavailable`, this is the file to apply first.
  static const String consoleV2MigrationFile = '0020_admin_console_v2.sql';

  bool get isConfigured =>
      supabaseUrl.trim().isNotEmpty &&
      anonKey.trim().isNotEmpty &&
      accessToken.trim().isNotEmpty;

  /// True for the sample-data console ([AdminDemoConsole]).
  bool get isDemo => this is AdminDemoConsole;

  Map<String, String> get _headers => <String, String>{
        'apikey': anonKey,
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  Future<T> _rpc<T>(
    String fn,
    Map<String, dynamic> args,
    T Function(Object? data) parse,
  ) async {
    final http.Client? client = _client;
    if (!isConfigured || client == null) {
      throw const AdminConsoleException(
        'Supabase URL, anon key and an admin session token are all required.',
      );
    }
    late final http.Response response;
    try {
      response = await client
          .post(
            Uri.parse('${supabaseUrl.trim()}/rest/v1/rpc/$fn'),
            headers: _headers,
            body: jsonEncode(args),
          )
          .timeout(const Duration(seconds: 20));
    } catch (error) {
      throw AdminConsoleException('Network error: $error');
    }
    if (response.statusCode == 403 || response.statusCode == 401) {
      throw const AdminConsoleException(
        'The server says this session is not an admin, or it expired.',
        notAdmin: true,
      );
    }
    if (response.statusCode >= 400) {
      final String body = response.body;
      if (body.contains('not_admin')) {
        throw const AdminConsoleException(
          'The server says this session is not an admin.',
          notAdmin: true,
        );
      }
      // PostgREST answers 404 (PGRST202) when the function does not exist yet:
      // a project that has not run the latest migration. Say so, so the UI can
      // degrade instead of showing a raw stack of JSON.
      if (response.statusCode == 404 || body.contains('PGRST202')) {
        throw AdminConsoleException(
          'The server does not know "$fn" yet — apply the latest Supabase '
          'migration.',
          unavailable: true,
        );
      }
      throw AdminConsoleException(
        'HTTP ${response.statusCode}: ${body.trim().isEmpty ? fn : body}',
      );
    }
    final Object? decoded =
        response.body.trim().isEmpty ? null : jsonDecode(response.body);
    return parse(decoded);
  }

  List<Map<String, dynamic>> _list(Object? data) {
    if (data is List) {
      return data
          .whereType<Map<dynamic, dynamic>>()
          .map((Map<dynamic, dynamic> row) => row.map(
              (dynamic k, dynamic v) => MapEntry<String, dynamic>('$k', v)))
          .toList(growable: false);
    }
    if (data is Map) {
      return <Map<String, dynamic>>[
        data.map((dynamic k, dynamic v) => MapEntry<String, dynamic>('$k', v)),
      ];
    }
    return const <Map<String, dynamic>>[];
  }

  /// One call for the Overview tab.
  Future<AdminDashboardStats> dashboard() {
    return _rpc<AdminDashboardStats>(
      'admin_dashboard',
      const <String, dynamic>{},
      (Object? data) {
        final List<Map<String, dynamic>> rows = _list(data);
        return rows.isEmpty
            ? const AdminDashboardStats()
            : AdminDashboardStats.fromJson(rows.first);
      },
    );
  }

  /// A page of students. [offset] pages through results ("Load more");
  /// [sort] is one of [AdminUserSort.values]. `p_sort` is only sent when it
  /// differs from the server default, so the three-argument SQL function
  /// still matches on projects that have not taken the `p_sort` overload.
  Future<List<AdminUserRow>> users({
    String query = '',
    int limit = 100,
    int offset = 0,
    String sort = AdminUserSort.newest,
  }) {
    return _rpc<List<AdminUserRow>>(
      'admin_users_page',
      <String, dynamic>{
        'p_query': query,
        'p_limit': limit,
        'p_offset': offset,
        if (sort != AdminUserSort.newest) 'p_sort': sort,
      },
      (Object? data) =>
          _list(data).map(AdminUserRow.fromJson).toList(growable: false),
    );
  }

  Future<List<AdminSubscriptionRow>> subscriptions({
    bool onlyActive = false,
    int limit = 200,
  }) {
    return _rpc<List<AdminSubscriptionRow>>(
      'admin_list_subscriptions',
      <String, dynamic>{'p_only_active': onlyActive, 'p_limit': limit},
      (Object? data) => _list(data)
          .map(AdminSubscriptionRow.fromJson)
          .toList(growable: false),
    );
  }

  Future<List<AdminUsageDay>> usageDaily({int days = 14}) {
    return _rpc<List<AdminUsageDay>>(
      'admin_usage_daily',
      <String, dynamic>{'p_days': days},
      (Object? data) =>
          _list(data).map(AdminUsageDay.fromJson).toList(growable: false),
    );
  }

  Future<List<AdminUsageUser>> usageTopUsers({int days = 7, int limit = 10}) {
    return _rpc<List<AdminUsageUser>>(
      'admin_usage_top_users',
      <String, dynamic>{'p_days': days, 'p_limit': limit},
      (Object? data) =>
          _list(data).map(AdminUsageUser.fromJson).toList(growable: false),
    );
  }

  /// Newest scans / doubts / sign-ups across all students
  /// (`public.admin_recent_activity()`).
  Future<List<AdminActivityRow>> recentActivity({int limit = 20}) {
    return _rpc<List<AdminActivityRow>>(
      'admin_recent_activity',
      <String, dynamic>{'p_limit': limit},
      (Object? data) =>
          _list(data).map(AdminActivityRow.fromJson).toList(growable: false),
    );
  }

  /// Promo codes stored on the server (`public.admin_promo_list()`).
  Future<List<AdminPromoCodeRow>> promoCodes({int limit = 50}) {
    return _rpc<List<AdminPromoCodeRow>>(
      'admin_promo_list',
      <String, dynamic>{'p_limit': limit},
      (Object? data) =>
          _list(data).map(AdminPromoCodeRow.fromJson).toList(growable: false),
    );
  }

  /// Stores freshly generated codes with their hashes
  /// (`public.admin_promo_create()`). [codes] are `AIT-XXXX-XXXX` strings;
  /// the server hashes and keeps them.
  Future<void> createPromoCodes({
    required List<String> codes,
    String note = '',
  }) {
    return _rpc<void>(
      'admin_promo_create',
      <String, dynamic>{'p_codes': codes, 'p_note': note},
      (Object? _) {},
    );
  }

  /// Retires a code by hash (`public.admin_promo_revoke()`).
  Future<void> revokePromoCode({required String sha256}) {
    return _rpc<void>(
      'admin_promo_revoke',
      <String, dynamic>{'p_sha256': sha256},
      (Object? _) {},
    );
  }

  /// Who did what (`public.admin_audit_list()`), newest first.
  Future<List<AdminAuditRow>> auditLog({int limit = 30}) {
    return _rpc<List<AdminAuditRow>>(
      'admin_audit_list',
      <String, dynamic>{'p_limit': limit},
      (Object? data) =>
          _list(data).map(AdminAuditRow.fromJson).toList(growable: false),
    );
  }

  /// Round-trip check for the Server tab (`public.admin_ping()`): returns the
  /// server's clock, so the UI can show "reachable · 120 ms".
  Future<DateTime> ping() async {
    final Stopwatch watch = Stopwatch()..start();
    final DateTime serverTime = await _rpc<DateTime>(
      'admin_ping',
      const <String, dynamic>{},
      (Object? data) {
        final List<Map<String, dynamic>> rows = _list(data);
        final Map<String, dynamic> row =
            rows.isEmpty ? const <String, dynamic>{} : rows.first;
        return readDate(row['server_time']) ?? DateTime.now().toUtc();
      },
    );
    lastPingMillis = watch.elapsedMilliseconds;
    return serverTime;
  }

  /// Milliseconds of the last [ping]; `null` until one ran.
  int? lastPingMillis;

  /// The database's own migration status (`public.admin_server_info()`,
  /// migration 0021): newest migration, how many are applied, Postgres major.
  /// Throws `AdminConsoleException.unavailable` on a project that has not run
  /// 0021 — callers then fall back to [ping] (0020) to name the missing file.
  Future<AdminServerInfo> serverInfo() {
    return _rpc<AdminServerInfo>(
      'admin_server_info',
      const <String, dynamic>{},
      (Object? data) {
        final List<Map<String, dynamic>> rows = _list(data);
        final Map<String, dynamic> row =
            rows.isEmpty ? const <String, dynamic>{} : rows.first;
        return AdminServerInfo.fromJson(row);
      },
    );
  }

  /// The newest Deepa answers (`public.admin_recent_ai_requests`, migration
  /// 0025) — who asked, whether the answer was grounded and with how many
  /// sources. `AdminConsoleException.unavailable` on a project that has not
  /// run 0025; callers show one line and keep the rest of the tab.
  Future<List<AdminAiRequest>> recentAiRequests({int limit = 20}) {
    return _rpc<List<AdminAiRequest>>(
      'admin_recent_ai_requests',
      <String, dynamic>{'p_limit': limit},
      (Object? data) =>
          _list(data).map(AdminAiRequest.fromJson).toList(growable: false),
    );
  }

  /// Grants or revokes premium by hand (`public.admin_set_subscription`).
  Future<void> setSubscription({
    required String userId,
    required bool active,
    DateTime? expiresAt,
  }) {
    return _rpc<void>(
      'admin_set_subscription',
      <String, dynamic>{
        'p_user': userId,
        'p_active': active,
        'p_expires_at': expiresAt?.toUtc().toIso8601String(),
      },
      (Object? _) {},
    );
  }
}
