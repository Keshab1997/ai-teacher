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

  /// Optional cache/token-savings detail returned by the AI backend.
  final String? tokensSavedLabel;

  static const TeacherAnswer empty = TeacherAnswer(text: '');
}

/// Raised when the AI cannot be reached or is not configured yet.
class AiTeacherException implements Exception {
  const AiTeacherException(
    this.message, {
    this.needsConfiguration = false,
    this.stopFallback = false,
  });

  final String message;
  final bool needsConfiguration;

  /// Prevents a later backend from bypassing a central quota or app kill switch.
  final bool stopFallback;

  @override
  String toString() => 'AiTeacherException: $message';
}
