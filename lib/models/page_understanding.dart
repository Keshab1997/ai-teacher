import 'dart:convert';

/// A suggestion, never an authoritative curriculum label.
class PageUnderstanding {
  const PageUnderstanding(
      {required this.subject,
      required this.topic,
      required this.confidence,
      required this.readable});
  final String subject;
  final String topic;
  final double confidence;
  final bool readable;
  bool get needsChoice => !readable || subject.isEmpty || confidence < 0.7;

  factory PageUnderstanding.parse(String raw) {
    final clean = raw
        .trim()
        .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
        .replaceFirst(RegExp(r'\s*```$'), '');
    final data = jsonDecode(clean) as Map<String, dynamic>;
    final subject =
        data['subject'] is String ? (data['subject'] as String).trim() : '';
    final topic =
        data['topic'] is String ? (data['topic'] as String).trim() : '';
    final score = data['confidence'];
    final confidence =
        score is num && score.isFinite ? score.toDouble().clamp(0.0, 1.0) : 0.0;
    return PageUnderstanding(
        subject: subject.length <= 80 ? subject : '',
        topic: topic.length <= 160 ? topic : '',
        confidence: confidence,
        readable: data['readable'] == true);
  }
}
