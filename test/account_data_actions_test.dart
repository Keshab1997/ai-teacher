import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/widgets/account_data_actions.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<TeacherServices> services() async {
    final pulse = AppPulseController(
        source: MemoryPulseSource(const PulseConfig()),
        storage: InMemoryPulseStorage(),
        appVersion: '1',
        buildNumber: 1);
    final review = SmartReviewController(
        feedbackSink: MemoryFeedbackSink(),
        storage: InMemoryReviewStorage(),
        storeAdapter: FakeStoreReviewAdapter(),
        appName: 'Test',
        appVersion: '1',
        buildNumber: '1');
    final s = await TeacherServices.forShots(
        preferences: AppPreferences.inMemory(isBangla: false),
        pulseController: pulse,
        reviewController: review);
    s.supabase!.adoptSession(SupabaseSession(
        accessToken: 'test',
        refreshToken: 'test',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        userId: 'student-a',
        email: 'student@example.test'));
    return s;
  }

  testWidgets(
      'account deletion needs warning, then typed confirmation; cancel is non-destructive',
      (tester) async {
    final s = await services();
    await tester.pumpWidget(TeacherScope(
        services: s,
        child: const MaterialApp(home: Scaffold(body: AccountDataActions()))));
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('does not cancel Google Play billing'),
        findsOneWidget);
    expect(find.byKey(const ValueKey('account-delete-confirmation')),
        findsNothing);
    await tester.tap(find.text('I understand, continue'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Delete permanently');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(
        find.byKey(const ValueKey('account-delete-confirmation')), 'DELETE');
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(s.supabase!.userId, 'student-a');
  });
  testWidgets(
      'ordinary sign-out is explicitly different from removing local cache',
      (tester) async {
    final s = await services();
    await tester.pumpWidget(TeacherScope(
        services: s,
        child: const MaterialApp(home: Scaffold(body: AccountDataActions()))));
    await tester.tap(find.text('Sign-out & device cache'));
    await tester.pumpAndSettle();
    expect(find.text('Keep cache & sign out'), findsOneWidget);
    expect(find.text('Remove cache…'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(s.supabase!.userId, 'student-a');
  });
}
