import 'dart:convert';

import 'package:ai_teacher/models/teacher_answer.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/supabase_key_pool.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

SupabaseSessionService signedInSession(
  Future<http.Response> Function(http.Request request) handler,
) {
  final SupabaseSessionService service = SupabaseSessionService(
    client: MockClient(handler),
    supabaseUrl: 'https://demo.supabase.co',
    anonKey: 'anon-key',
    prefs: null,
  )..adoptSession(
      SupabaseSession(
        accessToken: 'jwt-token',
        refreshToken: 'refresh',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        userId: 'admin-1',
        email: 'admin@example.com',
        isAnonymous: false,
      ),
    );
  return service;
}

String keyRow({
  String id = 'k1',
  String name = 'Gemini key 1',
  int priority = 100,
  bool active = true,
  String? cooldown,
}) =>
    jsonEncode(<String, dynamic>{
      'id': id,
      'name': name,
      'provider': 'google',
      'base_url': 'https://generativelanguage.googleapis.com/v1beta',
      'model': 'gemini-2.5-flash',
      'api_key': 'AIzaSECRET1234567890abcd',
      'is_active': active,
      'priority': priority,
      'usage_count': 3,
      'error_count': 1,
      'cooldown_until': cooldown,
      'last_used_at': null,
      'last_error': null,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('refresh reads the active keys with the user JWT', () async {
    http.Request? captured;
    final SupabaseKeyPool pool = SupabaseKeyPool(
      session:
          signedInSession((http.Request _) async => http.Response('{}', 200)),
      client: MockClient((http.Request request) async {
        captured = request;
        return http.Response('[${keyRow()}]', 200);
      }),
    );

    final List<PoolKey> keys = await pool.refresh();
    expect(keys, hasLength(1));
    expect(keys.first.name, 'Gemini key 1');
    expect(pool.healthyCount, 1);
    expect(captured!.url.query, contains('is_active=eq.true'));
    expect(captured!.headers['Authorization'], 'Bearer jwt-token');
    expect(captured!.headers['apikey'], 'anon-key');
  });

  test('pick() skips a key that is cooling down', () async {
    final SupabaseKeyPool pool = SupabaseKeyPool(
      session:
          signedInSession((http.Request _) async => http.Response('{}', 200)),
      client: MockClient((http.Request request) async {
        if (request.url.path.endsWith('/api_keys')) {
          return http.Response(
            '[${keyRow(id: 'cool', name: 'Dead key', priority: 10, cooldown: DateTime.now().add(const Duration(minutes: 5)).toUtc().toIso8601String())},'
            '${keyRow(id: 'ok', name: 'Good key', priority: 200)}]',
            200,
          );
        }
        return http.Response('{}', 201);
      }),
    );

    await pool.refresh();
    expect(pool.healthyCount, 1);
    expect(pool.pick()!.name, 'Good key');
  });

  test('add() inserts into public.api_keys with the provider defaults',
      () async {
    http.Request? captured;
    final SupabaseKeyPool pool = SupabaseKeyPool(
      session:
          signedInSession((http.Request _) async => http.Response('{}', 200)),
      client: MockClient((http.Request request) async {
        captured = request;
        if (request.method == 'POST' &&
            request.url.path.endsWith('/api_keys')) {
          return http.Response('[${keyRow()}]', 201);
        }
        return http.Response('[]', 200);
      }),
    );

    final PoolKey created =
        await pool.add(name: 'Gemini key 1', apiKey: 'AIzaX');
    expect(created.name, 'Gemini key 1');
    final Map<String, dynamic> body =
        jsonDecode(captured!.body) as Map<String, dynamic>;
    expect(body['provider'], 'google');
    expect(
        body['base_url'], 'https://generativelanguage.googleapis.com/v1beta');
    expect(body['model'], 'gemini-2.5-flash');
    expect(body['is_active'], true);
    expect(body['created_by'], 'admin-1');
  });

  test('a non-admin write is explained, not dumped as a raw status', () async {
    final SupabaseKeyPool pool = SupabaseKeyPool(
      session:
          signedInSession((http.Request _) async => http.Response('{}', 200)),
      client: MockClient((http.Request request) async {
        if (request.method == 'POST') {
          return http.Response(
              '{"message":"new row violates row-level security"}', 403);
        }
        return http.Response('[]', 200);
      }),
    );

    await expectLater(
      pool.add(name: 'x', apiKey: 'AIzaX'),
      throwsA(isA<SupabasePoolException>().having(
        (SupabasePoolException e) => e.message,
        'message',
        contains('only lets an admin'),
      )),
    );
  });

  test('test() asks the provider for its model list', () async {
    Uri? captured;
    final SupabaseKeyPool pool = SupabaseKeyPool(
      session:
          signedInSession((http.Request _) async => http.Response('{}', 200)),
      client: MockClient((http.Request request) async {
        captured = request.url;
        return http.Response(
            '{"models":[{"name":"models/gemini-2.5-flash"}]}', 200);
      }),
    );

    final String result = await pool.test(
      PoolKey.fromJson(jsonDecode(keyRow()) as Map<String, dynamic>),
    );
    expect(captured!.path, contains('/v1beta/models'));
    expect(captured!.queryParameters['key'], 'AIzaSECRET1234567890abcd');
    expect(result, contains('Key works'));
  });

  test('the pool backend serves a page without any server function', () async {
    final SupabaseSessionService session =
        signedInSession((http.Request _) async => http.Response('{}', 200));
    final SupabaseKeyPool pool = SupabaseKeyPool(
      session: session,
      client: MockClient((http.Request request) async {
        if (request.url.path.endsWith('/api_keys')) {
          return http.Response('[${keyRow()}]', 200);
        }
        return http.Response('{}', 201);
      }),
    );
    String? promptBody;
    final PoolTeacherBackend backend = PoolTeacherBackend(
      pool: pool,
      client: MockClient((http.Request request) async {
        if (request.url.path.contains(':generateContent')) {
          promptBody = request.body;
          expect(request.url.host, 'generativelanguage.googleapis.com');
          return http.Response.bytes(
            utf8.encode(jsonEncode(<String, dynamic>{
              'candidates': <dynamic>[
                <String, dynamic>{
                  'content': <String, dynamic>{
                    'parts': <dynamic>[
                      <String, dynamic>{'text': 'ম্যাডামের উত্তর'},
                    ],
                  },
                },
              ],
            })),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        return http.Response('{}', 201);
      }),
    );

    final TeacherAnswer answer = await backend.explainText(
      text: 'Photosynthesis is how plants make food.',
      subject: 'Science',
      language: 'bn',
      mode: ExplainMode.explain,
    );
    expect(answer.text, 'ম্যাডামের উত্তর');
    expect(promptBody, contains('Photosynthesis'));
    expect(answer.modelLabel, 'google/gemini-2.5-flash');
  });

  test('with no keys the pool backend refuses so the chain can fall back',
      () async {
    final SupabaseKeyPool pool = SupabaseKeyPool(
      session:
          signedInSession((http.Request _) async => http.Response('{}', 200)),
      client: MockClient((http.Request _) async => http.Response('[]', 200)),
    );
    final PoolTeacherBackend backend = PoolTeacherBackend(pool: pool);
    await expectLater(
      backend.explainText(
        text: 'x',
        subject: '',
        language: 'en',
        mode: ExplainMode.explain,
      ),
      throwsA(isA<AiTeacherException>()),
    );
  });
}
