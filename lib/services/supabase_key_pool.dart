import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'supabase_session.dart';

/// One row of the admin key pool (`public.api_keys`).
@immutable
class PoolKey {
  const PoolKey({
    required this.id,
    required this.name,
    required this.provider,
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    required this.isActive,
    required this.priority,
    required this.usageCount,
    required this.errorCount,
    this.cooldownUntil,
    this.lastUsedAt,
    this.lastError,
  });

  factory PoolKey.fromJson(Map<String, dynamic> json) {
    DateTime? parse(Object? value) =>
        value is String ? DateTime.tryParse(value)?.toLocal() : null;
    return PoolKey(
      id: '${json['id']}',
      name: '${json['name'] ?? 'Key'}',
      provider: '${json['provider'] ?? 'google'}',
      baseUrl: '${json['base_url'] ?? ''}',
      model: '${json['model'] ?? ''}',
      apiKey: '${json['api_key'] ?? ''}',
      isActive: json['is_active'] == true,
      priority: (json['priority'] as num?)?.toInt() ?? 100,
      usageCount: (json['usage_count'] as num?)?.toInt() ?? 0,
      errorCount: (json['error_count'] as num?)?.toInt() ?? 0,
      cooldownUntil: parse(json['cooldown_until']),
      lastUsedAt: parse(json['last_used_at']),
      lastError: json['last_error'] as String?,
    );
  }

  final String id;
  final String name;
  final String provider;
  final String baseUrl;
  final String model;
  final String apiKey;
  final bool isActive;
  final int priority;
  final int usageCount;
  final int errorCount;
  final DateTime? cooldownUntil;
  final DateTime? lastUsedAt;
  final String? lastError;

  bool get isCoolingDown {
    final DateTime? until = cooldownUntil;
    return until != null && until.isAfter(DateTime.now());
  }

  bool get isHealthy => isActive && !isCoolingDown;

  bool get isGoogle => provider == 'google';

  /// `AIza…7f2e` — enough to recognise a key in a list, useless to a shoulder
  /// surfer.
  String get maskedKey {
    if (apiKey.length <= 8) return '••••';
    return '${apiKey.substring(0, 4)}…${apiKey.substring(apiKey.length - 4)}';
  }

  String get cooldownLabel {
    final DateTime? until = cooldownUntil;
    if (until == null) return '';
    final Duration left = until.difference(DateTime.now());
    if (left.isNegative) return '';
    return '${left.inMinutes + 1} min';
  }
}

/// Read/write access to the admin key pool that lives in Supabase.
///
/// The Firestore copy (`admin_api_key_manager`) stays supported, but this is the
/// pool the admin console edits: Supabase already knows which account is the
/// admin, so no Firebase custom claims or anonymous Firebase users are needed.
class SupabaseKeyPool {
  SupabaseKeyPool({required this.session, http.Client? client})
      : _client = client ?? http.Client();

  final SupabaseSessionService session;
  final http.Client _client;

  /// Last successful snapshot — the AI chain reads this without awaiting.
  List<PoolKey> _cache = const <PoolKey>[];

  List<PoolKey> get cached => _cache;

  bool get isConfigured => session.isConfigured;

  int get healthyCount => _cache.where((PoolKey k) => k.isHealthy).length;

  int get totalCount => _cache.length;

  Map<String, String> get _headers => <String, String>{
        'apikey': session.anonKey,
        'Authorization': 'Bearer ${session.accessToken ?? session.anonKey}',
        'Content-Type': 'application/json',
        'Prefer': 'return=representation',
      };

  String get _rest => '${session.supabaseUrl}/rest/v1';

  /// Loads the active keys (student view) into [_cache].
  Future<List<PoolKey>> refresh() async {
    if (!session.isConfigured) return _cache;
    try {
      await session.ensureSession();
      final http.Response response = await _client
          .get(
            Uri.parse('$_rest/api_keys'
                '?select=*&is_active=eq.true&order=priority.asc,created_at.asc'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode >= 400) {
        debugPrint('SupabaseKeyPool: refresh ${response.statusCode}');
        return _cache;
      }
      final List<dynamic> rows =
          jsonDecode(response.body) as List<dynamic>? ?? <dynamic>[];
      _cache = rows
          .map((dynamic row) => PoolKey.fromJson(row as Map<String, dynamic>))
          .toList(growable: false);
      return _cache;
    } catch (error) {
      debugPrint('SupabaseKeyPool: refresh failed ($error)');
      return _cache;
    }
  }

  /// Next usable key: highest priority first, cooling keys skipped.
  PoolKey? pick() {
    final List<PoolKey> healthy =
        _cache.where((PoolKey k) => k.isHealthy).toList(growable: false);
    if (healthy.isEmpty) return null;
    return healthy.first;
  }

  Future<void> reportSuccess(PoolKey key) async {
    key.usageCount; // keep the instance immutable; server counts instead
    await _report(key, ok: true);
  }

  Future<void> reportFailure(PoolKey key, String error) async {
    await _report(key, ok: false, error: error);
  }

  Future<void> _report(PoolKey key, {required bool ok, String? error}) async {
    if (!session.isConfigured) return;
    try {
      await _client
          .post(
            Uri.parse('$_rest/rpc/record_api_key_result'),
            headers: _headers,
            body: jsonEncode(<String, dynamic>{
              'p_key': key.id,
              'p_ok': ok,
              'p_error': error,
            }),
          )
          .timeout(const Duration(seconds: 12));
    } catch (error) {
      debugPrint('SupabaseKeyPool: report failed ($error)');
    }
    // Cool the key down locally straight away so this session stops retrying it.
    if (!ok) {
      _cache = _cache
          .map((PoolKey k) => k.id == key.id
              ? PoolKey(
                  id: k.id,
                  name: k.name,
                  provider: k.provider,
                  baseUrl: k.baseUrl,
                  model: k.model,
                  apiKey: k.apiKey,
                  isActive: k.isActive,
                  priority: k.priority,
                  usageCount: k.usageCount,
                  errorCount: k.errorCount + 1,
                  cooldownUntil: DateTime.now().add(const Duration(minutes: 2)),
                  lastUsedAt: k.lastUsedAt,
                  lastError: error,
                )
              : k)
          .toList(growable: false);
    }
  }

  // ---------------------------------------------------------------- admin API

  /// Every key, active or not — requires an admin session (RLS enforces it).
  Future<List<PoolKey>> adminList() async {
    if (!session.isConfigured) return const <PoolKey>[];
    final http.Response response = await _client
        .get(
          Uri.parse(
              '$_rest/api_keys?select=*&order=priority.asc,created_at.asc'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw SupabasePoolException(_explain(response));
    }
    final List<dynamic> rows =
        jsonDecode(response.body) as List<dynamic>? ?? <dynamic>[];
    final List<PoolKey> keys = rows
        .map((dynamic row) => PoolKey.fromJson(row as Map<String, dynamic>))
        .toList(growable: false);
    _cache = keys.where((PoolKey k) => k.isActive).toList(growable: false);
    return keys;
  }

  Future<PoolKey> add({
    required String name,
    required String apiKey,
    String provider = 'google',
    String? baseUrl,
    String? model,
    int priority = 100,
    bool isActive = true,
  }) async {
    final http.Response response = await _client
        .post(
          Uri.parse('$_rest/api_keys'),
          headers: _headers,
          body: jsonEncode(<String, dynamic>{
            'name': name.trim(),
            'api_key': apiKey.trim(),
            'provider': provider,
            'base_url': baseUrl ?? defaultBaseUrl(provider),
            'model': model ?? defaultModel(provider),
            'priority': priority,
            'is_active': isActive,
            'created_by': session.userId,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw SupabasePoolException(_explain(response));
    }
    final List<dynamic> rows =
        jsonDecode(response.body) as List<dynamic>? ?? <dynamic>[];
    unawaited(refresh());
    return rows.isEmpty
        ? PoolKey.fromJson(<String, dynamic>{
            'id': 'pending',
            'name': name,
            'provider': provider,
            'api_key': apiKey,
            'is_active': isActive,
          })
        : PoolKey.fromJson(rows.first as Map<String, dynamic>);
  }

  Future<void> setActive(String id, bool isActive) async {
    final http.Response response = await _client
        .patch(
          Uri.parse('$_rest/api_keys?id=eq.$id'),
          headers: _headers,
          body: jsonEncode(<String, dynamic>{'is_active': isActive}),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw SupabasePoolException(_explain(response));
    }
    unawaited(refresh());
  }

  Future<void> remove(String id) async {
    final http.Response response = await _client
        .delete(
          Uri.parse('$_rest/api_keys?id=eq.$id'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw SupabasePoolException(_explain(response));
    }
    unawaited(refresh());
  }

  /// Asks the provider for its model list with this key — the cheapest way to
  /// tell a good key from a dead one.
  Future<String> test(PoolKey key) async {
    final String base = key.baseUrl.trim().isEmpty
        ? defaultBaseUrl(key.provider)
        : key.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final bool google = key.isGoogle;
    final Uri uri = google
        ? Uri.parse('$base/models?key=${Uri.encodeQueryComponent(key.apiKey)}')
        : Uri.parse('$base/models');
    final http.Response response = await _client.get(
      uri,
      headers: <String, String>{
        if (!google) 'Authorization': 'Bearer ${key.apiKey}',
        'Content-Type': 'application/json',
      },
    ).timeout(const Duration(seconds: 25));
    if (response.statusCode >= 400) {
      throw SupabasePoolException(
        'Provider answered ${response.statusCode}: ${_short(response.body)}',
      );
    }
    final Map<String, dynamic> body =
        jsonDecode(response.body) as Map<String, dynamic>? ??
            <String, dynamic>{};
    final List<dynamic> models = (body['models'] ?? body['data']) is List
        ? (body['models'] ?? body['data']) as List<dynamic>
        : <dynamic>[];
    return 'Key works — ${models.length} model(s) visible';
  }

  static String defaultBaseUrl(String provider) => switch (provider) {
        'openrouter' => 'https://openrouter.ai/api/v1',
        'openai' => 'https://api.openai.com/v1',
        _ => 'https://generativelanguage.googleapis.com/v1beta',
      };

  static String defaultModel(String provider) => switch (provider) {
        'openrouter' => 'openai/gpt-4o-mini',
        'openai' => 'gpt-4o-mini',
        _ => 'gemini-2.5-flash',
      };

  static const List<String> providers = <String>[
    'google',
    'openrouter',
    'openai',
  ];

  static String _short(String body) =>
      body.length > 160 ? '${body.substring(0, 160)}…' : body;

  static String _explain(http.Response response) {
    final int code = response.statusCode;
    if (code == 401 || code == 403) {
      return 'Not allowed (HTTP $code). The server only lets an admin '
          '(profiles.role = admin) change the pool.';
    }
    String detail = _short(response.body);
    try {
      final Map<String, dynamic> body =
          jsonDecode(response.body) as Map<String, dynamic>;
      detail = '${body['message'] ?? body['error'] ?? detail}';
    } catch (_) {}
    return 'HTTP $code — $detail';
  }
}

class SupabasePoolException implements Exception {
  SupabasePoolException(this.message);

  final String message;

  @override
  String toString() => message;
}
