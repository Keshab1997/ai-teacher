import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Server-side admin console calls (users, subscriptions, AI usage).
///
/// All of them hit `POST /rest/v1/rpc/<fn>` on Supabase with the admin's
/// **access token**. The SQL functions are `security definer` and re-check
/// `public.is_admin()`, so nothing here is trusted: the client only renders what
/// the server chose to return.
class AdminConsoleException implements Exception {
  const AdminConsoleException(this.message, {this.notAdmin = false});

  final String message;

  /// True when the server answered `not_admin` (HTTP 42501 / 403).
  final bool notAdmin;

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

/// One student row (`public.admin_users_page()`).
class AdminUserRow {
  const AdminUserRow({
    required this.id,
    this.displayName = '',
    this.classLevel = '',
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
  final String classLevel;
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

  String get label => displayName.trim().isEmpty
      ? 'Student ${id.substring(0, 6)}'
      : displayName;

  int get aiCalls30d => scans30d + doubts30d;

  factory AdminUserRow.fromJson(Map<String, dynamic> json) {
    return AdminUserRow(
      id: '${json['id'] ?? ''}',
      displayName: '${json['display_name'] ?? ''}',
      classLevel: '${json['class_level'] ?? ''}',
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
  final String planId;
  final String platform;
  final bool isActive;
  final bool stillValid;
  final DateTime? expiresAt;
  final DateTime? updatedAt;
  final bool hasPurchaseToken;

  String get label => displayName.trim().isEmpty
      ? 'Student ${userId.substring(0, 6)}'
      : displayName;

  factory AdminSubscriptionRow.fromJson(Map<String, dynamic> json) {
    return AdminSubscriptionRow(
      userId: '${json['user_id'] ?? ''}',
      displayName: '${json['display_name'] ?? ''}',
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
    this.isPremium = false,
    this.scans = 0,
    this.doubts = 0,
    this.tokens = 0,
  });

  final String userId;
  final String displayName;
  final bool isPremium;
  final int scans;
  final int doubts;
  final int tokens;

  String get label => displayName.trim().isEmpty
      ? 'Student ${userId.substring(0, 6)}'
      : displayName;

  factory AdminUsageUser.fromJson(Map<String, dynamic> json) {
    return AdminUsageUser(
      userId: '${json['user_id'] ?? ''}',
      displayName: '${json['display_name'] ?? ''}',
      isPremium: json['is_premium'] == true,
      scans: readInt(json['scans']),
      doubts: readInt(json['doubts']),
      tokens: readInt(json['tokens']),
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

/// Thin Supabase-RPC client used by the admin console screens.
class AdminConsoleService {
  AdminConsoleService({
    required this.supabaseUrl,
    required this.anonKey,
    required this.accessToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String supabaseUrl;
  final String anonKey;
  final String accessToken;
  final http.Client _client;

  bool get isConfigured =>
      supabaseUrl.trim().isNotEmpty &&
      anonKey.trim().isNotEmpty &&
      accessToken.trim().isNotEmpty;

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
    if (!isConfigured) {
      throw const AdminConsoleException(
        'Supabase URL, anon key and an admin session token are all required.',
      );
    }
    late final http.Response response;
    try {
      response = await _client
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

  Future<List<AdminUserRow>> users({String query = '', int limit = 100}) {
    return _rpc<List<AdminUserRow>>(
      'admin_users_page',
      <String, dynamic>{'p_query': query, 'p_limit': limit, 'p_offset': 0},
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
