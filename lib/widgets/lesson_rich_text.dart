import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as md;

/// Shared, offline-only lesson rendering. Images and links never fetch content.
class LessonRichText extends StatelessWidget {
  const LessonRichText(this.text,
      {super.key, this.style, this.selectable = true});
  final String text;
  final TextStyle? style;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = (theme.textTheme.bodyMedium ?? const TextStyle()).merge(style);
    return LayoutBuilder(
        builder: (context, constraints) => MarkdownBody(
              data: text,
              selectable: selectable,
              softLineBreak: true,
              extensionSet: md.ExtensionSet.gitHubFlavored,
              blockSyntaxes: const [LessonMathBlock()],
              inlineSyntaxes: [
                LessonMathInline(r'\\\(([\s\S]+?)\\\)', 'math-inline'),
                LessonMathInline(r'\\\[([\s\S]+?)\\\]', 'math-display'),
                LessonMathInline(r'\$\$([\s\S]+?)\$\$', 'math-display'),
                LessonMathInline(r'(?<![\\\$])\$(?!\s|\$)([^\$\n]*?\S)\$(?!\d)',
                    'math-inline'),
              ],
              builders: {
                'math-inline': _MathBuilder(base, constraints.maxWidth, false),
                'math-display': _MathBuilder(base, constraints.maxWidth, true),
              },
              imageBuilder: (uri, title, alt) =>
                  Text(alt ?? title ?? '', style: base),
              onTapLink: (_, __, ___) {},
              styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
                p: base.copyWith(height: 1.65),
                h1: base.copyWith(
                    fontSize: (base.fontSize ?? 15) * 1.5,
                    fontWeight: FontWeight.w800,
                    height: 1.3),
                h2: base.copyWith(
                    fontSize: (base.fontSize ?? 15) * 1.3,
                    fontWeight: FontWeight.w800,
                    height: 1.35),
                h3: base.copyWith(
                    fontSize: (base.fontSize ?? 15) * 1.15,
                    fontWeight: FontWeight.w700),
                strong: base.copyWith(fontWeight: FontWeight.w800),
                em: base.copyWith(fontStyle: FontStyle.italic),
                listBullet: base,
                blockSpacing: 12,
                listIndent: 22,
                blockquote: base.copyWith(height: 1.6),
                blockquoteDecoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: .06),
                    border: Border(
                        left: BorderSide(
                            color: theme.colorScheme.primary, width: 3))),
                blockquotePadding: const EdgeInsets.all(12),
                code: base.copyWith(
                    fontFamily: 'monospace',
                    backgroundColor:
                        theme.colorScheme.primary.withValues(alpha: .05)),
                codeblockDecoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12)),
                tableHead: base.copyWith(fontWeight: FontWeight.w800),
                tableBody: base,
                tableBorder:
                    TableBorder.all(color: theme.colorScheme.outlineVariant),
                tableCellsPadding: const EdgeInsets.all(10),
              ),
            ));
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
  Widget? visitElementAfterWithContext(BuildContext context, md.Element element,
      TextStyle? preferredStyle, TextStyle? parentStyle) {
    final source = element.textContent;
    final fallback =
        SelectableText(source, style: style.copyWith(fontFamily: 'monospace'));
    if (source.length > 12000) return fallback;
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
                      fontSize: (style.fontSize ?? 15) + (display ? 2 : 0)),
                  onErrorFallback: (_) => fallback,
                )),
          ),
        ));
  }
}
