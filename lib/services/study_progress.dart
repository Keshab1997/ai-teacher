import 'package:bangla_kit/bangla_kit.dart';

import '../chat_studio/hub_chat_models.dart';
import '../models/homework_task.dart';
import '../models/scan_record.dart';
import '../models/study_memory.dart';
import 'subject_catalog.dart';

/// What kind of nudge a [StudyPlanStep] is — drives the tile icon.
enum StudyPlanStepKind {
  start,
  reviseMisses,
  reviseRecent,
  newSubject,
  practice
}

/// One thing the student can do next, sized to a few minutes, with the Chat
/// Studio request it hands over. Text is already in the student's language.
class StudyPlanStep {
  const StudyPlanStep({
    required this.kind,
    required this.title,
    required this.detail,
    required this.subject,
    required this.prompt,
    required this.minutes,
  });

  final StudyPlanStepKind kind;
  final String title;
  final String detail;

  /// Canonical subject the request belongs to ('' when unknown).
  final String subject;

  /// Sentence Chat Studio starts with ('' = open the composer empty).
  final String prompt;
  final int minutes;

  String get id => '${kind.name}·$subject·$prompt';
}

/// Everything that happened on one calendar day (local time).
class StudyDayActivity {
  const StudyDayActivity({
    required this.day,
    this.explanations = 0,
    this.quizzes = 0,
    this.questions = 0,
    this.correct = 0,
    this.other = 0,
  });

  /// Date-only (local) — compare with `sameDay`, never by identity.
  final DateTime day;
  final int explanations;
  final int quizzes;
  final int questions;
  final int correct;

  /// Scans, homework and pinned notes — activity without a topic.
  final int other;

  int get total => explanations + quizzes + other;
  bool get isActive => total > 0;

  StudyDayActivity add({
    int explanations = 0,
    int quizzes = 0,
    int questions = 0,
    int correct = 0,
    int other = 0,
  }) =>
      StudyDayActivity(
        day: day,
        explanations: this.explanations + explanations,
        quizzes: this.quizzes + quizzes,
        questions: this.questions + questions,
        correct: this.correct + correct,
        other: this.other + other,
      );
}

/// The "আজ কী পড়ব?" picture of one student, built from what is already on
/// the device (Chat Studio sessions, scans, homework, study memory). Nothing
/// here is a diagnosis of ability — it is a log of what was done, and a few
/// suggestions for today.
class StudyProgressSnapshot {
  const StudyProgressSnapshot({
    required this.days,
    required this.streakDays,
    required this.goalDoneToday,
    required this.hasAnyActivity,
    required this.subjectsThisWeek,
    required this.questionsThisWeek,
    required this.correctThisWeek,
    required this.explanationsThisWeek,
    required this.lastTopic,
    required this.lastTopicSubject,
    required this.lastTopicAt,
    required this.weakTopic,
    required this.weakSubject,
    required this.weakMisses,
    required this.weakAt,
    required this.untouchedSubject,
    required this.suggestions,
  });

  /// Seven consecutive days, oldest first, today last.
  final List<StudyDayActivity> days;
  StudyDayActivity get today => days.last;

  /// Days in a row with any activity, ending today (or yesterday if today is
  /// still untouched).
  final int streakDays;

  /// The daily goal is one question or one quiz. Follows the streak kit's
  /// own record when it is available, so the card never disagrees with the
  /// 🔥 chip in the header.
  final bool goalDoneToday;
  final bool hasAnyActivity;

  final List<String> subjectsThisWeek;
  final int questionsThisWeek;
  final int correctThisWeek;
  final int explanationsThisWeek;

  /// Last topic Madam explained (the student's own words, shortened).
  final String? lastTopic;
  final String lastTopicSubject;
  final DateTime? lastTopicAt;

  /// Topic with the most quiz misses in the last two weeks.
  final String? weakTopic;
  final String weakSubject;
  final int weakMisses;
  final DateTime? weakAt;

  /// A subject from the student's profile with no activity this week.
  final String? untouchedSubject;

  /// Up to three, most useful first.
  final List<StudyPlanStep> suggestions;

  int get plannedMinutes =>
      suggestions.fold<int>(0, (sum, s) => sum + s.minutes);

  /// 0..1, null when no quiz question was answered this week.
  double? get accuracyThisWeek =>
      questionsThisWeek == 0 ? null : correctThisWeek / questionsThisWeek;

  int daysSinceLastTopic(DateTime now) {
    final at = lastTopicAt;
    if (at == null) return 0;
    return DateTime(now.year, now.month, now.day)
        .difference(DateTime(at.year, at.month, at.day))
        .inDays;
  }
}

bool sameStudyDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime studyDayOnly(DateTime t) => DateTime(t.year, t.month, t.day);

class _StudyEvent {
  const _StudyEvent({
    required this.at,
    this.subject = '',
    this.topic = '',
    this.explanations = 0,
    this.quizzes = 0,
    this.questions = 0,
    this.correct = 0,
    this.misses = 0,
    this.other = 0,
  });

  final DateTime at;
  final String subject;
  final String topic;
  final int explanations;
  final int quizzes;
  final int questions;
  final int correct;
  final int misses;
  final int other;

  bool get isQuiz => quizzes > 0;
}

String _shortTopic(String raw, [int max = 40]) {
  final clean = raw
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[^\p{L}\p{N}]+', unicode: true), '')
      .trim();
  if (clean.isEmpty) return '';
  if (clean.length <= max) return clean;
  final cut = clean.substring(0, max);
  final lastSpace = cut.lastIndexOf(' ');
  return '${(lastSpace > 16 ? cut.substring(0, lastSpace) : cut).trimRight()}…';
}

/// Sentence that turns Chat Studio into a quiz on [topic].
String studyQuizPrompt(String topic, {required bool bn}) =>
    bn ? '“$topic” নিয়ে গেম খেলি' : 'Play a quiz on “$topic”';

/// Builds the snapshot. [sessions] are the Chat Studio sessions (explanations
/// and quizzes carry their topics), [scans] / [homework] / [memories] are the
/// other things a student did, [profileSubjects] the subjects they study.
/// [streakDaysOverride] / [todayDoneOverride] are the streak kit's values when
/// it is available, so the card agrees with the chip in the header.
StudyProgressSnapshot computeStudyProgress({
  required List<HubChatSession> sessions,
  List<ScanRecord> scans = const <ScanRecord>[],
  List<HomeworkTask> homework = const <HomeworkTask>[],
  List<StudyMemory> memories = const <StudyMemory>[],
  List<String> profileSubjects = const <String>[],
  int? streakDaysOverride,
  bool? todayDoneOverride,
  DateTime? now,
  bool bn = true,
}) {
  final today = studyDayOnly(now ?? DateTime.now());
  final events = <_StudyEvent>[];

  for (final session in sessions) {
    final sessionSubject = session.subject.trim();
    String pendingQuestion = '';
    for (final turn in session.messages) {
      if (turn.role == HubTurnRole.user) {
        pendingQuestion = turn.content;
        continue;
      }
      if (turn.role != HubTurnRole.assistant) continue;
      final quiz = turn.quiz;
      if (quiz != null) {
        if (quiz.answers.isEmpty) continue;
        events.add(_StudyEvent(
          at: turn.createdAt,
          subject: quiz.subject.trim().isNotEmpty
              ? quiz.subject.trim()
              : sessionSubject,
          topic: quiz.topic.trim(),
          quizzes: 1,
          questions: quiz.answers.length,
          correct: quiz.score,
          misses: quiz.missed.length,
        ));
        continue;
      }
      if (turn.replies.isNotEmpty || turn.content.trim().length < 40) continue;
      events.add(_StudyEvent(
        at: turn.createdAt,
        subject: sessionSubject,
        topic: _shortTopic(pendingQuestion),
        explanations: 1,
      ));
    }
  }
  for (final scan in scans) {
    final at = scan.createdAt;
    if (at.millisecondsSinceEpoch > 0) {
      events.add(_StudyEvent(at: at, subject: scan.subject.trim(), other: 1));
    }
  }
  for (final task in homework) {
    final at = DateTime.tryParse(task.createdAtIso);
    if (at != null) {
      events.add(_StudyEvent(at: at, subject: task.subject.trim(), other: 1));
    }
  }
  for (final memory in memories) {
    final at = DateTime.tryParse(memory.createdAtIso);
    if (at != null) {
      events.add(_StudyEvent(at: at, subject: memory.subject.trim(), other: 1));
    }
  }
  events.sort((a, b) => a.at.compareTo(b.at));

  // ---- per-day buckets for the last 7 days -------------------------------
  final firstDay = today.subtract(const Duration(days: 6));
  String keyOf(DateTime t) => '${t.year}-${t.month}-${t.day}';
  final byDay = <String, StudyDayActivity>{
    for (var i = 6; i >= 0; i--)
      keyOf(today.subtract(Duration(days: i))):
          StudyDayActivity(day: today.subtract(Duration(days: i))),
  };

  final weekEvents = <_StudyEvent>[];
  final activeDays = <String>{};
  for (final e in events) {
    final day = studyDayOnly(e.at);
    if (!day.isBefore(firstDay)) {
      weekEvents.add(e);
      final cur = byDay[keyOf(day)]!;
      byDay[keyOf(day)] = cur.add(
        explanations: e.explanations,
        quizzes: e.quizzes,
        questions: e.questions,
        correct: e.correct,
        other: e.other,
      );
    }
    activeDays.add(keyOf(day));
  }
  final days = <StudyDayActivity>[
    for (var i = 6; i >= 0; i--)
      byDay[keyOf(today.subtract(Duration(days: i)))]!,
  ];

  // ---- streak --------------------------------------------------------------
  var streak = 0;
  if (streakDaysOverride != null) {
    streak = streakDaysOverride;
  } else {
    var cursor = activeDays.contains(keyOf(today))
        ? today
        : today.subtract(const Duration(days: 1));
    while (activeDays.contains(keyOf(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
  }

  // ---- this week -------------------------------------------------------------
  var questions = 0, correct = 0, explanations = 0;
  final subjectsOrdered = <String>[];
  for (final e in weekEvents) {
    questions += e.questions;
    correct += e.correct;
    explanations += e.explanations;
    final s = SubjectCatalog.canonical(e.subject);
    if (s.isNotEmpty && !subjectsOrdered.contains(s)) subjectsOrdered.add(s);
  }

  // ---- last explained topic --------------------------------------------------
  String? lastTopic;
  var lastTopicSubject = '';
  DateTime? lastTopicAt;
  for (final e in events.reversed) {
    if (e.explanations > 0 && e.topic.isNotEmpty) {
      lastTopic = e.topic;
      lastTopicSubject = SubjectCatalog.canonical(e.subject);
      lastTopicAt = e.at;
      break;
    }
  }

  // ---- weakest topic: most quiz misses in the last 14 days ------------------
  final twoWeeksAgo = today.subtract(const Duration(days: 13));
  final missTotals = <String, int>{};
  final missInfo = <String, _StudyEvent>{};
  for (final e in events.reversed) {
    if (!e.isQuiz || e.topic.trim().isEmpty || e.misses == 0) continue;
    if (studyDayOnly(e.at).isBefore(twoWeeksAgo)) continue;
    final k = e.topic.trim().toLowerCase();
    missTotals[k] = (missTotals[k] ?? 0) + e.misses;
    missInfo.putIfAbsent(k, () => e);
  }
  String? weakTopic;
  var weakSubject = '';
  var weakMisses = 0;
  DateTime? weakAt;
  if (missTotals.isNotEmpty) {
    // Most misses wins; on a tie, the one touched most recently.
    final best = missTotals.entries.reduce((a, b) {
      if (a.value != b.value) return a.value > b.value ? a : b;
      return missInfo[a.key]!.at.isAfter(missInfo[b.key]!.at) ? a : b;
    });
    weakTopic = missInfo[best.key]!.topic.trim();
    weakSubject = SubjectCatalog.canonical(missInfo[best.key]!.subject);
    weakMisses = best.value;
    weakAt = missInfo[best.key]!.at;
  }

  // ---- a profile subject not touched this week -----------------------------
  final weekSubjects = subjectsOrdered.map((s) => s.toLowerCase()).toSet();
  final lastSubject = <String>[
    lastTopicSubject,
    weakSubject,
    ...subjectsOrdered,
  ].firstWhere((s) => s.isNotEmpty, orElse: () => '');
  String? untouched;
  for (final raw in profileSubjects) {
    final s = SubjectCatalog.canonical(raw);
    if (s.isEmpty) continue;
    if (!weekSubjects.contains(s.toLowerCase())) {
      untouched = s;
      break;
    }
  }

  // ---- suggestions --------------------------------------------------------
  String label(String subject) =>
      subject.isEmpty ? '' : SubjectCatalog.label(subject, bn);
  final suggestions = <StudyPlanStep>[];
  void add(StudyPlanStep s) {
    if (suggestions.length >= 3) return;
    suggestions.add(s);
  }

  if (events.isEmpty) {
    add(StudyPlanStep(
      kind: StudyPlanStepKind.start,
      title: bn ? 'প্রথম প্রশ্ন করো' : 'Ask your first question',
      detail: bn
          ? 'যেটা বুঝছ না, সেটা লিখে দাও — দীপা ম্যাডাম সহজ করে বুঝিয়ে দেবেন'
          : 'Write what confuses you — Deepa explains it simply',
      subject: '',
      prompt: '',
      minutes: 2,
    ));
  } else {
    final t = lastTopic;
    final weakAgo =
        weakAt == null ? 0 : today.difference(studyDayOnly(weakAt)).inDays;
    if (weakTopic != null) {
      add(StudyPlanStep(
        kind: StudyPlanStepKind.reviseMisses,
        title: bn ? 'আবার শিখো: “$weakTopic”' : 'Retry: “$weakTopic”',
        detail: bn
            ? '${BanglaDigits.toBangla(weakMisses)}টা ভুল হয়েছিল${weakAgo > 0 ? ' (${BanglaDigits.toBangla(weakAgo)} দিন আগে)' : ''} — নতুন প্রশ্নে দেখো'
            : 'You missed ${BanglaDigits.toBangla(weakMisses)} there${weakAgo > 0 ? ' ($weakAgo day(s) ago)' : ''} — try new questions',
        subject: weakSubject,
        prompt: studyQuizPrompt(weakTopic, bn: bn),
        minutes: 3,
      ));
    }
    if (t != null &&
        (weakTopic == null || t.toLowerCase() != weakTopic.toLowerCase())) {
      final ago = lastTopicAt == null
          ? 0
          : today.difference(studyDayOnly(lastTopicAt)).inDays;
      add(StudyPlanStep(
        kind: StudyPlanStepKind.reviseRecent,
        title: bn ? 'Revision: “$t”' : 'Revise: “$t”',
        detail: bn
            ? (ago == 0
                ? 'আজ পড়েছ — ৩ মিনিটের ছোট quiz-এ মনে রাখো'
                : '${BanglaDigits.toBangla(ago)} দিন আগে পড়েছিলে — ৩ মিনিটের ছোট quiz')
            : (ago == 0
                ? 'Studied today — a 3-minute quiz to lock it in'
                : 'Studied ${BanglaDigits.toBangla(ago)} day(s) ago — a 3-minute quiz'),
        subject: lastTopicSubject,
        prompt: studyQuizPrompt(t, bn: bn),
        minutes: 3,
      ));
    }
    if (untouched != null) {
      add(StudyPlanStep(
        kind: StudyPlanStepKind.newSubject,
        title:
            bn ? 'নতুন বিষয়: ${label(untouched)}' : 'New subject: $untouched',
        detail: bn
            ? 'এই সপ্তাহে ধরোনি — ৫ মিনিটে একটা গুরুত্বপূর্ণ টপিক'
            : 'Not touched this week — 5 minutes on one key topic',
        subject: untouched,
        prompt: bn
            ? '${label(untouched)} থেকে একটা গুরুত্বপূর্ণ টপিক সহজ করে ধাপে ধাপে বুঝিয়ে দাও।'
            : 'Teach me one important topic from $untouched, step by step.',
        minutes: 5,
      ));
    }
    if (suggestions.length < 2) {
      final s = lastSubject;
      add(StudyPlanStep(
        kind: StudyPlanStepKind.practice,
        title: s.isEmpty
            ? (bn ? 'একটা quiz খেলো' : 'Play a quiz')
            : (bn ? 'Quiz খেলো: ${label(s)}' : 'Play a quiz: $s'),
        detail: bn
            ? 'যা পড়েছ তার উপর ৫টা প্রশ্ন — সাথে সাথে উত্তর মিলবে'
            : '5 questions on what you studied, graded instantly',
        subject: s,
        prompt: s.isEmpty
            ? (bn ? 'গেম খেলি' : 'Play a quiz')
            : (bn ? '${label(s)} নিয়ে গেম খেলি' : 'Play a quiz on $s'),
        minutes: 3,
      ));
    }
  }

  return StudyProgressSnapshot(
    days: days,
    streakDays: streak,
    goalDoneToday: todayDoneOverride ?? days.last.isActive,
    hasAnyActivity: events.isNotEmpty,
    subjectsThisWeek: subjectsOrdered,
    questionsThisWeek: questions,
    correctThisWeek: correct,
    explanationsThisWeek: explanations,
    lastTopic: lastTopic,
    lastTopicSubject: lastTopicSubject,
    lastTopicAt: lastTopicAt,
    weakTopic: weakTopic,
    weakSubject: weakSubject,
    weakMisses: weakMisses,
    weakAt: weakAt,
    untouchedSubject: untouched,
    suggestions: suggestions,
  );
}
