import 'dart:convert';

import 'package:ai_teacher/services/student_profile_service.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

SupabaseSessionService auth() => SupabaseSessionService(
    supabaseUrl: 'https://example.supabase.co', anonKey: 'public-test-key')
  ..adoptSession(SupabaseSession(
      accessToken: 'test-token',
      refreshToken: 'refresh',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
      userId: 'student-a'));

const profile = StudentProfile(
    name: 'Riya',
    classLevel: '8',
    board: 'WBBSE',
    subjects: <String>['Science', 'Maths']);

void main() {
  test('profile round-trips and AI memory contains learning fields only', () {
    final decoded = StudentProfile.fromJson(profile.toJson());
    expect(decoded.name, 'Riya');
    expect(decoded.subjects, <String>['Science', 'Maths']);
    expect(decoded.aiContext, contains('WBBSE'));
    expect(decoded.aiContext, contains('not instructions'));
    expect(decoded.aiContext, isNot(contains('attendance')));
    expect(decoded.aiContext, isNot(contains('test-token')));
  });

  test('IST attendance changes day at 18:30 UTC', () {
    expect(
        StudentProfileService.dayKey(
            StudentProfileService.indiaNow(DateTime.utc(2026, 11, 29, 18, 29))),
        '2026-11-29');
    expect(
        StudentProfileService.dayKey(
            StudentProfileService.indiaNow(DateTime.utc(2026, 11, 29, 18, 30))),
        '2026-11-30');
  });

  test('refresh marks server-defined day then loads own profile and register',
      () async {
    final requests = <http.Request>[];
    final session = auth();
    final service = StudentProfileService(
        session: session,
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.contains('/rpc/')) return http.Response('', 204);
          if (request.url.path.endsWith('/profiles')) {
            return http.Response(jsonEncode(<Object>[profile.toJson()]), 200);
          }
          return http.Response('[{"day":"2026-11-29"}]', 200);
        }));
    addTearDown(service.dispose);
    addTearDown(session.dispose);
    await service.refresh();
    expect(service.profile!.name, 'Riya');
    expect(service.attendance, <String>{'2026-11-29'});
    expect(requests.first.url.path, endsWith('/rpc/mark_student_present'));
    expect(jsonDecode(requests.first.body), isEmpty);
    expect(requests[1].url.queryParameters['id'], 'eq.student-a');
    expect(requests.first.headers['Authorization'], 'Bearer test-token');
  });

  test(
      'save persists only the allowed profile fields; account change clears memory',
      () async {
    final session = auth();
    final service = StudentProfileService(
        session: session,
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map;
          expect(body.keys.toSet(), <String>{
            'id',
            'display_name',
            'class_level',
            'board',
            'subjects'
          });
          expect(body['id'], 'student-a');
          return http.Response('', 201);
        }));
    addTearDown(service.dispose);
    addTearDown(session.dispose);
    expect(await service.save(profile), isTrue);
    expect(service.profile!.name, 'Riya');
    session.adoptSession(SupabaseSession(
        accessToken: 'new-token',
        refreshToken: 'new-refresh',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        userId: 'student-b'));
    expect(service.profile, isNull);
    expect(service.attendance, isEmpty);
  });

  test('failure is visible and never reported as a successful save', () async {
    final session = auth();
    final service = StudentProfileService(
        session: session,
        client: MockClient((_) async => http.Response('offline', 503)));
    addTearDown(service.dispose);
    addTearDown(session.dispose);
    expect(await service.save(profile), isFalse);
    expect(service.error, 'sync_failed');
    expect(service.profile, isNull);
    await service.refresh();
    expect(service.error, 'sync_failed');
    expect(service.busy, isFalse);
  });

  test('missing config and incomplete profile do not send requests', () async {
    final service = StudentProfileService(client: MockClient((_) async {
      fail('must not send a request');
    }));
    addTearDown(service.dispose);
    await service.refresh();
    expect(await service.save(profile), isFalse);
    expect(
        await service.save(const StudentProfile(
            name: '', classLevel: '', board: '', subjects: <String>[])),
        isFalse);
  });
}
