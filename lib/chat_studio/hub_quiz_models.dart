import 'dart:math' as math;

import 'package:smart_core/smart_core.dart';

import '../models/homework_task.dart';

/// Interactive MCQ quiz attached to one assistant turn in Chat Studio.
///
/// The whole quiz (questions + correct indices + explanations) arrives in a
/// single JSON reply, so **grading is local**: tapping an option never calls
/// the model, and auto-trim cannot make Madam "forget" which option was right
/// the way the old free-text quiz did. What the model sees on later turns is
/// [apiSummary] (kept on `HubChatTurn.apiText`), a few tokens instead of the
/// full JSON.
class HubQuizState {
  const HubQuizState({
    required this.topic,
    required this.questions,
    this.answers = const <int, int>{},
    this.index = 0,
    this.resultsShown = false,
    this.source = '',
    this.subject = '',
  });

  /// Short topic label shown in the card header ("সাঁতার", "Photosynthesis").
  final String topic;

  /// What the questions were built from — `chat` (Madam's explanation in this
  /// conversation), `doc` (the open document) or `topic` (the named topic) —
  /// kept for the automatic memory line so the model later knows what this
  /// quiz followed.
  final String source;

  /// Subject the quiz was set in ('' when unknown); carried on the state so a
  /// retry or a later bare request in a subject-less session stays on it.
  final String subject;
  final List<HomeworkQuestion> questions;

  /// question id → chosen option index (only answered questions present).
  final Map<int, int> answers;
  final int index;

  /// True once the student pressed "see result" after the last question — the
  /// last answer's feedback is shown first, the scorecard only after that.
  final bool resultsShown;

  static const int defaultQuestionCount = 5;

  bool get isEmpty => questions.isEmpty;
  HomeworkQuestion get current =>
      questions[index.clamp(0, math.max(0, questions.length - 1))];
  bool get isAnswered => !isEmpty && answers.containsKey(current.id);
  int? get chosen => answers[current.id];
  bool get isFinished => !isEmpty && answers.length >= questions.length;
  int get score =>
      questions.where((q) => answers[q.id] == q.correctIndex).length;

  /// Questions the student answered wrongly (unanswered ones are not misses —
  /// the quiz may still be in progress).
  List<HomeworkQuestion> get missed => questions
      .where(
          (q) => answers.containsKey(q.id) && answers[q.id] != q.correctIndex)
      .toList();

  /// Records [optionIndex] for the current question. Ignored once the question
  /// is answered (the card reveals the right answer, so a second tap would
  /// be cheating) or when the quiz is already finished.
  HubQuizState answer(int optionIndex) {
    if (isEmpty || resultsShown || isAnswered) return this;
    final q = current;
    if (optionIndex < 0 || optionIndex >= q.options.length) return this;
    return HubQuizState(
      topic: topic,
      questions: questions,
      answers: <int, int>{...answers, q.id: optionIndex},
      index: index,
      source: source,
      subject: subject,
    );
  }

  /// Moves to the next unanswered question. When the current one was the last
  /// unanswered, this reveals the scorecard ([resultsShown]) instead.
  HubQuizState next() {
    if (isEmpty || resultsShown) return this;
    var i = index + 1;
    while (i < questions.length && answers.containsKey(questions[i].id)) {
      i++;
    }
    if (i >= questions.length) {
      return HubQuizState(
        topic: topic,
        questions: questions,
        answers: answers,
        index: questions.length - 1,
        resultsShown: true,
        source: source,
        subject: subject,
      );
    }
    return HubQuizState(
      topic: topic,
      questions: questions,
      answers: answers,
      index: i,
      source: source,
      subject: subject,
    );
  }

  /// Same questions, answers cleared, options reshuffled (correct index
  /// remapped) so "play again" feels fresh without spending another credit.
  HubQuizState restart({int? seed}) {
    final rng = math.Random(seed ?? DateTime.now().microsecondsSinceEpoch);
    final reshuffled = <HomeworkQuestion>[];
    for (final q in questions) {
      final order = List<int>.generate(q.options.length, (i) => i)
        ..shuffle(rng);
      reshuffled.add(HomeworkQuestion(
        id: q.id,
        prompt: q.prompt,
        hint: q.hint,
        options: [for (final i in order) q.options[i]],
        correctIndex: order.indexOf(q.correctIndex ?? 0),
        explanation: q.explanation,
      ));
    }
    return HubQuizState(
      topic: topic,
      questions: reshuffled,
      source: source,
      subject: subject,
    );
  }

  /// Compact transcript line the model receives for this turn on later calls.
  String apiSummary({required bool bn}) {
    if (isEmpty) {
      return bn
          ? '[ইন্টারঅ্যাক্টিভ কুইজ — খালি]'
          : '[Interactive quiz — empty]';
    }
    String n(int v) => bn ? BanglaDigits.toBangla(v) : '$v';
    final buf = StringBuffer()
      ..write(bn ? '[ইন্টারঅ্যাক্টিভ কুইজ · ' : '[Interactive quiz · ')
      ..write('${n(questions.length)} MCQ')
      ..write(bn ? ' · বিষয়: ' : ' · topic: ')
      ..write(topic)
      ..write(' · ')
      ..write(bn ? 'উত্তর দিয়েছে ' : 'answered ')
      ..write('${n(answers.length)}/${n(questions.length)}');
    if (isFinished) {
      buf
        ..write(bn ? ' · স্কোর ' : ' · score ')
        ..write('${n(score)}/${n(questions.length)}');
    }
    final wrong = missed;
    String short(String s) {
      final t = s.trim();
      return t.length <= 90 ? t : '${t.substring(0, 90).trim()}…';
    }

    if (wrong.isNotEmpty) {
      buf.write(bn ? ' · ভুল: ' : ' · missed: ');
      buf.write(wrong.map((q) {
        final c = answers[q.id];
        final chose = c == null
            ? (bn ? 'উত্তর দেয়নি' : 'no answer')
            : (bn
                ? '${BanglaDigits.toBangla(c + 1)} নম্বর বেছেছে, সঠিক ${BanglaDigits.toBangla((q.correctIndex ?? 0) + 1)}'
                : 'chose ${c + 1}, correct ${(q.correctIndex ?? 0) + 1}');
        return 'Q${q.id} "${short(q.prompt)}" ($chose)';
      }).join('; '));
    }
    buf.write(']');
    return buf.toString();
  }

  // Serialised by hand: `HomeworkQuestion.toJson` only writes options for
  // strict 4-option MCQs and its parser rejects empty explanations, while a
  // chat quiz may legitimately carry 2–3 options or no explanation.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'topic': topic,
        'questions': questions
            .map((q) => <String, dynamic>{
                  'id': q.id,
                  'prompt': q.prompt,
                  'options': q.options,
                  'correct_index': q.correctIndex ?? 0,
                  'explanation': q.explanation,
                })
            .toList(),
        'answers': answers.map((k, v) => MapEntry('$k', v)),
        'index': index,
        if (resultsShown) 'results_shown': true,
        if (source.isNotEmpty) 'source': source,
        if (subject.isNotEmpty) 'subject': subject,
      };

  factory HubQuizState.fromJson(Map<String, dynamic> json) {
    final questions = <HomeworkQuestion>[];
    final rawQuestions = json['questions'];
    for (final row
        in (rawQuestions is List ? rawQuestions : const <dynamic>[])) {
      if (row is! Map) continue;
      final rawOptions = row['options'];
      final options = (rawOptions is List ? rawOptions : const <dynamic>[])
          .map((o) => '$o'.trim())
          .where((o) => o.isNotEmpty)
          .toList();
      final correct = row['correct_index'];
      if (options.isEmpty ||
          correct is! int ||
          correct < 0 ||
          correct >= options.length) {
        continue;
      }
      questions.add(HomeworkQuestion(
        id: (row['id'] as num?)?.toInt() ?? questions.length + 1,
        prompt: '${row['prompt'] ?? ''}',
        hint: '',
        options: options,
        correctIndex: correct,
        explanation: '${row['explanation'] ?? ''}',
      ));
    }
    final rawAnswers = json['answers'];
    final answers = <int, int>{};
    if (rawAnswers is Map) {
      rawAnswers.forEach((k, v) {
        final id = int.tryParse('$k');
        final choice = v is int ? v : int.tryParse('$v');
        if (id != null && choice != null) answers[id] = choice;
      });
    }
    final index = (json['index'] as num?)?.toInt() ?? 0;
    return HubQuizState(
      topic: json['topic'] as String? ?? '',
      questions: questions,
      answers: answers,
      index: index,
      resultsShown: json['results_shown'] == true,
      source: json['source'] as String? ?? '',
      subject: json['subject'] as String? ?? '',
    );
  }

  /// Parses the model's JSON-only reply. Lenient on purpose: accepts an
  /// optional ```json fence, 2–4 distinct options per question (the prompt
  /// asks for 4), any id order (renumbered 1..n), and a missing explanation.
  /// Throws [FormatException] when there is nothing usable.
  static HubQuizState parseAiResponse(
    String raw, {
    required String topic,
    String subject = '',
    String source = '',
  }) {
    Map<String, dynamic> decoded;
    try {
      decoded = homeworkJson(raw);
    } on FormatException {
      rethrow;
    } catch (_) {
      // Prose or a JSON array instead of an object.
      throw const FormatException('Quiz reply was not a JSON object');
    }
    final rows = decoded['questions'];
    if (rows is! List || rows.isEmpty) {
      throw const FormatException('Quiz JSON has no questions');
    }
    final questions = <HomeworkQuestion>[];
    for (final row in rows) {
      if (row is! Map) continue;
      final prompt = '${row['prompt'] ?? ''}'.trim();
      final rawOptions = row['options'];
      if (prompt.isEmpty || rawOptions is! List) continue;
      final options = rawOptions
          .map((o) => '$o'.trim())
          .where((o) => o.isNotEmpty)
          .toList();
      if (options.length < 2 || options.length > 4) continue;
      if (options.map((o) => o.toLowerCase()).toSet().length !=
          options.length) {
        continue;
      }
      final correct = row['correct_index'] is int
          ? row['correct_index'] as int
          : int.tryParse('${row['correct_index'] ?? ''}');
      if (correct == null || correct < 0 || correct >= options.length) continue;
      questions.add(HomeworkQuestion(
        id: questions.length + 1,
        prompt: prompt,
        hint: '',
        options: options,
        correctIndex: correct,
        explanation: '${row['explanation'] ?? ''}'.trim(),
      ));
    }
    if (questions.length < 2) {
      throw const FormatException('Quiz JSON had fewer than 2 usable MCQs');
    }
    // The model may title the quiz (useful when the request named no topic and
    // the lesson did); anything long or junk-looking is ignored.
    final rawTitle = decoded['topic'];
    var title = topic.trim();
    if (rawTitle is String) {
      final t = rawTitle.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isNotEmpty && t.length <= 60) title = t;
    }
    return HubQuizState(
      topic: title,
      questions: questions,
      subject: subject,
      source: source,
    );
  }
}
