/// Pure-Dart UX helpers for `ExplainScreen`:
/// 1. Cleans Markdown & LaTeX into natural spoken text for TTS.
/// 2. Extracts numbered questions / prompts locally from scanned page text.
/// 3. Builds contextual 1-tap follow-up chips tailored to Deepa Madam's reply.
class ChatUxHelpers {
  const ChatUxHelpers._();

  static final RegExp _numberedLinePattern = RegExp(
    r'^(?:(?:Q|Question|প্রশ্ন)\s*[\d০-৯]+[\.):\-]?|[\(\[]?[0-9০-৯a-dA-Dক-ঘ][\)\.\]:\-])\s+(.+)$',
    caseSensitive: false,
  );

  /// Converts Markdown + LaTeX math into smooth, human-sounding speech text so
  /// TTS engines never read out `"hash hash asterisk backslash frac"`.
  static String cleanForSpeech(String raw) {
    if (raw.trim().isEmpty) return '';
    var text = raw;

    // Strip fenced code blocks tags while keeping inner content readable.
    text = text.replaceAll(RegExp(r'```[a-zA-Z0-9_-]*'), ' ');
    text = text.replaceAll('`', '');

    // Unwrap inline and display LaTeX delimiters: \( ... \), \[ ... \], $$ ... $$.
    text = text
        .replaceAll(r'\(', ' ')
        .replaceAll(r'\)', ' ')
        .replaceAll(r'\[', ' ')
        .replaceAll(r'\]', ' ')
        .replaceAll(r'$$', ' ');

    // Common LaTeX math structures -> spoken equivalents.
    text = text.replaceAllMapped(
      RegExp(r'\\frac\s*\{([^{}]+)\}\s*\{([^{}]+)\}'),
      (Match m) => '${m.group(1)} by ${m.group(2)}',
    );
    text = text.replaceAllMapped(
      RegExp(r'\\sqrt\s*\{([^{}]+)\}'),
      (Match m) => 'square root of ${m.group(1)}',
    );
    text = text
        .replaceAll(r'\times', ' into ')
        .replaceAll(r'\cdot', ' into ')
        .replaceAll(r'\div', ' divided by ')
        .replaceAll(r'\pm', ' plus or minus ')
        .replaceAll(r'\neq', ' not equal to ')
        .replaceAll(r'\leq', ' less than or equal to ')
        .replaceAll(r'\geq', ' greater than or equal to ')
        .replaceAll(r'\approx', ' approximately ')
        .replaceAll(r'\rightarrow', ' gives ')
        .replaceAll(r'\to', ' to ')
        .replaceAll(r'\theta', ' theta ')
        .replaceAll(r'\alpha', ' alpha ')
        .replaceAll(r'\beta', ' beta ')
        .replaceAll(r'\gamma', ' gamma ')
        .replaceAll(r'\delta', ' delta ')
        .replaceAll(r'\pi', ' pi ')
        .replaceAll(r'\degree', ' degree ');

    // Superscripts like x^2, x^3, a^{n}.
    text = text.replaceAllMapped(
      RegExp(r'\^\{([^{}]+)\}'),
      (Match m) => ' power ${m.group(1)}',
    );
    text = text.replaceAll('^2', ' squared').replaceAll('^3', ' cubed');
    text = text.replaceAllMapped(
      RegExp(r'\^([0-9a-zA-Z]+)'),
      (Match m) => ' power ${m.group(1)}',
    );

    // Strip remaining LaTeX backslashes & braces.
    text = text.replaceAll(RegExp(r'\\([a-zA-Z]+)'), r'$1');
    text = text.replaceAll('{', ' ').replaceAll('}', ' ');

    // Markdown links [label](url) -> label.
    text = text.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^\)]+\)'),
      (Match m) => m.group(1) ?? '',
    );

    // Strip Markdown headings, bold/italic markers, blockquotes, and table pipes.
    text = text.replaceAll(RegExp(r'^\s*#{1,6}\s*', multiLine: true), '');
    text = text.replaceAll(RegExp(r'^\s*>\s*', multiLine: true), '');
    text = text.replaceAll(RegExp(r'^\s*[-*•]\s+', multiLine: true), '');
    text = text.replaceAll(
      RegExp(r'^\s*\|[-:\s|]+\|\s*$', multiLine: true),
      ' ',
    );
    text = text.replaceAll('|', ', ');
    text = text
        .replaceAll('***', '')
        .replaceAll('**', '')
        .replaceAll('__', '')
        .replaceAll('*', '');

    // Collapse extra whitespace cleanly.
    text = text.replaceAll(RegExp(r'[ \t]+'), ' ');
    text = text.replaceAll(RegExp(r'\n{2,}'), '\n');
    return text.trim();
  }

  /// Locally extracts up to [maxCount] numbered questions or question-mark
  /// prompts from [pageText] without spending any AI tokens.
  static List<String> extractPageQuestions(
    String? pageText, {
    int maxCount = 4,
  }) {
    if (pageText == null || pageText.trim().isEmpty || maxCount <= 0) {
      return const <String>[];
    }
    final results = <String>[];
    final seen = <String>{};

    for (final rawLine in pageText.split('\n')) {
      final line = rawLine.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (line.length < 5 || line.length > 140) continue;

      final numbered = _numberedLinePattern.firstMatch(line);
      final isQuestionMark = line.endsWith('?');
      if (numbered == null && !isQuestionMark) continue;

      final normalized = line.toLowerCase();
      if (seen.add(normalized)) {
        results.add(line);
        if (results.length >= maxCount) break;
      }
    }
    return results;
  }

  /// Builds 3 concise, context-aware 1-tap follow-up prompts to display right
  /// beneath Deepa Madam's latest explanation.
  static List<String> contextualFollowUps({
    required bool isBangla,
    required String lastAssistantReply,
  }) {
    final hasMathOrSteps = lastAssistantReply.contains(r'\(') ||
        lastAssistantReply.contains(r'\[') ||
        lastAssistantReply.contains('=') ||
        RegExp(r'\b(step|ধাপ)\b', caseSensitive: false)
            .hasMatch(lastAssistantReply);

    if (isBangla) {
      return <String>[
        hasMathOrSteps
            ? 'প্রতিটি ধাপ আরও ভেঙে বোঝাও'
            : 'বাস্তব জীবনের উদাহরণ দাও',
        'পরীক্ষায় লেখার মতো ছোট নোট দাও',
        'এখান থেকে ১টা ছোট MCQ ধরো',
      ];
    }
    return <String>[
      hasMathOrSteps
          ? 'Break down each step slowly'
          : 'Give a real-life example',
      'Give a short exam-ready note',
      'Ask me 1 quick MCQ on this',
    ];
  }
}
