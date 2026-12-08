import 'dart:io';

import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/screens/syllabus_screen.dart';
import 'package:ai_teacher/services/syllabus_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  final SyllabusCatalog catalog = SyllabusCatalog.parse(
      File(SyllabusCatalog.nctbAssetPath).readAsStringSync());

  Widget app(Widget home) => MaterialApp(home: home);

  testWidgets(
      'class 9 mathematics lists the chapters with Bangla digits and a tap opens the chapter chat',
      (WidgetTester tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      app(SyllabusScreen(
        subject: 'Mathematics',
        classLevel: '৯',
        isBangla: true,
        catalog: catalog,
        readStore: SyllabusReadStore(),
        openChapter: (SyllabusBook book, SyllabusChapter chapter) =>
            opened.add('${book.id}:${chapter.no}'),
      )),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('syllabus-hero')), findsOneWidget);
    expect(find.textContaining('গণিত সূচিপত্র'), findsOneWidget);
    expect(find.textContaining('০/১৭ অধ্যায় পড়া হয়েছে'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('syllabus-book-nctb-9-10-math')),
        findsOneWidget);
    expect(find.textContaining('৯ম–১০ম'), findsWidgets);
    expect(
        find.byKey(const ValueKey<String>('syllabus-chapter-nctb-9-10-math-1')),
        findsOneWidget);
    expect(find.text('বাস্তব সংখ্যা'), findsOneWidget);
    expect(find.textContaining('অধ্যায় • Real Numbers'), findsOneWidget);
    expect(find.text('১'), findsOneWidget);

    await tester.tap(find
        .byKey(const ValueKey<String>('syllabus-chapter-nctb-9-10-math-1')));
    await tester.pumpAndSettle();
    expect(opened, <String>['nctb-9-10-math:1']);
    expect(find.byType(ChatStudioScreen), findsNothing,
        reason: 'the injected opener is used');

    await tester.tap(
        find.byKey(const ValueKey<String>('syllabus-read-nctb-9-10-math-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('১/১৭ অধ্যায় পড়া হয়েছে'), findsOneWidget);
    expect(find.textContaining('পড়া হয়েছে ✓'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('syllabus-chapter-nctb-9-10-math-17')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('পরিসংখ্যান'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'a book whose chapter list is not in yet offers Deepa instead of inventing rows',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      app(SyllabusScreen(
        subject: 'Mathematics',
        classLevel: '৬ষ্ঠ',
        isBangla: true,
        catalog: catalog,
        readStore: SyllabusReadStore(),
        openChapter: (_, __) {},
      )),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('syllabus-empty-nctb-6-math')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('syllabus-ask-nctb-6-math')),
        findsOneWidget);
    expect(find.text('দীপাকে জিজ্ঞেস করো'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    expect(find.textContaining('অধ্যায় পড়া হয়েছে'), findsNothing);
  });

  testWidgets('a class or board without an NCTB book says so',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      app(SyllabusScreen(
        subject: 'Physics',
        classLevel: '11',
        isBangla: false,
        catalog: catalog,
        readStore: SyllabusReadStore(),
        openChapter: (_, __) {},
      )),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('syllabus-none')), findsOneWidget);
    expect(find.text('Ask Deepa'), findsOneWidget);
    expect(find.textContaining('Physics contents'), findsOneWidget);
  });

  testWidgets('Bangla lists all four books under the বাংলা chip',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      app(SyllabusScreen(
        subject: 'বাংলা',
        classLevel: '৯',
        isBangla: true,
        catalog: catalog,
        readStore: SyllabusReadStore(),
        openChapter: (_, __) {},
      )),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('০/৭৫ অধ্যায় পড়া হয়েছে'), findsOneWidget,
        reason: '26 prose + 28 poems + 5 সহপাঠ + 16 grammar');
    expect(
        find.byKey(
            const ValueKey<String>('syllabus-book-nctb-9-10-bangla-goddo')),
        findsOneWidget);
    expect(find.text('বন্দনা — শাহ মুহম্মদ সগীর'), findsNothing);
    expect(find.text('প্রত্যুপকার — ঈশ্বরচন্দ্র বিদ্যাসাগর'), findsOneWidget);
  });

  testWidgets('a WBBSE profile sees the West Bengal books and the WBBSE name',
      (WidgetTester tester) async {
    final SyllabusCatalog wbbse = SyllabusCatalog.parse(
        File(SyllabusCatalog.wbbseAssetPath).readAsStringSync());
    await tester.pumpWidget(
      app(SyllabusScreen(
        subject: 'বাংলা',
        classLevel: '৬',
        board: 'WBBSE',
        isBangla: true,
        catalog: wbbse,
        readStore: SyllabusReadStore(),
        openChapter: (_, __) {},
      )),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('পশ্চিমবঙ্গ মধ্যশিক্ষা পর্ষদের পাঠ্যবই'),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('syllabus-book-wbbse-6-sahityamela')),
        findsOneWidget);
    expect(find.text('সাহিত্যমেলা'), findsOneWidget);
    expect(find.text('ভরদুপুরে — নীরেন্দ্রনাথ চক্রবর্তী'), findsOneWidget);
    expect(find.textContaining('০/২৯'), findsOneWidget,
        reason: 'the reader header counts its chapters in Bangla digits');
    expect(find.text('এনসিটিবি পাঠ্যবই'), findsNothing,
        reason: 'a WBBSE profile never sees the NCTB label');

    // The 29-row reader pushes the next books below the fold — scroll to them.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('syllabus-book-wbbse-6-hajabarala')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('হ য ব র ল'), findsOneWidget);
    expect(find.text('পূর্ণাঙ্গ গ্রন্থ'), findsOneWidget,
        reason: 'a whole-book reader lists one readable row');
    expect(
        find.byKey(const ValueKey<String>('syllabus-empty-wbbse-6-hajabarala')),
        findsNothing);
    expect(
        find.byKey(
            const ValueKey<String>('syllabus-chapter-wbbse-6-hajabarala-1')),
        findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('syllabus-book-wbbse-6-bhashacharcha')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('ভাষাচর্চা'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('syllabus-book-wbbse-6-blossoms')),
        findsNothing,
        reason: 'English is a different subject chip');
    expect(tester.takeException(), isNull);
  });

  test('the composer draft names the book, the chapter word and the chapter',
      () {
    final math =
        catalog.books.firstWhere((SyllabusBook b) => b.id == 'nctb-9-10-math');
    final eft =
        catalog.books.firstWhere((SyllabusBook b) => b.id == 'nctb-9-10-eft');
    final grammar = catalog.books
        .firstWhere((SyllabusBook b) => b.id == 'nctb-9-10-bangla-grammar');
    expect(
      SyllabusScreen.chapterDraft(math, math.chapters[2], bn: true),
      'গণিত — অধ্যায় ৩: বীজগাণিতিক রাশি। সহজ করে বুঝিয়ে দাও।',
    );
    expect(
      SyllabusScreen.chapterDraft(math, math.chapters[2], bn: false),
      'Mathematics — Chapter 3: Algebraic Expressions. Explain it in simple words.',
    );
    expect(
      SyllabusScreen.chapterDraft(eft, eft.chapters[1], bn: true),
      'English For Today — Unit ২: Climate Change। সহজ করে বুঝিয়ে দাও।',
    );
    expect(
      SyllabusScreen.chapterDraft(grammar, grammar.chapters[10], bn: true),
      'বাংলা ভাষার ব্যাকরণ ও নির্মিতি — নির্মিতি ১১: অনুচ্ছেদ রচনা। সহজ করে বুঝিয়ে দাও।',
    );
  });
}
