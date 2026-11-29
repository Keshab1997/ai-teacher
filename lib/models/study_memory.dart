import 'dart:convert';

/// Observed study activity, not a diagnosis of the student's ability.
class StudyMemory {
  const StudyMemory(
      {required this.id,
      required this.subject,
      required this.title,
      required this.kind,
      required this.content,
      required this.createdAtIso});
  final String id, subject, title, kind, content, createdAtIso;
  Map<String, dynamic> toJson() => {
        'id': id,
        'subject': subject,
        'title': title,
        'kind': kind,
        'content': content,
        'created_at': createdAtIso
      };
  factory StudyMemory.fromJson(Map<String, dynamic> row) => StudyMemory(
      id: row['id'] as String,
      subject: row['subject'] as String,
      title: row['title'] as String,
      kind: row['kind'] as String,
      content: row['content'] as String,
      createdAtIso: row['created_at'] as String);
  String get evidence => jsonEncode({
        'date': createdAtIso,
        'subject': subject,
        'lesson': title,
        'activity': kind,
        'record': content
      });
}
