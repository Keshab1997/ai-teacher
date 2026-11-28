import 'package:ai_teacher/app_config.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';

Future<EntitlementService> _service({
  DateTime Function()? clock,
  bool purchaseSucceeds = true,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  return EntitlementService.init(
    prefs: prefs,
    clock: clock,
    billingBackend: FakeBillingBackend(shouldPurchaseSucceed: purchaseSucceeds),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('free tier allows exactly the configured number of scans per day',
      () async {
    final service = await _service();
    expect(service.scansLeftToday, AppConfig.freeScansPerDay);

    for (int i = 0; i < AppConfig.freeScansPerDay; i++) {
      expect(await service.consume(MeteredFeature.scan), isTrue);
    }
    expect(service.scansLeftToday, 0);
    expect(service.canUse(MeteredFeature.scan), isFalse);
    expect(await service.consume(MeteredFeature.scan), isFalse);
    // Doubts have their own meter.
    expect(service.doubtsLeftToday, AppConfig.freeDoubtsPerDay);
  });

  test('meters reset on the next day', () async {
    DateTime now = DateTime(2026, 11, 28, 10);
    final service = await _service(clock: () => now);
    for (int i = 0; i < AppConfig.freeScansPerDay; i++) {
      await service.consume(MeteredFeature.scan);
    }
    expect(service.scansLeftToday, 0);

    now = DateTime(2026, 11, 29, 9);
    expect(service.scansLeftToday, AppConfig.freeScansPerDay);
  });

  test('premium removes the limits', () async {
    final service = await _service();
    expect(await service.purchase(AppConfig.planMonthly), isTrue);
    expect(service.isPremium, isTrue);
    for (int i = 0; i < 10; i++) {
      expect(await service.consume(MeteredFeature.scan), isTrue);
    }
    expect(service.scansLeftToday, AppConfig.freeScansPerDay);
  });
}
