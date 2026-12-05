import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as md;

import '../theme/app_theme.dart';

/// Shared, offline-only lesson rendering with full Indic/Bangla script shaping,
/// CommonMark Bangla delimiter normalization, and native rendering for
/// equations containing Bangla words (`\text{সূর্যালোক}`, etc.).
class LessonRichText extends StatelessWidget {
  const LessonRichText(
    this.text, {
    super.key,
    this.style,
    this.selectable = true,
  });

  final String text;
  final TextStyle? style;
  final bool selectable;

  static final RegExp _indicScriptRe = RegExp(r'[\u0900-\u0DFF]');
  static final RegExp _fencedBlockRe = RegExp(r'```[\s\S]*?(?:```|$)');

  /// One LaTeX environment (`\begin{array}{lcl} … \end{array}`, `cases`,
  /// `matrix`, `tabular`, …) with its contents.
  static final RegExp _latexEnvSpanRe = RegExp(
      r'\\begin\{[a-zA-Z*]+\}(?:\{[^{}]*\})?[\s\S]*?\\end\{[a-zA-Z*]+\}');

  static const Map<String, String> _subscriptDigits = <String, String>{
    '0': '₀',
    '1': '₁',
    '2': '₂',
    '3': '₃',
    '4': '₄',
    '5': '₅',
    '6': '₆',
    '7': '₇',
    '8': '₈',
    '9': '₉',
    '+': '₊',
    '-': '₋',
    '=': '₌',
    '(': '₍',
    ')': '₎',
    'n': 'ₙ',
  };

  static const Map<String, String> _superscriptDigits = <String, String>{
    '0': '⁰',
    '1': '¹',
    '2': '²',
    '3': '³',
    '4': '⁴',
    '5': '⁵',
    '6': '⁶',
    '7': '⁷',
    '8': '⁸',
    '9': '⁹',
    '+': '⁺',
    '-': '⁻',
    '=': '⁼',
    '(': '⁽',
    ')': '⁾',
    'n': 'ⁿ',
  };

  /// Returns `true` when [input] contains Bangla or other Indic script glyphs
  /// that `flutter_math_fork`'s Latin-only `KaTeX_Main` font cannot render.
  static bool containsIndicScript(String input) =>
      _indicScriptRe.hasMatch(input);

  static String _mapScriptChars(String raw, Map<String, String> table) {
    final buf = StringBuffer();
    for (final rune in raw.runes) {
      final ch = String.fromCharCode(rune);
      final mapped = table[ch];
      if (mapped == null) return '';
      buf.write(mapped);
    }
    return buf.toString();
  }

  /// Converts a LaTeX expression containing Bangla/Indic words (e.g.
  /// `6CO_2 + 12H_2O \xrightarrow{\text{সূর্যালোক}} C_6H_{12}O_6`) into clean
  /// Unicode math + native Bangla text so HarfBuzz shapes every conjunct and
  /// vowel sign properly without KaTeX tofu boxes (`□□□`).
  static String formatIndicMathToUnicode(String raw) {
    var out = raw.trim();

    // Unwrap \text{...}, \textbf{...}, \textrm{...}, \mathrm{...} first so nested
    // commands like \xrightarrow{\text{সূর্যালোক}} flatten cleanly.
    for (var pass = 0; pass < 3; pass++) {
      out = out.replaceAllMapped(
        RegExp(r'\\(?:text|textbf|textit|textrm|mathrm|mathbf)\s*\{([^{}]*)\}'),
        (Match m) => m.group(1) ?? '',
      );
    }

    // \dfrac1x, \frac12, \sqrt[3]x: one token may stand for a braced
    // argument in LaTeX; the passes below want the braces, and \dfrac,
    // \tfrac, \cfrac are \frac.
    out = _braceLatexArgs(out);

    // \xrightarrow[below]{above} or \xrightarrow{above}
    out = out.replaceAllMapped(
      RegExp(r'\\xrightarrow(?:\[([^\]]*)\])?\{([^{}]*)\}'),
      (Match m) {
        final below = (m.group(1) ?? '').trim();
        final above = (m.group(2) ?? '').trim();
        final label = <String>[
          if (above.isNotEmpty) above,
          if (below.isNotEmpty) below,
        ].join(', ');
        return label.isEmpty ? ' → ' : ' ──[$label]──▶ ';
      },
    );

    // \overset{above}{base}
    out = out.replaceAllMapped(
      RegExp(r'\\overset\{([^{}]*)\}\{([^{}]*)\}'),
      (Match m) {
        final above = (m.group(1) ?? '').trim();
        final baseSym = (m.group(2) ?? '').trim();
        if (baseSym.contains('rightarrow') || baseSym == '→') {
          return above.isEmpty ? ' → ' : ' ──[$above]──▶ ';
        }
        return '$baseSym ($above)';
      },
    );

    // \frac{num}{den} - an argument may itself hold one brace group
    // (\dfrac{1}{R_{মোট}}); three passes unwind nested fractions.
    final fracRe = RegExp(
        r'\\frac\s*\{((?:[^{}]|\{[^{}]*\})+)\}\s*\{((?:[^{}]|\{[^{}]*\})+)\}');
    for (var pass = 0; pass < 3; pass++) {
      out = out.replaceAllMapped(fracRe, (Match m) {
        final numPart = (m.group(1) ?? '').trim();
        final denPart = (m.group(2) ?? '').trim();
        final n = _paren(numPart);
        final d = _paren(denPart);
        return '$n / $d';
      });
    }

    // \sqrt{x}
    out = out.replaceAllMapped(
      RegExp(r'\\sqrt\s*\{((?:[^{}]|\{[^{}]*\})+)\}'),
      (Match m) => '√(${(m.group(1) ?? '').trim()})',
    );

    // Common arrows, operators & Greek symbols
    const replacements = <String, String>{
      r'\longrightarrow': ' ⟶ ',
      r'\leftrightarrow': ' ↔ ',
      r'\rightleftharpoons': ' ⇌ ',
      r'\Rightarrow': ' ⇒ ',
      r'\rightarrow': ' → ',
      r'\leftarrow': ' ← ',
      r'\to': ' → ',
      r'\times': ' × ',
      r'\cdot': ' · ',
      r'\div': ' ÷ ',
      r'\pm': ' ± ',
      r'\leq': ' ≤ ',
      r'\geq': ' ≥ ',
      r'\neq': ' ≠ ',
      r'\approx': ' ≈ ',
      r'\equiv': ' ≡ ',
      r'\propto': ' ∝ ',
      r'\infty': '∞',
      r'\Delta': 'Δ',
      r'\delta': 'δ',
      r'\alpha': 'α',
      r'\beta': 'β',
      r'\gamma': 'γ',
      r'\theta': 'θ',
      r'\lambda': 'λ',
      r'\mu': 'μ',
      r'\pi': 'π',
      r'\omega': 'ω',
      r'\Omega': 'Ω',
      r'\degree': '°',
      r'\circ': '°',
      r'\,': ' ',
      r'\;': ' ',
      r'\quad': '  ',
      r'\qquad': '   ',
      r'\angle': '∠',
      r'\triangle': '△',
      r'\parallel': '∥',
      r'\perp': '⊥',
      r'\because': '∵',
      r'\therefore': '∴',
      r'\in': '∈',
      r'\notin': '∉',
      r'\subset': '⊂',
      r'\cup': '∪',
      r'\cap': '∩',
      r'\ne': '≠',
      r'\leqslant': '≤',
      r'\geqslant': '≥',
      r'\sum': 'Σ',
      r'\ldots': '…',
      r'\cdots': '…',
      r'\dots': '…',
      r'\!': '',
      r'\left': '',
      r'\right': '',
    };
    // Longest first: `\cdot` must not eat the head of `\cdots`,
    // `\left` the head of `\leftarrow`.
    final keys = replacements.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final k in keys) {
      out = out.replaceAll(k, replacements[k]!);
    }

    // Subscripts: _{12} or _2
    out = out.replaceAllMapped(RegExp(r'_\{([^{}]+)\}'), (Match m) {
      final inner = (m.group(1) ?? '').trim();
      final mapped = _mapScriptChars(inner, _subscriptDigits);
      if (mapped.isNotEmpty) return mapped;
      // R_{মোট} reads as R(মোট); R_{12a} stays R_(12a).
      return _indicScriptRe.hasMatch(inner) ? '($inner)' : '_($inner)';
    });
    out = out.replaceAllMapped(RegExp(r'_([0-9+\-=()n])'), (Match m) {
      final inner = m.group(1) ?? '';
      return _subscriptDigits[inner] ?? '_$inner';
    });

    // Superscripts: ^{12} or ^2
    out = out.replaceAllMapped(RegExp(r'\^\{([^{}]+)\}'), (Match m) {
      final inner = (m.group(1) ?? '').trim();
      final mapped = _mapScriptChars(inner, _superscriptDigits);
      return mapped.isNotEmpty ? mapped : '^($inner)';
    });
    out = out.replaceAllMapped(RegExp(r'\^([0-9+\-=()n])'), (Match m) {
      final inner = m.group(1) ?? '';
      return _superscriptDigits[inner] ?? '^$inner';
    });

    // Clean remaining braces and stray whitespace, then whatever is still
    // a command (\displaystyle, a \frac the passes above could not read):
    // a backslash word is never shown to a student.
    out = out
        .replaceAll('{', '')
        .replaceAll('}', '')
        .replaceAll(RegExp(r'\\[a-zA-Z]+'), ' ')
        .replaceAll(r'\', '')
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .replaceAllMapped(RegExp(r' ([,.;:!?])'), (Match m) => m.group(1)!)
        .trim();
    return out;
  }

  /// Parenthesises [part] when it is a sum, a difference or a product, so
  /// \frac{a+b}{c} reads (a+b) / c and not a+b / c.
  static String _paren(String part) {
    final needs = RegExp(r'[\s+*/]').hasMatch(part) ||
        (part.contains('-') && !part.startsWith('-'));
    return needs ? '($part)' : part;
  }

  static bool _isLetter(String ch) {
    final c = ch.codeUnitAt(0);
    return (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
  }

  /// Reads one LaTeX argument at [i]: a brace group (balanced), a command
  /// token (\alpha) or a single character; null when there is none.
  static (String, int)? _readArg(String s, int i) {
    while (i < s.length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\n')) {
      i++;
    }
    if (i >= s.length) return null;
    if (s[i] == '{') {
      var depth = 0;
      var j = i;
      for (; j < s.length; j++) {
        if (s[j] == '{') depth++;
        if (s[j] == '}') {
          depth--;
          if (depth == 0) break;
        }
      }
      if (depth != 0) return null;
      return (s.substring(i + 1, j), j + 1);
    }
    if (s[i] == r'\') {
      var j = i + 1;
      while (j < s.length && _isLetter(s[j])) {
        j++;
      }
      if (j == i + 1) j++;
      return (s.substring(i, j), j);
    }
    return (s[i], i + 1);
  }

  /// Rewrites \dfrac1x -> \frac{1}{x}, \frac12 -> \frac{1}{2},
  /// \sqrt[3]{x} -> ^{3}\sqrt{x}; other text is left as it is.
  static String _braceLatexArgs(String s) {
    final sb = StringBuffer();
    var i = 0;
    while (i < s.length) {
      if (s[i] != r'\') {
        sb.write(s[i]);
        i++;
        continue;
      }
      var k = i + 1;
      while (k < s.length && _isLetter(s[k])) {
        k++;
      }
      final name = s.substring(i + 1, k);
      final isFrac = name == 'frac' ||
          name == 'dfrac' ||
          name == 'tfrac' ||
          name == 'cfrac';
      final isSqrt = name == 'sqrt';
      if (!isFrac && !isSqrt) {
        sb.write(s.substring(i, k));
        i = k;
        continue;
      }
      var p = k;
      var index = '';
      final idx = RegExp(r'\s*\[([^\]]*)\]').matchAsPrefix(s, p);
      if (isSqrt && idx != null) {
        index = idx.group(1) ?? '';
        p = idx.end;
      }
      final a1 = _readArg(s, p);
      final a2 = isFrac && a1 != null ? _readArg(s, a1.$2) : null;
      if (a1 == null || (isFrac && a2 == null)) {
        sb.write(s.substring(i, k));
        i = k;
        continue;
      }
      if (isFrac) {
        sb.write(r'\frac{');
        sb.write('${a1.$1}}{${a2!.$1}}');
        i = a2.$2;
      } else {
        if (index.isNotEmpty) sb.write('^{$index}');
        sb.write(r'\sqrt{');
        sb.write('${a1.$1}}');
        i = a1.$2;
      }
    }
    return sb.toString();
  }

  /// Fixes CommonMark Bangla delimiter edge cases (`**উত্তর:**লোথাল`,
  /// `**'পদার্থ'**কে`) and gracefully closes half-streamed `**` tokens while
  /// preserving fenced code blocks (` ```...``` `) untouched.
  static String normalizeMarkdownForDisplay(String input) {
    if (input.isEmpty) return input;
    final unfenced = unfenceLatexBlocks(input);
    final buf = StringBuffer();
    var cursor = 0;
    for (final match in _fencedBlockRe.allMatches(unfenced)) {
      if (match.start > cursor) {
        buf.write(
            _normalizeNonCodeSegment(unfenced.substring(cursor, match.start)));
      }
      buf.write(match.group(0));
      cursor = match.end;
    }
    if (cursor < unfenced.length) {
      buf.write(_normalizeNonCodeSegment(unfenced.substring(cursor)));
    }
    return buf.toString();
  }

  /// A fenced block Madam wrote as LaTeX (a `latex`/`tex`/`math` fence, or
  /// any fence whose body opens a LaTeX environment) is shown as plain rows
  /// of text; other fences come back unchanged.
  static String unfenceLatexBlocks(String input) {
    if (!input.contains('```')) return input;
    return input.replaceAllMapped(_fencedBlockRe, (Match m) {
      final block = m.group(0)!;
      final nl = block.indexOf('\n');
      if (nl < 0) return block;
      final info = block.substring(3, nl).trim().toLowerCase();
      final body = block.substring(nl + 1);
      final closeIdx = body.lastIndexOf('```');
      final content = closeIdx >= 0 ? body.substring(0, closeIdx) : body;
      const latexInfos = <String>{'latex', 'tex', 'math', 'latexmath'};
      if (!latexInfos.contains(info) && !_latexEnvSpanRe.hasMatch(content)) {
        return block;
      }
      final rows = latexEnvironmentToText(content)
          .replaceAll(RegExp(r'^(\s*(?:\$\$|\\\[))\s*'), '')
          .replaceAll(RegExp(r'\s*(?:\$\$|\\\])\s*\$'), '')
          .trim();
      return rows.isEmpty ? '' : '\n\n$rows\n\n';
    });
  }

  /// Rows of a LaTeX environment as plain text: `\\` ends a row, `&`
  /// separates cells, the usual commands become Unicode (`→`, `×`, `√`,
  /// subscripts) through [formatIndicMathToUnicode]; anything left that is
  /// still a command is dropped, so no backslash ever reaches the student.
  static String latexEnvironmentToText(String raw) {
    final body = raw
        .replaceAllMapped(
            RegExp(r'\\begin\{[a-zA-Z*]+\}(?:\{[^{}]*\})?'), (Match _) => '')
        .replaceAll(RegExp(r'\\end\{[a-zA-Z*]+\}'), '')
        .replaceAll(r'\hline', '');
    final rows = <String>[];
    for (final line in body.split(RegExp(r'\\\\(?:\[[^\]]*\])?'))) {
      final cells =
          line.split('&').map((c) => c.trim()).where((c) => c.isNotEmpty);
      final text = cells
          .map((c) => formatIndicMathToUnicode(c))
          .where((c) => c.isNotEmpty)
          .join('  ')
          .replaceAll(RegExp(r'\\[a-zA-Z]+'), '')
          .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
          .trim();
      if (text.isNotEmpty) rows.add(text);
    }
    return rows.join('\n');
  }

  static String _normalizeNonCodeSegment(String seg) {
    var s = seg;

    // 0. A bare LaTeX environment (inside `$$ … $$` or `\[ … \]`) becomes
    // plain rows as well.
    if (_latexEnvSpanRe.hasMatch(s)) {
      s = s.replaceAllMapped(
          _latexEnvSpanRe, (Match m) => latexEnvironmentToText(m.group(0)!));
    }

    // 1. Prevent 4-space indented `\[ ... \]` lines from being parsed as raw
    // monospace code blocks instead of display math.
    s = s.replaceAllMapped(
      RegExp(r'^[ \t]{4,}(\\\[[\s\S]*?\\\])[ \t]*$', multiLine: true),
      (Match m) => m.group(1) ?? '',
    );

    // 2. Fix CommonMark right-flanking failure when `**` follows punctuation
    // (`:`, `'`, `"`, `)`, `।`) and is immediately followed by a Bangla/word
    // character without whitespace (e.g. `**উত্তর:**লোথাল` -> `**উত্তর:** লোথাল`).
    s = s.replaceAllMapped(
      RegExp(r'([:.;,!?\x27"\)\]\}।])\*\*(?=[\u0980-\u09FFa-zA-Z0-9])'),
      (Match m) => '${m.group(1)}** ',
    );

    // 3. During live token streaming, cleanly close an unclosed trailing `**`
    // (before any `▍` streaming cursor) so raw `* *` never flashes mid-word.
    var hasCursor = false;
    var trimmedRight = s;
    if (trimmedRight.endsWith(' ▍')) {
      hasCursor = true;
      trimmedRight = trimmedRight.substring(0, trimmedRight.length - 2);
    } else if (trimmedRight.endsWith('▍')) {
      hasCursor = true;
      trimmedRight = trimmedRight.substring(0, trimmedRight.length - 1);
    }

    final boldMatches = RegExp(r'(?<!\\)\*\*').allMatches(trimmedRight).length;
    if (boldMatches.isOdd) {
      final lastIdx = trimmedRight.lastIndexOf('**');
      final afterOpen = trimmedRight.substring(lastIdx + 2);
      if (afterOpen.trim().isEmpty) {
        // Just received opening `**` with no text yet — hide bare `**` for 1 frame
        trimmedRight = trimmedRight.substring(0, lastIdx);
      } else {
        trimmedRight = '$trimmedRight**';
      }
    }

    return hasCursor ? '$trimmedRight ▍' : trimmedRight;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base =
        (theme.textTheme.bodyMedium ?? const TextStyle()).merge(style).copyWith(
              letterSpacing: 0,
              fontFamilyFallback: AppTheme.fontFallback,
            );
    final normalizedData = normalizeMarkdownForDisplay(text);

    return LayoutBuilder(
      builder: (context, constraints) => MarkdownBody(
        data: normalizedData,
        selectable: selectable,
        softLineBreak: true,
        extensionSet: md.ExtensionSet.gitHubFlavored,
        blockSyntaxes: const [LessonMathBlock()],
        inlineSyntaxes: [
          LessonMathInline(r'\\\(([\s\S]+?)\\\)', 'math-inline'),
          LessonMathInline(r'\\\[([\s\S]+?)\\\]', 'math-display'),
          LessonMathInline(r'\$\$([\s\S]+?)\$\$', 'math-display'),
          LessonMathInline(
            r'(?<![\\\$])\$(?!\s|\$)([^\$\n]*?\S)\$(?!\d)',
            'math-inline',
          ),
        ],
        builders: {
          'math-inline': _MathBuilder(base, constraints.maxWidth, false),
          'math-display': _MathBuilder(base, constraints.maxWidth, true),
        },
        imageBuilder: (uri, title, alt) =>
            Text(alt ?? title ?? '', style: base),
        onTapLink: (_, __, ___) {},
        styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
          p: base.copyWith(height: 1.65, letterSpacing: 0),
          h1: base.copyWith(
            fontSize: (base.fontSize ?? 15) * 1.45,
            fontWeight: FontWeight.w800,
            height: 1.38,
            letterSpacing: 0,
          ),
          h2: base.copyWith(
            fontSize: (base.fontSize ?? 15) * 1.28,
            fontWeight: FontWeight.w800,
            height: 1.4,
            letterSpacing: 0,
          ),
          h3: base.copyWith(
            fontSize: (base.fontSize ?? 15) * 1.15,
            fontWeight: FontWeight.w700,
            height: 1.42,
            letterSpacing: 0,
          ),
          strong: base.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
          em: base.copyWith(
            fontStyle: FontStyle.italic,
            letterSpacing: 0,
          ),
          listBullet: base.copyWith(letterSpacing: 0),
          blockSpacing: 12,
          listIndent: 22,
          blockquote: base.copyWith(height: 1.62, letterSpacing: 0),
          blockquoteDecoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: .06),
            border: Border(
              left: BorderSide(color: theme.colorScheme.primary, width: 3),
            ),
          ),
          blockquotePadding: const EdgeInsets.all(12),
          code: base.copyWith(
            fontFamily: 'monospace',
            fontFamilyFallback: AppTheme.fontFallback,
            letterSpacing: 0,
            backgroundColor: theme.colorScheme.primary.withValues(alpha: .05),
          ),
          codeblockDecoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          tableHead: base.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
          tableBody: base.copyWith(height: 1.52, letterSpacing: 0),
          tableBorder: TableBorder.all(color: theme.colorScheme.outlineVariant),
          tableCellsPadding: const EdgeInsets.all(10),
        ),
      ),
    );
  }
}

class LessonMathInline extends md.InlineSyntax {
  LessonMathInline(super.pattern, this.tag);
  final String tag;

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Element.text(tag, match[1] ?? ''));
    return true;
  }
}

class LessonMathBlock extends md.BlockSyntax {
  const LessonMathBlock();

  @override
  RegExp get pattern => RegExp(r'^\s*(\$\$|\\\[)\s*$');

  @override
  md.Node parse(md.BlockParser parser) {
    final end = parser.current.content.trim() == r'$$' ? r'$$' : r'\]';
    parser.advance();
    final lines = <String>[];
    while (!parser.isDone && parser.current.content.trim() != end) {
      lines.add(parser.current.content);
      parser.advance();
    }
    if (!parser.isDone) parser.advance();
    return md.Element.text('math-display', lines.join('\n'));
  }
}

class _MathBuilder extends MarkdownElementBuilder {
  _MathBuilder(this.style, this.width, this.display);
  final TextStyle style;
  final double width;
  final bool display;

  @override
  bool isBlockElement() => display;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final source = element.textContent;
    final scheme = Theme.of(context).colorScheme;
    final fallback = SelectableText(
      source,
      style: style.copyWith(
        fontFamily: 'monospace',
        fontFamilyFallback: AppTheme.fontFallback,
        letterSpacing: 0,
      ),
    );
    if (source.length > 12000) return fallback;

    // CRITICAL: `flutter_math_fork` uses KaTeX Latin-only fonts (`KaTeX_Main`)
    // that have ZERO Bangla/Indic glyphs — rendering `\text{সূর্যালোক}` as
    // broken tofu boxes (`□□□`). Render Indic equations natively with shaped
    // Unicode math + NotoSansBengali fallback instead!
    if (LessonRichText.containsIndicScript(source)) {
      final readable = LessonRichText.formatIndicMathToUnicode(source);
      final formulaStyle = style.copyWith(
        fontSize: (style.fontSize ?? 15) + (display ? 0.5 : 0),
        fontWeight: FontWeight.w600,
        height: 1.5,
        letterSpacing: 0,
        fontFamilyFallback: AppTheme.fontFallback,
      );
      if (!display) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(readable, style: formulaStyle),
        );
      }
      return Semantics(
        label: readable,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Container(
            width: width.isFinite ? width : null,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.18),
              ),
            ),
            child: SelectableText(readable, style: formulaStyle),
          ),
        ),
      );
    }

    return Semantics(
      label: source,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: display ? 12 : 2),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width.isFinite ? width : 600),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Math.tex(
              source,
              mathStyle: display ? MathStyle.display : MathStyle.text,
              textStyle: style.copyWith(
                fontSize: (style.fontSize ?? 15) + (display ? 2 : 0),
                letterSpacing: 0,
                fontFamilyFallback: AppTheme.fontFallback,
              ),
              onErrorFallback: (_) => fallback,
            ),
          ),
        ),
      ),
    );
  }
}
