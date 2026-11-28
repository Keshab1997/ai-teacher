import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';

import '../app_config.dart';

/// Play Billing adapter for `smart_paywall_pro_kit`.
///
/// Only the *local* cache of the entitlement lives here — the authoritative
/// entitlement is the row the server writes after validating the purchase
/// token in the `verify-purchase` Edge Function. That is why a patched client
/// cannot keep premium: AI calls are refused server-side.
class PlayBillingBackend extends BillingBackend {
  PlayBillingBackend({InAppPurchase? iap})
      : _iap = iap ?? InAppPurchase.instance;

  final InAppPurchase _iap;
  final Set<String> _owned = <String>{};
  StreamSubscription<List<PurchaseDetails>>? _sub;
  Completer<bool>? _pending;

  static const Set<String> _planIds = <String>{
    AppConfig.planMonthly,
    AppConfig.planYearly,
  };

  void attach() {
    _sub ??= _iap.purchaseStream.listen(_onPurchases, onError: (Object error) {
      debugPrint('Play Billing stream error: $error');
    });
  }

  void dispose() {
    _sub?.cancel();
    _sub = null;
  }

  void _onPurchases(List<PurchaseDetails> purchases) {
    for (final purchase in purchases) {
      switch (purchase.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (purchase.productID.isNotEmpty) _owned.add(purchase.productID);
          _finish(true);
        case PurchaseStatus.error:
          debugPrint('Play Billing error: ${purchase.error}');
          _finish(false);
        case PurchaseStatus.canceled:
          _finish(false);
        case PurchaseStatus.pending:
          break;
      }
      if (purchase.pendingCompletePurchase) {
        unawaited(_iap.completePurchase(purchase));
      }
    }
  }

  void _finish(bool value) {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.complete(value);
    _pending = null;
  }

  @override
  Future<bool> buyPlan(String planId) async {
    try {
      if (!await _iap.isAvailable()) return false;
      final response = await _iap.queryProductDetails(<String>{planId});
      if (response.productDetails.isEmpty) {
        debugPrint('Play Billing: product $planId not found yet');
        return false;
      }
      attach();
      final completer = Completer<bool>();
      _pending = completer;
      await _iap.buyNonConsumable(
        purchaseParam: PurchaseParam(
          productDetails: response.productDetails.first,
        ),
      );
      return await completer.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => false,
      );
    } catch (error) {
      debugPrint('Play Billing buyPlan failed: $error');
      return false;
    }
  }

  @override
  Future<Set<String>> restoreActivePlanIds() async {
    try {
      if (!await _iap.isAvailable()) return _owned;
      attach();
      await _iap.restorePurchases();
      // Give the stream a moment to replay restored purchases.
      await Future<void>.delayed(const Duration(seconds: 3));
      return Set<String>.from(_owned);
    } catch (error) {
      debugPrint('Play Billing restore failed: $error');
      return _owned;
    }
  }

  static Set<String> get planIds => _planIds;
}
