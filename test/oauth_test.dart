import 'dart:convert';

import 'package:ai_teacher/services/supabase_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

SupabaseSessionService build(
  Future<http.Response> Function(http.Request request) handler, {
  SharedPreferences? prefs,
}) {
  return SupabaseSessionService(
    client: MockClient(handler),
    supabaseUrl: 'https://demo.supabase.co',
    anonKey: 'anon-key',
    prefs: prefs,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('startOAuth builds a PKCE authorize URL for Google', () async {
    final SupabaseSessionService service =
        build((http.Request _) async => http.Response('{}', 200));
    final String? url = await service.startOAuth('google');
    expect(url, isNotNull);
    final Uri uri = Uri.parse(url!);
    expect(uri.path, '/auth/v1/authorize');
    expect(uri.queryParameters['provider'], 'google');
    expect(uri.queryParameters['redirect_to'],
        SupabaseSessionService.oauthRedirect);
    expect(uri.queryParameters['code_challenge_method'], 's256');
    // 32 random bytes → base64url without padding.
    expect(uri.queryParameters['code_challenge']!.length, 43);
    expect(service.isWaitingForOAuth, isTrue);
  });

  test('completeOAuth exchanges the code and keeps the session', () async {
    http.Request? captured;
    final SupabaseSessionService service = build((http.Request request) async {
      captured = request;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'access_token': 'google-jwt',
          'refresh_token': 'google-refresh',
          'expires_in': 3600,
          'user': <String, dynamic>{
            'id': 'g-1',
            'email': 'riya@gmail.com',
            'is_anonymous': false,
          },
        }),
        200,
      );
    });

    await service.startOAuth('google');
    final bool ok = await service.completeOAuth(
      Uri.parse('${SupabaseSessionService.oauthRedirect}?code=auth-code-123'),
    );

    expect(ok, isTrue);
    expect(service.email, 'riya@gmail.com');
    expect(service.isSignedIn, isTrue);
    expect(captured!.url.path, '/auth/v1/token');
    expect(captured!.url.queryParameters['grant_type'], 'pkce');
    final Map<String, dynamic> body =
        jsonDecode(captured!.body) as Map<String, dynamic>;
    expect(body['auth_code'], 'auth-code-123');
    expect((body['code_verifier'] as String).isNotEmpty, isTrue);
    expect(service.isWaitingForOAuth, isFalse);
  });

  test('a provider error is reported in plain language', () async {
    final SupabaseSessionService service =
        build((http.Request _) async => http.Response('{}', 200));
    await service.startOAuth('google');
    final bool ok = await service.completeOAuth(Uri.parse(
      '${SupabaseSessionService.oauthRedirect}'
      '?error_description=provider+is+not+enabled',
    ));
    expect(ok, isFalse);
    expect(service.lastError, contains('Authentication → Providers'));
  });

  test('the verification page can hand over a ready session', () async {
    http.Request? captured;
    final SupabaseSessionService service = build((http.Request request) async {
      captured = request;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'id': 'user-9',
          'email': 'riya@example.com',
          'is_anonymous': false,
        }),
        200,
      );
    });

    final bool ok = await service.signInWithTokens(
      accessToken: 'email-link-jwt',
      refreshToken: 'email-link-refresh',
    );
    expect(ok, isTrue);
    expect(service.email, 'riya@example.com');
    expect(service.userId, 'user-9');
    expect(captured!.url.path, '/auth/v1/user');
    expect(captured!.headers['Authorization'], 'Bearer email-link-jwt');
  });

  test('a link without a code fails without touching the network', () async {
    var called = false;
    final SupabaseSessionService service = build((http.Request _) async {
      called = true;
      return http.Response('{}', 200);
    });
    await service.startOAuth('google');
    final bool ok = await service.completeOAuth(
      Uri.parse(SupabaseSessionService.oauthRedirect),
    );
    expect(ok, isFalse);
    expect(called, isFalse);
    expect(service.lastError, contains('without a code'));
  });
}
