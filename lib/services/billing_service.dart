import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import '../app_config.dart';
import 'supabase_session.dart';

/// Store callbacks are receipts, never proof of entitlement. Complete only
/// after server verification/acknowledgement, retaining pending events on error.
class PlayBillingBackend extends BillingBackend {
  PlayBillingBackend(
      {InAppPurchase? iap,
      SupabaseSessionService? session,
      http.Client? client})
      : _iap = iap ?? InAppPurchase.instance,
        _session = session,
        _client = client ?? http.Client();
  final InAppPurchase _iap;
  SupabaseSessionService? _session;
  final http.Client _client;
  final Set<String> _owned = <String>{};
  StreamSubscription<List<PurchaseDetails>>? _sub;
  Completer<bool>? _pending;
  String? _pendingPlan, _pendingOwner, _owner;
  int? _pendingSince;
  Future<void> _queue = Future<void>.value();
  bool _disposed = false, _restoring = false;
  static const Set<String> _planIds = {
    AppConfig.planMonthly,
    AppConfig.planYearly
  };
  static Set<String> get planIds => _planIds;

  void bindSession(SupabaseSessionService session) {
    _session?.removeListener(_accountChanged);
    _session = session;
    _owner = session.userId;
    session.addListener(_accountChanged);
    attach();
  }

  void _accountChanged() {
    if (_owner == _session?.userId) return;
    _owner = _session?.userId;
    _owned.clear();
    _finish(false);
  }

  void attach() {
    try {
      _sub ??= _iap.purchaseStream.listen((events) {
        final owner = _session?.userId;
        _queue = _queue
            .then((_) => _onPurchases(events, owner))
            .catchError((Object _) {
          _finish(false);
        });
      }, onError: (Object _) {
        _finish(false);
      });
    } catch (_) {
      // Unsupported/web platforms must still boot and offer free local study.
      _finish(false);
    }
  }

  void dispose() {
    _disposed = true;
    _session?.removeListener(_accountChanged);
    unawaited(_sub?.cancel());
    _client.close();
    _finish(false);
  }

  bool _sameOwner(String? owner) =>
      !_disposed && owner != null && owner == _session?.userId;
  Future<bool> _ready() async {
    final s = _session;
    return s != null &&
        s.isConfigured &&
        await s.ensureSession() &&
        !s.isAnonymous &&
        s.userId != null;
  }

  Future<bool> _verify(PurchaseDetails purchase, String owner) async {
    final s = _session!;
    final token = purchase.verificationData.serverVerificationData;
    if (token.isEmpty || !_planIds.contains(purchase.productID)) return false;
    if (!await s.ensureSession() || !_sameOwner(owner)) return false;
    final response = await _client
        .post(Uri.parse('${s.supabaseUrl}/functions/v1/verify-purchase'),
            headers: {
              'Authorization': 'Bearer ${s.accessToken}',
              'apikey': s.anonKey,
              'Content-Type': 'application/json'
            },
            body: jsonEncode(
                {'purchase_token': token, 'product_id': purchase.productID}))
        .timeout(const Duration(seconds: 65));
    if (!_sameOwner(owner) || response.statusCode != 200) return false;
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final expiry = DateTime.tryParse('${data['expires_at']}');
    return data['active'] == true &&
        data['product_id'] == purchase.productID &&
        expiry != null &&
        expiry.isAfter(DateTime.now());
  }

  Future<void> _onPurchases(
      List<PurchaseDetails> purchases, String? owner) async {
    for (final p in purchases) {
      if (!_sameOwner(owner) || !_planIds.contains(p.productID)) continue;
      final transactionMs = int.tryParse(p.transactionDate ?? '');
      final matches = _pending != null &&
          _pendingOwner == owner &&
          _pendingPlan == p.productID &&
          (p.status != PurchaseStatus.purchased ||
              (transactionMs != null && transactionMs >= (_pendingSince ?? 0)));
      if (p.status == PurchaseStatus.purchased ||
          p.status == PurchaseStatus.restored) {
        bool verified = false;
        try {
          verified = await _verify(p, owner!);
        } catch (_) {/* Leave pending; Play restore replays for recovery. */}
        if (!_sameOwner(owner)) continue;
        if (verified) {
          _owned.add(p.productID);
          if (p.pendingCompletePurchase) {
            try {
              await _iap.completePurchase(p);
            } catch (_) {
              if (matches) _finish(false);
              continue;
            }
          }
        } else {
          _owned.remove(p.productID);
        }
        // A replayed restore must never complete a different/new purchase.
        if (matches && p.status == PurchaseStatus.purchased) _finish(verified);
      } else if (matches &&
          (p.status == PurchaseStatus.error ||
              p.status == PurchaseStatus.canceled)) {
        _finish(false);
      }
    }
  }

  void _finish(bool value) {
    final pending = _pending;
    _pending = null;
    _pendingPlan = null;
    _pendingOwner = null;
    _pendingSince = null;
    if (pending != null && !pending.isCompleted) pending.complete(value);
  }

  @override
  Future<bool> buyPlan(String planId) async {
    if (!_planIds.contains(planId) || _pending != null || _restoring) {
      return false;
    }
    try {
      if (!await _ready()) return false;
      final owner = _session!.userId!;
      if (!await _iap.isAvailable() || !_sameOwner(owner)) return false;
      final response = await _iap.queryProductDetails({planId});
      final products =
          response.productDetails.where((p) => p.id == planId).toList();
      if (products.length != 1 || !_sameOwner(owner) || _pending != null) {
        return false;
      }
      attach();
      final completer = Completer<bool>();
      _pending = completer;
      _pendingPlan = planId;
      _pendingOwner = owner;
      _pendingSince = DateTime.now().millisecondsSinceEpoch;
      final started = await _iap.buyNonConsumable(
          purchaseParam: PurchaseParam(
              productDetails: products.single,
              applicationUserName:
                  sha256.convert(utf8.encode('ai-teacher:$owner')).toString()));
      if (!started && identical(_pending, completer)) _finish(false);
      return await completer.future.timeout(const Duration(minutes: 3),
          onTimeout: () {
        if (identical(_pending, completer)) _finish(false);
        return false;
      });
    } catch (_) {
      _finish(false);
      return false;
    }
  }

  @override
  Future<Set<String>> restoreActivePlanIds() async {
    if (_pending != null || _restoring) return {};
    _restoring = true;
    _owned.clear();
    try {
      if (!await _ready()) return {};
      final owner = _session!.userId!;
      if (!await _iap.isAvailable()) return {};
      attach();
      await _iap.restorePurchases();
      // Play's API has no end-of-restore event. Late receipts are still
      // verified, but no unverified/stale cache is returned to the paywall.
      await Future<void>.delayed(const Duration(seconds: 3));
      await _queue;
      return _sameOwner(owner) ? Set<String>.from(_owned) : {};
    } catch (_) {
      return {};
    } finally {
      _restoring = false;
    }
  }
}
