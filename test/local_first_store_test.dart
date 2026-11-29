import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:ai_teacher/services/homework_store.dart';
import 'package:ai_teacher/services/local_study_database.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/study_memory_store.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'homework_test.dart' show authSession, mcqTask;
import 'saved_lessons_test.dart' show lesson;
import 'study_memory_test.dart' show memory;

class FailingDisk extends LocalStudyDatabase {
  @override
  Future<void> write(String key, String value) async =>
      throw StateError('Disk full');
}

SupabaseSessionService auth() => SupabaseSessionService(
    supabaseUrl: 'https://example.supabase.co', anonKey: 'public')
  ..adoptSession(authSession('student-a'));
void main() {
  test('a slow cloud never blocks save, subsequent edit or deletion', () async {
    final session = auth();
    final gate = Completer<http.Response>();
    final calls = <http.Request>[];
    final store = ScanStore(client: MockClient((r) {
      calls.add(r);
      return r.method == 'POST'
          ? gate.future
          : Future.value(http.Response('', 204));
    }))
      ..bindSession(session);
    addTearDown(store.dispose);
    addTearDown(session.dispose);
    await store.add(lesson(id: 'first')).timeout(const Duration(seconds: 1));
    final sync = store.sync();
    await Future<void>.delayed(Duration.zero);
    await store.add(lesson(id: 'second')).timeout(const Duration(seconds: 1));
    await store.remove('first').timeout(const Duration(seconds: 1));
    expect(store.records.single.id, 'second');
    expect(store.hasPending, isTrue);
    gate.complete(http.Response('', 204));
    await sync;
    expect(store.hasPending, isFalse);
    expect(calls.last.method, 'DELETE');
  });
  test(
      'real Hive restart retains offline records and durable delete tombstones',
      () async {
    final dir = await Directory.systemTemp.createTemp('deepa-hive-');
    Hive.init(dir.path);
    final session = auth();
    var box = await Hive.openBox<String>('offline_records');
    var store = ScanStore(
        database: LocalStudyDatabase.hive(box),
        client: MockClient((_) async => http.Response('', 503)))
      ..bindSession(session);
    await store.add(lesson(id: 'retained'));
    await store.sync();
    expect(store.error, isNotNull);
    store.dispose();
    await box.close();
    box = await Hive.openBox<String>('offline_records');
    store = ScanStore(
        database: LocalStudyDatabase.hive(box),
        client: MockClient((_) async => http.Response('', 503)))
      ..bindSession(session);
    expect(store.records.single.id, 'retained');
    expect(store.hasPending, isTrue);
    await store.remove('retained');
    await store.sync();
    store.dispose();
    await box.close();
    box = await Hive.openBox<String>('offline_records');
    final requests = <http.Request>[];
    store = ScanStore(
        database: LocalStudyDatabase.hive(box),
        client: MockClient((r) async {
          requests.add(r);
          return http.Response('', 204);
        }))
      ..bindSession(session);
    expect(store.records, isEmpty);
    expect(store.hasPending, isTrue);
    await store.sync();
    expect(store.hasPending, isFalse);
    expect(requests.last.method, 'DELETE');
    expect(
        requests.every((r) =>
            r.url.queryParameters['user_id'] == 'eq.student-a' ||
            jsonDecode(r.body)['user_id'] == 'student-a'),
        isTrue);
    store.dispose();
    session.dispose();
    await box.close();
    await dir.delete(recursive: true);
  });
  test(
      'legacy preference records and memory outbox migrate without cross-account import',
      () async {
    SharedPreferences.setMockInitialValues({
      'ai_teacher_scans_v1': jsonEncode([lesson(id: 'legacy-device').toJson()]),
      'ai_teacher_homework_v1': jsonEncode([mcqTask().toJson()]),
      'ai_teacher_memory_v1_student-a': jsonEncode([memory().toJson()]),
      'ai_teacher_memory_v1_student-a_pending': jsonEncode([memory().toJson()]),
    });
    final prefs = await SharedPreferences.getInstance();
    final db = LocalStudyDatabase(prefs: prefs);
    final session = auth();
    final scans = ScanStore(database: db);
    expect(scans.records.single.id, 'legacy-device');
    final homework = HomeworkStore(database: db);
    expect(homework.records.single.isMcq, isTrue);
    scans.bindSession(session);
    expect(scans.records, isEmpty);
    final memories = StudyMemoryStore(
        database: db, client: MockClient((_) async => http.Response('', 503)))
      ..bindSession(session);
    expect(memories.records.single.id, 'one');
    expect(memories.hasPending, isTrue);
    session.adoptSession(authSession('student-b'));
    expect(memories.records, isEmpty);
    expect(scans.records, isEmpty);
    session.adoptSession(authSession('student-a'));
    expect(memories.records.single.id, 'one');
    scans.dispose();
    homework.dispose();
    memories.dispose();
    session.dispose();
  });
  test('failed local commits do not claim success or enqueue cloud writes',
      () async {
    final requests = <http.Request>[];
    final session = auth();
    final store = ScanStore(
        database: FailingDisk(),
        client: MockClient((r) async {
          requests.add(r);
          return http.Response('', 204);
        }))
      ..bindSession(session);
    await expectLater(store.add(lesson()), throwsStateError);
    expect(store.records, isEmpty);
    expect(store.hasPending, isFalse);
    expect(requests, isEmpty);
    store.dispose();
    session.dispose();
  });
  test('an old download cannot overwrite a newer local save', () async {
    final session = auth();
    final gate = Completer<http.Response>();
    final store = ScanStore(
        client: MockClient((r) => r.method == 'GET'
            ? gate.future
            : Future.value(http.Response('', 204))))
      ..bindSession(session);
    final pull = store.refresh();
    await Future<void>.delayed(Duration.zero);
    await store.add(lesson(id: 'newer'));
    await store.sync();
    gate.complete(http.Response('[]', 200));
    await pull;
    expect(store.records.single.id, 'newer');
    store.dispose();
    session.dispose();
  });
  test('delete-all then new save sync in order without resurrecting old rows',
      () async {
    final session = auth();
    var fail = true;
    final calls = <http.Request>[];
    final store = HomeworkStore(client: MockClient((r) async {
      calls.add(r);
      return http.Response('', fail ? 503 : 204);
    }))
      ..bindSession(session);
    await store.add(mcqTask());
    await store.sync();
    await store.clearAll();
    await store.add(mcqTask());
    fail = false;
    await store.sync();
    expect(store.hasPending, isFalse);
    final last = calls.sublist(calls.indexWhere((r) => r.method == 'DELETE'));
    expect(last.first.method, 'DELETE');
    expect(last.last.method, 'POST');
    expect(store.records.length, 1);
    store.dispose();
    session.dispose();
  });
}
