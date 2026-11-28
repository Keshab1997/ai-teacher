import 'dart:convert';

import 'package:ai_teacher/services/supabase_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

SupabaseSessionService build(
  Future<http.Response> Function(http.Request request) handler, {
  String url = 'https://demo.supabase.co',
  String key = 'anon-key',
  SharedPreferences? prefs,
}) {
  return SupabaseSessionService(
    client: MockClient(handler),
    supabaseUrl: url,
    anonKey: key,
    prefs: prefs,
  );
}

String sessionJson({String email = '', bool anonymous = true}) => jsonEncode(
      <String, dynamic>{
        'access_token': 'jwt-token',
        'refresh_token': 'refresh-token',
        'expires_in': 3600,
        'user': <String, dynamic>{
          'id': 'user-123',
          if (email.isNotEmpty) 'email': email,
          'is_anonymous': anonymous,
        },
      },
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('anonymous sign-in stores the JWT and the user id', () async {
    late http.Request captured;
    final service = build((http.Request request) async {
      captured = request;
      return http.Response(sessionJson(), 200);
    });

    expect(await service.ensureSession(), isTrue);
    expect(captured.url.path, '/auth/v1/signup');
    expect(captured.headers['apikey'], 'anon-key');
    expect(service.userId, 'user-123');
    expect(service.isAnonymous, isTrue);
    expect(service.accessToken, 'jwt-token');
  });

  test('anonymous disabled is reported in plain language', () async {
    final service = build((http.Request _) async {
      return http.Response(
        jsonEncode(<String, dynamic>{
          'code': 422,
          'error_code': 'anonymous_provider_disabled',
          'msg': 'Anonymous sign-ins are disabled',
        }),
        422,
      );
    });
    expect(await service.signInAnonymously(), isFalse);
    expect(service.lastError, contains('Anonymous sign-ins are disabled'));
    expect(service.isSignedIn, isFalse);
  });

  test('email + password sign-in and wrong credentials', () async {
    final service = build((http.Request request) async {
      if (request.url.query.contains('grant_type=password')) {
        final Map<String, dynamic> body =
            jsonDecode(request.body) as Map<String, dynamic>;
        if (body['password'] == 'secret123') {
          return http.Response(
              sessionJson(email: 'admin@example.com', anonymous: false), 200);
        }
        return http.Response(
          jsonEncode(<String, dynamic>{
            'error': 'invalid_grant',
            'error_description': 'Invalid login credentials',
          }),
          400,
        );
      }
      return http.Response('{}', 200);
    });

    expect(
      await service.signInWithPassword(
          email: 'admin@example.com', password: 'nope'),
      isFalse,
    );
    expect(service.lastError, 'Wrong email or password.');

    expect(
      await service.signInWithPassword(
          email: 'admin@example.com', password: 'secret123'),
      isTrue,
    );
    expect(service.email, 'admin@example.com');
    expect(service.isAnonymous, isFalse);
  });

  test('an expired session is refreshed, not re-created', () async {
    final List<String> calls = <String>[];
    final expired = SupabaseSession(
      accessToken: 'old-token',
      refreshToken: 'refresh-token',
      expiresAt: DateTime.now().subtract(const Duration(minutes: 5)),
      userId: 'user-123',
      isAnonymous: true,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ai_teacher_supabase_session_v1': jsonEncode(expired.toJson()),
    });
    final restored = await SupabaseSessionService.init(
      prefs: await SharedPreferences.getInstance(),
      supabaseUrl: 'https://demo.supabase.co',
      anonKey: 'anon-key',
      client: MockClient((http.Request request) async {
        calls.add(request.url.toString());
        if (request.url.query.contains('grant_type=refresh_token')) {
          final Map<String, dynamic> body =
              jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['refresh_token'], 'refresh-token');
        }
        return http.Response(sessionJson(), 200);
      }),
    );

    expect(restored.session?.isExpired, isTrue);
    expect(await restored.ensureSession(), isTrue);
    expect(calls.single, contains('grant_type=refresh_token'));
    expect(restored.accessToken, 'jwt-token');
  });

  test('the session survives a restart', () async {
    final prefs = await SharedPreferences.getInstance();
    final service = build(
      (http.Request _) async => http.Response(sessionJson(), 200),
      prefs: prefs,
    );
    await service.signInAnonymously();

    final restored = await SupabaseSessionService.init(
      prefs: prefs,
      supabaseUrl: 'https://demo.supabase.co',
      anonKey: 'anon-key',
    );
    expect(restored.accessToken, 'jwt-token');
    expect(restored.userId, 'user-123');
  });

  test('sign-up that needs email confirmation is not an error', () async {
    final service = build((http.Request _) async {
      return http.Response(
        jsonEncode(<String, dynamic>{
          'id': 'user-123',
          'user': <String, dynamic>{
            'id': 'user-123',
            'email': 'keshabsarkar2018@gmail.com',
            'identities': <Object>[],
          },
        }),
        200,
      );
    });
    expect(
      await service.signUpWithPassword(
        email: 'keshabsarkar2018@gmail.com',
        password: 'secret123',
      ),
      isFalse,
    );
    expect(service.pendingConfirmation, isTrue);
    expect(service.lastError, contains('confirmation email'));
    expect(service.isSignedIn, isFalse);
  });

  test('password reset posts to /auth/v1/recover', () async {
    late http.Request captured;
    final service = build((http.Request request) async {
      captured = request;
      return http.Response('{}', 200);
    });
    expect(await service.sendPasswordReset('riya@example.com'), isTrue);
    expect(captured.url.path, '/auth/v1/recover');
    expect(jsonDecode(captured.body)['email'], 'riya@example.com');
  });

  test('a build without Supabase simply reports not configured', () async {
    final service = build((http.Request _) async => http.Response('{}', 200),
        url: '', key: '');
    expect(service.isConfigured, isFalse);
    expect(await service.ensureSession(), isFalse);
  });
}
