import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'supabase_session.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';

import '../app_config.dart';

/// Which metered action the student is about to spend.
enum MeteredFeature { scan, doubt }

/// Combines the Play-Billing-backed [SmartPaywallController] with the free-tier
/// daily meters. Every AI entry point asks this class first, so premium gating
/// lives in exactly one place.
class EntitlementService extends ChangeNotifier {
  EntitlementService({
    required this.paywall,
    SharedPreferences? prefs,
    DateTime Function()? clock,
  })  : _prefs = prefs,
        _clock = clock ?? DateTime.now {
    paywall.addListener(_onPaywallChanged);
  }

  SupabaseSessionService? _gateSession;
  http.Client? _gateClient;
  String? _gateOwner;
  bool _serverMode = false, _serverAdmin = false, _serverPremium = false;
  int _serverScans = 0, _serverDoubts = 0;
  bool get isServerAdmin => _serverMode && _serverAdmin;
  void bindServerGate(SupabaseSessionService session, {http.Client? client}) {
    _gateSession?.removeListener(_gateAccountChanged);
    _gateClient?.close();
    _gateSession = session;
    _gateClient = client ?? http.Client();
    _serverMode = true;
    _gateOwner = session.userId;
    _serverAdmin = false;
    _serverPremium = false;
    _serverScans = 0;
    _serverDoubts = 0;
    session.addListener(_gateAccountChanged);
    unawaited(refreshServerGate());
  }

  void _gateAccountChanged() {
    if (_gateOwner == _gateSession?.userId) return;
    _gateOwner = _gateSession?.userId;
    _serverAdmin = false;
    _serverPremium = false;
    _serverScans = 0;
    _serverDoubts = 0;
    _freeScansPerDay = AppConfig.freeScansPerDay;
    _freeDoubtsPerDay = AppConfig.freeDoubtsPerDay;
    notifyListeners();
    unawaited(refreshServerGate());
  }

  Future<void> refreshServerGate() async {
    final s = _gateSession;
    if (!_serverMode || s == null || s.userId == null) return;
    final owner = s.userId;
    try {
      if (!await s.ensureSession() || owner != s.userId) return;
      if (!s.isAnonymous) {
        await _gateClient!
            .post(Uri.parse('${s.supabaseUrl}/functions/v1/verify-purchase'),
                headers: {
                  'apikey': s.anonKey,
                  'Authorization': 'Bearer ${s.accessToken}',
                  'Content-Type': 'application/json'
                },
                body: '{"action":"sync"}')
            .timeout(const Duration(seconds: 65));
        if (owner != s.userId) return;
      }
      final response = await _gateClient!
          .post(Uri.parse('${s.supabaseUrl}/rest/v1/rpc/teacher_gate_status'),
              headers: {
                'apikey': s.anonKey,
                'Authorization': 'Bearer ${s.accessToken}',
                'Content-Type': 'application/json'
              },
              body: '{}')
          .timeout(const Duration(seconds: 15));
      if (owner != s.userId || response.statusCode != 200) return;
      final row = jsonDecode(response.body) as Map<String, dynamic>;
      _serverAdmin = row['admin'] == true;
      _serverPremium = row['premium'] == true;
      _serverScans = row['scans_used'] as int;
      _serverDoubts = row['doubts_used'] as int;
      _freeScansPerDay = row['scan_limit'] as int;
      _freeDoubtsPerDay = row['doubt_limit'] as int;
      notifyListeners();
    } catch (_) {
      // A failed refresh must not present cached Play access as permanent.
      if (owner == s.userId) {
        _serverPremium = false;
        notifyListeners();
      }
    }
  }

  final SmartPaywallController paywall;
  final SharedPreferences? _prefs;
  final DateTime Function() _clock;

  /// Live free-tier limits. These come from `app_config` by way of
  /// [RemoteConfigService], **not** from the build: `AppConfig.freeScansPerDay`
  /// is only the fallback used before the first fetch (and in offline builds).
  /// `-1` means unlimited, `0` means the feature is closed.
  int _freeScansPerDay = AppConfig.freeScansPerDay;
  int _freeDoubtsPerDay = AppConfig.freeDoubtsPerDay;

  /// Applies the admin-controlled meters. Called on launch and whenever the
  /// remote config changes, so a limit edited in the console takes effect on the
  /// next app start without a release.
  void applyRemoteLimits({required int scans, required int doubts}) {
    if (_serverMode) {
      unawaited(refreshServerGate());
      return;
    }
    if (_freeScansPerDay == scans && _freeDoubtsPerDay == doubts) return;
    _freeScansPerDay = scans;
    _freeDoubtsPerDay = doubts;
    notifyListeners();
  }

  int get freeScansPerDay => _freeScansPerDay;

  int get freeDoubtsPerDay => _freeDoubtsPerDay;

  bool _isUnlimited(int perDay) => perDay < 0;

  static const String _scanCountKey = 'ai_teacher_scan_count';
  static const String _doubtCountKey = 'ai_teacher_doubt_count';
  static const String _dayKey = 'ai_teacher_meter_day';

  static Future<EntitlementService> init({
    BillingBackend? billingBackend,
    SharedPreferences? prefs,
    DateTime Function()? clock,
  }) async {
    final resolvedPrefs = prefs ?? await SharedPreferences.getInstance();
    final paywall = await SmartPaywallController.init(
      prefs: resolvedPrefs,
      billingBackend: billingBackend,
    );
    return EntitlementService(
      paywall: paywall,
      prefs: resolvedPrefs,
      clock: clock,
    );
  }

  void _onPaywallChanged() {
    notifyListeners();
    if (_serverMode) unawaited(refreshServerGate());
  }

  @override
  void dispose() {
    _gateSession?.removeListener(_gateAccountChanged);
    _gateClient?.close();
    paywall.removeListener(_onPaywallChanged);
    super.dispose();
  }

  /// Permanent Play Billing entitlement.
  bool get isPremium => _serverMode ? _serverPremium : paywall.isPermanentPro;

  /// Premium or a 24-hour rewarded pass.
  bool get hasAiAccess =>
      _serverMode ? (_serverAdmin || _serverPremium) : paywall.isProOrAdFree;

  String? get activePlanId =>
      _serverMode && !_serverPremium ? null : paywall.activePlanId;

  Duration get passRemaining => paywall.temporaryPassRemaining;

  String get _todayKey {
    final now = _clock();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '${now.year}-$month-$day';
  }

  void _rollDayIfNeeded() {
    final prefs = _prefs;
    if (prefs == null) return;
    if (prefs.getString(_dayKey) == _todayKey) return;
    prefs.setString(_dayKey, _todayKey);
    prefs.setInt(_scanCountKey, 0);
    prefs.setInt(_doubtCountKey, 0);
  }

  int _count(String key) {
    final prefs = _prefs;
    if (prefs == null) return 0;
    _rollDayIfNeeded();
    return prefs.getInt(key) ?? 0;
  }

  Future<void> _increment(String key) async {
    final prefs = _prefs;
    if (prefs == null) return;
    _rollDayIfNeeded();
    await prefs.setInt(key, (prefs.getInt(key) ?? 0) + 1);
    notifyListeners();
  }

  int get scansUsedToday => _serverMode ? _serverScans : _count(_scanCountKey);
  int get doubtsUsedToday =>
      _serverMode ? _serverDoubts : _count(_doubtCountKey);

  int get scansLeftToday => _isUnlimited(_freeScansPerDay)
      ? _freeScansPerDay
      : (_freeScansPerDay - scansUsedToday).clamp(0, _freeScansPerDay);
  int get doubtsLeftToday => _isUnlimited(_freeDoubtsPerDay)
      ? _freeDoubtsPerDay
      : (_freeDoubtsPerDay - doubtsUsedToday).clamp(0, _freeDoubtsPerDay);

  bool get hasUnlimitedScans => _isUnlimited(_freeScansPerDay);
  bool get hasUnlimitedDoubts => _isUnlimited(_freeDoubtsPerDay);

  bool canUse(MeteredFeature feature) {
    if (hasAiAccess) return true;
    return switch (feature) {
      MeteredFeature.scan => hasUnlimitedScans || scansLeftToday > 0,
      MeteredFeature.doubt => hasUnlimitedDoubts || doubtsLeftToday > 0,
    };
  }

  /// Spends one unit of the meter. Returns `false` when the student is blocked,
  /// so the caller can open the paywall instead of calling the AI.
  Future<bool> consume(MeteredFeature feature) async {
    // The server atomically reserves each real request. No client debit or
    // stale local counter may block an administrator or grant extra access.
    if (_serverMode) return true;
    if (!canUse(feature)) return false;
    if (hasAiAccess) return true;
    await _increment(
      feature == MeteredFeature.scan ? _scanCountKey : _doubtCountKey,
    );
    return true;
  }

  Future<bool> purchase(String planId) async {
    final ok = await paywall.purchasePlan(planId);
    if (_serverMode) await refreshServerGate();
    if (ok) notifyListeners();
    return _serverMode ? ok && _serverPremium : ok;
  }

  Future<bool> restore() async {
    final ok = await paywall.restorePurchases();
    if (_serverMode) await refreshServerGate();
    if (ok) notifyListeners();
    return _serverMode ? ok && _serverPremium : ok;
  }

  Future<void> redeemPromo(String code) async {
    await paywall.redeemPromoCode(code);
    notifyListeners();
  }

  Future<void> grantPass(
      {Duration duration = const Duration(hours: 24)}) async {
    await paywall.grantTemporaryPass(duration: duration);
    notifyListeners();
  }
}
