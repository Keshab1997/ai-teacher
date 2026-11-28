import 'package:ai_teacher/models/remote_settings.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('admin access is denied when the build has no admin defines', () async {
    final service = await AdminService.init();
    expect(AdminService.devAccessConfigured, isFalse);
    final result = service.verifyDevAccess(
      email: 'anyone@example.com',
      passcode: '1234',
    );
    expect(result.granted, isFalse);
    expect(service.isUnlocked, isFalse);
    expect(result.reason, contains('not configured'));
  });

  test('generated promo codes are unique and hash to the code', () {
    final first = AdminService.generatePromoCodes(count: 25, seed: 7);
    final second = AdminService.generatePromoCodes(count: 25, seed: 7);
    expect(first.length, 25);
    expect(
      first.map((PromoCode c) => c.code).toSet().length,
      25,
      reason: 'codes must not repeat',
    );
    expect(
      first.map((PromoCode c) => c.sha256).toSet().length,
      25,
      reason: 'hashes must be unique too',
    );
    // Deterministic for a fixed seed — so the same batch can be re-derived.
    expect(
      first.map((PromoCode c) => c.code).toList(),
      second.map((PromoCode c) => c.code).toList(),
    );
    for (final PromoCode code in first) {
      expect(code.code, startsWith('AIT-'));
      expect(code.sha256.length, 64);
    }
  });

  test('remote settings survive a JSON round-trip', () {
    const RemoteAppSettings settings = RemoteAppSettings(
      welcomeVideoUrl: 'https://example.com/welcome.mp4',
      noticeEn: 'Exam week',
      noticeBn: 'পরীক্ষার সপ্তাহ',
      freeScansPerDay: 5,
      freeDoubtsPerDay: 4,
      maintenanceMode: true,
    );
    final decoded = RemoteAppSettings.fromJson(settings.toJson());
    expect(decoded.welcomeVideoUrl, settings.welcomeVideoUrl);
    expect(decoded.noticeBn, settings.noticeBn);
    expect(decoded.freeScansPerDay, 5);
    expect(decoded.freeDoubtsPerDay, 4);
    expect(decoded.maintenanceMode, isTrue);
    expect(settings.hasNotice, isTrue);
  });

  test('config saves locally and is reloaded on next start', () async {
    final service = await AdminService.init();
    await service.saveSettings(
      const RemoteAppSettings(freeScansPerDay: 9, noticeEn: 'Holiday'),
    );
    expect(service.settings.freeScansPerDay, 9);

    final reloaded = await AdminService.init();
    expect(reloaded.settings.freeScansPerDay, 9);
    expect(reloaded.settings.noticeEn, 'Holiday');
    expect(reloaded.settings.updatedAtIso, isNotEmpty);
  });
}
