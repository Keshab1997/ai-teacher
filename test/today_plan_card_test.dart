import 'dart:convert';

import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/chat_studio/hub_quiz_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:ai_teacher/widgets/today_plan_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'page_study_test.dart' show PageTeacher, studyServices;

const String _kQuizJson =
    '{"questions":[{"id":1,"prompt":"সাঁতারে কোন চালে হাত ও পা একসাথে নড়ে?","options":["ক্রল","ব্রেস্টস্ট্রোক","বাটারফ্লাই","ফ্রিস্টাইল"],"correct_index":1,"explanation":"ব্রেস্টস্ট্রোক।"},'
    '{"id":2,"prompt":"Which gas do plants absorb?","options":["Oxygen","Nitrogen","Carbon dioxide","Hydrogen"],"correct_index":2,"explanation":"CO2."}]}';

const String _kLesson =
    'সালোকসংশ্লেষ হলো সবুজ উদ্ভিদের আলোর উপস্থিতিতে নিজেদের খাদ্য তৈরি করার প্রক্রিয়া। '
    'এতে ক্লোরোফিল সূর্যালোক শোষণ করে এবং অক্সিজেন বের হয়।';

final DateTime _now = DateTime(2026, 12, 2, 9, 30);

/// Two days ago: a lesson on photosynthesis. Yesterday: a quiz on swimming
/// with one miss. Nothing today yet.
HubChatSession _returningSession() {
  var quiz = HubQuizState.parseAiResponse(_kQuizJson,
      topic: 'সাঁতার', subject: 'Physical Science');
  quiz = quiz.answer(0).next().answer(2).next();
  return HubChatSession(
    id: 's-plan',
    title: 'পড়া',
    subject: 'Life Science',
    createdAt: DateTime(2026, 11, 30, 18),
    updatedAt: DateTime(2026, 12, 1, 7, 5),
    messages: <HubChatTurn>[
      HubChatTurn(
        id: 'u1',
        role: HubTurnRole.user,
        content: 'সালোকসংশ্লেষ কী?',
        createdAt: DateTime(2026, 11, 30, 18),
      ),
      HubChatTurn(
        id: 'a1',
        role: HubTurnRole.assistant,
        content: _kLesson,
        createdAt: DateTime(2026, 11, 30, 18, 1),
      ),
      HubChatTurn(
        id: 'u2',
        role: HubTurnRole.user,
        content: 'সাঁতার নিয়ে গেম খেলি',
        createdAt: DateTime(2026, 12, 1, 7),
      ),
      HubChatTurn(
        id: 'a2',
        role: HubTurnRole.assistant,
        content: 'চলো খেলি!',
        apiText: quiz.apiSummary(bn: true),
        createdAt: DateTime(2026, 12, 1, 7, 2),
        quiz: quiz,
      ),
    ],
  );
}

Widget _host(
  TeacherServices services, {
  Size viewport = const Size(390, 844),
  double textScale = 1,
}) {
  return TeacherScope(
    services: services,
    child: MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              TodayPlanCard(
                services: services,
                now: () => _now,
                onPick: (step) => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => ChatStudioScreen(
                      initialSubject: step.subject,
                      initialDraft: step.prompt,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  TeacherServices services, {
  Size viewport = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester
      .pumpWidget(_host(services, viewport: viewport, textScale: textScale));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'returning student: misses first, then the last lesson; streak and goal '
      'follow the kit; a tap opens Chat Studio with the request ready',
      (WidgetTester tester) async {
    final services = await studyServices(PageTeacher());
    await services.preferences.setBangla(true);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[
        _returningSession().toJson(),
      ]),
    });
    // The streak kit is the single source for streak / today's goal, and it
    // reads the real clock — so record against it, not the fixed session date.
    final realToday = DateTime.now();
    await services.streakController!
        .recordActivity(now: realToday.subtract(const Duration(days: 1)));
    await services.streakController!.recordActivity(now: realToday);
    await _pump(tester, services);

    expect(
        find.byKey(const ValueKey<String>('home-today-plan')), findsOneWidget);
    expect(find.text('আজ কী পড়ব?'), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('home-plan-streak')), findsOneWidget);
    expect(find.text('২ দিন'), findsOneWidget);
    expect(find.byIcon(Icons.local_fire_department_rounded), findsOneWidget);
    expect(find.textContaining('আজকের লক্ষ্য'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('home-plan-step-0')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('home-plan-step-1')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('home-plan-step-2')), findsNothing);
    expect(find.textContaining('আবার শিখো: “সাঁতার”'), findsOneWidget);
    expect(find.textContaining('Revision: “সালোকসংশ্লেষ কী?”'), findsOneWidget);
    expect(find.textContaining('১টা ভুল হয়েছিল'), findsOneWidget);
    expect(find.textContaining('২ দিন আগে পড়েছিলে'), findsOneWidget);
    expect(find.textContaining('৬ মিনিটের প্ল্যান'), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('home-plan-week')), findsOneWidget);
    expect(find.textContaining('জীবনবিজ্ঞান, ভৌতবিজ্ঞান'), findsOneWidget);
    expect(find.textContaining('২ প্রশ্ন'), findsOneWidget);
    expect(find.textContaining('৫০% সঠিক'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('home-plan-step-0')));
    await tester.pumpAndSettle();
    expect(find.byType(ChatStudioScreen), findsOneWidget);
    expect(find.text('“সাঁতার” নিয়ে গেম খেলি'), findsOneWidget,
        reason: 'the request waits in the composer, nothing is sent yet');
    // Nothing was sent: no error bubble, no new turn beyond the seeded history.
    expect(find.textContaining('এখন উত্তর আনা যায়নি'), findsNothing);
    expect(find.text('“সাঁতার” নিয়ে গেম খেলি'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fresh student: nothing to plan from, so no card at all',
      (WidgetTester tester) async {
    final services = await studyServices(PageTeacher());
    await services.preferences.setBangla(true);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await _pump(tester, services);

    expect(find.byKey(const ValueKey<String>('home-today-plan')), findsNothing);
    expect(
        find.byKey(const ValueKey<String>('home-plan-streak')), findsNothing);
    expect(find.textContaining('Loading'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow 320px viewport with 1.3× Bangla text never overflows',
      (WidgetTester tester) async {
    final services = await studyServices(PageTeacher());
    await services.preferences.setBangla(true);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[
        _returningSession().toJson(),
      ]),
    });
    await _pump(tester, services,
        viewport: const Size(320, 720), textScale: 1.3);
    expect(
        find.byKey(const ValueKey<String>('home-plan-step-1')), findsOneWidget);
    expect(find.textContaining('আবার শিখো'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('English students get English steps',
      (WidgetTester tester) async {
    final services = await studyServices(PageTeacher());
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(<Object>[
        _returningSession().toJson(),
      ]),
    });
    await _pump(tester, services);
    expect(find.text('What shall we study today?'), findsOneWidget);
    expect(find.textContaining('Retry: “সাঁতার”'), findsOneWidget);
    expect(find.textContaining('Revise: “সালোকসংশ্লেষ কী?”'), findsOneWidget);
    expect(find.textContaining('6-minute plan'), findsOneWidget);
    expect(find.textContaining('Nothing yet this week'), findsNothing);
    expect(find.textContaining('2 questions'), findsOneWidget);
  });
}
