import 'dart:async';
import 'dart:convert';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:ai_teacher/chat_studio/hub_chat_controller.dart';
import 'package:ai_teacher/chat_studio/hub_chat_engine.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kQuizJson =
    '{"questions":[{"id":1,"prompt":"ক্লোরোফিল কী কাজ করে?","options":["আলো শোষণ","পানি শোষণ","গ্লুকোজ ভাঙে","অক্সিজেন নেয়"],"correct_index":0,"explanation":"ক্লোরোফিল আলো শোষণ করে।"},'
    '{"id":2,"prompt":"সালোকসংশ্লেষে কী মুক্ত হয়?","options":["নাইট্রোজেন","অক্সিজেন","কার্বন ডাই-অক্সাইড","হিলিয়াম"],"correct_index":1,"explanation":"অক্সিজেন মুক্ত হয়।"}]}';

const String _kLessonReply =
    'সালোকসংশ্লেষে ক্লোরোফিল সূর্যালোক শোষণ করে এবং পানি ও কার্বন ডাই-অক্সাইড থেকে গ্লুকোজ তৈরি করে।';

/// Records every call so the test can prove what reached the model.
class _RecordingTeacher extends AiTeacherService {
  _RecordingTeacher({this.reply = _kLessonReply});

  final String reply;
  int quizCalls = 0;
  int streamCalls = 0;
  List<AiMessage>? lastQuizMessages;
  List<AiMessage>? lastStreamMessages;

  @override
  bool get isConfigured => true;

  @override
  Future<AiChatResponse> completeStudioMessages({
    required List<AiMessage> messages,
    String action = 'doubt',
    bool ecoMode = true,
    AiModelTier modelTier = AiModelTier.fast,
  }) async {
    quizCalls++;
    lastQuizMessages = messages;
    return const AiChatResponse(
      text: _kQuizJson,
      model: 'gemini-test',
      provider: 'google',
      keyName: '',
      finishReason: 'stop',
      usage: AiUsage(promptTokens: 20, completionTokens: 160, totalTokens: 180),
      latencyMs: 900,
      attempts: 1,
    );
  }

  @override
  Stream<AiStreamEvent> streamStudioMessages({
    required List<AiMessage> messages,
    required bool hasVisionImage,
    String action = 'doubt',
    String? studySessionId,
    bool ecoMode = false,
    bool autoTrimHistory = true,
    AiModelTier modelTier = AiModelTier.balanced,
  }) {
    streamCalls++;
    lastStreamMessages = messages;
    final controller = StreamController<AiStreamEvent>();
    controller.add(AiStreamEvent(
      type: AiStreamEventType.delta,
      delta: reply,
      accumulatedText: reply,
    ));
    controller.add(AiStreamEvent(
      type: AiStreamEventType.done,
      accumulatedText: reply,
      provider: 'google',
      model: 'gemini-test',
    ));
    unawaited(controller.close());
    return controller.stream;
  }
}

Future<HubChatStudioController> _ctrl(
  _RecordingTeacher ai, {
  String subject = '',
  List<String>? subjects,
  Map<String, Object> seed = const <String, Object>{},
}) async {
  SharedPreferences.setMockInitialValues(seed);
  final ctrl = HubChatStudioController(
    ai: ai,
    languageResolver: () => 'bn',
    isBanglaResolver: () => true,
    initialSubject: subject,
    quizSubjectChoicesResolver: subjects == null ? null : () => subjects,
  );
  await ctrl.init();
  return ctrl;
}

String _systemOf(List<AiMessage> messages) =>
    messages.firstWhere((m) => m.role == 'system').content ?? '';

String _userOf(List<AiMessage> messages) =>
    messages.firstWhere((m) => m.role == 'user').content ?? '';

Future<List<Map<String, dynamic>>> _persistedMemories() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString('ai_teacher_hub_memories_v1');
  if (raw == null) return const <Map<String, dynamic>>[];
  return (jsonDecode(raw) as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .toList();
}

Iterable<HubMemoryItem> _auto(HubChatStudioController ctrl) =>
    ctrl.memories.where((m) => m.auto);

void main() {
  group('automatic activity memory', () {
    test('a finished explanation is logged once and fed back with its time',
        () async {
      final ai = _RecordingTeacher();
      final ctrl = await _ctrl(ai, subject: 'Life Science');

      await ctrl.sendMessage('সালোকসংশ্লেষ কী?');
      expect(_auto(ctrl), hasLength(1));
      final logged = _auto(ctrl).single;
      expect(logged.category, HubMemoryCategory.activity);
      expect(logged.subject, 'Life Science');
      expect(logged.content, startsWith('Chat · Life Science:'));
      expect(logged.content, contains('সালোকসংশ্লেষ কী?'));
      expect(logged.content, contains('ক্লোরোফিল সূর্যালোক শোষণ করে'));
      expect(logged.enabled, isTrue);
      // Persisted locally, with the auto flag — not only in memory.
      final stored = await _persistedMemories();
      expect(stored.single['auto'], isTrue);
      expect(stored.single['subject'], 'Life Science');

      // The next turn carries the log (newest first, time-stamped) in the
      // system prompt; hand-written memories would still be BM25-selected.
      await ctrl.sendMessage('আরও বুঝিয়ে দাও');
      final system = _systemOf(ai.lastStreamMessages!);
      expect(system, contains('RECENT STUDY ACTIVITY'));
      expect(system, contains(RegExp(r'\[\d{4}-\d{2}-\d{2} \d{2}:\d{2}\]')));
      expect(system, contains('Chat · Life Science: student asked'));
      expect(system, isNot(contains('STUDENT LONG-TERM MEMORY')));
      // One entry per assistant turn — a second reply adds a second line.
      expect(_auto(ctrl), hasLength(2));
      expect(ctrl.manualMemories, isEmpty);
    });

    test('a hand-written pin still travels as long-term memory', () async {
      final ai = _RecordingTeacher();
      final ctrl = await _ctrl(ai);
      await ctrl
          .addMemory('পদার্থবিজ্ঞানে সংখ্যা দিয়ে সমস্যা বুঝিয়ে দিতে হয়');
      // First call: the pin is there, no activity yet.
      await ctrl.sendMessage('সালোকসংশ্লেষ কী?');
      final first = _systemOf(ai.lastStreamMessages!);
      expect(first, contains('STUDENT LONG-TERM MEMORY'));
      expect(first, contains('সংখ্যা দিয়ে সমস্যা'));
      expect(first, isNot(contains('RECENT STUDY ACTIVITY')));
      // Second call: both blocks, pins first.
      await ctrl.sendMessage('আরও বুঝিয়ে দাও');
      final system = _systemOf(ai.lastStreamMessages!);
      expect(system, contains('STUDENT LONG-TERM MEMORY'));
      expect(system, contains('RECENT STUDY ACTIVITY'));
      expect(system.indexOf('RECENT STUDY ACTIVITY'),
          greaterThan(system.indexOf('STUDENT LONG-TERM MEMORY')));
    });

    test('one-line replies are not lessons and are not logged', () async {
      final ai = _RecordingTeacher(reply: 'ঠিক আছে!');
      final ctrl = await _ctrl(ai);
      await ctrl.sendMessage('ধন্যবাদ');
      expect(ctrl.turns.last.content, 'ঠিক আছে!');
      expect(ctrl.memories, isEmpty);
    });

    test('memory switch off: nothing is logged and nothing is injected',
        () async {
      final ai = _RecordingTeacher();
      final ctrl = await _ctrl(ai, subject: 'Life Science');
      ctrl.setMemoryEnabled(false);
      await ctrl.sendMessage('সালোকসংশ্লেষ কী?');
      expect(ctrl.memories, isEmpty);
      expect(_systemOf(ai.lastStreamMessages!),
          isNot(contains('RECENT STUDY ACTIVITY')));
    });

    test('quiz result is logged with score and misses; replay updates it',
        () async {
      final ai = _RecordingTeacher();
      final ctrl = await _ctrl(ai, subject: 'Life Science');
      await ctrl.sendMessage('সালোকসংশ্লেষ কী?');
      await ctrl.startQuiz();
      expect(ai.quizCalls, 1);
      // The bare request is set on the explanation, not on a random topic.
      expect(_systemOf(ai.lastQuizMessages!),
          contains('your own explanation from this chat'));
      final lesson = _userOf(ai.lastQuizMessages!);
      expect(lesson, contains('Student asked: সালোকসংশ্লেষ কী?'));
      expect(lesson, contains('গ্লুকোজ তৈরি করে'));

      final quizTurn = ctrl.turns.last;
      expect(quizTurn.quiz, isNotNull);
      expect(quizTurn.quiz!.source, 'chat');
      expect(quizTurn.quiz!.subject, 'Life Science');
      expect(_auto(ctrl).map((m) => m.content),
          everyElement(isNot(contains('Quiz'))),
          reason: 'nothing is logged before the scorecard');

      // Q1 wrong, Q2 right → 1/2, one miss.
      ctrl.answerQuizOption(quizTurn.id, 1);
      ctrl.nextQuizQuestion(quizTurn.id);
      ctrl.answerQuizOption(quizTurn.id, 1);
      ctrl.nextQuizQuestion(quizTurn.id);
      expect(ctrl.turns.last.quiz!.resultsShown, isTrue);

      final quizMemory =
          ctrl.memories.firstWhere((m) => m.id == 'auto-quiz-${quizTurn.id}');
      expect(quizMemory.auto, isTrue);
      expect(quizMemory.subject, 'Life Science');
      expect(quizMemory.content, contains('Quiz · Life Science'));
      expect(quizMemory.content, contains('played 2 questions, score 1/2'));
      expect(quizMemory.content, contains('ক্লোরোফিল কী কাজ করে?'));
      final stored = await _persistedMemories();
      expect(stored.where((m) => m['auto'] == true), hasLength(2));

      // Play again (options reshuffled), all correct → the same line is
      // updated, not duplicated.
      ctrl.restartQuiz(quizTurn.id);
      final again = ctrl.turns.last.quiz!;
      for (var i = 0; i < again.questions.length; i++) {
        ctrl.answerQuizOption(quizTurn.id, again.questions[i].correctIndex!);
        ctrl.nextQuizQuestion(quizTurn.id);
      }
      final line =
          ctrl.memories.firstWhere((m) => m.id == 'auto-quiz-${quizTurn.id}');
      expect(line.content, contains('score 2/2'));
      expect(line.content, isNot(contains('missed')));
      expect(_auto(ctrl), hasLength(2));
      expect(
          ctrl.memories.where((m) => m.content.contains('Quiz')), hasLength(1));
    });

    test('auto log stays bounded: newest 60 kept, hand-written pins survive',
        () async {
      final ai = _RecordingTeacher();
      final base = DateTime(2026, 12, 2, 10);
      final seedMemories = <Map<String, dynamic>>[
        for (var i = 0; i < 65; i++)
          HubMemoryItem(
            id: 'auto-chat-$i',
            content: 'Chat: student asked "q$i"',
            category: HubMemoryCategory.activity,
            auto: true,
            createdAt: base.add(Duration(minutes: i)),
            updatedAt: base,
          ).toJson(),
        HubMemoryItem(
          id: 'manual-1',
          content: 'Prefers short answers',
          createdAt: base,
          updatedAt: base,
        ).toJson(),
      ];
      final ctrl = await _ctrl(ai, seed: <String, Object>{
        'ai_teacher_hub_memories_v1': jsonEncode(seedMemories),
      });
      expect(ctrl.memories, hasLength(66));
      // Any write trims the persisted list (and the live one) to the policy.
      await ctrl.addMemory('পরীক্ষার আগে সংক্ষিপ্ত রিভিশন চাই');
      final auto = _auto(ctrl).toList();
      expect(auto, hasLength(60));
      expect(auto.first.id, 'auto-chat-64');
      expect(auto.last.id, 'auto-chat-5');
      expect(ctrl.manualMemories.map((m) => m.id),
          containsAll(<String>['manual-1']));
      final stored = await _persistedMemories();
      expect(stored, hasLength(62));
    });
  });

  group('quiz subject choice', () {
    test('bare request with nothing to go on asks locally, chip starts it',
        () async {
      final ai = _RecordingTeacher();
      final ctrl = await _ctrl(ai, subjects: <String>[
        'Physical Science',
        'Life Science',
        'Bengali',
      ]);
      await ctrl.startQuiz();
      expect(ai.quizCalls, 0);
      final ask = ctrl.turns.last;
      expect(ask.role, HubTurnRole.assistant);
      expect(ask.content, hubQuizSubjectQuestionText(bn: true));
      expect(ask.replies.map((r) => r.label).toList(),
          <String>['ভৌতবিজ্ঞান', 'জীবনবিজ্ঞান', 'বাংলা']);
      // Survives a restart (persisted with the session).
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ai_teacher_hub_sessions_v1'), isNotNull);

      await ctrl.sendMessage(ask.replies[1].prompt);
      expect(ai.quizCalls, 1);
      expect(
          _systemOf(ai.lastQuizMessages!), contains('subject: Life Science'));
      expect(_userOf(ai.lastQuizMessages!), contains('TOPIC: জীবনবিজ্ঞান'));
      expect(_userOf(ai.lastQuizMessages!), isNot(contains('LESSON DATA')));
      final quiz = ctrl.turns.last.quiz!;
      expect(quiz.subject, 'Life Science');
      expect(quiz.topic, 'জীবনবিজ্ঞান');
      // A later bare request in the same chat stays on that subject.
      await ctrl.startQuiz();
      expect(ai.quizCalls, 2);
      expect(
          _systemOf(ai.lastQuizMessages!), contains('subject: Life Science'));
    });

    test('typed topic wins; a known session subject skips the question',
        () async {
      final ai = _RecordingTeacher();
      final ctrl = await _ctrl(ai);
      await ctrl.startQuiz(userRequestText: 'সাঁতার নিয়ে গেম খেলি');
      expect(ai.quizCalls, 1);
      expect(ctrl.turns.last.quiz!.topic, 'সাঁতার');
      expect(ctrl.turns.last.quiz!.source, 'topic');
      expect(_systemOf(ai.lastQuizMessages!), isNot(contains('your own')));

      final ai2 = _RecordingTeacher();
      final ctrl2 = await _ctrl(ai2, subject: 'History');
      await ctrl2.startQuiz();
      expect(ai2.quizCalls, 1);
      expect(ctrl2.turns.last.quiz!.topic, 'History');
      expect(ctrl2.turns.last.quiz!.subject, 'History');
      expect(ctrl2.turns.any((t) => t.replies.isNotEmpty), isFalse);
    });
  });
}
