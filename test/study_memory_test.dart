import 'dart:async';
import 'dart:convert';
import 'package:ai_teacher/models/study_memory.dart';
import 'package:ai_teacher/screens/study_memory_screen.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/services/study_memory_store.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'homework_test.dart' show authSession, mcqTask, correctChoices;
import 'page_study_test.dart' show studyServices, PageTeacher;

StudyMemory memory(
        {String id = 'one',
        String subject = 'Science',
        String content = 'Plants need sunlight.',
        String date = '2026-11-28T12:00:00Z'}) =>
    StudyMemory(
        id: id,
        subject: subject,
        title: 'Plants',
        kind: 'lesson_chat',
        content: content,
        createdAtIso: date);
void main() {
  test('automatic records persist separately and serialise concurrent capture',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = StudyMemoryStore(prefs: prefs);
    await Future.wait(
        [store.capture(memory()), store.capture(memory(id: 'two'))]);
    expect(StudyMemoryStore(prefs: prefs).records.length, 2);
    expect(prefs.getString('ai_teacher_scans_v1'), isNull);
    expect(prefs.getString('ai_teacher_homework_v1'), isNull);
    await store.remove('one');
    expect(store.records.single.id, 'two');
    await store.clearAll();
    expect(StudyMemoryStore(prefs: prefs).records, isEmpty);
  });
  test('subject and date filters prevent mixed context, with bounded excerpts',
      () async {
    final store = StudyMemoryStore(seeded: [
      memory(),
      memory(
          id: 'two',
          subject: 'History',
          content: 'Plants war history',
          date: '2026-11-29T12:00:00Z')
    ]);
    expect(store.contextFor('plants', subject: 'Science'),
        isNot(contains('History')));
    expect(store.contextFor('2026-11-29 plants'),
        isNot(contains('Plants need sunlight')));
    expect(store.contextFor('2020-01-01'), isEmpty);
    expect(
        store.contextFor('plants', budget: 40).length, lessThanOrEqualTo(40));
  });
  test('offline outbox retries same IDs, private account caches do not mix',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final session = SupabaseSessionService(
        supabaseUrl: 'https://example.supabase.co', anonKey: 'public')
      ..adoptSession(authSession('student-a'));
    var fail = true;
    final requests = <http.Request>[];
    final store = StudyMemoryStore(
        prefs: prefs,
        client: MockClient((r) async {
          requests.add(r);
          return http.Response(
              fail
                  ? ''
                  : r.method == 'GET'
                      ? jsonEncode([
                          {...memory().toJson(), 'user_id': 'student-a'}
                        ])
                      : '',
              fail
                  ? 503
                  : r.method == 'GET'
                      ? 200
                      : 204);
        }))
      ..bindSession(session);
    await store.capture(memory());
    await store.sync();
    expect(store.records.length, 1);
    expect(store.hasPending, isTrue);
    expect(store.error, isNotNull);
    session.adoptSession(authSession('student-b'));
    expect(store.records, isEmpty);
    expect(store.hasPending, isFalse);
    session.adoptSession(authSession('student-a'));
    expect(store.records.length, 1);
    expect(store.hasPending, isTrue);
    fail = false;
    await store.refresh();
    expect(store.hasPending, isFalse);
    expect(
        requests
            .where((r) => r.method == 'POST')
            .map((r) => jsonDecode(r.body)['id']),
        everyElement('one'));
    expect(
        requests
            .where((r) => r.method == 'POST')
            .map((r) => jsonDecode(r.body)['user_id']),
        everyElement('student-a'));
    await store.clearAll();
    await store.sync();
    expect(requests.last.url.queryParameters['user_id'], 'eq.student-a');
    store.dispose();
    session.dispose();
  });
  test('account switch during cloud write discards queued old-owner capture',
      () async {
    final session = SupabaseSessionService(
        supabaseUrl: 'https://example.supabase.co', anonKey: 'public')
      ..adoptSession(authSession('student-a'));
    final gate = Completer<http.Response>();
    final requests = <http.Request>[];
    final store = StudyMemoryStore(client: MockClient((r) {
      requests.add(r);
      return gate.future;
    }))
      ..bindSession(session);
    final first = store.capture(memory());
    final second = store.capture(memory(id: 'two'));
    await Future<void>.delayed(Duration.zero);
    session.adoptSession(authSession('student-b'));
    gate.complete(http.Response('', 204));
    await Future.wait([first, second]);
    expect(store.records, isEmpty);
    expect(requests.length, 1);
    store.dispose();
    session.dispose();
  });
  test('cloud refresh paginates without dropping older study records',
      () async {
    final session = SupabaseSessionService(
        supabaseUrl: 'https://example.supabase.co', anonKey: 'public')
      ..adoptSession(authSession('student-a'));
    final store = StudyMemoryStore(client: MockClient((r) async {
      final offset = int.parse(r.url.queryParameters['offset']!);
      return http.Response(
          jsonEncode(offset == 0
              ? List.generate(200, (i) => memory(id: '$i').toJson())
              : [memory(id: 'older').toJson()]),
          200);
    }))
      ..bindSession(session);
    await store.refresh();
    expect(store.records.length, 201);
    expect(store.records.last.id, 'older');
    store.dispose();
    session.dispose();
  });
  testWidgets(
      'normal chat records automatically but never receives prior memory',
      (tester) async {
    final ai = PageTeacher();
    final s = await studyServices(ai);
    await s.memory.capture(memory(content: 'PRIVATE PRIOR MEMORY'));
    await tester.pumpWidget(TeacherScope(
        services: s,
        child: const MaterialApp(
            home: ChatStudioScreen(
                initialSubject: 'Science',
                sourcePage: HubSourcePage(pageText: 'Current page text')))));
    await tester.pumpAndSettle();
    expect(ai.texts, isEmpty);
    await tester.tap(find.byKey(const ValueKey('quick-explain-page')));
    await tester.pumpAndSettle();
    await s.memory.refresh();
    expect(s.memory.records.length, 2);
    expect(s.memory.records.first.content, contains('Deepa (AI answer)'));
    expect(ai.texts.single, 'Current page text');
    expect(ai.texts.single, isNot(contains('PRIVATE PRIOR MEMORY')));
    // The lesson is kept for "Continue learning"; memory stays the notebook.
    expect(s.scans.records.single.extractedText, 'Current page text');
    expect(
      find.byKey(const ValueKey<String>('studio-memory-btn')),
      findsOneWidget,
    );
  });
  test(
      'every homework attempt is recorded without losing earlier wrong answers',
      () async {
    final s = await studyServices(PageTeacher());
    await s.homework.add(mcqTask());
    await s.memory.refresh();
    expect(s.memory.records.single.content, isNot(contains('correct index')));
    await s.homework
        .add(mcqTask().grade(correctChoices()..[1] = 3, bangla: false));
    await s.memory.refresh();
    await s.homework.add(mcqTask().grade(correctChoices(), bangla: false));
    await s.memory.refresh();
    expect(s.memory.records.length, 3);
    expect(
        s.memory.records.any((r) => r.content.contains('Practice score: 4/5')),
        isTrue);
    expect(
        s.memory.records.any((r) => r.content.contains('Practice score: 5/5')),
        isTrue);
    expect(s.scans.records, isEmpty);
  });
  testWidgets(
      'explicit memory question uses records, one credit, and no recursive recording',
      (tester) async {
    final ai = PageTeacher();
    final s = await studyServices(ai);
    await s.memory.capture(memory(content: 'MEMORY EVIDENCE FOR PLANTS'));
    await tester.pumpWidget(TeacherScope(
        services: s, child: const MaterialApp(home: StudyMemoryScreen())));
    await tester.pumpAndSettle();
    expect(ai.texts, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('memory-question')),
        'What did I learn about plants?');
    await tester.ensureVisible(find.byKey(const ValueKey('ask-memory')));
    await tester.tap(find.byKey(const ValueKey('ask-memory')));
    await tester.pumpAndSettle();
    expect(ai.texts.single, contains('MEMORY EVIDENCE FOR PLANTS'));
    expect(ai.texts.single, contains('not proof of weakness'));
    expect(s.entitlement.doubtsUsedToday, 1);
    expect(s.memory.records.length, 1);
    expect(s.scans.records, isEmpty);
  });
  testWidgets('empty memory questions do not spend a credit', (tester) async {
    final ai = PageTeacher();
    final s = await studyServices(ai);
    await tester.pumpWidget(TeacherScope(
        services: s, child: const MaterialApp(home: StudyMemoryScreen())));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('memory-question')), 'What did I study?');
    await tester.ensureVisible(find.byKey(const ValueKey('ask-memory')));
    await tester.tap(find.byKey(const ValueKey('ask-memory')));
    await tester.pumpAndSettle();
    expect(ai.texts, isEmpty);
    expect(s.entitlement.doubtsUsedToday, 0);
  });
  testWidgets('memory answering is quota gated, browsing is free',
      (tester) async {
    final ai = PageTeacher();
    final s = await studyServices(ai);
    await s.memory.capture(memory());
    s.entitlement.applyRemoteLimits(scans: 0, doubts: 0);
    await tester.pumpWidget(TeacherScope(
        services: s, child: const MaterialApp(home: StudyMemoryScreen())));
    await tester.pumpAndSettle();
    expect(s.memory.records.length, 1);
    expect(s.entitlement.doubtsUsedToday, 0);
    await tester.enterText(
        find.byKey(const ValueKey('memory-question')), 'What did I learn?');
    await tester.ensureVisible(find.byKey(const ValueKey('ask-memory')));
    await tester.tap(find.byKey(const ValueKey('ask-memory')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(ai.texts, isEmpty);
    expect(s.entitlement.doubtsUsedToday, 0);
  });
  test('deleted memory is not recalled or recreated by later refresh',
      () async {
    final store = StudyMemoryStore();
    await store.capture(memory());
    await store.clearAll();
    await store.refresh();
    expect(store.contextFor('plants'), isEmpty);
    expect(store.records, isEmpty);
  });
  testWidgets('Bangla memory notebook fits narrow enlarged-text display',
      (tester) async {
    tester.view.physicalSize = const Size(640, 1480);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = await studyServices(PageTeacher());
    await s.preferences.setBangla(true);
    await s.memory.capture(memory());
    await tester.pumpWidget(TeacherScope(
        services: s,
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!),
            home: const StudyMemoryScreen())));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
