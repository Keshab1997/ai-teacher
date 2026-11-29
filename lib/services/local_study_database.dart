import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One atomic JSON envelope per dataset/account: records + durable sync outbox.
/// Hive owns production storage; preferences are a one-time migration source.
class LocalStudyDatabase {
  LocalStudyDatabase({SharedPreferences? prefs})
      : _prefs = prefs,
        _box = null;
  LocalStudyDatabase.hive(this._box, {SharedPreferences? legacyPrefs})
      : _prefs = legacyPrefs;
  final SharedPreferences? _prefs;
  final Box<String>? _box;
  final Map<String, String> _memory = {};
  static Future<LocalStudyDatabase> open(SharedPreferences prefs) async {
    await Hive.initFlutter();
    return LocalStudyDatabase.hive(await Hive.openBox<String>('deepa_study_v1'),
        legacyPrefs: prefs);
  }

  String? read(String key) =>
      _box?.get(key) ?? _prefs?.getString(key) ?? _memory[key];
  Future<void> migrate(String key, String value, List<String> oldKeys) async {
    await write(key, value);
    // Remove legacy copies only after the replacement is durable. Otherwise a
    // deleted memory could remain hidden in the old preference storage.
    for (final old in oldKeys) {
      await _prefs?.remove(old);
    }
  }

  /// Delete exact owner-scoped keys from every backing store; never clear the
  /// whole box or another user's envelope. Hive deletion is flushed to disk.
  Future<void> removeKeys(Iterable<String> keys) async {
    final exact = keys.toSet();
    if (_box != null) {
      await _box.deleteAll(exact);
      await _box.compact();
      await _box.flush();
    }
    for (final key in exact) {
      if (_prefs != null && !await _prefs.remove(key)) {
        throw StateError('Local cleanup failed');
      }
      _memory.remove(key);
    }
  }

  Future<void> write(String key, String value) async {
    if (_box != null) {
      await _box.put(key, value);
    } else if (_prefs != null) {
      if (!await _prefs.setString(key, value)) {
        throw StateError('Local save failed');
      }
    } else {
      _memory[key] = value;
    }
  }
}
