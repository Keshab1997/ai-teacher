import 'package:ai_teacher/widgets/lesson_rich_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// Madam sometimes writes a diagram as LaTeX (an `array` of Sun → Moon →
/// Earth) inside a fenced block; on the phone the student saw
/// `\beginarray{lcl` and `&` signs. Those blocks become plain rows.
void main() {
  group('LessonRichText LaTeX blocks', () {
    const leaked =
        'সূর্যগ্রহণের সময় সূর্য, চাঁদ ও পৃথিবী একই সরলরেখায় থাকে।\n\n'
        '```latex\n'
        r'\begin{array}{lcl}'
        '\n'
        r'O & o & O \\'
        '\n'
        r'সূর্য & —[আলোর রশ্মি]—► & চাঁদ —[ছায়া]—► & পৃথিবী'
        '\n'
        r'\end{array}'
        '\n'
        '```\n\n'
        'তাই সূর্যগ্রহণ হয়।';

    test('a latex fence with an array becomes plain rows, no fence, no &', () {
      final out = LessonRichText.normalizeMarkdownForDisplay(leaked);
      expect(out, isNot(contains('```')));
      expect(out, isNot(contains('\\begin')));
      expect(out, isNot(contains('\\end')));
      expect(out, isNot(contains('&')));
      expect(out, isNot(contains('\\\\')));
      expect(out, contains('সূর্যগ্রহণের সময়'));
      expect(out, contains('O o O'));
      expect(out, contains('সূর্য —[আলোর রশ্মি]—► চাঁদ —[ছায়া]—► পৃথিবী'));
      expect(out, contains('তাই সূর্যগ্রহণ হয়।'));
      // Rows are separate lines (soft breaks render as lines).
      final rows = out.split('\n').where((l) => l.trim().isNotEmpty).toList();
      expect(rows, contains('O o O'));
      expect(rows.last, 'তাই সূর্যগ্রহণ হয়।');
    });

    test('an untagged fence whose body opens a LaTeX environment is read too',
        () {
      const text = 'X\n\n```\n\\begin{array}{c} a \\\\ b \\end{array}\n```';
      final out = LessonRichText.normalizeMarkdownForDisplay(text);
      expect(out, isNot(contains('```')));
      expect(out, contains('a\nb'));
      expect(out, isNot(contains('begin')));
    });

    test('a \$\$ block with an array becomes rows as well', () {
      const text = 'ফল:\n\n\$\$\n'
          r'\begin{array}{l}'
          '\n'
          r' CO_2 + H_2O \xrightarrow{\text{সূর্যালোক}} C_6H_{12}O_6 '
          '\n'
          r'\end{array}'
          '\n\$\$';
      final out = LessonRichText.normalizeMarkdownForDisplay(text);
      expect(out, isNot(contains('\\begin')));
      expect(out, isNot(contains('&')));
      expect(out, contains('──[সূর্যালোক]──▶'));
      expect(out, contains('CO₂ + H₂O'));
    });

    test('ordinary code blocks are left alone', () {
      const text =
          'কোড:\n\n```dart\nvoid main() { final a = b & c; }\n```\n\nশেষ';
      final out = LessonRichText.normalizeMarkdownForDisplay(text);
      expect(out, text);
    });

    test('latexEnvironmentToText: commands become Unicode, unknowns vanish',
        () {
      final out = LessonRichText.latexEnvironmentToText(
          r'\begin{cases} x = \frac{1}{2} & \text{যদি} \\ y = \sqrt{16} & \text{না হলে} \end{cases}');
      expect(out, 'x = 1 / 2 যদি\ny = √(16) না হলে');
      final stray = LessonRichText.latexEnvironmentToText(
          r'\begin{matrix} \displaystyle a \to b \end{matrix}');
      expect(stray, 'a → b');
      expect(stray, isNot(contains('\\')));
    });
  });

  group('formatIndicMathToUnicode', () {
    test('the parallel-resistance formulas from the phone', () {
      expect(
          LessonRichText.formatIndicMathToUnicode(
              r'R_{\text{মোট}} = R_1 + R_2 + \ldots'),
          'R(মোট) = R₁ + R₂ + …');
      expect(
          LessonRichText.formatIndicMathToUnicode(
              r'\dfrac{1}{R_{\text{মোট}}} = \dfrac{1}{R_1} + \dfrac{1}{R_2} + \cdots'),
          '1 / R(মোট) = 1 / R₁ + 1 / R₂ + …');
    });

    test('brace-less arguments, nested fractions, roots, leftovers', () {
      expect(LessonRichText.formatIndicMathToUnicode(r'\frac12 + \frac1x'),
          '1 / 2 + 1 / x');
      expect(LessonRichText.formatIndicMathToUnicode(r'\frac{a+b}{c}'),
          '(a+b) / c');
      expect(
          LessonRichText.formatIndicMathToUnicode(
              r'\frac{1}{\frac{1}{R_1} + \frac{1}{R_2}}'),
          '1 / (1 / R₁ + 1 / R₂)');
      expect(LessonRichText.formatIndicMathToUnicode(r'\sqrt[3]{27} = 3'),
          '³√(27) = 3');
      expect(LessonRichText.formatIndicMathToUnicode(r'P = \frac{V^2}{R}'),
          'P = V² / R');
      expect(
          LessonRichText.formatIndicMathToUnicode(
              r'\displaystyle x \left( y \right)'),
          'x ( y )');
      expect(LessonRichText.formatIndicMathToUnicode(r'5\%'), '5%');
      expect(
          LessonRichText.formatIndicMathToUnicode(r'a \leftarrow b'), 'a ← b');
    });
  });
}
