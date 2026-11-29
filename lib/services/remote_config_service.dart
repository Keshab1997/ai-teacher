import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../app_config.dart';
import '../models/remote_settings.dart';

/// The **student-side** half of the control plane.
///
/// [AdminService] writes `app_config`; before this class existed nothing but the
/// admin screen ever read it, so every switch, meter and notice in the database
/// was decoration. This fetches the one row over PostgREST (the `anon` role has
/// `select` — see `0004`/`0008`), caches it locally, and notifies the widget tree
/// so a change in the admin console reaches a running app without a rebuild.
///
/// Failure is always non-fatal: the last cached copy is kept, and a build with no
/// Supabase URL simply uses [RemoteAppSettings]' built-in defaults.
class RemoteConfigService extends ChangeNotifier {
  RemoteConfigService({
    SharedPreferences? prefs,
    http.Client? client,
    String? supabaseUrl,
    String? anonKey,
  })  : _prefs = prefs,
        _client = client ?? http.Client(),
        _supabaseUrl = supabaseUrl ?? AppConfig.supabaseUrl,
        _anonKey = anonKey ?? AppConfig.supabaseAnonKey;

  final SharedPreferences? _prefs;
  final http.Client _client;
  final String _supabaseUrl;
  final String _anonKey;

  static const String _cacheKey = 'ai_teacher_remote_config';
  static const Duration _timeout = Duration(seconds: 12);

  RemoteAppSettings _settings = const RemoteAppSettings();
  bool _loadedFromServer = false;
  String? _lastError;

  RemoteAppSettings get settings => _settings;

  /// True once a real server row has been applied (as opposed to cache/defaults).
  bool get loadedFromServer => _loadedFromServer;

  String? get lastError => _lastError;

  bool get isConfigured =>
      _supabaseUrl.trim().isNotEmpty && _anonKey.trim().isNotEmpty;

  static Future<RemoteConfigService> init({
    SharedPreferences? prefs,
    http.Client? client,
  }) async {
    final resolved = prefs ?? await SharedPreferences.getInstance();
    final service = RemoteConfigService(prefs: resolved, client: client);
    service._loadCache();
    return service;
  }

  void _loadCache() {
    final raw = _prefs?.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return;
    try {
      _settings = RemoteAppSettings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (error) {
      debugPrint('RemoteConfigService: bad cache ($error)');
    }
  }

  /// Pulls `app_config` and applies it. Called once on launch and again when the
  /// app resumes, so an admin change shows up without a reinstall.
  Future<void> refresh() async {
    if (!isConfigured) return;
    try {
      final response = await _client.get(
        Uri.parse(
          '${_supabaseUrl.trim()}/rest/v1/app_config'
          '?select=*&id=eq.1&limit=1',
        ),
        headers: <String, String>{
          'apikey': _anonKey,
          'Authorization': 'Bearer $_anonKey',
          'Accept': 'application/json',
        },
      ).timeout(_timeout);

      if (response.statusCode >= 400) {
        _lastError = 'HTTP ${response.statusCode}';
        notifyListeners();
        return;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List || decoded.isEmpty) return;
      final row = decoded.first;
      if (row is! Map<String, dynamic>) return;

      _settings = RemoteAppSettings.fromJson(row);
      _loadedFromServer = true;
      _lastError = null;
      await _prefs?.setString(_cacheKey, jsonEncode(row));
      notifyListeners();
    } catch (error) {
      _lastError = '$error';
      debugPrint('RemoteConfigService: refresh failed ($error)');
      notifyListeners();
    }
  }

  /// Applies settings the admin console just saved on this device, so the admin
  /// sees their own change immediately instead of after the next fetch.
  void adopt(RemoteAppSettings next) {
    _settings = next;
    notifyListeners();
  }

  // ── Convenience getters used across the screens ─────────────────────────────

  bool get aiEnabled => _settings.aiEnabled;

  bool get premiumEnabled => _settings.premiumEnabled;

  bool get paywallEnabled =>
      _settings.paywallEnabled && _settings.premiumEnabled;

  bool get guestLoginEnabled => _settings.guestLoginEnabled;

  int get freeScansPerDay => _settings.freeScansPerDay;

  int get freeDoubtsPerDay => _settings.freeDoubtsPerDay;

  bool get unlimitedScans => RemoteAppSettings.isUnlimited(freeScansPerDay);

  bool get unlimitedDoubts => RemoteAppSettings.isUnlimited(freeDoubtsPerDay);

  String get notice => _isBangla
      ? _pick(_settings.noticeBn, _settings.noticeEn)
      : _pick(_settings.noticeEn, _settings.noticeBn);

  String get aiNotice => _isBangla
      ? _pick(_settings.aiEnabledNoticeBn, _settings.aiEnabledNoticeEn)
      : _pick(_settings.aiEnabledNoticeEn, _settings.aiEnabledNoticeBn);

  String get homeTitle => _isBangla
      ? _pick(_settings.homeTitleBn, _settings.homeTitleEn)
      : _pick(_settings.homeTitleEn, _settings.homeTitleBn);

  String get homeTagline => _isBangla
      ? _pick(_settings.homeTaglineBn, _settings.homeTaglineEn)
      : _pick(_settings.homeTaglineEn, _settings.homeTaglineBn);

  String get authTitle => _isBangla
      ? _pick(_settings.authTitleBn, _settings.authTitleEn)
      : _pick(_settings.authTitleEn, _settings.authTitleBn);

  String get authSubtitle => _isBangla
      ? _pick(_settings.authSubtitleBn, _settings.authSubtitleEn)
      : _pick(_settings.authSubtitleEn, _settings.authSubtitleBn);

  /// Set by [TeacherServices] wiring so the copy getters can pick a language
  /// before the widget tree exists.
  bool _isBangla = false;

  void bindLanguage({required bool isBangla}) {
    if (_isBangla == isBangla) return;
    _isBangla = isBangla;
    notifyListeners();
  }

  /// Returns [preferred] when the admin has written something, else [fallback].
  String _pick(String preferred, String secondary) =>
      preferred.trim().isNotEmpty ? preferred.trim() : secondary.trim();
}
