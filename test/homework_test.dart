import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_teacher/models/homework_task.dart';
import 'package:ai_teacher/screens/homework_screen.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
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

const mcqQuestions = [
  HomeworkQuestion(
      id: 1,
      prompt: 'What gives plants the energy to make food?',
      hint: '',
      options: ['Sunlight', 'Plastic', 'Sand', 'Sound'],
      correctIndex: 0,
      explanation: 'Sunlight supplies the energy for photosynthesis.'),
  HomeworkQuestion(
      id: 2,
      prompt: 'Where do roots usually absorb water from?',
      hint: '',
      options: ['Clouds directly', 'The soil', 'Flowers', 'Sunlight'],
      correctIndex: 1,
      explanation: 'Roots absorb water from the soil.'),
  HomeworkQuestion(
      id: 3,
      prompt: 'What do green leaves make during photosynthesis?',
      hint: '',
      options: ['Metal', 'Plastic', 'Food', 'Stones'],
      correctIndex: 2,
      explanation: 'Green leaves use sunlight to make food for the plant.'),
  HomeworkQuestion(
      id: 4,
      prompt: 'Which substance helps leaves capture light?',
      hint: '',
      options: ['Salt', 'Glass', 'Sand', 'Chlorophyll'],
      correctIndex: 3,
      explanation: 'Chlorophyll is the green pigment that captures light.'),
  HomeworkQuestion(
      id: 5,
      prompt: 'Why might a plant struggle in a dark room?',
      hint: '',
      options: [
        'It gets too much sunlight',
        'It cannot capture enough light to make food',
        'Its leaves turn into roots',
        'It no longer needs water'
      ],
      correctIndex: 1,
      explanation:
          'Without enough light, photosynthesis is limited and the plant cannot make enough food.'),
];
const studySuggestions = [
  StudySuggestion(
      question: 'Explain how plants make food.',
      keyPoints: [
        'Sunlight supplies energy.',
        'Leaves use water and carbon dioxide.'
      ],
      revise: 'Revise the photosynthesis diagram.'),
  StudySuggestion(
      question: 'Describe the role of roots.',
      keyPoints: ['Roots absorb water.', 'Roots anchor plants.'],
      revise: 'Revise root structure and functions.'),
];
HomeworkPack mcqPack() =>
    const HomeworkPack(questions: mcqQuestions, suggestions: studySuggestions);
HomeworkTask mcqTask() => HomeworkTask(
    id: homeworkTask().id,
    title: 'Plants practice',
    subject: 'Science',
    questions: mcqQuestions,
    format: 'mcq',
    suggestions: studySuggestions,
    lessonContext: 'Plants use sunlight.',
    studentContext: 'Class 8; WBBSE',
    createdAtIso: '2026-11-29T12:00:00Z');
Map<int, int> correctChoices() =>
    {for (final q in mcqQuestions) q.id: q.correctIndex!};

class HomeworkTeacher extends PageTeacher {
  @override
  Future<HomeworkPack> createMcqHomework(
      {required String subject,
      required String lessonContext,
      required String studentContext,
      required String language,
      Uint8List? imageBytes}) async {
    creations++;
    contextReceived = lessonContext;
    if (fail) throw StateError('Network failure');
    return mcqPack();
  }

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
  test('cloud upsert is owner scoped and failed sync retains local changes',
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
    await store.sync();
    expect(jsonDecode(requests.single.body)['user_id'], 'student-a');
    expect(requests.single.url.path, '/rest/v1/homework_tasks');
    fail = true;
    await store.add(homeworkTask().submit('answer', false));
    await store.sync();
    expect(store.records.single.status, 'submitted');
    expect(store.hasPending, isTrue);
    expect(store.error, isNotNull);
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
    await store.add(homeworkTask());
    final sync = store.sync();
    await Future<void>.delayed(Duration.zero);
    session.adoptSession(authSession('student-b'));
    gate.complete(http.Response('', 204));
    await sync;
    expect(store.records, isEmpty);
    await Future<void>.delayed(Duration.zero);
    store.dispose();
    session.dispose();
  });

  test('MCQ pack validates options, answers, explanations and suggestions', () {
    Map<String, dynamic> json() => {
          'questions': mcqQuestions.map((q) => q.toJson()).toList(),
          'suggestions': studySuggestions.map((s) => s.toJson()).toList()
        };
    expect(HomeworkPack.parse(jsonEncode(json())).questions.length, 5);
    final badIndex = json();
    (badIndex['questions'] as List)[0]['correct_index'] = 4;
    expect(
        () => HomeworkPack.parse(jsonEncode(badIndex)), throwsFormatException);
    final duplicate = json();
    (duplicate['questions'] as List)[0]['options'] = ['A', 'A', 'B', 'C'];
    expect(
        () => HomeworkPack.parse(jsonEncode(duplicate)), throwsFormatException);
    final missingSuggestions = json()..['suggestions'] = [];
    expect(() => HomeworkPack.parse(jsonEncode(missingSuggestions)),
        throwsFormatException);
    final shortSet = json();
    (shortSet['questions'] as List).removeLast();
    expect(
        () => HomeworkPack.parse(jsonEncode(shortSet)), throwsFormatException);
  });

  test('local grading, persistence and retry retain the same generated pack',
      () {
    final choices = correctChoices()..[1] = 3;
    final graded = mcqTask().grade(choices, bangla: false);
    expect(graded.score, 4);
    expect(graded.status, 'reviewed');
    final copy = HomeworkTask.fromJson(graded.toJson());
    expect(copy.answers, choices);
    expect(copy.score, 4);
    expect(copy.suggestions.length, 2);
    final retry = copy.restart();
    expect(retry.status, 'pending');
    expect(retry.review, isNull);
    expect(retry.answers, isEmpty);
    expect(retry.questions, copy.questions);
    expect(retry.suggestions, copy.suggestions);
    expect(() => mcqTask().grade({1: 0}, bangla: false), throwsFormatException);
    expect(HomeworkTask.fromJson(homeworkTask().toJson()).isMcq, isFalse);
  });

  test('one Hub call creates both MCQs and study advice', () async {
    final requests = <http.Request>[];
    final ai = AiTeacherService(
        backend: HubTeacherBackend(client: clientFor((request) async {
      requests.add(request);
      return hubSuccess(
          text: jsonEncode({
        'questions': mcqQuestions.map((q) => q.toJson()).toList(),
        'suggestions': studySuggestions.map((s) => s.toJson()).toList()
      }));
    })));
    final pack = await ai.createMcqHomework(
        subject: 'Science',
        lessonContext: 'THIS LESSON ONLY',
        studentContext: 'Class 8; WBBSE',
        language: 'bn');
    expect(pack.questions.length, 5);
    expect(pack.suggestions.length, 2);
    expect(requests.length, 1);
    expect(requests.single.body, contains('THIS LESSON ONLY'));
    expect(requests.single.body, contains('Class 8; WBBSE'));
    expect(requests.single.body, contains('NEVER predictions or guarantees'));
  });

  testWidgets(
      'take once; no answers upfront; grade and retry without AI credits',
      (tester) async {
    final ai = HomeworkTeacher();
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
    expect(services.entitlement.doubtsUsedToday, 1);
    expect(services.homework.records.single.isMcq, isTrue);
    expect(find.text(mcqQuestions.first.explanation), findsNothing);
    await answerAll(tester);
    await tester.tap(find.byKey(const ValueKey('submit-homework')));
    await tester.pumpAndSettle();
    expect(services.homework.records.single.score, 5);
    expect(services.homework.records.single.status, 'reviewed');
    expect(ai.creations, 1);
    expect(ai.checks, 0);
    expect(services.entitlement.doubtsUsedToday, 1);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('homework-retry')), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const ValueKey('homework-retry')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('homework-retry')));
    await tester.pumpAndSettle();
    expect(services.homework.records.single.answers, isEmpty);
    expect(services.homework.records.single.status, 'pending');
    expect(ai.creations, 1);
    expect(ai.checks, 0);
    expect(services.scans.records, isEmpty);
  });

  testWidgets(
      'suggestions open locally; all five answers required before checking',
      (tester) async {
    final ai = HomeworkTeacher();
    final services = await studyServices(ai);
    await services.homework.add(mcqTask());
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: MaterialApp(home: HomeworkScreen(existingId: mcqTask().id))));
    await tester.tap(find.byKey(const ValueKey('homework-study-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Explain how plants make food.'), findsOneWidget);
    expect(
        find.textContaining('not guaranteed exam questions'), findsOneWidget);
    expect(ai.creations, 0);
    expect(ai.checks, 0);
    await tester.tap(find.byKey(const ValueKey('homework-mcq-tab')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('submit-homework')), 300,
        scrollable: find.byType(Scrollable).first);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('submit-homework')))
            .onPressed,
        isNull);
    expect(services.entitlement.doubtsUsedToday, 0);
  });

  testWidgets('generation is quota gated', (tester) async {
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

  testWidgets(
      'checking existing MCQs works at zero credits with AI switched off',
      (tester) async {
    final ai = HomeworkTeacher();
    final original = await studyServices(ai);
    final services = pausedServices(original, ai);
    services.entitlement.applyRemoteLimits(scans: 0, doubts: 0);
    await services.homework.add(mcqTask());
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: MaterialApp(home: HomeworkScreen(existingId: mcqTask().id))));
    await answerAll(tester);
    await tester.tap(find.byKey(const ValueKey('submit-homework')));
    await tester.pumpAndSettle();
    expect(services.homework.records.single.score, 5);
    expect(ai.creations, 0);
    expect(ai.checks, 0);
    expect(services.entitlement.doubtsUsedToday, 0);
  });

  testWidgets(
      'legacy written homework stays readable without paid photo checking',
      (tester) async {
    final ai = HomeworkTeacher();
    final services = await studyServices(ai);
    await services.homework
        .add(homeworkTask().submit('1. Sunlight', false).withReview(review()));
    await tester.pumpWidget(TeacherScope(
        services: services,
        child:
            MaterialApp(home: HomeworkScreen(existingId: homeworkTask().id))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Earlier written homework'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const ValueKey('submit-homework')), findsNothing);
    expect(ai.checks, 0);
    expect(ai.creations, 0);
  });

  testWidgets(
      'chat reopens same pack without regenerating and does not save chat',
      (tester) async {
    final ai = HomeworkTeacher();
    final services = await studyServices(ai);
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: MaterialApp(
            home: ChatStudioScreen(
                sourcePage:
                    HubSourcePage(imageBytes: LocalImagePicker().bytes)))));
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('chat-homework'));
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(ai.creations, 0);
    await tester.tap(find.byKey(const ValueKey('take-homework')));
    await tester.pumpAndSettle();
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

  testWidgets('notebook filters and narrow Bangla practice fit without AI',
      (tester) async {
    tester.view.physicalSize = const Size(640, 1480);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ai = HomeworkTeacher();
    final services = await studyServices(ai);
    await services.homework
        .add(mcqTask().grade(correctChoices(), bangla: false));
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: const MaterialApp(home: HomeworkListScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Reviewed · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Plants practice'), findsOneWidget);
    await services.preferences.setBangla(true);
    await tester.pumpWidget(TeacherScope(
        services: services,
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!),
            home: HomeworkScreen(existingId: mcqTask().id))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(ai.creations, 0);
    expect(ai.checks, 0);
  });

  testWidgets('AI kill switch blocks generation before credits',
      (tester) async {
    final ai = HomeworkTeacher();
    final original = await studyServices(ai);
    final services = pausedServices(original, ai);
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

Future<void> answerAll(WidgetTester tester) async {
  for (final q in mcqQuestions) {
    final option = find.byKey(ValueKey('mcq-${q.id}-option-${q.correctIndex}'));
    await tester.scrollUntilVisible(option, 250,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
  }
  final submit = find.byKey(const ValueKey('submit-homework'));
  await tester.scrollUntilVisible(submit, 200,
      scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(submit);
  await tester.pumpAndSettle();
}

TeacherServices pausedServices(TeacherServices original, HomeworkTeacher ai) =>
    TeacherServices(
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
