import 'package:ai_teacher/screens/explain_screen.dart';
import 'package:ai_teacher/screens/lesson_reading_screen.dart';
import 'package:ai_teacher/services/teacher_services.dart';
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
            home: ExplainScreen(
                subject: '', imageBytes: LocalImagePicker().bytes))));
    await tester.pumpAndSettle();
    final calls = ai.subjects.length;
    await tester.tap(find.byKey(const ValueKey('chat-reading-preview')));
    await tester.pumpAndSettle();
    expect(find.byType(LessonReadingScreen), findsOneWidget);
    expect(find.text('Your lesson book'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reading-larger')));
    await tester.pumpAndSettle();
    expect(find.text('18'), findsOneWidget);
    expect(ai.subjects.length, calls);
    expect(ai.inspections, 1);
    expect(services.scans.records, isEmpty);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ExplainScreen), findsOneWidget);
  });
}
