import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/screens/lesson_reading_screen.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:ai_teacher/utils/chat_ux_helpers.dart';
import 'package:ai_teacher/widgets/lesson_rich_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';

import 'page_study_test.dart' show PageTeacher, LocalImagePicker, studyServices;

const sampleLesson = r'''## Fractions made simple

**Remember:** keep the denominator the same.

1. Add the numerators.
2. Simplify the answer.

- Work slowly.
- Check each step.

Inline: \(x^2 + y^2\), $\sqrt{16}=4$.

\[
\frac{1}{4}+\frac{2}{4}=\frac{3}{4}
\]

$$
E=mc^2
$$

| Step | Result |
| --- | --- |
| Add | 3/4 |

> A little practice helps!
''';

void main() {
  testWidgets('headings, lists, table and all four math delimiters render',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: LessonRichText(sampleLesson)))));
    await tester.pumpAndSettle();
    expect(find.byType(Math), findsNWidgets(4));
    expect(find.byType(Table), findsOneWidget);
    expect(find.text('Fractions made simple'), findsOneWidget);
    expect(find.text('Add the numerators.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'invalid math falls back and code stays literal; images never load',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: LessonRichText(r'''
Bad maths: $\unknowncommand{x}$.

```text
$not_math$ and **not bold**
```

![Diagram](https://example.invalid/tracker.png)
''')))));
    await tester.pumpAndSettle();
    expect(find.textContaining('unknowncommand'), findsWidgets);
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide equations and tables fit narrow enlarged text',
      (tester) async {
    tester.view.physicalSize = const Size(640, 1400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.4)),
            child: child!),
        home: const Scaffold(
            body: SingleChildScrollView(
                child: Padding(
                    padding: EdgeInsets.all(20), child: LessonRichText(r'''
$$
a+b+c+d+e+f+g+h+i+j+k+l+m+n+o+p+q+r=s
$$

| A long heading | Another column | Third column |
| --- | --- | --- |
| Words and details | More details | The result |
'''))))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Math), findsOneWidget);
  });

  testWidgets(
      'preview is a local snapshot, resizes and never calls AI or saves',
      (tester) async {
    final ai = PageTeacher();
    final services = await studyServices(ai);
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: MaterialApp(
            home: ChatStudioScreen(
                sourcePage:
                    HubSourcePage(imageBytes: LocalImagePicker().bytes)))));
    await tester.pumpAndSettle();
    final calls = ai.subjects.length;
    final book = find.byKey(const ValueKey('chat-reading-preview'));
    await tester.ensureVisible(book);
    await tester.pumpAndSettle();
    await tester.tap(book);
    await tester.pumpAndSettle();
    expect(find.byType(LessonReadingScreen), findsOneWidget);
    expect(find.text('Your lesson book'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reading-larger')));
    await tester.pumpAndSettle();
    expect(find.text('18'), findsOneWidget);
    expect(ai.subjects.length, calls);
    expect(ai.inspections, 0);
    expect(services.scans.records, isEmpty);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ChatStudioScreen), findsOneWidget);
  });

  testWidgets(
      'Bangla inside LaTeX equations renders shaped Unicode text instead of KaTeX tofu boxes',
      (tester) async {
    const banglaScienceLesson = r'''### সালোকসংশ্লেষ সমীকরণ

\[
6CO_2 + 12H_2O \xrightarrow{\text{সূর্যালোক, ক্লোরোফিল}} C_6H_{12}O_6 + 6O_2 + 6H_2O
\]

\[
C_6H_{12}O_6 + 6O_2 \rightarrow 6CO_2 + 6H_2O + \text{শক্তি (ATP)}
\]

সূত্র: \(\text{রোধ (R)} = \frac{\text{বিভব (V)}}{\text{প্রবাহমাত্রা (I)}}\).
''';

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: const Scaffold(
        body: SingleChildScrollView(child: LessonRichText(banglaScienceLesson)),
      ),
    ));
    await tester.pumpAndSettle();

    // Indic equations bypass Latin-only KaTeX_Main (`Math`) so Bangla glyphs
    // never render as tofu boxes or raw `\xrightarrow{\text{...}}`.
    expect(find.byType(Math), findsNothing);
    expect(find.textContaining('সূর্যালোক, ক্লোরোফিল'), findsOneWidget);
    expect(find.textContaining('C₆H₁₂O₆'), findsNWidgets(2));
    expect(find.textContaining('শক্তি (ATP)'), findsOneWidget);
    expect(find.textContaining(r'\xrightarrow'), findsNothing);
    expect(find.textContaining(r'\text'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Bangla bold flanking and mid-stream unclosed ** never leak raw asterisks',
      (tester) async {
    const streamingBangla =
        '''**'আমাদের পারিপার্শ্বিক পদার্থ'** অধ্যায়ে স্বাগতম।

**উত্তর:**লোথাল হলো সিন্ধু সভ্যতার বন্দর।

১. **কণাগুলো খুব ▍''';

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: const Scaffold(
        body: SingleChildScrollView(
          child: LessonRichText(streamingBangla, selectable: false),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('কণাগুলো খুব'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
      'AppTheme zeroes letterSpacing and sets NotoSansBengali fallback; safeTruncate preserves conjuncts',
      () {
    final light = AppTheme.light();
    final dark = AppTheme.dark();
    for (final style in <TextStyle?>[
      light.textTheme.bodyLarge,
      light.textTheme.bodyMedium,
      light.textTheme.bodySmall,
      light.textTheme.titleMedium,
      light.textTheme.labelLarge,
      dark.textTheme.bodyMedium,
    ]) {
      expect(style?.letterSpacing, 0);
      expect(style?.fontFamilyFallback, contains('NotoSansBengali'));
    }

    // `বিজ্ঞান` has UTF-16 code units: ব + ি + জ + ্ + ঞ + া + ন (3 graphemes: বি, জ্ঞা, ন).
    // Raw `.substring(0, 4)` would slice right after `্` (dangling halant)!
    final truncated = ChatUxHelpers.safeTruncate('বিজ্ঞান ও প্রযুক্তি', 2);
    expect(truncated, 'বিজ্ঞা…');
    expect(truncated.contains('্…'), isFalse);
  });
}
