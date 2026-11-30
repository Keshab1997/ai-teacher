import 'package:flutter/widgets.dart';

/// Pure-Dart UX & Teacher-Voice helpers:
/// 1. Cleans Markdown & LaTeX into calm, natural spoken sentences with proper
///    terminal stops so headings/bullets never run together during TTS.
/// 2. Splits multi-sentence explanations into sentence-by-sentence teacher
///    phrases with natural breathing pauses.
/// 3. Extracts numbered questions locally & builds 1-tap follow-up chips.
class SpeechPhrase {
  const SpeechPhrase({
    required this.text,
    required this.pauseAfterMs,
  });

  final String text;
  final int pauseAfterMs;
}

class ChatUxHelpers {
  const ChatUxHelpers._();

  static final RegExp _banglaScriptRe = RegExp(r'[\u0980-\u09FF]');
  static final RegExp _terminalPunctRe = RegExp(r'[.!?।॥:;]$');

  static final RegExp _numberedLinePattern = RegExp(
    r'^(?:(?:Q|Question|প্রশ্ন)\s*[\d০-৯]+[\.):\-]?|[\(\[]?[0-9০-৯a-dA-Dক-ঘ][\)\.\]:\-])\s+(.+)$',
    caseSensitive: false,
  );

  /// Grapheme-cluster-safe string truncation so Bangla conjuncts (`ক্ষ`, `জ্ঞ`,
  /// `ত্র`) and dependent vowel signs (`া`, `ি`, `ী`, `ু`, `ে`, `ো`) are never
  /// sliced in half at arbitrary UTF-16 code-unit boundaries.
  static String safeTruncate(
    String input,
    int maxGraphemes, {
    String ellipsis = '…',
  }) {
    final trimmed = input.trim();
    final chars = trimmed.characters;
    if (chars.length <= maxGraphemes) return trimmed;
    if (maxGraphemes <= 0) return '';
    final taken = chars.take(maxGraphemes).toString().trimRight();
    return '$taken$ellipsis';
  }

  /// Splits [input] into grapheme-safe chunks of at most [chunkSize] clusters.
  static List<String> chunkGraphemes(String input, int chunkSize) {
    final clean = input.trim();
    if (clean.isEmpty) return const <String>[];
    final chars = clean.characters;
    if (chars.length <= chunkSize) return <String>[clean];
    final out = <String>[];
    var skip = 0;
    final total = chars.length;
    while (skip < total) {
      out.add(chars.skip(skip).take(chunkSize).toString());
      skip += chunkSize;
    }
    return out;
  }

  /// Converts Markdown + LaTeX math into smooth, well-punctuated teacher speech
  /// so TTS engines never read raw syntax or glue headings/steps together.
  static String cleanForSpeech(String raw) {
    if (raw.trim().isEmpty) return '';
    final hasBangla = _banglaScriptRe.hasMatch(raw);
    var text = raw.replaceAll('\r\n', '\n');

    // Strip fenced code block markers while keeping inner text readable.
    text = text.replaceAll(RegExp(r'```[a-zA-Z0-9_-]*'), '\n');
    text = text.replaceAll('`', '');

    // Unwrap inline and display LaTeX delimiters: \( ... \), \[ ... \], $$ ... $$.
    text = text
        .replaceAll(r'\(', ' ')
        .replaceAll(r'\)', ' ')
        .replaceAll(r'\[', '\n')
        .replaceAll(r'\]', '\n')
        .replaceAll(r'$$', '\n');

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
        .replaceAll(r'\rightarrow', hasBangla ? ' থেকে পাই ' : ' gives ')
        .replaceAll(r'\to', ' to ')
        .replaceAll(r'\theta', ' theta ')
        .replaceAll(r'\alpha', ' alpha ')
        .replaceAll(r'\beta', ' beta ')
        .replaceAll(r'\gamma', ' gamma ')
        .replaceAll(r'\delta', ' delta ')
        .replaceAll(r'\pi', ' pi ')
        .replaceAll(r'\degree', ' degree ');

    // Markdown links [label](url) -> label (strip URLs before replacing '=').
    text = text.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^\)]+\)'),
      (Match m) => m.group(1) ?? '',
    );

    // Plain arrows & equals signs -> clear spoken words instead of rushed skips.
    text = text
        .replaceAll('→', hasBangla ? ' থেকে পাই ' : ' gives ')
        .replaceAll('->', hasBangla ? ' থেকে পাই ' : ' gives ')
        .replaceAll('=', hasBangla ? ' সমান ' : ' equals ');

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

    // Strip horizontal rules & Markdown table separator lines.
    text = text.replaceAll(RegExp(r'^\s*[-*_]{3,}\s*$', multiLine: true), '');
    text = text.replaceAll(
      RegExp(r'^\s*\|[-:\s|]+\|\s*$', multiLine: true),
      '',
    );

    // Process line by line so headings, bullets, and numbered steps get natural
    // sentence-ending punctuation instead of running together breathless!
    final cleanedLines = <String>[];
    for (final rawLine in text.split('\n')) {
      var line = rawLine.trim();
      if (line.isEmpty) continue;

      // Strip heading hashes, blockquotes, bullets, and bold/italic markers.
      line = line.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
      line = line.replaceFirst(RegExp(r'^>\s*'), '');
      line = line.replaceFirst(RegExp(r'^[-*•▪▸]\s+'), '');

      // Turn leading "১." / "(১)" / "1." into a paused spoken marker ("১, " / "1, ")
      // so TTS doesn't say "এক দশমিক" / "one dot" or rush into the next word.
      line = line.replaceFirstMapped(
        RegExp(r'^[\(\[]?([0-9০-৯]+)[\)\.\]:\-]\s+'),
        (Match m) => '${m.group(1)}, ',
      );

      line = line
          .replaceAll('|', ', ')
          .replaceAll('***', '')
          .replaceAll('**', '')
          .replaceAll('__', '')
          .replaceAll('*', '')
          .replaceAll(RegExp(r'[ \t]+'), ' ')
          .trim();
      if (line.isEmpty) continue;

      // Ensure every heading / bullet / step line ends with a real stop so the
      // TTS engine drops intonation and pauses before the next line.
      if (!_terminalPunctRe.hasMatch(line)) {
        final lineBangla = _banglaScriptRe.hasMatch(line);
        line = '$line${lineBangla ? '।' : '.'}';
      }
      cleanedLines.add(line);
    }

    return cleanedLines.join('\n').trim();
  }

  /// Breaks a cleaned explanation into calm sentence-sized [SpeechPhrase]s so
  /// Deepa Madam pauses naturally after headings, numbered steps, and sentences.
  static List<SpeechPhrase> splitIntoSpeechPhrases(
    String text, {
    int maxChars = 180,
  }) {
    final normalized = text.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return const <SpeechPhrase>[];

    final phrases = <SpeechPhrase>[];
    final paragraphs = normalized.split(RegExp(r'\n+'));

    for (var pIdx = 0; pIdx < paragraphs.length; pIdx++) {
      final para = paragraphs[pIdx].trim();
      if (para.isEmpty) continue;

      final sentences = para
          .split(RegExp(r'(?<=[.!?।॥])\s+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      for (var sIdx = 0; sIdx < sentences.length; sIdx++) {
        final sentence = sentences[sIdx];
        final isEndOfParagraph = sIdx == sentences.length - 1;
        final basePause = isEndOfParagraph ? 420 : 260;

        if (sentence.length <= maxChars) {
          phrases.add(SpeechPhrase(text: sentence, pauseAfterMs: basePause));
        } else {
          // Split extra-long sentences gently on clauses (, ; : —)
          final clauses = sentence
              .split(RegExp(r'(?<=[,;:])\s+'))
              .map((c) => c.trim())
              .where((c) => c.isNotEmpty)
              .toList();
          final buf = StringBuffer();
          for (final clause in clauses) {
            if (buf.isNotEmpty && buf.length + 1 + clause.length > maxChars) {
              phrases.add(
                SpeechPhrase(text: buf.toString().trim(), pauseAfterMs: 180),
              );
              buf.clear();
            }
            if (buf.isNotEmpty) buf.write(' ');
            buf.write(clause);
          }
          if (buf.isNotEmpty) {
            phrases.add(
              SpeechPhrase(
                text: buf.toString().trim(),
                pauseAfterMs: basePause,
              ),
            );
          }
        }
      }
    }
    return phrases;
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
