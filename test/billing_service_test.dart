import 'dart:async';
import 'dart:convert';
import 'package:ai_teacher/app_config.dart';
import 'package:ai_teacher/services/billing_service.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Store implements InAppPurchase {
  final events = StreamController<List<PurchaseDetails>>.broadcast();
  final launched = Completer<void>();
  int completed = 0, buys = 0;
  PurchaseParam? param;
  @override
  Stream<List<PurchaseDetails>> get purchaseStream => events.stream;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) async =>
      ProductDetailsResponse(
          productDetails: ids
              .map((id) => ProductDetails(
                  id: id,
                  title: 'Plan',
                  description: 'Plan',
                  price: '99',
                  rawPrice: 99,
                  currencyCode: 'INR'))
              .toList(),
          notFoundIDs: []);
  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    param = purchaseParam;
    buys++;
    if (!launched.isCompleted) launched.complete();
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails p) async {
    completed++;
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

PurchaseDetails receipt(
        {String product = AppConfig.planMonthly,
        PurchaseStatus status = PurchaseStatus.purchased,
        String token = 'receipt',
        String? date}) =>
    PurchaseDetails(
        status: status,
        purchaseID: 'order',
        productID: product,
        verificationData: PurchaseVerificationData(
            localVerificationData: '',
            serverVerificationData: token,
            source: 'google_play'),
        transactionDate: date ??
            DateTime.now()
                .add(const Duration(seconds: 1))
                .millisecondsSinceEpoch
                .toString())
      ..status = status
      ..pendingCompletePurchase = true;
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<SupabaseSessionService> auth() async {
    final s = SupabaseSessionService(
        supabaseUrl: 'https://demo.supabase.co',
        anonKey: 'public',
        client: MockClient((_) async => http.Response(
            jsonEncode({
              'access_token': 'jwt',
              'refresh_token': 'refresh',
              'expires_in': 3600,
              'user': {
                'id': 'user-a',
                'email': 'a@example.com',
                'is_anonymous': false
              }
            }),
            200)));
    await s.signInWithPassword(email: 'a@example.com', password: 'password');
    return s;
  }

  test(
      'purchase succeeds only after verification and then completes store event',
      () async {
    final store = Store(), s = await auth();
    final verification = Completer<http.Response>();
    final billing = PlayBillingBackend(
        iap: store,
        session: s,
        client: MockClient((r) async {
          expect(r.url.path, '/functions/v1/verify-purchase');
          expect(r.headers['Authorization'], 'Bearer jwt');
          expect(jsonDecode(r.body)['purchase_token'], 'receipt');
          return verification.future;
        }));
    final result = billing.buyPlan(AppConfig.planMonthly);
    await store.launched.future;
    expect(store.param!.applicationUserName, hasLength(64));
    store.events.add([receipt()]);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(store.completed, 0);
    verification.complete(http.Response(
        jsonEncode({
          'active': true,
          'product_id': AppConfig.planMonthly,
          'expires_at':
              DateTime.now().add(const Duration(days: 1)).toIso8601String()
        }),
        200));
    expect(await result, isTrue);
    expect(store.completed, 1);
    billing.dispose();
    s.dispose();
    await store.events.close();
  });
  test('server rejects receipt: no premium and no store completion', () async {
    final store = Store(), s = await auth();
    final billing = PlayBillingBackend(
        iap: store,
        session: s,
        client: MockClient(
            (_) async => http.Response('{"error":"purchase_mismatch"}', 403)));
    final result = billing.buyPlan(AppConfig.planMonthly);
    await store.launched.future;
    store.events.add([receipt()]);
    expect(await result, isFalse);
    expect(store.completed, 0);
    billing.dispose();
    s.dispose();
    await store.events.close();
  });
  test(
      'unrelated restored event cannot satisfy pending purchase; account change cancels',
      () async {
    final store = Store(), s = await auth();
    final billing = PlayBillingBackend(
        iap: store, client: MockClient((_) async => http.Response('{}', 503)))
      ..bindSession(s);
    var resolved = false;
    final result = billing.buyPlan(AppConfig.planMonthly);
    unawaited(result.then((_) {
      resolved = true;
    }));
    await store.launched.future;
    store.events.add([
      receipt(product: AppConfig.planYearly, status: PurchaseStatus.restored)
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(resolved, isFalse);
    await s.signOut();
    expect(await result, isFalse);
    billing.dispose();
    s.dispose();
    await store.events.close();
  });
  test('unsupported plan never launches store', () async {
    final store = Store();
    final billing = PlayBillingBackend(iap: store);
    expect(await billing.buyPlan('forged'), isFalse);
    expect(store.buys, 0);
    billing.dispose();
    await store.events.close();
  });
}
