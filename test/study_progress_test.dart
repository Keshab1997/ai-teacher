import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/chat_studio/hub_quiz_models.dart';
import 'package:ai_teacher/models/scan_record.dart';
import 'package:ai_teacher/services/study_progress.dart';
import 'package:flutter_test/flutter_test.dart';

const String _kQuizJson =
    '{"questions":[{"id":1,"prompt":"সাঁতারে কোন চালে হাত ও পা একসাথে নড়ে?","options":["ক্রল","ব্রেস্টস্ট্রোক","বাটারফ্লাই","ফ্রিস্টাইল"],"correct_index":1,"explanation":"ব্রেস্টস্ট্রোক।"},'
    '{"id":2,"prompt":"Which gas do plants absorb?","options":["Oxygen","Nitrogen","Carbon dioxide","Hydrogen"],"correct_index":2,"explanation":"CO2."}]}';

const String _kLongAnswer =
    'সালোকসংশ্লেষ হলো সবুজ উদ্ভিদের আলোর উপস্থিতিতে নিজেদের খাদ্য তৈরি করার প্রক্রিয়া। '
    'এতে ক্লোরোফিল সূর্যালোক শোষণ করে, পানি ও কার্বন ডাই-অক্সাইড থেকে গ্লুকোজ তৈরি হয় এবং অক্সিজেন বের হয়।';

final DateTime _now = DateTime(2026, 12, 2, 9, 30);

/// A quiz on [topic] with [wrong] of its two questions answered wrongly.
HubChatTurn _quizTurn(String id, DateTime at,
    {required String topic, required int wrong, String subject = ''}) {
  var quiz =
      HubQuizState.parseAiResponse(_kQuizJson, topic: topic, subject: subject);
  quiz = quiz.answer(wrong > 0 ? 0 : 1).next();
  quiz = quiz.answer(wrong > 1 ? 0 : 2).next();
  return HubChatTurn(
    id: id,
    role: HubTurnRole.assistant,
    content: 'intro',
    createdAt: at,
    quiz: quiz,
  );
}

HubChatSession _session(String id, String subject, List<HubChatTurn> turns) =>
    HubChatSession(
      id: id,
      title: id,
      subject: subject,
      createdAt: turns.first.createdAt,
      updatedAt: turns.last.createdAt,
      messages: turns,
    );

void main() {
  group('computeStudyProgress', () {
    test('empty history: one start step, no streak, nothing this week', () {
      final snap =
          computeStudyProgress(sessions: const <HubChatSession>[], now: _now);
      expect(snap.hasAnyActivity, isFalse);
      expect(snap.streakDays, 0);
      expect(snap.days, hasLength(7));
      expect(snap.days.every((d) => !d.isActive), isTrue);
      expect(snap.suggestions.single.kind, StudyPlanStepKind.start);
      expect(snap.suggestions.single.prompt, '');
      expect(snap.suggestions.single.title, 'প্রথম প্রশ্ন করো');
      final en = computeStudyProgress(
          sessions: const <HubChatSession>[], now: _now, bn: false);
      expect(en.suggestions.single.title, 'Ask your first question');
    });

    test(
        'explanations and quizzes land on their days; streak counts back from today',
        () {
      final sessions = <HubChatSession>[
        _session('s1', 'Life Science', <HubChatTurn>[
          HubChatTurn(
              id: 'u',
              role: HubTurnRole.user,
              content: 'সালোকসংশ্লেষ কী?',
              createdAt: DateTime(2026, 11, 30, 18)),
          HubChatTurn(
              id: 'a',
              role: HubTurnRole.assistant,
              content: _kLongAnswer,
              createdAt: DateTime(2026, 11, 30, 18, 1)),
        ]),
        _session('s2', 'Physical Science', <HubChatTurn>[
          HubChatTurn(
              id: 'u2',
              role: HubTurnRole.user,
              content: 'সাঁতার নিয়ে গেম খেলি',
              createdAt: DateTime(2026, 12, 1, 7)),
          _quizTurn('q', DateTime(2026, 12, 1, 7, 1),
              topic: 'সাঁতার', wrong: 1),
          // A quiz nobody answered is not activity.
          HubChatTurn(
            id: 'q2',
            role: HubTurnRole.assistant,
            content: 'intro',
            createdAt: DateTime(2026, 12, 1, 8),
            quiz: HubQuizState.parseAiResponse(_kQuizJson, topic: 'ফুটবল'),
          ),
        ]),
      ];
      final snap = computeStudyProgress(sessions: sessions, now: _now);
      final byDay = {for (final d in snap.days) d.day.day: d};
      expect(byDay[30]!.explanations, 1);
      expect(byDay[1]!.quizzes, 1);
      expect(byDay[1]!.questions, 2);
      expect(byDay[1]!.correct, 1);
      expect(snap.today.isActive, isFalse);
      // Today untouched → the streak is counted from yesterday.
      expect(snap.streakDays, 2);
      expect(snap.questionsThisWeek, 2);
      expect(snap.correctThisWeek, 1);
      expect(snap.accuracyThisWeek, closeTo(0.5, 1e-9));
      expect(
          snap.subjectsThisWeek, <String>['Life Science', 'Physical Science']);
      expect(snap.lastTopic, 'সালোকসংশ্লেষ কী?');
      expect(snap.lastTopicSubject, 'Life Science');
      expect(snap.daysSinceLastTopic(_now), 2);
      expect(snap.weakTopic, 'সাঁতার');
      expect(snap.weakSubject, 'Physical Science');
      expect(snap.weakMisses, 1);
    });

    test('today counts towards the streak; the kit number wins when given', () {
      final sessions = <HubChatSession>[
        _session('s', 'History', <HubChatTurn>[
          HubChatTurn(
              id: 'u',
              role: HubTurnRole.user,
              content: 'x',
              createdAt: DateTime(2026, 12, 2, 8)),
          HubChatTurn(
              id: 'a',
              role: HubTurnRole.assistant,
              content: _kLongAnswer,
              createdAt: DateTime(2026, 12, 2, 8)),
        ]),
      ];
      final own = computeStudyProgress(sessions: sessions, now: _now);
      expect(own.today.isActive, isTrue);
      expect(own.streakDays, 1);
      final kit = computeStudyProgress(
          sessions: sessions, streakDaysOverride: 7, now: _now);
      expect(kit.streakDays, 7);
    });

    test('weak topic is the one with the most misses in the last 14 days', () {
      final sessions = <HubChatSession>[
        _session('a', 'Physical Science', <HubChatTurn>[
          _quizTurn('q1', DateTime(2026, 11, 28), topic: 'আলো', wrong: 1),
        ]),
        _session('b', 'Physical Science', <HubChatTurn>[
          _quizTurn('q2', DateTime(2026, 11, 29), topic: 'শব্দ', wrong: 2),
          _quizTurn('q3', DateTime(2026, 12, 1), topic: 'আলো', wrong: 1),
        ]),
        // Older than two weeks: ignored.
        _session('c', 'Life Science', <HubChatTurn>[
          _quizTurn('q4', DateTime(2026, 11, 10), topic: 'কোষ', wrong: 2),
        ]),
      ];
      final snap = computeStudyProgress(sessions: sessions, now: _now);
      expect(snap.weakTopic, 'আলো');
      expect(snap.weakMisses, 2);
      final step = snap.suggestions.first;
      expect(step.kind, StudyPlanStepKind.reviseMisses);
      expect(step.subject, 'Physical Science');
      expect(step.prompt, '“আলো” নিয়ে গেম খেলি');
    });

    test(
        'suggestions: misses first, then last lesson (if different), then an '
        'untouched subject, never more than three', () {
      final sessions = <HubChatSession>[
        _session('a', 'Life Science', <HubChatTurn>[
          HubChatTurn(
              id: 'u',
              role: HubTurnRole.user,
              content: 'সালোকসংশ্লেষ কী?',
              createdAt: DateTime(2026, 12, 1, 10)),
          HubChatTurn(
              id: 'x',
              role: HubTurnRole.assistant,
              content: _kLongAnswer,
              createdAt: DateTime(2026, 12, 1, 10)),
        ]),
        _session('b', 'Physical Science', <HubChatTurn>[
          _quizTurn('q', DateTime(2026, 11, 30), topic: 'সাঁতার', wrong: 2),
        ]),
      ];
      final snap = computeStudyProgress(
        sessions: sessions,
        profileSubjects: <String>[
          'Life Science',
          'Physical Science',
          'History',
          'Geography'
        ],
        now: _now,
      );
      expect(snap.untouchedSubject, 'History');
      expect(snap.suggestions.map((s) => s.kind).toList(), <StudyPlanStepKind>[
        StudyPlanStepKind.reviseMisses,
        StudyPlanStepKind.reviseRecent,
        StudyPlanStepKind.newSubject,
      ]);
      expect(snap.suggestions[0].title, contains('সাঁতার'));
      expect(snap.suggestions[1].title, contains('সালোকসংশ্লেষ কী?'));
      expect(snap.suggestions[1].detail, contains('১ দিন আগে'));
      expect(snap.suggestions[2].title, 'নতুন বিষয়: ইতিহাস');
      expect(snap.suggestions[2].prompt, contains('ইতিহাস থেকে'));
      expect(snap.plannedMinutes, 11);

      // Same topic missed and last explained → one step, not two.
      final same = computeStudyProgress(
        sessions: <HubChatSession>[
          _session('a', 'Life Science', <HubChatTurn>[
            HubChatTurn(
                id: 'u',
                role: HubTurnRole.user,
                content: 'সাঁতার',
                createdAt: DateTime(2026, 12, 1)),
            HubChatTurn(
                id: 'x',
                role: HubTurnRole.assistant,
                content: _kLongAnswer,
                createdAt: DateTime(2026, 12, 1)),
          ]),
          _session('b', 'Physical Science', <HubChatTurn>[
            _quizTurn('q', DateTime(2026, 11, 30), topic: 'সাঁতার', wrong: 1),
          ]),
        ],
        now: _now,
      );
      expect(same.suggestions.map((s) => s.kind), <StudyPlanStepKind>[
        StudyPlanStepKind.reviseMisses,
        StudyPlanStepKind.practice,
      ]);
      expect(same.suggestions[1].subject, 'Life Science');
    });

    test('a student with activity but no topic gets a practice step', () {
      final snap = computeStudyProgress(
        sessions: const <HubChatSession>[],
        scans: <ScanRecord>[
          ScanRecord(
            id: 's',
            subject: 'Mathematics',
            title: 'p1',
            source: 'camera',
            extractedText: 'text',
            explanation: '',
            pageNumber: 1,
            createdAtIso: DateTime(2026, 12, 1).toIso8601String(),
          ),
        ],
        now: _now,
        bn: false,
      );
      expect(snap.hasAnyActivity, isTrue);
      expect(snap.days[5].other, 1);
      expect(snap.streakDays, 1);
      // The scanned page names the subject, so the practice step does too.
      final step = snap.suggestions.single;
      expect(step.kind, StudyPlanStepKind.practice);
      expect(step.title, 'Play a quiz: Mathematics');
      expect(step.prompt, 'Play a quiz on Mathematics');
      expect(step.subject, 'Mathematics');
    });

    test(
        'one-line replies, chip prompts and streaming placeholders are not lessons',
        () {
      final sessions = <HubChatSession>[
        _session('s', '', <HubChatTurn>[
          HubChatTurn(
              id: 'u',
              role: HubTurnRole.user,
              content: 'ধন্যবাদ',
              createdAt: DateTime(2026, 12, 1)),
          HubChatTurn(
              id: 'a',
              role: HubTurnRole.assistant,
              content: 'ঠিক আছে!',
              createdAt: DateTime(2026, 12, 1)),
          HubChatTurn(
            id: 'ask',
            role: HubTurnRole.assistant,
            content:
                'কোন বিষয়ে খেলবে? একটা বিষয় বেছে নাও, প্রশ্নগুলো সেটার উপরেই আনব।',
            createdAt: DateTime(2026, 12, 1),
            replies: const <HubQuickReply>[
              HubQuickReply(label: 'বিজ্ঞান', prompt: 'বিজ্ঞান নিয়ে গেম খেলি')
            ],
          ),
        ]),
      ];
      final snap = computeStudyProgress(sessions: sessions, now: _now);
      expect(snap.hasAnyActivity, isFalse);
      expect(snap.lastTopic, isNull);
    });

    test('long questions are shortened for the tile title', () {
      final long = List<String>.generate(
          8, (i) => 'শব্দের ধরন ও প্রতিধ্বনি নিয়ে প্রশ্ন $i').join(' ');
      final sessions = <HubChatSession>[
        _session('s', 'Physical Science', <HubChatTurn>[
          HubChatTurn(
              id: 'u',
              role: HubTurnRole.user,
              content: long,
              createdAt: DateTime(2026, 12, 1)),
          HubChatTurn(
              id: 'a',
              role: HubTurnRole.assistant,
              content: _kLongAnswer,
              createdAt: DateTime(2026, 12, 1)),
        ]),
      ];
      final snap = computeStudyProgress(sessions: sessions, now: _now);
      expect(snap.lastTopic!.length, lessThanOrEqualTo(41));
      expect(snap.lastTopic, endsWith('…'));
      expect(snap.lastTopic, startsWith('শব্দের ধরন'));
    });
  });
}
