import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'local_study_database.dart';
import 'supabase_session.dart';

/// Local commit first; a durable, owner-scoped outbox syncs independently.
/// Only explicit add/remove/clearAll enqueue writes. A refresh never re-uploads
/// cached rows, so cloud deletions do not resurrect on another device.
class LocalFirstStore<T> extends ChangeNotifier {
  LocalFirstStore(
      {required this.table,
      required this.legacyKey,
      required this.decode,
      required this.encode,
      this.legacyAccountCache = false,
      SharedPreferences? prefs,
      LocalStudyDatabase? database,
      List<T>? seeded,
      http.Client? client})
      : _db = database ?? LocalStudyDatabase(prefs: prefs),
        _client = client ?? http.Client() {
    if (seeded != null) {
      _records.addAll(seeded);
    } else {
      _load();
    }
  }
  final String table, legacyKey;
  final bool legacyAccountCache;
  final T Function(Map<String, dynamic>) decode;
  final Map<String, dynamic> Function(T) encode;
  final LocalStudyDatabase _db;
  final http.Client _client;
  final List<T> _records = [];
  final List<Map<String, dynamic>> _pending = [];
  SupabaseSessionService? _session;
  String? _owner;
  int _generation = 0, _revision = 0, _next = 0;
  Future<void> _writes = Future<void>.value();
  Future<void>? _flight;
  int? _flightGeneration;
  Timer? _retry;
  bool _disposed = false, _accountPaused = false;
  bool busy = false;
  String? error;
  String? get ownerIdentity => _owner;
  Future<void> get localReady => _writes;
  void reportLocalFailure() {
    error = 'local_save_failed';
    _notify();
  }

  bool get isCloud => _session?.isConfigured ?? false;
  bool get hasPending => _pending.isNotEmpty;
  int get pendingCount => _pending.length;
  List<T> get records => List<T>.unmodifiable(_records);
  String get _scope => isCloud ? 'account:${_owner ?? 'signed_out'}' : 'device';
  String get _key => 'local_first_v1:$table:$_scope';
  String _id(T r) => encode(r)['id'] as String;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Freeze local edits/downloads and invalidate every late completion before
  /// account deletion or device-only purge. Already sent HTTP uses its old JWT.
  Future<void> pauseAccount(String owner) async {
    if (_owner != owner) throw StateError('Account changed');
    _accountPaused = true;
    _generation++;
    _revision++;
    _retry?.cancel();
    await _writes;
  }

  Future<void> purgeAccount(String owner) async {
    if (_owner == owner && !_accountPaused) {
      throw StateError('Account cleanup not paused');
    }
    await _writes;
    await _db.removeKeys([
      'local_first_v1:$table:account:$owner',
      '${legacyKey}_$owner',
      '${legacyKey}_${owner}_pending',
    ]);
    if (_owner == owner) {
      _records.clear();
      _pending.clear();
      _next = 0;
      error = null;
      _notify();
    }
  }

  void resumeAccount(String owner) {
    if (_owner != owner) return;
    _accountPaused = false;
    _notify();
  }

  void bindSession(SupabaseSessionService? session) {
    if (_session == session) return;
    _session?.removeListener(_accountChanged);
    final wasCloud = isCloud;
    _session = session;
    _owner = session?.userId;
    if (isCloud || wasCloud) {
      _generation++;
      _records.clear();
      _pending.clear();
      _load();
    }
    _session?.addListener(_accountChanged);
  }

  void _accountChanged() {
    if (_owner == _session?.userId) return;
    _owner = _session?.userId;
    _accountPaused = false;
    _generation++;
    _revision++;
    _retry?.cancel();
    _records.clear();
    _pending.clear();
    error = null;
    _load();
    _notify();
    if (_owner != null) unawaited(refresh());
  }

  void _load() {
    _next = 0;
    if (isCloud && _owner == null) return;
    try {
      final raw = _db.read(_key);
      if (raw != null) {
        final row = jsonDecode(raw) as Map;
        _records.addAll((row['records'] as List)
            .map((r) => decode(Map<String, dynamic>.from(r as Map))));
        _pending.addAll((row['outbox'] as List)
            .map((r) => Map<String, dynamic>.from(r as Map)));
        _next = row['next'] as int? ?? 0;
      } else {
        final legacy = isCloud
            ? (legacyAccountCache ? '${legacyKey}_$_owner' : null)
            : legacyKey;
        final old = legacy == null ? null : _db.read(legacy);
        if (old != null) {
          _records.addAll((jsonDecode(old) as List)
              .map((r) => decode(Map<String, dynamic>.from(r as Map))));
        }
        // Earlier memory outboxes were a separate preference key.
        final pending = legacy == null || !isCloud || !legacyAccountCache
            ? null
            : _db.read('${legacy}_pending');
        if (pending != null) {
          for (final row in jsonDecode(pending) as List) {
            final value = Map<String, dynamic>.from(row as Map);
            _pending.add(
                {'seq': ++_next, 'op': 'put', 'id': value['id'], 'row': value});
          }
        }
        // One-time copy on first read; discard legacy copies only after persistence.
        if (_records.isNotEmpty || _pending.isNotEmpty) {
          final key = _key;
          final value = _envelope(_records, _pending);
          final oldKeys = <String>[
            if (legacy != null) legacy,
            if (legacy != null && legacyAccountCache) '${legacy}_pending'
          ];
          _writes = _writes
              .then((_) => _db.migrate(key, value, oldKeys))
              .catchError((Object _) {
            error = 'local_save_failed';
            _notify();
          });
        }
      }
    } catch (_) {
      _records.clear();
      _pending.clear();
      error = 'cache_failed';
    }
  }

  String _envelope(List<T> rows, List<Map<String, dynamic>> pending) =>
      jsonEncode({
        'records': rows.map(encode).toList(),
        'outbox': pending,
        'next': _next
      });

  /// Serialise disk writes, but never hold a local write behind network IO.
  Future<void> _change(
      void Function(List<T>, List<Map<String, dynamic>>) change,
      {int? expectedRevision}) {
    final epoch = _generation;
    final key = _key;
    final result = _writes.then((_) async {
      if (_disposed || _accountPaused || epoch != _generation) {
        throw StateError('Account changed');
      }
      if (expectedRevision != null && expectedRevision != _revision) return;
      final rows = List<T>.of(_records);
      final pending =
          _pending.map((r) => Map<String, dynamic>.from(r)).toList();
      change(rows, pending);
      await _db.write(key, _envelope(rows, pending));
      if (_disposed || _accountPaused || epoch != _generation) {
        throw StateError('Account changed');
      }
      _records
        ..clear()
        ..addAll(rows);
      _pending
        ..clear()
        ..addAll(pending);
      _revision++;
      _notify();
    });
    _writes = result.catchError((Object _) {});
    return result;
  }

  void _requireOwner() {
    if (_accountPaused) throw StateError('Account cleanup in progress');
    if (isCloud && (_owner == null || _owner != _session?.userId)) {
      throw StateError('Sign-in required');
    }
  }

  Future<void> add(T record) async {
    _requireOwner();
    final owner = _owner;
    await _change((rows, pending) {
      rows.removeWhere((r) => _id(r) == _id(record));
      rows.insert(0, record);
      if (isCloud) {
        pending.add({
          'seq': ++_next,
          'op': 'put',
          'id': _id(record),
          'row': encode(record)
        });
      }
    });
    if (owner == _owner) unawaited(sync());
  }

  Future<void> remove(String id) async {
    _requireOwner();
    await _change((rows, pending) {
      rows.removeWhere((r) => _id(r) == id);
      if (isCloud) pending.add({'seq': ++_next, 'op': 'delete', 'id': id});
    });
    unawaited(sync());
  }

  Future<void> clearAll() async {
    _requireOwner();
    await _change((rows, pending) {
      rows.clear();
      pending.clear();
      if (isCloud) pending.add({'seq': ++_next, 'op': 'clear'});
    });
    unawaited(sync());
  }

  /// Legacy device-only reset, not a cloud deletion.
  Future<void> clear() => _change((rows, pending) {
        rows.clear();
        pending.clear();
      });

  /// Deep-copied snapshot of the current scope's records, safe for encrypted
  /// backup export. Never includes outbox internals, JWTs, or another
  /// owner's envelope — only the active `_records` of this store.
  Future<List<Map<String, dynamic>>> exportRecords() async {
    await localReady;
    return _records
        .map((r) => jsonDecode(jsonEncode(encode(r))) as Map<String, dynamic>)
        .toList();
  }

  /// Merges backup records into the current scope only. Every item is decoded
  /// (and thereby validated) before any mutation, so one corrupt entry fails
  /// the whole import atomically and leaves storage untouched.
  Future<int> importRecords(Iterable<Map<String, dynamic>> rawItems) async {
    if (_accountPaused) throw StateError('Account cleanup in progress');
    if (isCloud && _owner == null) {
      throw StateError('Sign-in required');
    }
    final imported = <T>[];
    for (final raw in rawItems) {
      final record = decode(Map<String, dynamic>.from(raw));
      if (_id(record).isEmpty) {
        throw FormatException('Backup record is missing an id.');
      }
      imported.add(record);
    }
    await _change((rows, pending) {
      for (final record in imported) {
        final id = _id(record);
        rows.removeWhere((r) => _id(r) == id);
        rows.insert(0, record);
        if (isCloud) {
          pending.add({
            'seq': ++_next,
            'op': 'put',
            'id': id,
            'row': encode(record)
          });
        }
      }
    });
    if (isCloud) unawaited(sync());
    return imported.length;
  }

  Future<http.Response> _request(String method, String path,
      {Object? body}) async {
    final s = _session!;
    final request =
        http.Request(method, Uri.parse('${s.supabaseUrl}/rest/v1/$path'))
          ..headers.addAll({
            'apikey': s.anonKey,
            'Authorization': 'Bearer ${s.accessToken}',
            'Content-Type': 'application/json',
            'Prefer': 'resolution=merge-duplicates,return=minimal'
          })
          ..body = body == null ? '' : jsonEncode(body);
    final response = await http.Response.fromStream(await _client.send(request))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Cloud sync failed');
    }
    return response;
  }

  Future<void> sync() {
    if (_disposed || _accountPaused || !isCloud || _owner == null) {
      return Future<void>.value();
    }
    final active = _flight;
    if (active != null) {
      if (_flightGeneration == _generation) return active;
      return active.then((_) => sync());
    }
    final epoch = _generation;
    _flightGeneration = epoch;
    final future = _runSync(epoch);
    _flight = future;
    return future.whenComplete(() {
      if (identical(_flight, future)) {
        _flight = null;
        if (!_disposed && hasPending && error == null) unawaited(sync());
      }
    });
  }

  Future<void> _runSync(int epoch) async {
    busy = true;
    _notify();
    final owner = _owner;
    try {
      await _writes;
      if (!await _session!.ensureSession()) {
        throw StateError('Sign-in required');
      }
      if (epoch != _generation || owner != _session?.userId) return;
      while (_pending.isNotEmpty) {
        if (_accountPaused ||
            epoch != _generation ||
            owner != _session?.userId) {
          return;
        }
        final op = Map<String, dynamic>.from(_pending.first);
        final id = Uri.encodeQueryComponent('${op['id']}');
        if (op['op'] == 'put') {
          await _request('POST', '$table?on_conflict=id', body: {
            ...Map<String, dynamic>.from(op['row'] as Map),
            'user_id': owner
          });
        } else {
          await _request('DELETE',
              '$table?user_id=eq.$owner${op['op'] == 'delete' ? '&id=eq.$id' : ''}');
        }
        if (epoch != _generation || owner != _session?.userId || _disposed) {
          return;
        }
        await _change((rows, pending) =>
            pending.removeWhere((r) => r['seq'] == op['seq']));
      }
      if (epoch == _generation) {
        error = null;
        _retry?.cancel();
      }
    } catch (_) {
      if (epoch == _generation && !_disposed) {
        error = 'sync_failed';
        _retry?.cancel();
        if (hasPending) {
          _retry = Timer(const Duration(seconds: 45), () => unawaited(sync()));
        }
      }
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> refresh() async {
    await _writes;
    if (_disposed || _accountPaused || !isCloud || _owner == null) return;
    final epoch = _generation;
    final owner = _owner;
    await sync();
    if (_disposed || epoch != _generation || hasPending) return;
    final version = _revision;
    busy = true;
    _notify();
    try {
      final loaded = <T>[];
      for (int offset = 0;; offset += 200) {
        if (epoch != _generation || owner != _session?.userId) return;
        final response = await _request('GET',
            '$table?user_id=eq.$owner&select=*&order=created_at.desc,id.desc&limit=200&offset=$offset');
        if (epoch != _generation || owner != _session?.userId) return;
        final list = jsonDecode(response.body) as List;
        loaded.addAll(
            list.map((r) => decode(Map<String, dynamic>.from(r as Map))));
        if (list.length < 200) break;
      }
      // A local edit during download wins; a later refresh can retry the pull.
      await _change((rows, pending) {
        rows
          ..clear()
          ..addAll(loaded);
      }, expectedRevision: version);
      if (epoch == _generation) error = null;
    } catch (_) {
      if (epoch == _generation) error = 'sync_failed';
    } finally {
      busy = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _session?.removeListener(_accountChanged);
    _client.close();
    super.dispose();
  }
}
