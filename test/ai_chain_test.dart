import 'dart:typed_data';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:ai_teacher/models/teacher_answer.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

/// A backend that either answers or throws, and records how often it was used.
class FakeBackend extends TeacherBackend {
  FakeBackend(
    this.label, {
    this.failure,
    this.configured = true,
    this.stopFallback = false,
  });

  final String label;
  final String? failure;
  final bool configured;
  final bool stopFallback;
  int calls = 0;

  @override
  bool get isConfigured => configured;

  Future<TeacherAnswer> _answer() async {
    calls++;
    if (failure != null) {
      throw AiTeacherException(failure!, stopFallback: stopFallback);
    }
    return TeacherAnswer(text: 'answered by $label');
  }

  @override
  Future<TeacherAnswer> explainImage({
    required Uint8List imageBytes,
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  }) =>
      _answer();

  @override
  Future<TeacherAnswer> explainText({
    required String text,
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  }) =>
      _answer();
}

AiHubClient testHubClient() => AiHubClient(
      supabaseUrl: 'https://hub.example.test',
      appId: 'ai-teacher',
      appToken: 'test-app-token',
      enableLocalCache: false,
      httpClient: MockClient((_) async => throw StateError('not used')),
    );

void main() {
  test('falls through to the next backend when the first cannot answer',
      () async {
    final pool = FakeBackend('hub', failure: 'temporary outage');
    final server = FakeBackend('server');
    final chain = ChainedTeacherBackend(<TeacherBackend>[pool, server]);

    final answer = await chain.explainText(
      text: 'Photosynthesis',
      subject: 'science',
      language: 'bn',
      mode: ExplainMode.explain,
    );
    expect(answer.text, 'answered by server');
    expect(pool.calls, 1);
    expect(server.calls, 1);
    expect(chain.lastServed, same(server));
  });

  test('a premium_required answer is never fallen through', () async {
    final server = FakeBackend('server', failure: 'premium_required');
    final hub = FakeBackend('hub');
    final chain = ChainedTeacherBackend(<TeacherBackend>[server, hub]);

    await expectLater(
      chain.explainText(
        text: 'x',
        subject: 's',
        language: 'bn',
        mode: ExplainMode.doubt,
      ),
      throwsA(isA<AiTeacherException>().having(
          (AiTeacherException e) => e.message, 'message', 'premium_required')),
    );
    expect(hub.calls, 0, reason: 'the paywall must not be bypassed');
  });

  test('a Hub quota/kill-switch error blocks fallback', () async {
    final hub = FakeBackend(
      'hub',
      failure: 'app quota exceeded',
      stopFallback: true,
    );
    final server = FakeBackend('server');
    final chain = ChainedTeacherBackend(<TeacherBackend>[hub, server]);

    await expectLater(
      chain.explainText(
        text: 'x',
        subject: 's',
        language: 'en',
        mode: ExplainMode.explain,
      ),
      throwsA(isA<AiTeacherException>().having(
          (AiTeacherException e) => e.stopFallback, 'stopFallback', isTrue)),
    );
    expect(server.calls, 0);
  });

  test('unconfigured backends are skipped', () async {
    final disabled = FakeBackend('disabled', configured: false);
    final server = FakeBackend('server');
    final chain = ChainedTeacherBackend(<TeacherBackend>[disabled, server]);

    await chain.explainImage(
      imageBytes: Uint8List(1),
      subject: 's',
      language: 'bn',
      mode: ExplainMode.explain,
    );
    expect(disabled.calls, 0);
    expect(chain.lastServed, same(server));
  });

  test('when everything fails the last error surfaces', () async {
    final chain = ChainedTeacherBackend(<TeacherBackend>[
      FakeBackend('hub', failure: 'hub unavailable'),
      FakeBackend('server', failure: 'network down'),
    ]);
    await expectLater(
      chain.explainText(
        text: 'x',
        subject: 's',
        language: 'en',
        mode: ExplainMode.explain,
      ),
      throwsA(isA<AiTeacherException>().having(
          (AiTeacherException e) => e.message, 'message', 'network down')),
    );
  });

  test('hub is identified separately from the legacy server route', () {
    final TeacherBackend hub = HubTeacherBackend(client: testHubClient());
    final TeacherBackend edge = EdgeTeacherBackend();
    final service = AiTeacherService(
      backend: ChainedTeacherBackend(<TeacherBackend>[hub, edge]),
    );
    expect(service.isConfigured, isTrue);
    expect(service.isHubBacked, isTrue);
    expect(service.isServerGated, isTrue);

    final hubOnly = AiTeacherService(
      backend: ChainedTeacherBackend(<TeacherBackend>[hub]),
    );
    expect(hubOnly.isServerGated, isFalse);
    expect(hubOnly.isHubBacked, isTrue);
  });
}
