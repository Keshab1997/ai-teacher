import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/scan_record.dart';

/// Local-first store for studied pages, newest first. Kept in
/// [SharedPreferences] as a JSON list so it works offline and in widget tests;
/// `smart_cloud_sync_kit` can mirror it to Supabase later without changing the
/// screens.
class ScanStore extends ChangeNotifier {
  ScanStore({SharedPreferences? prefs, List<ScanRecord>? seeded})
      : _prefs = prefs,
        _records = seeded ?? <ScanRecord>[] {
    if (seeded == null) _load();
  }

  static const String _key = 'ai_teacher_scans_v1';
  static const int _maxRecords = 200;

  final SharedPreferences? _prefs;
  final List<ScanRecord> _records;

  List<ScanRecord> get records => List<ScanRecord>.unmodifiable(_records);

  void _load() {
    final raw = _prefs?.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      _records
        ..clear()
        ..addAll(
          decoded.map(
              (dynamic e) => ScanRecord.fromJson(e as Map<String, dynamic>)),
        );
    } catch (_) {
      _records.clear();
    }
  }

  Future<void> _persist() async {
    final prefs = _prefs;
    if (prefs == null) return;
    final encoded = jsonEncode(
      _records.map((ScanRecord r) => r.toJson()).toList(growable: false),
    );
    await prefs.setString(_key, encoded);
  }

  Future<void> add(ScanRecord record) async {
    _records.insert(0, record);
    if (_records.length > _maxRecords) {
      _records.removeRange(_maxRecords, _records.length);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> remove(String id) async {
    _records.removeWhere((ScanRecord r) => r.id == id);
    notifyListeners();
    await _persist();
  }

  Future<void> clear() async {
    _records.clear();
    notifyListeners();
    await _persist();
  }
}
