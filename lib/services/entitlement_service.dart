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

  void _onPaywallChanged() => notifyListeners();

  @override
  void dispose() {
    paywall.removeListener(_onPaywallChanged);
    super.dispose();
  }

  /// Permanent Play Billing entitlement.
  bool get isPremium => paywall.isPermanentPro;

  /// Premium or a 24-hour rewarded pass.
  bool get hasAiAccess => paywall.isProOrAdFree;

  String? get activePlanId => paywall.activePlanId;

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

  int get scansUsedToday => _count(_scanCountKey);
  int get doubtsUsedToday => _count(_doubtCountKey);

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
    if (!canUse(feature)) return false;
    if (hasAiAccess) return true;
    await _increment(
      feature == MeteredFeature.scan ? _scanCountKey : _doubtCountKey,
    );
    return true;
  }

  Future<bool> purchase(String planId) async {
    final ok = await paywall.purchasePlan(planId);
    if (ok) notifyListeners();
    return ok;
  }

  Future<bool> restore() async {
    final ok = await paywall.restorePurchases();
    if (ok) notifyListeners();
    return ok;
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
