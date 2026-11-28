import 'dart:typed_data';

import 'package:ai_teacher/models/teacher_answer.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// A backend that either answers or throws, and records how often it was used.
class FakeBackend extends TeacherBackend {
  FakeBackend(this.label, {this.failure, this.configured = true});

  final String label;
  final String? failure;
  final bool configured;
  int calls = 0;

  @override
  bool get isConfigured => configured;

  Future<TeacherAnswer> _answer() async {
    calls++;
    if (failure != null) throw AiTeacherException(failure!);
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

void main() {
  test('falls through to the next backend when the first cannot answer',
      () async {
    final pool = FakeBackend('pool', failure: 'no_api_key');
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
    final pool = FakeBackend('pool');
    final chain = ChainedTeacherBackend(<TeacherBackend>[server, pool]);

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
    expect(pool.calls, 0, reason: 'the paywall must not be bypassed');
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
      FakeBackend('pool', failure: 'no_api_key'),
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

  test('the service reports which paths it can use', () {
    final service = AiTeacherService(
      backend: ChainedTeacherBackend(<TeacherBackend>[
        KitTeacherBackend(),
        EdgeTeacherBackend(),
      ]),
    );
    expect(service.isConfigured, isTrue);
    expect(service.isPoolBacked, isTrue);
    expect(service.isServerGated, isTrue);

    // A chain with no Edge backend is not server-gated.
    final poolOnly = AiTeacherService(
      backend: ChainedTeacherBackend(<TeacherBackend>[KitTeacherBackend()]),
    );
    expect(poolOnly.isServerGated, isFalse);
    expect(poolOnly.isPoolBacked, isTrue);
  });
}
