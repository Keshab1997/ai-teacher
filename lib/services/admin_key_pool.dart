import 'package:admin_api_key_manager/admin_api_key_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:smart_ocr_ai_bridge/smart_ocr_ai_bridge.dart';

import 'firebase_bootstrap.dart';

/// Thin, app-side wrapper over `admin_api_key_manager` so the rest of the code
/// never touches Firestore directly.
///
/// Booting it also *binds* the key pool to `smart_ocr_ai_bridge`, which is what
/// makes the on-device kit backend actually able to call a model: the bridge
/// asks the pool for the next healthy key and reports success/failure back.
class AdminKeyPool {
  const AdminKeyPool._();

  static bool _booted = false;

  static bool get isReady => _booted && ApiKeyManager.instance.isReady;

  static bool get canUse => FirebaseBootstrap.isReady;

  /// Idempotent. Safe to call on every start; a no-op without Firebase.
  static Future<void> bootstrap() async {
    if (_booted || !FirebaseBootstrap.isReady) return;
    try {
      await Hive.initFlutter();
      await KeyCache.init();
      await ApiKeyManager.instance.initialize();
      SmartOcrAiBridge.instance.bindApiKeyManager(ApiKeyManager.instance);
      _booted = true;
      debugPrint(
          'AdminKeyPool: bound ${health().length} key(s) to the OCR bridge');
    } catch (error) {
      debugPrint('AdminKeyPool bootstrap failed: $error');
    }
  }

  /// Per-key health rows (id, label, healthy, cooldownUntil, usage, errors).
  static List<Map<String, dynamic>> health() {
    if (!FirebaseBootstrap.isReady) return const <Map<String, dynamic>>[];
    try {
      return ApiKeyManager.instance.getKeyHealth();
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  static int get totalKeys => health().length;

  static int get healthyKeys =>
      health().where((Map<String, dynamic> k) => k['isHealthy'] == true).length;

  /// Keys exist but every one is disabled / cooling down.
  static bool get allKeysDown => totalKeys > 0 && healthyKeys == 0;
}
