import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:ai_teacher/services/local_study_database.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'saved_lessons_test.dart' show lesson;
import 'homework_test.dart' show authSession;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<SupabaseSessionService> session(
          Future<http.Response> Function(http.Request) fn) async =>
      SupabaseSessionService(
          prefs: await SharedPreferences.getInstance(),
          supabaseUrl: 'https://test.supabase.co',
          anonKey: 'public',
          client: MockClient(fn))
        ..adoptSession(authSession('student-a'));
  test(
      'successful deletion freezes auth, purges only owner and removes credentials',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final db = LocalStudyDatabase(prefs: prefs);
    final request = Completer<http.Response>();
    final sent = Completer<void>();
    final s = await session((r) {
      expect(r.url.path, '/rest/v1/rpc/delete_own_account');
      expect(r.body, '{}');
      expect(r.headers['Authorization'], 'Bearer test-token');
      sent.complete();
      return request.future;
    });
    final store = ScanStore(
        database: db, client: MockClient((_) async => http.Response('', 503)))
      ..bindSession(s);
    await store.add(lesson(id: 'a'));
    await db.write('local_first_v1:study_pages:account:student-b', 'other');
    await db.write('local_first_v1:study_pages:device', 'device');
    await db.write('ai_teacher_scans_v1_student-a', 'legacy');
    final closing = s.closeAccount(
        expectedOwner: 'student-a',
        deleteCloud: true,
        pause: () => store.pauseAccount('student-a'),
        purge: () => store.purgeAccount('student-a'),
        resume: () => store.resumeAccount('student-a'));
    await sent.future;
    expect(s.closingAccount, isTrue);
    expect(await s.ensureSession(), isFalse);
    await expectLater(store.add(lesson(id: 'late')), throwsStateError);
    request.complete(http.Response('', 204));
    await closing;
    expect(s.userId, isNull);
    expect(store.records, isEmpty);
    expect(store.hasPending, isFalse);
    expect(db.read('local_first_v1:study_pages:account:student-a'), isNull);
    expect(db.read('ai_teacher_scans_v1_student-a'), isNull);
    expect(db.read('local_first_v1:study_pages:account:student-b'), 'other');
    expect(db.read('local_first_v1:study_pages:device'), 'device');
    expect(prefs.getString('ai_teacher_supabase_session_v1'), isNull);
    expect(s.pendingCleanupOwner, isNull);
    store.dispose();
    s.dispose();
  });
  test('late cloud download cannot restore a purged owner envelope', () async {
    final db = LocalStudyDatabase();
    final s = await session((_) async => http.Response('', 204));
    final response = Completer<http.Response>(), sent = Completer<void>();
    final store = ScanStore(
        database: db,
        client: MockClient((r) {
          sent.complete();
          return response.future;
        }))
      ..bindSession(s);
    final download = store.refresh();
    await sent.future;
    await s.closeAccount(
        expectedOwner: 'student-a',
        deleteCloud: true,
        pause: () => store.pauseAccount('student-a'),
        purge: () => store.purgeAccount('student-a'),
        resume: () => store.resumeAccount('student-a'));
    response.complete(
        http.Response(jsonEncode([lesson(id: 'late').toJson()]), 200));
    await download;
    expect(store.records, isEmpty);
    expect(db.read('local_first_v1:study_pages:account:student-a'), isNull);
    store.dispose();
    s.dispose();
  });
  test('recovering an old owner purge never alters current owner records',
      () async {
    final db = LocalStudyDatabase();
    final s = await session((_) async => http.Response('', 204));
    final store = ScanStore(
        database: db, client: MockClient((_) async => http.Response('', 503)))
      ..bindSession(s);
    await store.add(lesson(id: 'current'));
    await db.write('local_first_v1:study_pages:account:student-b', 'old-owner');
    await store.purgeAccount('student-b');
    expect(store.records.single.id, 'current');
    expect(store.hasPending, isTrue);
    expect(db.read('local_first_v1:study_pages:account:student-b'), isNull);
    store.dispose();
    s.dispose();
  });
  test(
      'Hive purge survives reopening, including legacy preferences, without removing another account',
      () async {
    final dir = await Directory.systemTemp.createTemp('account-purge-');
    Hive.init(dir.path);
    final prefs = await SharedPreferences.getInstance();
    final box = await Hive.openBox<String>('purge');
    final db = LocalStudyDatabase.hive(box, legacyPrefs: prefs);
    const a = 'local_first_v1:study_pages:account:student-a',
        b = 'local_first_v1:study_pages:account:student-b';
    await db.write(a, 'sensitive');
    await db.write(b, 'preserve');
    await prefs.setString(a, 'legacy-copy');
    await db.removeKeys([a]);
    await box.close();
    final reopened = await Hive.openBox<String>('purge');
    expect(reopened.get(a), isNull);
    expect(prefs.getString(a), isNull);
    expect(reopened.get(b), 'preserve');
    await reopened.close();
    await dir.delete(recursive: true);
  });
  test('device-only purge remains available with an expired offline session',
      () async {
    final s = await session((r) async {
      expect(r.url.path, '/auth/v1/logout');
      return http.Response('', 204);
    });
    s.adoptSession(SupabaseSession(
        accessToken: 'expired',
        refreshToken: 'refresh',
        expiresAt: DateTime(2020),
        userId: 'student-a'));
    var purged = false;
    await s.closeAccount(
        expectedOwner: 'student-a',
        deleteCloud: false,
        pause: () async {},
        purge: () async {
          purged = true;
        },
        resume: () {});
    expect(purged, isTrue);
    expect(s.userId, isNull);
    s.dispose();
  });
  test('server failure does not falsely purge or sign out', () async {
    final s = await session((_) async => http.Response('', 500));
    var purged = false, resumed = false;
    await expectLater(
        s.closeAccount(
            expectedOwner: 'student-a',
            deleteCloud: true,
            pause: () async {},
            purge: () async {
              purged = true;
            },
            resume: () {
              resumed = true;
            }),
        throwsStateError);
    expect(purged, isFalse);
    expect(resumed, isTrue);
    expect(s.userId, 'student-a');
    expect(s.pendingCleanupOwner, isNull);
    s.dispose();
  });
  test('local-only purge signs out without deleting cloud', () async {
    final calls = <String>[];
    final s = await session((r) async {
      calls.add(r.url.path);
      return http.Response('', 204);
    });
    var purged = false;
    await s.closeAccount(
        expectedOwner: 'student-a',
        deleteCloud: false,
        pause: () async {},
        purge: () async {
          purged = true;
        },
        resume: () {});
    expect(purged, isTrue);
    expect(s.userId, isNull);
    expect(calls, isNot(contains('/rest/v1/rpc/delete_own_account')));
    s.dispose();
  });
  test(
      'cleanup failure persists retry marker and blocks new anonymous creation',
      () async {
    final s = await session((_) async => http.Response('', 204));
    await expectLater(
        s.closeAccount(
            expectedOwner: 'student-a',
            deleteCloud: true,
            pause: () async {},
            purge: () async {
              throw StateError('disk full');
            },
            resume: () {}),
        throwsStateError);
    expect(s.userId, isNull);
    expect(s.pendingCleanupOwner, 'student-a');
    expect(await s.ensureSession(), isFalse);
    expect(await s.signInAnonymously(), isFalse);
    var retried = false;
    await s.finishPendingCleanup((owner) async {
      expect(owner, 'student-a');
      retried = true;
    });
    expect(retried, isTrue);
    expect(s.pendingCleanupOwner, isNull);
    s.dispose();
  });
  test('wrong expected account cannot dispatch deletion', () async {
    var calls = 0;
    final s = await session((_) async {
      calls++;
      return http.Response('', 204);
    });
    await expectLater(
        s.closeAccount(
            expectedOwner: 'student-b',
            deleteCloud: true,
            pause: () async {},
            purge: () async {},
            resume: () {}),
        throwsStateError);
    expect(calls, 0);
    s.dispose();
  });
  test(
      'late refresh cannot restore signed-out credentials or create anonymous user',
      () async {
    final response = Completer<http.Response>();
    final sent = Completer<void>();
    var calls = 0;
    final s = await session((r) {
      calls++;
      if (r.url.path.endsWith('/logout')) {
        return Future.value(http.Response('', 204));
      }
      sent.complete();
      return response.future;
    });
    s.adoptSession(SupabaseSession(
        accessToken: 'expired',
        refreshToken: 'refresh',
        expiresAt: DateTime(2020),
        userId: 'student-a'));
    final refresh = s.ensureSession();
    await sent.future;
    await s.signOut();
    response.complete(http.Response(
        jsonEncode({
          'access_token': 'late',
          'refresh_token': 'refresh',
          'expires_in': 3600,
          'user': {'id': 'student-a'}
        }),
        200));
    expect(await refresh, isFalse);
    expect(s.userId, isNull);
    expect(calls, 2);
    s.dispose();
  });
}
