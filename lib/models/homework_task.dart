import 'dart:convert';

Map<String, dynamic> homeworkJson(String raw) =>
    Map<String, dynamic>.from(jsonDecode(raw
        .trim()
        .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
        .replaceFirst(RegExp(r'\s*```$'), '')) as Map);
String _requiredText(dynamic value, int limit) {
  if (value is! String || value.trim().isEmpty || value.length > limit) {
    throw const FormatException('Invalid homework text');
  }
  return value.trim();
}

class HomeworkQuestion {
  const HomeworkQuestion(
      {required this.id,
      required this.prompt,
      required this.hint,
      this.options = const [],
      this.correctIndex,
      this.explanation = ''});
  final int id;
  final String prompt, hint, explanation;
  final List<String> options;
  final int? correctIndex;
  bool get isMcq => options.length == 4 && correctIndex != null;
  Map<String, dynamic> toJson() => {
        'id': id,
        'prompt': prompt,
        'hint': hint,
        if (isMcq) 'options': options,
        if (isMcq) 'correct_index': correctIndex,
        if (isMcq) 'explanation': explanation
      };
  factory HomeworkQuestion.fromJson(Map<String, dynamic> row) {
    final hasOptions = row.containsKey('options');
    final options = hasOptions
        ? (row['options'] as List).map((v) => _requiredText(v, 800)).toList()
        : <String>[];
    final index = row['correct_index'];
    if (hasOptions &&
        (options.length != 4 ||
            options.map((s) => s.toLowerCase()).toSet().length != 4 ||
            index is! int ||
            index < 0 ||
            index > 3)) {
      throw const FormatException(
          'Expected four distinct options and one valid answer');
    }
    return HomeworkQuestion(
        id: row['id'] as int,
        prompt: _requiredText(row['prompt'], 2000),
        hint: row['hint'] is String ? (row['hint'] as String).trim() : '',
        options: options,
        correctIndex: hasOptions ? index as int : null,
        explanation: hasOptions ? _requiredText(row['explanation'], 2000) : '');
  }
  static List<HomeworkQuestion> parseSet(String raw) {
    final rows = homeworkJson(raw)['questions'] as List;
    if (rows.length < 3 || rows.length > 5) {
      throw const FormatException('Expected 3–5 questions');
    }
    final result = rows
        .map((r) =>
            HomeworkQuestion.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
    for (var i = 0; i < result.length; i++) {
      if (result[i].id != i + 1) {
        throw const FormatException('Invalid question order');
      }
    }
    return result;
  }
}

class StudySuggestion {
  const StudySuggestion(
      {required this.question, required this.keyPoints, required this.revise});
  final String question, revise;
  final List<String> keyPoints;
  Map<String, dynamic> toJson() =>
      {'question': question, 'key_points': keyPoints, 'revise': revise};
  factory StudySuggestion.fromJson(Map<String, dynamic> row) {
    final points =
        (row['key_points'] as List).map((v) => _requiredText(v, 800)).toList();
    if (points.length < 2 || points.length > 6) {
      throw const FormatException('Invalid study guidance');
    }
    return StudySuggestion(
        question: _requiredText(row['question'], 2000),
        keyPoints: points,
        revise: _requiredText(row['revise'], 1000));
  }
}

class HomeworkPack {
  const HomeworkPack({required this.questions, required this.suggestions});
  final List<HomeworkQuestion> questions;
  final List<StudySuggestion> suggestions;
  factory HomeworkPack.parse(String raw) {
    final questions = HomeworkQuestion.parseSet(raw);
    final rows = homeworkJson(raw)['suggestions'] as List;
    if (questions.length != 5 ||
        questions.any((q) => !q.isMcq) ||
        rows.length < 2 ||
        rows.length > 3) {
      throw const FormatException('Expected 5 MCQs and 2–3 suggestions');
    }
    return HomeworkPack(
        questions: questions,
        suggestions: rows
            .map((r) =>
                StudySuggestion.fromJson(Map<String, dynamic>.from(r as Map)))
            .toList());
  }
}

class HomeworkReview {
  const HomeworkReview(
      {required this.readable, required this.summary, required this.items});
  final bool readable;
  final String summary;
  final List<Map<String, dynamic>> items;
  Map<String, dynamic> toJson() =>
      {'readable': readable, 'summary': summary, 'items': items};
  factory HomeworkReview.parse(String raw, List<HomeworkQuestion> questions) {
    final row = homeworkJson(raw);
    if (row['readable'] is! bool) {
      throw const FormatException('Missing readability');
    }
    final readable = row['readable'] == true;
    final items = (row['items'] as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
    if (items.length != questions.length) {
      throw const FormatException('Incomplete review');
    }
    final checked = <Map<String, dynamic>>[];
    for (final question in questions) {
      final matches = items.where((r) => r['id'] == question.id).toList();
      if (matches.length != 1 ||
          !['correct', 'needs_work', 'unclear']
              .contains(matches.single['status'])) {
        throw const FormatException('Invalid review');
      }
      checked.add({
        'id': question.id,
        'status': readable ? matches.single['status'] : 'unclear',
        'feedback': _requiredText(matches.single['feedback'], 4000)
      });
    }
    return HomeworkReview(
        readable: readable,
        summary: _requiredText(row['summary'], 2000),
        items: checked);
  }
}

class HomeworkTask {
  const HomeworkTask(
      {required this.id,
      required this.title,
      required this.subject,
      required this.questions,
      required this.lessonContext,
      required this.studentContext,
      required this.createdAtIso,
      this.format = 'written',
      this.suggestions = const [],
      this.answers = const {},
      this.status = 'pending',
      this.submission = '',
      this.photoSubmitted = false,
      this.review});
  final String id,
      title,
      subject,
      lessonContext,
      studentContext,
      createdAtIso,
      status,
      submission;
  final String format;
  final List<StudySuggestion> suggestions;
  final Map<int, int> answers;
  bool get isMcq => format == 'mcq';
  int get score => isMcq
      ? questions
          .where(
              (q) => q.correctIndex != null && answers[q.id] == q.correctIndex)
          .length
      : 0;
  final List<HomeworkQuestion> questions;
  final bool photoSubmitted;
  final HomeworkReview? review;
  bool get needsRetry =>
      review != null &&
      (!review!.readable || review!.items.any((r) => r['status'] == 'unclear'));
  HomeworkTask submit(String text, bool photo) => HomeworkTask(
      id: id,
      title: title,
      subject: subject,
      questions: questions,
      lessonContext: lessonContext,
      studentContext: studentContext,
      createdAtIso: createdAtIso,
      format: format,
      suggestions: suggestions,
      answers: answers,
      status: 'submitted',
      submission: text,
      photoSubmitted: photo);
  HomeworkTask withReview(HomeworkReview value) => HomeworkTask(
      id: id,
      title: title,
      subject: subject,
      questions: questions,
      lessonContext: lessonContext,
      studentContext: studentContext,
      createdAtIso: createdAtIso,
      status:
          value.readable && value.items.every((r) => r['status'] != 'unclear')
              ? 'reviewed'
              : 'submitted',
      submission: submission,
      photoSubmitted: photoSubmitted,
      format: format,
      suggestions: suggestions,
      answers: answers,
      review: value);
  HomeworkTask grade(Map<int, int> selected, {required bool bangla}) {
    if (!isMcq ||
        questions.length != 5 ||
        selected.length != questions.length ||
        questions.any((q) =>
            !q.isMcq ||
            selected[q.id] == null ||
            selected[q.id]! < 0 ||
            selected[q.id]! > 3)) {
      throw const FormatException('Answer every question first');
    }
    final score =
        questions.where((q) => selected[q.id] == q.correctIndex).length;
    return HomeworkTask(
      id: id,
      title: title,
      subject: subject,
      questions: questions,
      lessonContext: lessonContext,
      studentContext: studentContext,
      createdAtIso: createdAtIso,
      format: format,
      suggestions: suggestions,
      answers: Map<int, int>.unmodifiable(selected),
      status: 'reviewed',
      review: HomeworkReview(
          readable: true,
          summary: bangla
              ? '$score / 5 — অনুশীলনের ফল। নিচে উত্তর ও ব্যাখ্যা দেখো।'
              : '$score / 5 — Practice result. Explore the answers and explanations below.',
          items: [
            for (final q in questions)
              {
                'id': q.id,
                'status':
                    selected[q.id] == q.correctIndex ? 'correct' : 'needs_work',
                'feedback': q.explanation
              }
          ]),
    );
  }

  HomeworkTask restart() => HomeworkTask(
      id: id,
      title: title,
      subject: subject,
      questions: questions,
      lessonContext: lessonContext,
      studentContext: studentContext,
      createdAtIso: createdAtIso,
      format: format,
      suggestions: suggestions);

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subject': subject,
        'questions': questions.map((q) => q.toJson()).toList(),
        'lesson_context': lessonContext,
        'student_context': studentContext,
        'created_at': createdAtIso,
        'format': format,
        'study_suggestions': suggestions.map((s) => s.toJson()).toList(),
        'selected_answers':
            answers.map((key, value) => MapEntry(key.toString(), value)),
        'status': status,
        'submission': submission,
        'photo_submitted': photoSubmitted,
        'review': review?.toJson()
      };
  factory HomeworkTask.fromJson(Map<String, dynamic> row) {
    final questions = (row['questions'] as List)
        .map((q) =>
            HomeworkQuestion.fromJson(Map<String, dynamic>.from(q as Map)))
        .toList();
    return HomeworkTask(
        id: row['id'] as String,
        title: row['title'] as String,
        subject: row['subject'] as String,
        questions: questions,
        lessonContext: row['lesson_context'] as String? ?? '',
        studentContext: row['student_context'] as String? ?? '',
        createdAtIso: row['created_at'] as String,
        format: row['format'] as String? ?? 'written',
        suggestions: (row['study_suggestions'] as List? ?? [])
            .map((s) =>
                StudySuggestion.fromJson(Map<String, dynamic>.from(s as Map)))
            .toList(),
        answers:
            Map<String, dynamic>.from(row['selected_answers'] as Map? ?? {})
                .map((key, value) => MapEntry(int.parse(key), value as int)),
        status: row['status'] as String? ?? 'pending',
        submission: row['submission'] as String? ?? '',
        photoSubmitted: row['photo_submitted'] == true,
        review: row['review'] == null
            ? null
            : HomeworkReview.parse(jsonEncode(row['review']), questions));
  }
}
