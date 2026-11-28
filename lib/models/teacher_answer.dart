/// One explanation returned by the teacher backend.
class TeacherAnswer {
  const TeacherAnswer({
    required this.text,
    this.extractedText = '',
    this.modelLabel = '',
    this.tokensSavedLabel,
  });

  /// Markdown-ish explanation shown in the chat bubble.
  final String text;

  /// OCR text the answer was built from (empty when the model saw only pixels).
  final String extractedText;

  /// Short provider/model label for the debug line under the bubble.
  final String modelLabel;

  /// e.g. "Saved ~1460 tokens (91.8% reduction)" from the OCR bridge.
  final String? tokensSavedLabel;

  static const TeacherAnswer empty = TeacherAnswer(text: '');
}

/// Raised when the AI cannot be reached or is not configured yet.
class AiTeacherException implements Exception {
  const AiTeacherException(this.message, {this.needsConfiguration = false});

  final String message;
  final bool needsConfiguration;

  @override
  String toString() => 'AiTeacherException: $message';
}
