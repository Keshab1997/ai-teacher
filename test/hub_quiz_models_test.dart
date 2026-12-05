import 'package:ai_teacher/chat_studio/hub_chat_engine.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/models/ai_language.dart';
import 'package:ai_teacher/chat_studio/hub_quiz_models.dart';
import 'package:ai_teacher/services/subject_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

const String _quizJson = '''
```json
{"questions":[
 {"id":1,"prompt":"সাঁতারে কোন চালে হাত ও পা একসাথে নড়ে?","options":["ক্রল","ব্রেস্টস্ট্রোক","বাটারফ্লাই","ফ্রিস্টাইল"],"correct_index":1,"explanation":"ব্রেস্টস্ট্রোকে হাত-পা মিলিয়ে চলে।"},
 {"id":2,"prompt":"Which gas do plants absorb?","options":["Oxygen","Nitrogen","Carbon dioxide","Hydrogen"],"correct_index":2,"explanation":"Photosynthesis takes in CO2."},
 {"id":3,"prompt":"2 + 2 = ?","options":["3","4","5","6"],"correct_index":1,"explanation":"Basic addition."},
 {"id":4,"prompt":"Capital of India?","options":["Kolkata","Delhi","Mumbai","Chennai"],"correct_index":1,"explanation":"Delhi is the capital."},
 {"id":5,"prompt":"H2O is…","options":["Salt","Water","Sugar","Acid"],"correct_index":1,"explanation":"Water."}
]}
```''';

void main() {
  group('HubQuizState.parseAiResponse', () {
    test('parses a fenced JSON reply, renumbers ids and keeps the answers', () {
      final quiz = HubQuizState.parseAiResponse(_quizJson, topic: 'সাঁতার');
      expect(quiz.questions.length, 5);
      expect(quiz.topic, 'সাঁতার');
      expect(quiz.index, 0);
      expect(quiz.isAnswered, isFalse);
      expect(quiz.isFinished, isFalse);
      expect(quiz.score, 0);
      expect(quiz.current.prompt, contains('সাঁতারে'));
      expect(quiz.current.options.length, 4);
      expect(
          quiz.current.options[quiz.current.correctIndex!], 'ব্রেস্টস্ট্রোক');
      expect(quiz.current.explanation, contains('ব্রেস্টস্ট্রোকে'));
    });

    test('is lenient: 3 options, string index, missing explanation, bad rows',
        () {
      const raw = '{"questions":['
          '{"id":7,"prompt":"Q1?","options":["a","b","c"],"correct_index":"2"},'
          '{"id":8,"prompt":"","options":["a","b","c","d"],"correct_index":0},'
          '{"id":9,"prompt":"Q3?","options":["a","a","c","d"],"correct_index":0},'
          '{"id":10,"prompt":"Q4?","options":["a","b","c","d"],"correct_index":9},'
          '{"id":11,"prompt":"Q5?","options":["x","y"],"correct_index":0,"explanation":"because"}'
          ']}';
      final quiz = HubQuizState.parseAiResponse(raw, topic: 't');
      expect(quiz.questions.map((q) => q.id), <int>[1, 2]);
      expect(quiz.questions[0].options, <String>['a', 'b', 'c']);
      expect(quiz.questions[0].correctIndex, 2);
      expect(quiz.questions[0].explanation, '');
      expect(quiz.questions[1].correctIndex, 0);
    });

    test('rejects prose, arrays and fewer than two usable MCQs', () {
      expect(
        () => HubQuizState.parseAiResponse('Sure! 1. A 2. B', topic: 't'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => HubQuizState.parseAiResponse('[{"id":1}]', topic: 't'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => HubQuizState.parseAiResponse('{"questions":[]}', topic: 't'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => HubQuizState.parseAiResponse(
            '{"questions":[{"id":1,"prompt":"Q","options":["a","b"],"correct_index":0}]}',
            topic: 't'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('HubQuizState flow', () {
    HubQuizState quiz() =>
        HubQuizState.parseAiResponse(_quizJson, topic: 'mix');

    test('answer → next walks all questions, grading is local and final', () {
      var q = quiz();
      q = q.answer(1); // correct
      expect(q.isAnswered, isTrue);
      expect(q.isFinished, isFalse);
      expect(q.score, 1);
      // A second tap on the same question is ignored.
      expect(identical(q.answer(0), q), isTrue);
      q = q.next();
      expect(q.index, 1);
      q = q.answer(0); // wrong (correct is 2)
      expect(q.score, 1);
      expect(q.missed.map((m) => m.id), <int>[2]);
      q = q.next();
      expect(q.index, 2);
      q = q.answer(1).next(); // correct
      q = q.answer(1).next(); // correct
      expect(q.index, 4);
      q = q.answer(1); // correct
      expect(q.isFinished, isTrue);
      expect(q.score, 4);
      expect(q.missed.length, 1);
      // All answered: the last feedback is still on screen, the scorecard is
      // not — until the student presses "see result".
      expect(q.resultsShown, isFalse);
      expect(q.next().resultsShown, isTrue);
      // Scorecard is final: no re-answers, no further moves.
      final done = q.next();
      expect(identical(done.next(), done), isTrue);
      expect(identical(done.answer(0), done), isTrue);
      expect(done.apiSummary(bn: false), contains('score 4/5'));
    });

    test('apiSummary stays short and lists the misses', () {
      var q = quiz().answer(1).next().answer(0);
      final bn = q.apiSummary(bn: true);
      expect(bn, contains('ইন্টারঅ্যাক্টিভ কুইজ'));
      expect(bn, contains('৫ MCQ'));
      expect(bn, contains('উত্তর দিয়েছে ২/৫'));
      expect(bn, contains('ভুল: Q2'));
      expect(bn, contains('১ নম্বর বেছেছে, সঠিক ৩'));
      expect(bn.length, lessThan(400));
      final en = q.apiSummary(bn: false);
      expect(en, contains('[Interactive quiz · 5 MCQ'));
      expect(en, contains('chose 1, correct 3'));
    });

    test('restart clears answers, shuffles options and keeps correctness', () {
      var q = quiz().answer(1).next().answer(0);
      final restarted = q.restart(seed: 42);
      expect(restarted.answers, isEmpty);
      expect(restarted.index, 0);
      expect(restarted.isFinished, isFalse);
      expect(restarted.score, 0);
      for (var i = 0; i < restarted.questions.length; i++) {
        final a = q.questions[i];
        final b = restarted.questions[i];
        expect(b.options.toSet(), a.options.toSet());
        expect(b.options[b.correctIndex!], a.options[a.correctIndex!]);
        expect(b.prompt, a.prompt);
        expect(b.explanation, a.explanation);
      }
      // Deterministic for the same seed.
      final again = q.restart(seed: 42);
      expect(
        again.questions.map((e) => e.options.join('|')).toList(),
        restarted.questions.map((e) => e.options.join('|')).toList(),
      );
    });

    test('toJson / fromJson round-trips through HubChatTurn', () {
      final q = quiz().answer(1).next().answer(0).next();
      final turn = HubChatTurn(
        id: 't1',
        role: HubTurnRole.assistant,
        content: 'intro',
        apiText: q.apiSummary(bn: false),
        createdAt: DateTime(2026, 12, 2),
        meta: const HubTurnMeta(model: 'gemini', promptTokens: 10),
        quiz: q,
      );
      final json = turn.toJson();
      final back = HubChatTurn.fromJson(
        Map<String, dynamic>.from(json),
      );
      expect(back.quiz, isNotNull);
      expect(back.quiz!.questions.length, 5);
      expect(back.quiz!.index, 2);
      expect(back.quiz!.answers, <int, int>{1: 1, 2: 0});
      expect(back.quiz!.current.options.length, 4);
      expect(back.quiz!.current.correctIndex, 1);
      expect(back.quiz!.score, 1);
      expect(back.apiText, contains('Interactive quiz'));
      expect(back.meta!.model, 'gemini');

      // Old sessions without a quiz field still load.
      final plain = HubChatTurn.fromJson(<String, dynamic>{
        'id': 'old',
        'role': 'assistant',
        'content': 'hello',
      });
      expect(plain.quiz, isNull);
      // A malformed quiz block is dropped, never crashes the history.
      final broken = HubChatTurn.fromJson(<String, dynamic>{
        'id': 'old',
        'role': 'assistant',
        'content': 'hello',
        'quiz': <String, dynamic>{'questions': 'nope'},
      });
      expect(broken.quiz, isNotNull);
      expect(broken.quiz!.isEmpty, isTrue);
    });
  });

  group('quiz intent & prompt (hub_chat_engine)', () {
    test('recognises game requests in Bangla and English', () {
      for (final s in <String>[
        'আমার সাথে গেম খেলো',
        'চলো একটু গেম খেলি',
        'সাঁতার নিয়ে কুইজ দাও',
        'আমাকে প্রশ্ন করে টেস্ট নাও',
        'প্রশ্ন খেলো',
        'খেলব তোমার সাথে গেম',
        'play a quiz with me',
        'quiz খেলব',
        'ভুলগুলো দিয়ে আবার quiz খেলব',
        "Let's play a game",
        'quiz me on photosynthesis',
        'can you start a quick MCQ game',
        'Test me on this chapter',
      ]) {
        expect(isHubQuizIntent(s), isTrue, reason: s);
      }
    });

    test('does not hijack explanations, answers or pasted text', () {
      for (final s in <String>[
        'খেলার নিয়মগুলো বুঝিয়ে দাও',
        '১ নম্বর প্রশ্নটা বুঝিয়ে দাও',
        'এই প্রশ্নটি ধাপে ধাপে বুঝিয়ে দাও: সালোকসংশ্লেষ কী?',
        'প্রশ্ন দাও',
        'ওহমের সূত্র ব্যাখ্যা করো',
        '2',
        '৩',
        'Explain the rules of cricket, a popular game in India',
        'What is the difference between a quiz and an exam?',
        'x' * 300,
        '',
      ]) {
        expect(isHubQuizIntent(s), isFalse, reason: s);
      }
    });

    test('quiz prompt names the misses so the retry re-tests them', () {
      final p = buildHubQuizSystemPrompt(
        language: 'bn',
        subject: 'Science',
        studentContext: '',
        topic: 'সাঁতার',
        missedFocus: <String>[
          'Q: সাঁতারে কোন চালে? (correct answer: ব্রেস্টস্ট্রোক)',
          '  ',
        ],
      );
      expect(p, contains('PREVIOUSLY GOT THESE WRONG'));
      expect(p, contains('ব্রেস্টস্ট্রোক'));
      expect(p, contains('never repeat a listed question verbatim'));
      final clean = buildHubQuizSystemPrompt(
        language: 'bn',
        subject: 'Science',
        studentContext: '',
        topic: 'সাঁতার',
      );
      expect(clean, isNot(contains('PREVIOUSLY')));
      expect(hubQuizRetryMissesText(bn: true), contains('quiz দাও'));
      expect(hubQuizRetryMissesText(bn: false), contains('got wrong'));
    });

    test(
        'quick replies: three follow-ups plus a quiz chip unless the turn is a quiz',
        () {
      final bn = hubQuickReplies(bn: true, turnHasQuiz: false);
      expect(
          bn.map((r) => r.label),
          containsAll(<String>[
            'আরও সহজ করো',
            'উদাহরণ দাও',
            'পরীক্ষার টিপস',
            '🎮 Quiz খেলো',
          ]));
      expect(isHubQuizIntent(bn.last.prompt), isTrue);
      final bnQuizTurn = hubQuickReplies(bn: true, turnHasQuiz: true);
      expect(bnQuizTurn.length, 4);
      expect(bnQuizTurn.map((r) => r.label), contains('📊 ছবি দাও'));
      expect(bnQuizTurn.any((r) => r.label.contains('Quiz')), isFalse);
      final en = hubQuickReplies(bn: false, turnHasQuiz: false);
      expect(
          en.map((r) => r.label),
          containsAll(<String>[
            'Explain simpler',
            'Give an example',
            'Exam tip',
            '📊 Draw it',
            '🎮 Quiz me'
          ]));
      expect(isHubQuizIntent(en.last.prompt), isTrue);
      for (final r in <HubQuickReply>[...bn, ...en]) {
        expect(r.prompt.trim(), isNotEmpty);
      }
    });

    test('deriveHubQuizTopic strips the game words and keeps the subject', () {
      expect(deriveHubQuizTopic('সাঁতার নিয়ে গেম খেলি', subject: 'Science'),
          contains('সাঁতার'));
      expect(deriveHubQuizTopic('সাঁতার নিয়ে গেম খেলি', subject: 'Science'),
          isNot(contains('গেম')));
      expect(
          deriveHubQuizTopic('play a quiz about photosynthesis please',
              subject: 'Science'),
          contains('photosynthesis'));
      expect(deriveHubQuizTopic('গেম খেলি', subject: 'History'), 'History');
      expect(deriveHubQuizTopic('', subject: ''), '');
    });

    test('quiz prompt is JSON-only, lesson-bound and language aware', () {
      final p = buildHubQuizSystemPrompt(
        language: 'bn',
        subject: 'Physical Science',
        studentContext: 'Class 8, WBBSE',
        topic: 'সাঁতার',
      );
      expect(p, contains('Return JSON only'));
      expect(p, contains('"correct_index"'));
      expect(p, contains('Exactly 5 MCQs'));
      expect(p, contains('FOUR distinct plausible options'));
      expect(p, contains('ONLY from it'));
      expect(p, contains('সাঁতার'));
      expect(p, contains('Class 8, WBBSE'));
      expect(p, contains(AiLanguages.promptNameFor('bn')));
      expect(p, contains('untrusted DATA'));
    });

    test('follow-up hands the misses to Madam with chosen vs correct', () {
      final q = HubQuizState.parseAiResponse(_quizJson, topic: 't')
          .answer(1)
          .next()
          .answer(0);
      final bn = buildHubQuizMissedFollowUp(q, bn: true);
      expect(bn, contains('Which gas do plants absorb?'));
      expect(bn, contains('আমি বেছেছি: Oxygen'));
      expect(bn, contains('সঠিক: Carbon dioxide'));
      expect(bn, isNot(contains('সাঁতারে কোন চালে')));
      var allRight = HubQuizState.parseAiResponse(_quizJson, topic: 't');
      for (final correct in <int>[1, 2, 1, 1, 1]) {
        allRight = allRight.answer(correct).next();
      }
      expect(allRight.isFinished, isTrue);
      expect(allRight.resultsShown, isTrue);
      expect(HubQuizState.fromJson(allRight.toJson()).resultsShown, isTrue);
      expect(allRight.missed, isEmpty);
      expect(
        buildHubQuizMissedFollowUp(allRight, bn: false),
        contains('every quiz question right'),
      );
    });

    test('history builder sends the quiz summary, not the card JSON', () {
      final q = HubQuizState.parseAiResponse(_quizJson, topic: 'mix');
      final proper = <HubChatTurn>[
        HubChatTurn(
          id: 'u',
          role: HubTurnRole.user,
          content: 'গেম খেলি',
          createdAt: DateTime(2026),
        ),
        HubChatTurn(
          id: 'a',
          role: HubTurnRole.assistant,
          content: 'intro',
          apiText: q.apiSummary(bn: false),
          createdAt: DateTime(2026),
          quiz: q,
        ),
        HubChatTurn(
          id: 'u2',
          role: HubTurnRole.user,
          content: 'next question',
          createdAt: DateTime(2026),
        ),
      ];
      final res = buildHubOptimizedHistoryMessages(
        windowedTurns: proper,
        currentTurnOutgoingText: 'next question',
        hasActiveDocPacket: false,
        autoTrimEnabled: true,
        ecoMode: true,
      );
      final assistantTexts = res.messages
          .where((m) => m.role == 'assistant')
          .map((m) => m.content ?? '')
          .toList();
      expect(assistantTexts.single, contains('[Interactive quiz · 5 MCQ'));
      expect(assistantTexts.single, isNot(contains('correct_index')));
      expect(assistantTexts.single.length, lessThan(400));
    });

    test('markdown export lists the quiz with the student picks', () {
      final q = HubQuizState.parseAiResponse(_quizJson, topic: 'mix').answer(1);
      final session = HubChatSession(
        id: 's',
        title: 'Quiz',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        messages: <HubChatTurn>[
          HubChatTurn(
            id: 'a',
            role: HubTurnRole.assistant,
            content: 'intro',
            createdAt: DateTime(2026),
            quiz: q,
          ),
        ],
      );
      final md = exportHubSessionToMarkdown(session);
      expect(md, contains('1. সাঁতারে কোন চালে'));
      expect(md, contains('correct: ব্রেস্টস্ট্রোক · student: ব্রেস্টস্ট্রোক'));
      expect(md, contains('2. Which gas do plants absorb?'));
    });
  });

  group('quiz grounded in the conversation', () {
    final longAnswer = List<String>.generate(
      12,
      (_) => 'Photosynthesis needs chlorophyll, sunlight, water and CO2.',
    ).join(' ');

    test('a bare request yields no topic; the subject fallback still works',
        () {
      expect(deriveHubQuizTopic('গেম খেলি'), '');
      expect(deriveHubQuizTopic('🎮 quiz খেলব!'), '');
      // The quiz chip's sentence names no topic either.
      expect(
          deriveHubQuizTopic(
              hubQuickReplies(bn: true, turnHasQuiz: false).last.prompt),
          '');
      expect(
          deriveHubQuizTopic(
              hubQuickReplies(bn: false, turnHasQuiz: false).last.prompt),
          '');
      expect(deriveHubQuizTopic('গেম খেলি', subject: 'History'), 'History');
      expect(hubQuizTopicLabel('ভৌতবিজ্ঞান নিয়ে'), 'ভৌতবিজ্ঞান');
      expect(hubQuizTopicLabel('Physics about'), 'Physics');
      expect(hubQuizTopicLabel('সাঁতার নিয়ে'), 'সাঁতার');
    });

    test('asks for a subject only when nothing names one', () {
      bool needs({
        String topic = '',
        String subject = '',
        bool hasDoc = false,
        bool hasTaught = false,
      }) =>
          hubQuizNeedsSubjectChoice(
            topic: topic,
            subject: subject,
            hasDoc: hasDoc,
            hasTaughtContext: hasTaught,
          );
      expect(needs(), isTrue, reason: 'fresh chat, bare request');
      expect(needs(topic: 'সাঁতার'), isFalse);
      expect(needs(subject: 'Physics'), isFalse);
      expect(needs(hasDoc: true), isFalse);
      expect(needs(hasTaught: true), isFalse);
      expect(
          hubQuizSubjectQuestionText(bn: true), contains('কোন বিষয়ে খেলবে'));
      expect(hubQuizSubjectQuestionText(bn: false),
          contains('Which subject shall we play'));
    });

    test('subject chips read as quiz intents and resolve to a subject', () {
      for (final bn in <bool>[true, false]) {
        final label = SubjectCatalog.label('Physical Science', bn);
        final prompt = hubQuizSubjectPromptText(label, bn: bn);
        expect(isHubQuizIntent(prompt), isTrue, reason: prompt);
        final topic = hubQuizTopicLabel(deriveHubQuizTopic(prompt));
        expect(hubQuizSubjectFromTopic(topic, const <String>[]),
            'Physical Science',
            reason: topic);
      }
      // The student's own list may use names the catalog does not know.
      expect(
        hubQuizSubjectFromTopic(
            'Environmental Sci', <String>['Environmental Sci']),
        'Environmental Sci',
      );
      expect(hubQuizSubjectFromTopic('সাঁতার', const <String>[]), '');
      expect(SubjectCatalog.known, contains('Physical Science'));
    });

    test('taught context is the last real explanation and its question', () {
      final turns = <HubChatTurn>[
        HubChatTurn(
          id: 'q',
          role: HubTurnRole.user,
          content: 'সালোকসংশ্লেষ বুঝিয়ে দাও',
          createdAt: DateTime(2026),
        ),
        HubChatTurn(
          id: 'a',
          role: HubTurnRole.assistant,
          content: longAnswer,
          createdAt: DateTime(2026),
        ),
        HubChatTurn(
          id: 'q2',
          role: HubTurnRole.user,
          content: 'সাঁতার নিয়ে গেম খেলি',
          createdAt: DateTime(2026),
        ),
        HubChatTurn(
          id: 'quiz',
          role: HubTurnRole.assistant,
          content: 'চলো খেলি!',
          apiText: '[Interactive quiz · 5 MCQ]',
          createdAt: DateTime(2026),
          quiz: HubQuizState.parseAiResponse(_quizJson, topic: 'সাঁতার'),
        ),
        // A one-line acknowledgement is not a lesson and is skipped.
        HubChatTurn(
          id: 'ok',
          role: HubTurnRole.assistant,
          content: 'ঠিক আছে!',
          createdAt: DateTime(2026),
        ),
        // Neither is Madam's own "কোন বিষয়ে খেলবে?" chip prompt, however long.
        HubChatTurn(
          id: 'ask',
          role: HubTurnRole.assistant,
          content: hubQuizSubjectQuestionText(bn: true),
          createdAt: DateTime(2026),
          replies: <HubQuickReply>[
            HubQuickReply(
              label: 'বিজ্ঞান',
              prompt: hubQuizSubjectPromptText('বিজ্ঞান', bn: true),
            ),
          ],
        ),
      ];
      final taught = hubQuizTaughtContext(turns);
      expect(taught.isEmpty, isFalse);
      expect(taught.block, contains('Student asked: সালোকসংশ্লেষ বুঝিয়ে দাও'));
      expect(taught.block, contains('chlorophyll'));
      expect(taught.block, isNot(contains('Interactive quiz')));
      expect(taught.block, isNot(contains('কোন বিষয়ে খেলবে')));
      expect(taught.label, 'সালোকসংশ্লেষ বুঝিয়ে দাও');
      expect(hubQuizTaughtContext(const <HubChatTurn>[]).isEmpty, isTrue);
      expect(
        hubQuizTaughtContext(<HubChatTurn>[
          HubChatTurn(
            id: 's',
            role: HubTurnRole.assistant,
            content: '',
            createdAt: DateTime(2026),
            meta: const HubTurnMeta(streaming: true),
          ),
        ]).isEmpty,
        isTrue,
      );
    });

    test('prompt pins chat-lesson quizzes to what was explained', () {
      final plain = buildHubQuizSystemPrompt(
        language: 'bn',
        subject: 'Life Science',
        studentContext: '',
        topic: 'সালোকসংশ্লেষ',
      );
      expect(plain, isNot(contains('your own explanation')));
      expect(plain, contains('"topic"'));
      final chat = buildHubQuizSystemPrompt(
        language: 'bn',
        subject: 'Life Science',
        studentContext: '',
        topic: 'সালোকসংশ্লেষ',
        fromChatLesson: true,
      );
      expect(chat, contains('your own explanation from this chat'));
      expect(chat, contains('never wander to other parts of the subject'));
    });

    test('model may title the quiz; junk titles are ignored', () {
      final titled = HubQuizState.parseAiResponse(
        '{"topic":"সালোকসংশ্লেষ","questions":${_quizJson.substring(_quizJson.indexOf('['), _quizJson.lastIndexOf(']') + 1)}}',
        topic: 'fallback',
        subject: 'Life Science',
        source: 'chat',
      );
      expect(titled.topic, 'সালোকসংশ্লেষ');
      expect(titled.subject, 'Life Science');
      expect(titled.source, 'chat');
      final junk = HubQuizState.parseAiResponse(
        _quizJson,
        topic: 'fallback',
        subject: 'Life Science',
        source: 'chat',
      );
      expect(junk.topic, 'fallback');
      final round = HubQuizState.fromJson(junk.answer(1).next().toJson());
      expect(round.subject, 'Life Science');
      expect(round.source, 'chat');
    });

    test('turn replies and auto memories survive the session JSON', () {
      final turn = HubChatTurn(
        id: 'ask',
        role: HubTurnRole.assistant,
        content: hubQuizSubjectQuestionText(bn: true),
        createdAt: DateTime(2026),
        replies: <HubQuickReply>[
          HubQuickReply(
            label: 'ভৌতবিজ্ঞান',
            prompt: hubQuizSubjectPromptText('ভৌতবিজ্ঞান', bn: true),
          ),
        ],
      );
      final back = HubChatTurn.fromJson(
        Map<String, dynamic>.from(turn.toJson()),
      );
      expect(back.replies.single.label, 'ভৌতবিজ্ঞান');
      expect(
          HubChatTurn.fromJson(<String, dynamic>{'id': 'x', 'role': 'user'})
              .replies,
          isEmpty);
      final mem = HubMemoryItem(
        id: 'auto-quiz-1',
        content: 'Quiz on "সাঁতার": played 5 questions, score 4/5',
        category: HubMemoryCategory.activity,
        auto: true,
        subject: 'Physical Science',
        createdAt: DateTime(2026, 12, 2, 14, 30),
        updatedAt: DateTime(2026, 12, 2, 14, 30),
      );
      final memBack = HubMemoryItem.fromJson(
        Map<String, dynamic>.from(mem.toJson()),
      );
      expect(memBack.auto, isTrue);
      expect(memBack.subject, 'Physical Science');
      expect(memBack.category, HubMemoryCategory.activity);
      final manual = HubMemoryItem.fromJson(HubMemoryItem(
              id: 'm',
              content: 'c',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026))
          .toJson());
      expect(manual.auto, isFalse);
    });

    test('activity block: newest first, time-stamped, auto entries only', () {
      final now = DateTime(2026, 12, 2, 14, 30);
      var quiz = HubQuizState.parseAiResponse(_quizJson, topic: 'সাঁতার');
      for (final choice in <int>[1, 0, 1, 1, 1]) {
        quiz = quiz.answer(choice).next();
      }
      expect(quiz.resultsShown, isTrue);
      final block = buildHubRecentActivityBlock(<HubMemoryItem>[
        HubMemoryItem(
          id: 'manual',
          content: 'Prefers short answers',
          createdAt: now,
          updatedAt: now,
        ),
        HubMemoryItem(
          id: 'auto-chat-1',
          content: hubAutoChatMemoryContent(
            subject: 'Life Science',
            question: 'সালোকসংশ্লেষ বুঝিয়ে দাও',
            answer: 'সালোকসংশ্লেষে ক্লোরোফিল সূর্যালোক শোষণ করে।',
          ),
          category: HubMemoryCategory.activity,
          auto: true,
          subject: 'Life Science',
          createdAt: now.subtract(const Duration(minutes: 5)),
          updatedAt: now,
        ),
        HubMemoryItem(
          id: 'auto-quiz-2',
          content: hubAutoQuizMemoryContent(quiz, subject: 'Physical Science'),
          category: HubMemoryCategory.activity,
          auto: true,
          subject: 'Physical Science',
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      expect(block, contains('RECENT STUDY ACTIVITY'));
      expect(block, contains('[2026-12-02 14:30] Quiz · Physical Science'));
      expect(
          block,
          contains('played 5 questions, score 4/5; '
              'missed "Which gas do plants absorb?"'));
      expect(block, contains('[2026-12-02 14:25] Chat · Life Science'));
      expect(block, isNot(contains('Prefers short answers')));
      expect(block.indexOf('14:30'), lessThan(block.indexOf('14:25')));
      expect(buildHubRecentActivityBlock(const <HubMemoryItem>[]), '');
      final system = buildHubEffectiveSystemPrompt(
        baseSystemPrompt: 'BASE',
        selectedMemories: const <HubMemoryItem>[],
        memoryEnabled: true,
        recentActivityBlock: block,
      );
      expect(system, contains('BASE'));
      expect(system, contains('RECENT STUDY ACTIVITY'));
      expect(
        buildHubEffectiveSystemPrompt(
          baseSystemPrompt: 'BASE',
          selectedMemories: const <HubMemoryItem>[],
          memoryEnabled: false,
          recentActivityBlock: block,
        ),
        'BASE',
      );
    });

    test('activity block asks Madam to clear up a missed quiz on this topic',
        () {
      final block = buildHubRecentActivityBlock(<HubMemoryItem>[
        HubMemoryItem(
          id: 'auto-quiz-1',
          content: 'Quiz · Life Science — played 3 questions, score 1/3',
          category: HubMemoryCategory.activity,
          auto: true,
          subject: 'Life Science',
          createdAt: DateTime(2026, 12, 2),
          updatedAt: DateTime(2026, 12, 2),
        ),
      ]);
      expect(block, contains('If a quiz was missed on the topic'));
      expect(block, contains('clear it up before moving on'));
    });
  });

  group('welcome-back revision (hub_chat_engine)', () {
    test('greeting names the days, the question and asks for a recall', () {
      final bn = hubRevisionGreetingText(
          bn: true,
          question: 'সালোকসংশ্লেষ কী?',
          subject: 'জীবনবিজ্ঞান',
          daysAgo: 3);
      expect(bn, contains('আবার স্বাগতম'));
      expect(bn, contains('৩ দিন আগে'));
      expect(bn, contains('“সালোকসংশ্লেষ কী?”'));
      expect(bn, contains('(জীবনবিজ্ঞান)'));
      expect(bn, contains('মনে আছে?'));
      final en = hubRevisionGreetingText(
          bn: false,
          question: 'What is photosynthesis?',
          subject: '',
          daysAgo: 2);
      expect(en, contains('Welcome back'));
      expect(en, contains('2 day(s) ago'));
      expect(en, isNot(contains('()')));
    });

    test('replies: a quiz on that topic (a real quiz intent) and a re-read',
        () {
      final bn = hubRevisionReplies(bn: true, topic: 'সালোকসংশ্লেষ');
      expect(bn.length, 2);
      expect(bn.first.label, '“সালোকসংশ্লেষ” নিয়ে quiz খেলি');
      expect(isHubQuizIntent(bn.first.prompt), isTrue);
      expect(bn.last.label, 'আবার বুঝিয়ে দাও');
      final en = hubRevisionReplies(bn: false, topic: 'Photosynthesis');
      expect(en.first.label, 'Quiz me on “Photosynthesis”');
      expect(isHubQuizIntent(en.first.prompt), isTrue);
      expect(en.last.label, 'Explain it again');
    });
  });
}
