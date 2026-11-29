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
      {required this.id, required this.prompt, required this.hint});
  final int id;
  final String prompt;
  final String hint;
  Map<String, dynamic> toJson() => {'id': id, 'prompt': prompt, 'hint': hint};
  factory HomeworkQuestion.fromJson(Map<String, dynamic> row) =>
      HomeworkQuestion(
          id: row['id'] as int,
          prompt: _requiredText(row['prompt'], 2000),
          hint: _requiredText(row['hint'], 800));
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
      review: value);
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subject': subject,
        'questions': questions.map((q) => q.toJson()).toList(),
        'lesson_context': lessonContext,
        'student_context': studentContext,
        'created_at': createdAtIso,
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
        status: row['status'] as String? ?? 'pending',
        submission: row['submission'] as String? ?? '',
        photoSubmitted: row['photo_submitted'] == true,
        review: row['review'] == null
            ? null
            : HomeworkReview.parse(jsonEncode(row['review']), questions));
  }
}
