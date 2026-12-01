import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';

import '../app_config.dart';
import '../models/remote_settings.dart';
import 'admin_console_service.dart';

/// Result of an admin sign-in attempt.
class AdminAccessResult {
  const AdminAccessResult({required this.granted, this.reason});

  final bool granted;
  final String? reason;

  static const AdminAccessResult ok = AdminAccessResult(granted: true);
}

/// Numbers the admin dashboard shows at a glance.
class AdminSnapshot {
  const AdminSnapshot({
    required this.savedPages,
    required this.scansUsedToday,
    required this.doubtsUsedToday,
    required this.premiumActive,
    required this.aiHubConfigured,
    required this.supabaseConfigured,
  });

  final int savedPages;
  final int scansUsedToday;
  final int doubtsUsedToday;
  final bool premiumActive;
  final bool aiHubConfigured;
  final bool supabaseConfigured;
}

/// One generated promo code, shown once to the admin.
class PromoCode {
  const PromoCode({required this.code, required this.sha256});

  final String code;
  final String sha256;

  /// The line to paste into `SmartPaywallController(validPromoSha256Hashes: …)`
  /// or into the `promo_codes` table.
  String get csvLine => '$code,$sha256';
}

/// Admin console backend.
///
/// Access model — deliberately boring and server-verifiable:
/// 1. **Supabase (production):** the signed-in user's id must satisfy
///    `public.is_admin()` (a `security definer` SQL function over
///    `profiles.role`). The Edge Functions re-check the same claim, so a patched
///    client can read nothing it is not entitled to.
/// 2. **Build-time dev access:** `--dart-define=ADMIN_EMAILS=a@b.com` plus
///    `--dart-define=ADMIN_PASSCODE_SHA256=<sha256>`. Both must match. This
///    exists so the console is testable before auth is wired, and it is inert in
///    a release build that does not pass those defines.
class AdminService extends ChangeNotifier {
  AdminService({
    SharedPreferences? prefs,
    http.Client? client,
    String? supabaseUrl,
  })  : _prefs = prefs,
        _client = client ?? http.Client(),
        _supabaseUrl = supabaseUrl ?? AppConfig.supabaseUrl;

  static const String _settingsKey = 'ai_teacher_remote_settings_v1';

  final SharedPreferences? _prefs;
  final http.Client _client;
  final String _supabaseUrl;

  bool _unlocked = false;
  String _adminIdentity = '';
  String _accessToken = '';
  RemoteAppSettings _settings = const RemoteAppSettings();
  bool _loaded = false;
  String? _lastSyncError;

  /// Sample-data preview (see [AdminDemoConsole]). Started by the `ADMIN_DEMO`
  /// define, the web `?admin=demo` link, or the gate's preview button.
  bool _demo = AdminService.demoBuild;
  AdminConsoleService? _demoConsole;

  bool get isUnlocked => _unlocked;
  String get adminIdentity => _adminIdentity;

  /// True while the console shows sample data instead of the server's.
  bool get isDemo => _demo;

  /// Opens the console on sample data. No credentials, no network: every RPC
  /// is answered by [AdminDemoData] on this device.
  void enableDemoMode() {
    _demo = true;
    _unlocked = true;
    _adminIdentity = 'demo-preview';
    notifyListeners();
  }

  /// True when a Supabase session token is attached, i.e. the console can read
  /// users / subscriptions / AI usage from the server.
  bool get hasServerSession => _accessToken.trim().isNotEmpty;
  RemoteAppSettings get settings => _settings;
  String? get lastSyncError => _lastSyncError;
  bool get supabaseConfigured => _supabaseUrl.trim().isNotEmpty;

  static Future<AdminService> init({SharedPreferences? prefs}) async {
    final resolved = prefs ?? await SharedPreferences.getInstance();
    final service = AdminService(prefs: resolved);
    await service.loadSettings();
    return service;
  }

  // ── Dev access (build-time) ────────────────────────────────────────────────

  static const String _devEmails = String.fromEnvironment('ADMIN_EMAILS');
  static const String _devPasscodeHash =
      String.fromEnvironment('ADMIN_PASSCODE_SHA256');

  static List<String> get devEmails => _devEmails
      .split(',')
      .map((String e) => e.trim().toLowerCase())
      .where((String e) => e.isNotEmpty)
      .toList(growable: false);

  static bool get devAccessConfigured =>
      devEmails.isNotEmpty && _devPasscodeHash.isNotEmpty;

  // ── Sample-data preview ────────────────────────────────────────────────────

  /// `--dart-define=ADMIN_DEMO=true` starts with the preview console open.
  /// Harmless by construction: the preview never contacts the server.
  static const String _demoDefine = String.fromEnvironment('ADMIN_DEMO');

  static bool get demoBuild =>
      _demoDefine.toLowerCase() == 'true' || _demoDefine == '1';

  /// Lets a test show the gate's preview button off-platform.
  @visibleForTesting
  static bool debugDemoAvailable = false;

  /// Web only: `…/preview/main/?admin=demo` opens the preview directly, so the
  /// console can be reviewed in the GitHub Pages build without credentials.
  static bool webDemoRequested() {
    if (!kIsWeb) return false;
    try {
      return Uri.base.queryParameters['admin'] == 'demo';
    } catch (_) {
      return false;
    }
  }

  /// The gate offers the sample-data preview on web builds (where reviewers
  /// look) and wherever `ADMIN_DEMO` is compiled in. Mobile release builds
  /// without the define keep the gate as it was.
  static bool get demoAvailable => demoBuild || kIsWeb || debugDemoAvailable;

  /// Verifies the dev credentials. In production this is replaced by the
  /// Supabase `is_admin()` check below.
  AdminAccessResult verifyDevAccess({
    required String email,
    required String passcode,
  }) {
    if (!devAccessConfigured) {
      return const AdminAccessResult(
        granted: false,
        reason: 'Admin access is not configured in this build.',
      );
    }
    final normalised = email.trim().toLowerCase();
    if (!devEmails.contains(normalised)) {
      return const AdminAccessResult(
        granted: false,
        reason: 'This account is not an admin.',
      );
    }
    if (PromoCodeHasher.sha256Hex(passcode.trim()) != _devPasscodeHash) {
      return const AdminAccessResult(
        granted: false,
        reason: 'Wrong passcode.',
      );
    }
    _unlocked = true;
    _adminIdentity = normalised;
    notifyListeners();
    return AdminAccessResult.ok;
  }

  /// Production path: ask the server whether this user id is an admin.
  Future<AdminAccessResult> verifyRemoteAccess(String accessToken) async {
    if (!supabaseConfigured) {
      return const AdminAccessResult(
        granted: false,
        reason: 'Supabase is not configured in this build.',
      );
    }
    try {
      final response = await _client
          .post(
            Uri.parse('$_supabaseUrl/rest/v1/rpc/is_admin'),
            headers: <String, String>{
              'apikey': AppConfig.supabaseAnonKey,
              'Authorization': 'Bearer $accessToken',
              'Content-Type': 'application/json',
            },
            // Send no arguments on purpose: `p_user` defaults to auth.uid(),
            // and an explicit `null` would make the server answer false.
            body: jsonEncode(<String, dynamic>{}),
          )
          .timeout(const Duration(seconds: 15));
      final bool granted =
          response.statusCode == 200 && response.body.trim() == 'true';
      if (granted) {
        _unlocked = true;
        _adminIdentity = 'supabase';
        _accessToken = accessToken.trim();
        notifyListeners();
        return AdminAccessResult.ok;
      }
      if (response.statusCode == 200) {
        return const AdminAccessResult(
          granted: false,
          reason: 'Signed in, but this account is not an admin yet. The server '
              "needs profiles.role = 'admin' for it, and it re-checks that on "
              'every request.',
        );
      }
      return AdminAccessResult(
        granted: false,
        reason: 'Server said HTTP ${response.statusCode}: ${response.body}',
      );
    } catch (error) {
      return AdminAccessResult(granted: false, reason: '$error');
    }
  }

  /// Unlocks the console with an already-verified Supabase session (JWT).
  /// The server still re-checks `is_admin()` on every RPC.
  void attachSession(
      {required String accessToken, String identity = 'supabase'}) {
    _accessToken = accessToken.trim();
    if (_accessToken.isEmpty) return;
    _unlocked = true;
    _adminIdentity = identity;
    notifyListeners();
  }

  /// The RPC client for the users / subscriptions / usage screens, or `null`
  /// when the build has no Supabase project or no admin session attached.
  ///
  /// In preview mode this is the sample-data console instead — one instance,
  /// so a grant made in the preview is still there after the list reloads.
  AdminConsoleService? console() {
    if (_demo) {
      return _demoConsole ??= AdminDemoConsole();
    }
    if (!supabaseConfigured || !hasServerSession) return null;
    return AdminConsoleService(
      supabaseUrl: _supabaseUrl,
      anonKey: AppConfig.supabaseAnonKey,
      accessToken: _accessToken,
      client: _client,
    );
  }

  void lock() {
    _unlocked = false;
    _demo = false;
    _demoConsole = null;
    _adminIdentity = '';
    _accessToken = '';
    notifyListeners();
  }

  // ── Settings ───────────────────────────────────────────────────────────────

  Future<void> loadSettings() async {
    final raw = _prefs?.getString(_settingsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        _settings = RemoteAppSettings.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      } catch (error) {
        debugPrint('AdminService: bad cached settings ($error)');
      }
    }
    _loaded = true;
    notifyListeners();
  }

  /// Saves locally, then pushes to Supabase when configured.
  ///
  /// The push **must** carry the admin's JWT: `admin-config` is deployed with
  /// `verify_jwt = true` and re-checks `is_admin()` itself, so a request with
  /// only `apikey` is rejected with 401 before it reaches the function. Without
  /// the bearer header every save silently "succeeded" on the device and never
  /// reached `app_config` — see `hasServerSession`.
  Future<bool> saveSettings(RemoteAppSettings next) async {
    _settings = next.copyWith(
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
      updatedBy: _adminIdentity.isEmpty ? 'local-admin' : _adminIdentity,
    );
    notifyListeners();
    await _prefs?.setString(_settingsKey, jsonEncode(_settings.toJson()));

    // The preview never reaches a server; the local copy is the whole save.
    if (_demo) {
      _lastSyncError = null;
      return true;
    }
    if (!supabaseConfigured) {
      _lastSyncError = null;
      return true;
    }
    if (_accessToken.trim().isEmpty) {
      _lastSyncError =
          'No admin session. Unlock the console with a Supabase login first — '
          'settings cannot reach the server without one.';
      notifyListeners();
      return false;
    }
    try {
      final response = await _client
          .post(
            Uri.parse('$_supabaseUrl/functions/v1/admin-config'),
            headers: <String, String>{
              'apikey': AppConfig.supabaseAnonKey,
              'Authorization': 'Bearer $_accessToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(_settings.toJson()),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 400) {
        _lastSyncError = 'HTTP ${response.statusCode}: ${response.body}';
        notifyListeners();
        return false;
      }
      _lastSyncError = null;
      return true;
    } catch (error) {
      _lastSyncError = '$error';
      notifyListeners();
      return false;
    }
  }

  // ── Dashboard ──────────────────────────────────────────────────────────────

  AdminSnapshot snapshot({
    required int savedPages,
    required int scansUsedToday,
    required int doubtsUsedToday,
    required bool premiumActive,
  }) {
    return AdminSnapshot(
      savedPages: savedPages,
      scansUsedToday: scansUsedToday,
      doubtsUsedToday: doubtsUsedToday,
      premiumActive: premiumActive,
      aiHubConfigured: AppConfig.aiHubConfigured,
      supabaseConfigured: supabaseConfigured,
    );
  }

  // ── Promo codes ────────────────────────────────────────────────────────────

  /// Generates readable codes (`AIT-XXXX-XXXX`) with their SHA-256 hashes. Only
  /// the hash ever needs to ship — the paywall kit compares hashes.
  static List<PromoCode> generatePromoCodes({
    int count = 5,
    String prefix = 'AIT',
    int? seed,
  }) {
    const String alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final math.Random random = math.Random(seed);
    final Set<String> seen = <String>{};
    final List<PromoCode> codes = <PromoCode>[];
    int attempts = 0;
    while (codes.length < count && attempts < count * 20) {
      attempts++;
      String block() => List<String>.generate(
            4,
            (int _) => alphabet[random.nextInt(alphabet.length)],
          ).join();
      final String code = '$prefix-${block()}-${block()}';
      if (!seen.add(code)) continue;
      codes.add(PromoCode(code: code, sha256: PromoCodeHasher.sha256Hex(code)));
    }
    return codes;
  }

  bool get isLoaded => _loaded;
}
