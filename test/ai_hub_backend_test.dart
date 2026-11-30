import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:ai_teacher/models/teacher_answer.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';

http.Response hubSuccess({
  String text = 'ম্যাডামের উত্তর',
  String provider = 'google',
  String model = 'gemini-2.5-flash',
}) =>
    http.Response(
      jsonEncode(<String, dynamic>{
        'text': text,
        'provider': provider,
        'model': model,
        'usage': <String, int>{
          'prompt_tokens': 15,
          'completion_tokens': 20,
          'total_tokens': 35,
        },
        'latency_ms': 120,
        'attempts': 1,
      }),
      200,
      headers: <String, String>{'content-type': 'application/json'},
    );

AiHubClient clientFor(
  Future<http.Response> Function(http.Request request) handler,
) =>
    AiHubClient(
      supabaseUrl: 'https://hub.example.test',
      appId: 'ai-teacher',
      appToken: 'revocable-test-token',
      enableLocalCache: false,
      httpClient: MockClient(handler),
    );

void main() {
  test(
    'streamChatAboutPage sends selected page text, student context, and Eco/Tier flags to Hub',
    () async {
      http.Request? captured;
      final service = AiTeacherService(
        backend: HubTeacherBackend(
          client: clientFor((request) async {
            captured = request;
            return hubSuccess(text: 'সহজ ব্যাখ্যা');
          }),
        ),
      );
      final events = await service
          .streamChatAboutPage(
            prompt: 'এই পাতাটি বুঝিয়ে দাও',
            history: const <AiChatMessage>[],
            subject: 'Science',
            language: 'bn',
            studentContext: 'Class 8; Board WBBSE',
            pageText: 'ONLY SELECTED PAGE',
            ecoMode: true,
            autoTrimHistory: true,
            modelTier: AiModelTier.fast,
          )
          .toList();
      expect(events.last.accumulatedText, 'সহজ ব্যাখ্যা');
      expect(captured!.body, contains('ONLY SELECTED PAGE'));
      expect(captured!.body, contains('Class 8; Board WBBSE'));
      expect(captured!.body, contains('"eco":true'));
    },
  );

  test('text explanations use the Hub app credential and return Hub metadata',
      () async {
    http.Request? captured;
    final HubTeacherBackend backend = HubTeacherBackend(
      client: clientFor((http.Request request) async {
        captured = request;
        return hubSuccess();
      }),
    );

    final TeacherAnswer answer = await backend.explainText(
      text: 'Plants turn sunlight into food.',
      subject: 'Science',
      language: 'bn',
      mode: ExplainMode.explain,
    );

    expect(backend.isConfigured, isTrue);
    expect(answer.text, 'ম্যাডামের উত্তর');
    expect(answer.extractedText, 'Plants turn sunlight into food.');
    expect(answer.modelLabel, 'google/gemini-2.5-flash');
    expect(captured!.url.path, '/functions/v1/ai-chat');
    expect(captured!.headers['x-app-id'], 'ai-teacher');
    expect(captured!.headers['x-app-token'], 'revocable-test-token');
    final Map<String, dynamic> body =
        jsonDecode(captured!.body) as Map<String, dynamic>;
    expect(body['feature'], 'ai_teacher_text');
    final List<dynamic> messages = body['messages'] as List<dynamic>;
    expect(messages[0]['role'], 'system');
    expect(messages[1]['content'], contains('Plants turn sunlight into food.'));
    expect(captured!.body, isNot(contains('provider-api-key')));
  });

  test('page explanations send the image to the Hub vision router', () async {
    http.Request? captured;
    final HubTeacherBackend backend = HubTeacherBackend(
      client: clientFor((http.Request request) async {
        captured = request;
        return hubSuccess(provider: 'openrouter', model: 'vision-model');
      }),
    );

    final TeacherAnswer answer = await backend.explainImage(
      imageBytes: Uint8List.fromList(<int>[0, 1, 2]),
      subject: 'Science',
      language: 'en',
      mode: ExplainMode.simpler,
      question: 'What is this diagram?',
    );

    expect(answer.text, 'ম্যাডামের উত্তর');
    expect(answer.modelLabel, 'openrouter/vision-model');
    final Map<String, dynamic> body =
        jsonDecode(captured!.body) as Map<String, dynamic>;
    expect(body['feature'], 'ai_teacher_page');
    final List<dynamic> messages = body['messages'] as List<dynamic>;
    final List<dynamic> parts = messages[1]['content'] as List<dynamic>;
    expect(parts[0]['text'], contains('What is this diagram?'));
    expect(parts[1]['image_url']['url'], 'data:image/jpeg;base64,AAEC');
  });

  test('Hub quota errors are terminal and not mapped to a fallback', () async {
    final HubTeacherBackend backend = HubTeacherBackend(
      client: clientFor((http.Request _) async => http.Response(
            jsonEncode(<String, dynamic>{
              'error': <String, String>{
                'code': 'APP_QUOTA_EXCEEDED',
                'message': 'Daily AI Teacher quota reached.',
              },
            }),
            429,
          )),
    );

    await expectLater(
      backend.explainText(
        text: 'x',
        subject: '',
        language: 'en',
        mode: ExplainMode.explain,
      ),
      throwsA(isA<AiTeacherException>().having(
        (AiTeacherException error) => error.stopFallback,
        'stopFallback',
        isTrue,
      )),
    );
  });

  test('chat turns send page context and the full conversation to the Hub',
      () async {
    http.Request? captured;
    final HubTeacherBackend backend = HubTeacherBackend(
      client: clientFor((http.Request request) async {
        captured = request;
        return hubSuccess(text: 'Here is the next step.');
      }),
    );
    final AiTeacherService service = AiTeacherService(backend: backend);
    final DateTime sentAt = DateTime(2026, 11, 29);
    final List<AiChatMessage> history = <AiChatMessage>[
      AiChatMessage(
        id: 'student-1',
        role: AiMessageRole.user,
        text: 'What does the first paragraph mean?',
        createdAt: sentAt,
      ),
      AiChatMessage(
        id: 'teacher-1',
        role: AiMessageRole.assistant,
        text: 'It introduces the topic.',
        createdAt: sentAt,
      ),
    ];

    final String answer = await service.chatAboutPage(
      prompt: 'Give me an example.',
      history: history,
      subject: 'Science',
      language: 'en',
      pageText: 'Plants use sunlight to make food.',
    );

    expect(answer, 'Here is the next step.');
    final Map<String, dynamic> body =
        jsonDecode(captured!.body) as Map<String, dynamic>;
    expect(body['feature'], 'ai_teacher_text');
    final List<dynamic> messages = body['messages'] as List<dynamic>;
    expect(messages, hasLength(4));
    expect(
        messages[0]['content'], contains('Plants use sunlight to make food.'));
    expect(messages[1]['content'], 'What does the first paragraph mean?');
    expect(messages[2]['content'], 'It introduces the topic.');
    expect(messages[3]['content'], 'Give me an example.');
  });

  test('without a build-time Hub token the backend is not selected', () {
    expect(HubTeacherBackend().isConfigured, isFalse);
  });
}
