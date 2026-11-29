import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/study_memory.dart';
import 'supabase_session.dart';

/// Automatic study records, never injected into ordinary lesson chat.
/// Account-scoped local outbox retries on refresh, without more AI calls.
class StudyMemoryStore extends ChangeNotifier {
  StudyMemoryStore(
      {SharedPreferences? prefs,
      List<StudyMemory>? seeded,
      http.Client? client})
      : _prefs = prefs,
        _records = List<StudyMemory>.of(seeded ?? <StudyMemory>[]),
        _client = client ?? http.Client() {
    if (seeded == null) _loadLocal();
  }
  static const String _key = 'ai_teacher_memory_v1';
  final SharedPreferences? _prefs;
  final List<StudyMemory> _records;
  final http.Client _client;
  final Map<String, StudyMemory> _pending = {};
  Future<void> _tail = Future<void>.value();
  bool get hasPending => _pending.isNotEmpty;
  String get _cacheKey => isCloud ? '${_key}_${_owner ?? 'signed_out'}' : _key;
  String get _pendingKey => '${_cacheKey}_pending';

  /// Serialise automatic writes and discard delayed writes after an account switch.
  Future<void> capture(StudyMemory record) {
    final generation = _generation;
    final next = _tail.then((_) async {
      if (_disposed || generation != _generation) return;
      await add(record);
    });
    _tail = next.catchError((Object _) {
      error = 'sync_failed';
      _notify();
    });
    return _tail;
  }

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
  bool get isCloud => _session?.isConfigured ?? false;
  List<StudyMemory> get records => List<StudyMemory>.unmodifiable(_records);

  void bindSession(SupabaseSessionService? session) {
    if (session == _session) return;
    _session?.removeListener(_accountChanged);
    _session = session;
    if (!isCloud) return;
    _owner = session?.userId;
    _records.clear();
    _pending.clear();
    _loadLocal();
    _generation++;
    _session?.addListener(_accountChanged);
  }

  void _accountChanged() {
    if (_owner == _session?.userId) return;
    _owner = _session?.userId;
    _generation++;
    _reload = true;
    _records.clear();
    _pending.clear();
    _loadLocal();
    error = null;
    _notify();
  }

  void _loadLocal() {
    final raw = _prefs?.getString(_cacheKey);
    if (isCloud && _owner == null) return;
    final pending = _prefs?.getString(_pendingKey);
    if (pending != null) {
      try {
        for (final row in jsonDecode(pending) as List) {
          final r = StudyMemory.fromJson(Map<String, dynamic>.from(row as Map));
          _pending[r.id] = r;
        }
      } catch (_) {
        error = 'cache_failed';
      }
    }
    if (raw == null || raw.isEmpty) return;
    try {
      _records.addAll((jsonDecode(raw) as List).map((dynamic row) =>
          StudyMemory.fromJson(Map<String, dynamic>.from(row as Map))));
    } catch (_) {
      _records.clear();
    }
  }

  Future<void> _persistLocal() async {
    if (isCloud && _owner == null) return;
    await _prefs?.setString(
        _cacheKey, jsonEncode(_records.map((r) => r.toJson()).toList()));
    await _prefs?.setString(_pendingKey,
        jsonEncode(_pending.values.map((r) => r.toJson()).toList()));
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

  Future<void> refresh() {
    final generation = _generation;
    final next = _tail.then((_) async {
      if (!_disposed && generation == _generation) await _refresh();
    });
    _tail = next.catchError((Object _) {
      error = 'sync_failed';
      _notify();
    });
    return _tail;
  }

  Future<void> _refresh() async {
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
      for (final record in _pending.values.toList()) {
        await _request('POST', 'study_memories?on_conflict=id',
            body: {...record.toJson(), 'user_id': owner});
        if (generation != _generation || owner != _session?.userId) return;
        _pending.remove(record.id);
      }
      final loaded = <StudyMemory>[];
      for (int offset = 0;; offset += 200) {
        final response = await _request('GET',
            'study_memories?user_id=eq.$owner&select=*&order=created_at.desc,id.desc&limit=200&offset=$offset');
        if (generation != _generation || owner != _session?.userId) return;
        final rows = jsonDecode(response.body) as List;
        loaded.addAll(rows.map((dynamic r) =>
            StudyMemory.fromJson(Map<String, dynamic>.from(r as Map))));
        if (rows.length < 200) break;
      }
      _records
        ..clear()
        ..addAll(loaded);
      await _persistLocal();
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

  Future<void> add(StudyMemory record) async {
    if (busy) throw StateError('Please wait for sync');
    final generation = _generation;
    final owner = _session?.userId;
    if (isCloud && owner == null) {
      error = 'sign_in_required';
      _notify();
      return;
    }
    // Persist before network IO. Never upload a device-only record to a new account.
    _records.removeWhere((r) => r.id == record.id);
    _records.insert(0, record);
    if (isCloud) _pending[record.id] = record;
    await _persistLocal();
    busy = true;
    _notify();
    try {
      if (isCloud) {
        if (!await _session!.ensureSession() ||
            owner != _session?.userId ||
            generation != _generation) {
          return;
        }
        await _request('POST', 'study_memories?on_conflict=id',
            body: {...record.toJson(), 'user_id': owner});
        if (owner != _session?.userId || generation != _generation) return;
        _pending.remove(record.id);
        await _persistLocal();
      }
      error = null;
    } catch (_) {
      if (generation == _generation) error = 'sync_failed';
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> remove(String id) => _mutate(() => _remove(id));
  Future<void> _remove(String id) async {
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
            'study_memories?id=eq.${Uri.encodeQueryComponent(id)}&user_id=eq.$owner');
        if (owner != _session?.userId) throw StateError('Account changed');
      }
      _pending.remove(id);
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

  /// Explicit, owner-filtered deletion; never called on sign-out.
  Future<void> _mutate(Future<void> Function() action) {
    final generation = _generation;
    final next = _tail.then((_) async {
      if (generation != _generation || _disposed) {
        throw StateError('Account changed');
      }
      await action();
    });
    _tail = next.catchError((Object _) {
      error = 'sync_failed';
      _notify();
    });
    return next;
  }

  Future<void> clearAll() => _mutate(_clearAll);
  Future<void> _clearAll() async {
    if (busy) throw StateError('Please wait for sync');
    final owner = _session?.userId;
    final generation = _generation;
    if (isCloud) {
      if (owner == null ||
          !await _session!.ensureSession() ||
          owner != _session?.userId) {
        throw StateError('Sign-in required');
      }
      await _request('DELETE', 'study_memories?user_id=eq.$owner');
      if (generation != _generation || owner != _session?.userId) {
        throw StateError('Account changed');
      }
    }
    _records.clear();
    _pending.clear();
    error = null;
    await _persistLocal();
    _notify();
  }

  /// Local relevance selection bounds AI context cost, not stored history.
  /// Records remain inspectable in the notebook even when not selected.
  String contextFor(String query, {String subject = '', int budget = 16000}) {
    final terms = query
        .toLowerCase()
        .split(RegExp(r'[\s.,!?।]+'))
        .where((s) => s.length > 2)
        .toSet();
    int score(StudyMemory r) {
      final text = '${r.subject} ${r.title} ${r.content}'.toLowerCase();
      return terms.where(text.contains).length +
          (subject.isNotEmpty && r.subject == subject ? 4 : 0);
    }

    final lower = query.toLowerCase();
    final indiaNow =
        DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final explicitDate =
        RegExp(r'\b\d{4}-\d{2}-\d{2}\b').firstMatch(query)?.group(0);
    final relativeDay = lower.contains('yesterday') || lower.contains('গতকাল')
        ? indiaNow.subtract(const Duration(days: 1))
        : lower.contains('today') || lower.contains('আজকে')
            ? indiaNow
            : null;
    final day = explicitDate ?? relativeDay?.toIso8601String().substring(0, 10);
    final ranked = records.where((r) {
      if (subject.isNotEmpty && r.subject != subject) return false;
      if (day == null) return true;
      final date = DateTime.tryParse(r.createdAtIso)
          ?.toUtc()
          .add(const Duration(hours: 5, minutes: 30))
          .toIso8601String()
          .substring(0, 10);
      return date == day;
    }).toList()
      ..sort((a, b) {
        final rank = score(b).compareTo(score(a));
        return rank == 0 ? b.createdAtIso.compareTo(a.createdAtIso) : rank;
      });
    final parts = <String>[];
    int size = 0;
    for (final r in ranked) {
      if (parts.length == 12 || size >= budget) break;
      final text = r.evidence;
      final available = budget - size;
      parts.add(text.length > available
          ? '${text.substring(0, available)} [excerpt truncated]'
          : text);
      size += parts.last.length;
    }
    final result = parts.join('\n\n');
    return result.length > budget ? result.substring(0, budget) : result;
  }

  @override
  void dispose() {
    _disposed = true;
    _session?.removeListener(_accountChanged);
    _client.close();
    super.dispose();
  }
}
