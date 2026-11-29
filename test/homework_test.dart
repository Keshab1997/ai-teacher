import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_teacher/models/homework_task.dart';
import 'package:ai_teacher/screens/homework_screen.dart';
import 'package:ai_teacher/screens/explain_screen.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'ai_hub_backend_test.dart' show clientFor, hubSuccess;
import 'package:ai_teacher/services/homework_store.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'page_study_test.dart' show PageTeacher, LocalImagePicker, studyServices;

const questions = [
  HomeworkQuestion(
      id: 1,
      prompt: 'What do plants need to make food?',
      hint: 'Think about sunlight.'),
  HomeworkQuestion(
      id: 2, prompt: 'What do roots absorb?', hint: 'Think about the soil.'),
  HomeworkQuestion(
      id: 3,
      prompt: 'Why do plants need leaves?',
      hint: 'Think about their kitchen.'),
];
HomeworkTask homeworkTask() => const HomeworkTask(
    id: 'f50c6d41-6e9a-4cb4-83bf-80781d5a5607',
    title: 'Plants homework',
    subject: 'Science',
    questions: questions,
    lessonContext: 'Plants use sunlight.',
    studentContext: 'Class 8; WBBSE',
    createdAtIso: '2026-11-29T12:00:00Z');
HomeworkReview review({bool readable = true}) => HomeworkReview.parse(
    jsonEncode({
      'readable': readable,
      'summary': readable ? 'Good practice!' : 'Please send a clearer photo.',
      'items': [
        for (final q in questions)
          {
            'id': q.id,
            'status': 'correct',
            'feedback': readable
                ? 'Well done. Keep practising.'
                : 'The answer cannot be read reliably.'
          }
      ]
    }),
    questions);

class HomeworkTeacher extends PageTeacher {
  int creations = 0;
  int checks = 0;
  String? contextReceived;
  Uint8List? photoReceived;
  Completer<HomeworkReview>? pending;
  bool fail = false;
  @override
  Future<List<HomeworkQuestion>> createHomework(
      {required String subject,
      required String lessonContext,
      required String studentContext,
      required String language,
      Uint8List? imageBytes}) async {
    creations++;
    contextReceived = lessonContext;
    return questions;
  }

  @override
  Future<HomeworkReview> checkHomework(
      {required HomeworkTask task,
      required String language,
      Uint8List? imageBytes}) async {
    checks++;
    photoReceived = imageBytes;
    if (fail) throw StateError('Network failure');
    return pending == null ? review() : pending!.future;
  }
}

SupabaseSession authSession(String user) => SupabaseSession(
    accessToken: 'test-token',
    refreshToken: 'test-refresh',
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    userId: user);

class PausedHomeworkConfig extends RemoteConfigService {
  @override
  bool get aiEnabled => false;
}

void main() {
  test('Hub homework uses lesson/profile and photo checks use the PNG mime',
      () async {
    final requests = <http.Request>[];
    var checking = false;
    final ai = AiTeacherService(
        backend: HubTeacherBackend(client: clientFor((request) async {
      requests.add(request);
      return hubSuccess(
          text: jsonEncode(checking
              ? review().toJson()
              : {'questions': questions.map((q) => q.toJson()).toList()}));
    })));
    final generated = await ai.createHomework(
        subject: 'Science',
        lessonContext: 'SELECTED LESSON ONLY',
        studentContext: 'Class 8; WBBSE',
        language: 'bn');
    expect(generated.length, 3);
    expect(requests.single.body, contains('SELECTED LESSON ONLY'));
    expect(requests.single.body, contains('Class 8; WBBSE'));
    expect(requests.single.body, contains('NO answers'));
    checking = true;
    final result = await ai.checkHomework(
        task: homeworkTask().submit('', true),
        language: 'bn',
        imageBytes: LocalImagePicker().bytes);
    expect(result.readable, isTrue);
    expect(requests.last.body, contains('data:image/png;base64,'));
    expect(requests.last.body, contains('never an official grade'));
  });

  test('question parser enforces 3–5 questions and sequential IDs', () {
    expect(
        HomeworkQuestion.parseSet(jsonEncode(
            {'questions': questions.map((q) => q.toJson()).toList()})).length,
        3);
    expect(() => HomeworkQuestion.parseSet('{"questions":[]}'),
        throwsFormatException);
    expect(
        () => HomeworkQuestion.parseSet(jsonEncode({
              'questions': [
                questions[0].toJson(),
                questions[0].toJson(),
                questions[2].toJson()
              ]
            })),
        throwsFormatException);
  });
  test('unclear answers never become wrong grades or Reviewed', () {
    final task =
        homeworkTask().submit('', true).withReview(review(readable: false));
    expect(task.status, 'submitted');
    expect(task.review!.items.every((r) => r['status'] == 'unclear'), isTrue);
    expect(task.needsRetry, isTrue);
    expect(HomeworkTask.fromJson(task.toJson()).status, 'submitted');
    expect(
        () => HomeworkReview.parse(
            '{"readable":true,"summary":"Okay","items":[]}', questions),
        throwsFormatException);
    expect(
        homeworkTask().submit('1. Sunlight', false).withReview(review()).status,
        'reviewed');
  });
  test('homework persists locally without touching saved chat history',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = HomeworkStore(prefs: prefs);
    await store.add(homeworkTask());
    await store.add(homeworkTask().submit('1. Sunlight', false));
    final reopened = HomeworkStore(prefs: prefs);
    expect(reopened.records.single.status, 'submitted');
    expect(reopened.records.single.submission, '1. Sunlight');
    expect(prefs.getString('ai_teacher_scans_v1'), isNull);
    expect(
        reopened.records.single.toJson().keys.any((k) => k.contains('bytes')),
        isFalse);
    store.dispose();
    reopened.dispose();
  });
  test('cloud upsert is owner scoped and failed writes retain old state',
      () async {
    final session = SupabaseSessionService(
        supabaseUrl: 'https://example.supabase.co', anonKey: 'public')
      ..adoptSession(authSession('student-a'));
    final requests = <http.Request>[];
    bool fail = false;
    final store = HomeworkStore(client: MockClient((request) async {
      requests.add(request);
      return http.Response('', fail ? 503 : 204);
    }))
      ..bindSession(session);
    addTearDown(store.dispose);
    addTearDown(session.dispose);
    await store.add(homeworkTask());
    expect(jsonDecode(requests.single.body)['user_id'], 'student-a');
    expect(requests.single.url.path, '/rest/v1/homework_tasks');
    fail = true;
    await expectLater(
        store.add(homeworkTask().submit('answer', false)), throwsStateError);
    expect(store.records.single.status, 'pending');
    session.adoptSession(authSession('student-b'));
    expect(store.records, isEmpty);
  });
  test('account switch during cloud write cannot leak old homework', () async {
    final session = SupabaseSessionService(
        supabaseUrl: 'https://example.supabase.co', anonKey: 'public')
      ..adoptSession(authSession('student-a'));
    final gate = Completer<http.Response>();
    final store = HomeworkStore(
        client: MockClient((request) => request.method == 'POST'
            ? gate.future
            : Future.value(http.Response('[]', 200))))
      ..bindSession(session);
    final save = store.add(homeworkTask());
    final expectation = expectLater(save, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    session.adoptSession(authSession('student-b'));
    gate.complete(http.Response('', 204));
    await expectation;
    expect(store.records, isEmpty);
    await Future<void>.delayed(Duration.zero);
    store.dispose();
    session.dispose();
  });

  testWidgets(
      'explicit take, local hint, submitted state and review; reopening is free',
      (tester) async {
    final ai = HomeworkTeacher()..pending = Completer<HomeworkReview>();
    final services = await studyServices(ai);
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: const MaterialApp(
            home: HomeworkScreen(
                subject: 'Science', lessonContext: 'Plants use sunlight.'))));
    expect(ai.creations, 0);
    await tester.tap(find.byKey(const ValueKey('take-homework')));
    await tester.pumpAndSettle();
    expect(ai.creations, 1);
    expect(ai.contextReceived, 'Plants use sunlight.');
    expect(services.homework.records.single.status, 'pending');
    expect(services.entitlement.doubtsUsedToday, 1);
    await tester.scrollUntilVisible(find.text('A little hint').first, 150,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('A little hint').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('A little hint').first);
    await tester.pumpAndSettle();
    expect(find.text('Think about sunlight.'), findsOneWidget);
    expect(ai.creations, 1);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('homework-answer')), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byKey(const ValueKey('homework-answer')),
        '1. Sunlight and water. 2. Water. 3. Make food.');
    await tester.ensureVisible(find.byKey(const ValueKey('submit-homework')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('submit-homework')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(services.homework.records.single.status, 'submitted');
    expect(ai.checks, 1);
    ai.pending!.complete(review());
    await tester.pumpAndSettle();
    expect(services.homework.records.single.status, 'reviewed');
    expect(services.scans.records, isEmpty);
    final id = services.homework.records.single.id;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: MaterialApp(home: HomeworkScreen(existingId: id))));
    await tester.pumpAndSettle();
    expect(ai.creations, 1);
    expect(ai.checks, 1);
    expect(services.entitlement.doubtsUsedToday, 2);
  });
  testWidgets(
      'photo attachment sends nothing until submit and unclear review stays submitted',
      (tester) async {
    final ai = HomeworkTeacher()..pending = Completer<HomeworkReview>();
    final services = await studyServices(ai);
    await services.homework.add(homeworkTask());
    final picker = LocalImagePicker();
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: MaterialApp(
            home: HomeworkScreen(
                existingId: homeworkTask().id, picker: picker))));
    await tester.scrollUntilVisible(find.text('Attach notebook photo'), 250,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Attach notebook photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Attach notebook photo'));
    await tester.pumpAndSettle();
    expect(ai.checks, 0);
    await tester.ensureVisible(find.byKey(const ValueKey('submit-homework')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('submit-homework')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(ai.photoReceived, picker.bytes);
    ai.pending!.complete(review(readable: false));
    await tester.pumpAndSettle();
    expect(services.homework.records.single.status, 'submitted');
    expect(services.homework.records.single.photoSubmitted, isTrue);
    expect(services.scans.records, isEmpty);
  });
  testWidgets('no answer means no AI call and no credit spent', (tester) async {
    final ai = HomeworkTeacher();
    final services = await studyServices(ai);
    await services.homework.add(homeworkTask());
    await tester.pumpWidget(TeacherScope(
        services: services,
        child:
            MaterialApp(home: HomeworkScreen(existingId: homeworkTask().id))));
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('submit-homework')), 250,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const ValueKey('submit-homework')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('submit-homework')));
    await tester.pumpAndSettle();
    expect(ai.checks, 0);
    expect(services.entitlement.doubtsUsedToday, 0);
  });
  testWidgets('quota blocks homework without an AI call or a record',
      (tester) async {
    final ai = HomeworkTeacher();
    final services = await studyServices(ai);
    services.entitlement.applyRemoteLimits(scans: 3, doubts: 0);
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: const MaterialApp(
            home:
                HomeworkScreen(subject: 'Science', lessonContext: 'Plants'))));
    await tester.tap(find.byKey(const ValueKey('take-homework')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(ai.creations, 0);
    expect(services.homework.records, isEmpty);
  });

  testWidgets('failed AI check preserves Submitted and typed answers',
      (tester) async {
    final ai = HomeworkTeacher()..fail = true;
    final services = await studyServices(ai);
    await services.homework.add(homeworkTask());
    await tester.pumpWidget(TeacherScope(
        services: services,
        child:
            MaterialApp(home: HomeworkScreen(existingId: homeworkTask().id))));
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('homework-answer')), 250,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(
        find.byKey(const ValueKey('homework-answer')), '1. Sunlight');
    await tester.ensureVisible(find.byKey(const ValueKey('submit-homework')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('submit-homework')));
    await tester.pumpAndSettle();
    expect(services.homework.records.single.status, 'submitted');
    expect(services.homework.records.single.submission, '1. Sunlight');
    expect(services.homework.records.single.review, isNull);
    expect(services.scans.records, isEmpty);
  });

  testWidgets('notebook filters and narrow Bangla homework fit without AI',
      (tester) async {
    tester.view.physicalSize = const Size(640, 1480);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ai = HomeworkTeacher();
    final services = await studyServices(ai);
    await services.homework
        .add(homeworkTask().submit('1. Sunlight', false).withReview(review()));
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: const MaterialApp(home: HomeworkListScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Reviewed · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Plants homework'), findsOneWidget);
    expect(ai.creations, 0);
    expect(ai.checks, 0);
    await services.preferences.setBangla(true);
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!),
            home: HomeworkScreen(existingId: homeworkTask().id))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'chat opens an explicit homework choice and reopens the same task',
      (tester) async {
    final ai = HomeworkTeacher();
    final services = await studyServices(ai);
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: MaterialApp(
            home: ExplainScreen(
                subject: '', imageBytes: LocalImagePicker().bytes))));
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('chat-homework'));
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(ai.creations, 0);
    await tester.tap(find.byKey(const ValueKey('take-homework')));
    await tester.pumpAndSettle();
    expect(ai.creations, 1);
    expect(services.homework.records.length, 1);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('take-homework')), findsNothing);
    expect(ai.creations, 1);
    expect(services.scans.records, isEmpty);
  });

  testWidgets('AI kill switch blocks homework before quota or generation',
      (tester) async {
    final ai = HomeworkTeacher();
    final original = await studyServices(ai);
    final services = TeacherServices(
        preferences: original.preferences,
        entitlement: original.entitlement,
        ai: ai,
        scans: original.scans,
        homework: original.homework,
        pdf: original.pdf,
        voice: original.voice,
        admin: original.admin,
        remoteConfig: PausedHomeworkConfig(),
        supabase: original.supabase,
        pulseController: original.pulseController,
        reviewController: original.reviewController);
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: const MaterialApp(
            home:
                HomeworkScreen(subject: 'Science', lessonContext: 'Plants'))));
    await tester.tap(find.byKey(const ValueKey('take-homework')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(ai.creations, 0);
    expect(services.homework.records, isEmpty);
    expect(services.entitlement.doubtsUsedToday, 0);
  });
}
