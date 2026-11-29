import 'dart:convert';

import 'package:ai_teacher/models/scan_record.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

ScanRecord lesson({String? id}) => ScanRecord(
        id: id ?? ScanStore.newId(),
        title: 'Plants',
        subject: 'Science',
        source: 'pdf',
        extractedText: 'Plants need light.',
        explanation: 'Sunlight helps plants make food.',
        createdAtIso: '2026-11-29T12:00:00Z',
        pageNumber: 24,
        messages: const <Map<String, String>>[
          <String, String>{'role': 'user', 'text': 'Why sunlight?'},
          <String, String>{'role': 'assistant', 'text': 'To make food.'},
        ]);

SupabaseSession session(String user) => SupabaseSession(
    accessToken: 'test-jwt',
    refreshToken: 'refresh',
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    userId: user);

void main() {
  test('conversation round trip preserves questions and answers', () {
    final value = lesson();
    expect(ScanRecord.fromJson(value.toJson()).messages, value.messages);
    expect(ScanRecord.fromJson(<String, dynamic>{}).messages, isEmpty);
    expect(
        value.id,
        matches(RegExp(
            r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$')));
  });

  test('binding a cloud account does not upload or show legacy device notes',
      () async {
    final auth = SupabaseSessionService(
        supabaseUrl: 'https://example.supabase.co', anonKey: 'public')
      ..adoptSession(session('student-a'));
    final requests = <http.Request>[];
    final store = ScanStore(
        seeded: <ScanRecord>[lesson()],
        client: MockClient((request) async {
          requests.add(request);
          return http.Response('[]', 200);
        }));
    addTearDown(store.dispose);
    addTearDown(auth.dispose);
    store.bindSession(auth);
    expect(store.records, isEmpty);
    expect(requests, isEmpty);
    await store.refresh();
    expect(requests.every((r) => r.method == 'GET'), isTrue);
    expect(requests.single.url.queryParameters['user_id'], 'eq.student-a');
  });

  test('explicit Save upserts one stable record; delete is owner scoped',
      () async {
    final auth = SupabaseSessionService(
        supabaseUrl: 'https://example.supabase.co', anonKey: 'public')
      ..adoptSession(session('student-a'));
    final requests = <http.Request>[];
    final store = ScanStore(client: MockClient((request) async {
      requests.add(request);
      return http.Response('', 204);
    }))
      ..bindSession(auth);
    addTearDown(store.dispose);
    addTearDown(auth.dispose);
    final saved = lesson();
    await store.add(saved);
    await store.add(saved);
    await store.sync();
    expect(store.records.length, 1);
    final body = jsonDecode(requests.first.body) as Map;
    expect(body['user_id'], 'student-a');
    expect(body['messages'], saved.messages);
    await store.remove(saved.id);
    await store.sync();
    expect(requests.last.method, 'DELETE');
    expect(requests.last.url.queryParameters['user_id'], 'eq.student-a');
    expect(store.records, isEmpty);
  });

  test('failed sync keeps saved rows and deletion tombstones locally',
      () async {
    final auth = SupabaseSessionService(
        supabaseUrl: 'https://example.supabase.co', anonKey: 'public')
      ..adoptSession(session('student-a'));
    bool failRequest = true;
    final store = ScanStore(
        client:
            MockClient((_) async => http.Response('', failRequest ? 503 : 204)))
      ..bindSession(auth);
    addTearDown(store.dispose);
    addTearDown(auth.dispose);
    final saved = lesson();
    await store.add(saved);
    await store.sync();
    expect(store.records.single.id, saved.id);
    expect(store.hasPending, isTrue);
    failRequest = false;
    await store.sync();
    failRequest = true;
    await store.remove(saved.id);
    await store.sync();
    expect(store.records, isEmpty);
    expect(store.hasPending, isTrue);
  });

  test('switching account immediately clears saved content from memory',
      () async {
    final auth = SupabaseSessionService(
        supabaseUrl: 'https://example.supabase.co', anonKey: 'public')
      ..adoptSession(session('student-a'));
    final store =
        ScanStore(client: MockClient((_) async => http.Response('', 204)))
          ..bindSession(auth);
    addTearDown(store.dispose);
    addTearDown(auth.dispose);
    await store.add(lesson());
    auth.adoptSession(session('student-b'));
    expect(store.records, isEmpty);
  });
}
