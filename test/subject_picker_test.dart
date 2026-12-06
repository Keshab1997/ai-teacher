import 'package:ai_teacher/screens/profile_screen.dart';
import 'package:ai_teacher/services/student_profile_service.dart';
import 'package:ai_teacher/services/subject_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ProfileRecorder extends StudentProfileService {
  StudentProfile? saved;
  @override
  Future<bool> save(StudentProfile value) async {
    saved = value;
    return true;
  }
}

Future<void> openEditor(
    WidgetTester tester, StudentProfileService service) async {
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) =>
                          StudentProfileEditor(service: service, bn: false)),
                  child: const Text('Open editor'))))));
  await tester.tap(find.text('Open editor'));
  await tester.pumpAndSettle();
}

void main() {
  test(
      'recommendations follow board and class without claiming an official syllabus',
      () {
    expect(SubjectCatalog.suggestions('WBBSE', '10'), contains('Life Science'));
    expect(SubjectCatalog.suggestions('WBBSE', '10'), contains('Mathematics'));
    // The app's own board comes first and knows the NCTB book set.
    expect(SubjectCatalog.boards.first, 'NCTB');
    expect(SubjectCatalog.suggestions('NCTB', '৮'),
        contains('Bangladesh & Global Studies'));
    expect(SubjectCatalog.suggestions('NCTB', '10'), contains('Chemistry'));
    expect(SubjectCatalog.suggestions('NCTB', '10'),
        isNot(contains('Digital Technology')));
    for (final board in SubjectCatalog.boards) {
      for (final level in <String>['4', '8', '10', '12']) {
        for (final subject in SubjectCatalog.suggestions(board, level)) {
          expect(SubjectCatalog.label(subject, true), isNot(subject),
              reason: '$board $level: $subject has no Bangla name');
        }
      }
    }
    expect(
        SubjectCatalog.suggestions('CBSE', '10'), contains('Social Science'));
    expect(SubjectCatalog.suggestions('CBSE', '4'),
        contains('Environmental Studies'));
    expect(SubjectCatalog.suggestions('WBCHSE', '11'), contains('Accountancy'));
    expect(SubjectCatalog.suggestions('ISC', '8'), isEmpty);
    expect(SubjectCatalog.suggestions('My school board', '8'), isEmpty);
    expect(SubjectCatalog.gradeOf('ক্লাস আট'), isNull);
    expect(SubjectCatalog.gradeOf('৮'), 8);
    expect(SubjectCatalog.gradeOf('Class 8'), 8);
    expect(SubjectCatalog.gradeOf('99'), isNull);
    expect(SubjectCatalog.canonical('বাংলা'), 'Bengali');
    expect(SubjectCatalog.canonical('science'), 'Science');
    expect(SubjectCatalog.canonical('Music'), 'Music');
  });

  testWidgets('suggested chips toggle; manual subjects are kept and saved',
      (tester) async {
    final service = _ProfileRecorder()
      ..profile = const StudentProfile(
          name: 'Riya',
          classLevel: '8',
          board: 'WBBSE',
          subjects: <String>['Bengali', 'Science']);
    addTearDown(service.dispose);
    await openEditor(tester, service);
    expect(find.widgetWithText(FilterChip, 'History'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Mathematics'), findsOneWidget,
        reason: 'maths is suggested for every board');
    await tester.ensureVisible(find.widgetWithText(FilterChip, 'History'));
    await tester.tap(find.widgetWithText(FilterChip, 'History'));
    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('custom-subject')));
    await tester.enterText(
        find.byKey(const ValueKey<String>('custom-subject')), 'Music, science');
    await tester.ensureVisible(find.text('Save profile'));
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();
    expect(service.saved!.subjects,
        containsAll(<String>['Bengali', 'Science', 'History', 'Music']));
    expect(
        service.saved!.subjects
            .where((s) => s.toLowerCase() == 'science')
            .length,
        1);
    expect(service.saved!.board, 'WBBSE');
    expect(service.saved!.classLevel, '8');
  });

  testWidgets(
      'board change refreshes suggestions without discarding selected subjects',
      (tester) async {
    final service = _ProfileRecorder()
      ..profile = const StudentProfile(
          name: 'Riya',
          classLevel: '10',
          board: 'WBBSE',
          subjects: <String>['Life Science', 'Music']);
    addTearDown(service.dispose);
    await openEditor(tester, service);
    expect(find.widgetWithText(FilterChip, 'Physical Science'), findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('profile-board')));
    await tester.tap(find.byKey(const ValueKey<String>('profile-board')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CBSE').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilterChip, 'Social Science'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Physical Science'), findsNothing);
    expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'Life Science'))
            .selected,
        isTrue);
    expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'Music'))
            .selected,
        isTrue);
  });

  testWidgets('unlisted class and board remain manually editable',
      (tester) async {
    final service = _ProfileRecorder()
      ..profile = const StudentProfile(
          name: 'Riya',
          classLevel: 'Foundation',
          board: 'My school',
          subjects: <String>['Music']);
    addTearDown(service.dispose);
    await openEditor(tester, service);
    expect(find.text('Enter your class'), findsOneWidget);
    expect(find.text('Enter your board'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Music'), findsOneWidget);
    await tester.ensureVisible(find.text('Save profile'));
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();
    expect(service.saved!.classLevel, 'Foundation');
    expect(service.saved!.board, 'My school');
  });
}
