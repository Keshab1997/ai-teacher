import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/homework_task.dart';
import 'supabase_session.dart';

/// Explicitly accepted homework, separate from saved chat history. Cloud builds are account-scoped; legacy local
/// notes are never silently uploaded or attributed to a newly signed-in user.
class HomeworkStore extends ChangeNotifier {
  HomeworkStore(
      {SharedPreferences? prefs,
      List<HomeworkTask>? seeded,
      http.Client? client})
      : _prefs = prefs,
        _records = List<HomeworkTask>.of(seeded ?? <HomeworkTask>[]),
        _client = client ?? http.Client() {
    if (seeded == null) _loadLocal();
  }
  static const String _key = 'ai_teacher_homework_v1';
  final SharedPreferences? _prefs;
  final List<HomeworkTask> _records;
  final http.Client _client;
  SupabaseSessionService? _session;
  String? _owner;
  int _generation = 0;
  bool busy = false;
  bool _reload = false;
  bool _disposed = false;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  String? error;
  Future<void> Function(HomeworkTask)? onRecorded;
  bool get isCloud => _session?.isConfigured ?? false;
  List<HomeworkTask> get records => List<HomeworkTask>.unmodifiable(_records);

  void bindSession(SupabaseSessionService? session) {
    if (session == _session) return;
    _session?.removeListener(_accountChanged);
    _session = session;
    if (!isCloud) return;
    _owner = session?.userId;
    _records.clear();
    _generation++;
    _session?.addListener(_accountChanged);
  }

  void _accountChanged() {
    if (_owner == _session?.userId) return;
    _owner = _session?.userId;
    _generation++;
    _reload = true;
    _records.clear();
    error = null;
    _notify();
  }

  void _loadLocal() {
    final raw = _prefs?.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      _records.addAll((jsonDecode(raw) as List).map((dynamic row) =>
          HomeworkTask.fromJson(Map<String, dynamic>.from(row as Map))));
    } catch (_) {
      _records.clear();
    }
  }

  Future<void> _persistLocal() async {
    if (isCloud) return;
    await _prefs?.setString(
        _key, jsonEncode(_records.map((r) => r.toJson()).toList()));
  }

  Future<http.Response> _request(String method, String path,
      {Object? body}) async {
    final session = _session!;
    final response = await _client
        .send(http.Request(
            method, Uri.parse('${session.supabaseUrl}/rest/v1/$path'))
          ..headers.addAll(<String, String>{
            'apikey': session.anonKey,
            'Authorization': 'Bearer ${session.accessToken}',
            'Content-Type': 'application/json',
            'Prefer': 'resolution=merge-duplicates,return=minimal'
          })
          ..body = body == null ? '' : jsonEncode(body))
        .timeout(const Duration(seconds: 20));
    final result = await http.Response.fromStream(response);
    if (result.statusCode < 200 || result.statusCode >= 300) {
      throw StateError('Cloud request failed');
    }
    return result;
  }

  Future<void> refresh() async {
    if (_disposed || !isCloud || busy) return;
    busy = true;
    error = null;
    _notify();
    try {
      if (!await _session!.ensureSession()) {
        throw StateError('Sign-in required');
      }
      _accountChanged();
      final owner = _session!.userId!;
      final generation = _generation;
      final loaded = <HomeworkTask>[];
      for (int offset = 0;; offset += 200) {
        final response = await _request('GET',
            'homework_tasks?user_id=eq.$owner&select=*&order=created_at.desc,id.desc&limit=200&offset=$offset');
        if (generation != _generation || owner != _session?.userId) return;
        final rows = jsonDecode(response.body) as List;
        loaded.addAll(rows.map((dynamic r) =>
            HomeworkTask.fromJson(Map<String, dynamic>.from(r as Map))));
        if (rows.length < 200) break;
      }
      _records
        ..clear()
        ..addAll(loaded);
    } catch (_) {
      error = 'sync_failed';
    } finally {
      busy = false;
      _notify();
      if (_reload) {
        _reload = false;
        scheduleMicrotask(refresh);
      }
    }
  }

  Future<void> add(HomeworkTask record) async {
    if (busy) throw StateError('Please wait for sync');
    busy = true;
    _notify();
    try {
      if (isCloud) {
        final before = _session?.userId;
        if (!await _session!.ensureSession()) {
          throw StateError('Sign-in required');
        }
        if (before != null && before != _session?.userId) {
          throw StateError('Account changed');
        }
        _accountChanged();
        final owner = _session!.userId!;
        await _request('POST', 'homework_tasks?on_conflict=id',
            body: <String, dynamic>{...record.toJson(), 'user_id': owner});
        if (owner != _session?.userId) throw StateError('Account changed');
      }
      _records.removeWhere((r) => r.id == record.id);
      _records.insert(0, record);
      final recordedGeneration = _generation;
      _notify();
      await _persistLocal();
      final observer = onRecorded;
      if (observer != null && recordedGeneration == _generation) {
        unawaited(observer(record));
      }
    } finally {
      busy = false;
      _notify();
      if (_reload) {
        _reload = false;
        scheduleMicrotask(refresh);
      }
    }
  }

  Future<void> remove(String id) async {
    if (busy) throw StateError('Please wait for sync');
    busy = true;
    _notify();
    try {
      if (isCloud) {
        final owner = _session?.userId;
        if (owner == null ||
            !await _session!.ensureSession() ||
            owner != _session?.userId) {
          throw StateError('Account changed');
        }
        await _request('DELETE',
            'homework_tasks?id=eq.${Uri.encodeQueryComponent(id)}&user_id=eq.$owner');
        if (owner != _session?.userId) throw StateError('Account changed');
      }
      _records.removeWhere((r) => r.id == id);
      _notify();
      await _persistLocal();
    } finally {
      busy = false;
      _notify();
      if (_reload) {
        _reload = false;
        scheduleMicrotask(refresh);
      }
    }
  }

  /// Device-only reset. Cloud deletion is always a separate explicit action.
  Future<void> clear() async {
    _records.clear();
    _notify();
    await _persistLocal();
  }

  @override
  void dispose() {
    _disposed = true;
    _session?.removeListener(_accountChanged);
    _client.close();
    super.dispose();
  }
}
