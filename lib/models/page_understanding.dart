import 'dart:convert';

/// A suggestion, never an authoritative curriculum label.
///
/// When inspecting an image page, [extractedText] also carries the transcribed
/// textbook text, formulas, and brief diagram descriptions so subsequent chat
/// turns and homework generation run fast on text without re-uploading the
/// image on every turn.
class PageUnderstanding {
  const PageUnderstanding({
    required this.subject,
    required this.topic,
    required this.confidence,
    required this.readable,
    this.extractedText = '',
  });

  final String subject;
  final String topic;
  final double confidence;
  final bool readable;
  final String extractedText;

  bool get needsChoice => !readable || subject.isEmpty || confidence < 0.7;

  PageUnderstanding copyWith({
    String? subject,
    String? topic,
    double? confidence,
    bool? readable,
    String? extractedText,
  }) {
    return PageUnderstanding(
      subject: subject ?? this.subject,
      topic: topic ?? this.topic,
      confidence: confidence ?? this.confidence,
      readable: readable ?? this.readable,
      extractedText: extractedText ?? this.extractedText,
    );
  }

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
    final rawExtracted = data['extracted_text'] is String
        ? (data['extracted_text'] as String).trim()
        : (data['text'] is String ? (data['text'] as String).trim() : '');
    final extracted = rawExtracted.length > 24000
        ? rawExtracted.substring(0, 24000)
        : rawExtracted;
    final score = data['confidence'];
    final confidence =
        score is num && score.isFinite ? score.toDouble().clamp(0.0, 1.0) : 0.0;
    return PageUnderstanding(
      subject: subject.length <= 80 ? subject : '',
      topic: topic.length <= 160 ? topic : '',
      confidence: confidence,
      readable: data['readable'] == true,
      extractedText: extracted,
    );
  }
}
