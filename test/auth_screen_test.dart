import 'package:ai_teacher/screens/auth_screen.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_crash_diagnostics_kit/smart_crash_diagnostics_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

Future<TeacherServices> _services({
  SupabaseSessionService? session,
  bool bangla = false,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();

  final pulse = AppPulseController(
    source: MemoryPulseSource(const PulseConfig()),
    storage: InMemoryPulseStorage(),
    appVersion: '1.0.0',
    buildNumber: 1,
  );
  await pulse.init();

  final review = SmartReviewController(
    feedbackSink: MemoryFeedbackSink(),
    storage: InMemoryReviewStorage(),
    storeAdapter: FakeStoreReviewAdapter(),
    appName: 'AI Teacher',
    appVersion: '1.0.0',
    buildNumber: '1',
  );
  await review.init();

  return TeacherServices(
    preferences: AppPreferences.inMemory(isBangla: bangla),
    entitlement: await EntitlementService.init(
      prefs: prefs,
      billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
    ),
    ai: AiTeacherService(),
    scans: ScanStore(prefs: prefs),
    pdf: PdfImportService(),
    voice: await SmartVoiceController.init(prefs: prefs),
    admin: await AdminService.init(prefs: prefs),
    remoteConfig: await RemoteConfigService.init(prefs: prefs),
    supabase: session,
    pulseController: pulse,
    reviewController: review,
    diagnosticsController: await CrashDiagnosticsController.init(
      appName: 'AI Teacher',
      installErrorHooks: false,
    ),
    onboardingController: OnboardingController(),
  );
}

Widget _wrap(TeacherServices services, Widget child) {
  return TeacherScope(
    services: services,
    child: MaterialApp(theme: AppTheme.light(), home: child),
  );
}

/// The account page scrolls; bring a widget into view before asserting on it.
Future<void> _reveal(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isNotEmpty) return;
  await tester.scrollUntilVisible(
    finder,
    220,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('guest path is offered even without Supabase configured',
      (WidgetTester tester) async {
    final services = await _services();
    await tester.pumpWidget(_wrap(services, const AuthScreen()));
    await tester.pumpAndSettle();

    // Login-first: the email form is open by default, Google is the top
    // action, and the guest door sits below as a secondary button.
    expect(find.text('Continue without login'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Continue with Google'), findsOneWidget);

    // No Supabase in the test build → the explainer note is shown up top, but
    // the guest door is still offered (it just cannot complete).
    expect(
      find.textContaining('Supabase is not configured in this build'),
      findsOneWidget,
    );

    expect(find.text('Sign in'), findsWidgets);
  });

  testWidgets('the eye icon reveals the typed password',
      (WidgetTester tester) async {
    final services = await _services();
    await tester.pumpWidget(_wrap(services, const AuthScreen()));
    await tester.pumpAndSettle();

    await _reveal(tester, find.byType(TextField).last);
    await tester.enterText(find.byType(TextField).last, 'secret123');
    await tester.pump();
    TextField field = tester.widget<TextField>(find.byType(TextField).last);
    expect(field.obscureText, isTrue);
    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    await tester.pump();
    field = tester.widget<TextField>(find.byType(TextField).last);
    expect(field.obscureText, isFalse);
    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pump();
    field = tester.widget<TextField>(find.byType(TextField).last);
    expect(field.obscureText, isTrue);
  });

  testWidgets('Bangla screen explains a rejected form in Bangla',
      (WidgetTester tester) async {
    final services = await _services(bangla: true);
    await tester.pumpWidget(_wrap(services, const AuthScreen()));
    await tester.pumpAndSettle();

    expect(find.text('লগইন / অ্যাকাউন্ট'), findsOneWidget);
    await _reveal(tester, find.byType(TextField).first);
    await tester.enterText(find.byType(TextField).first, 'riya@example.com');
    await tester.enterText(find.byType(TextField).last, '123');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(
      find.textContaining('কমপক্ষে ৬ অক্ষরের পাসওয়ার্ড'),
      findsWidgets,
      reason: 'a Bangla student must not be told to fix the form in English',
    );
    expect(find.textContaining('at least 6 characters'), findsNothing);
  });

  testWidgets('guest button finishes the step and reports the choice',
      (WidgetTester tester) async {
    final services = await _services();
    bool finished = false;
    await tester.pumpWidget(
      _wrap(services, AuthScreen(onFinished: () => finished = true)),
    );
    await tester.pumpAndSettle();

    await _reveal(tester, find.text('Continue without login'));
    await tester.tap(find.text('Continue without login'));
    await tester.pumpAndSettle();
    expect(finished, isTrue);
  });

  testWidgets('short passwords are rejected before any network call',
      (WidgetTester tester) async {
    // A session object exists (Supabase just is not reachable in tests), so the
    // client-side validation — not the "not configured" guard — is what runs.
    final services = await _services(
      session: SupabaseSessionService(
        supabaseUrl: 'https://demo.supabase.co',
        anonKey: 'anon',
        prefs: await SharedPreferences.getInstance(),
      ),
    );
    await tester.pumpWidget(_wrap(services, const AuthScreen()));
    await tester.pumpAndSettle();

    await _reveal(tester, find.byType(TextField).first);
    await tester.enterText(find.byType(TextField).first, 'riya@example.com');
    await tester.enterText(find.byType(TextField).last, '123');
    // Submitting from the keyboard runs the same validation as the button…
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(); // …and the SnackBar appears without scrolling.
    expect(
      find.textContaining('at least 6 characters'),
      findsWidgets,
      reason: 'validation must be explained to the student',
    );
  });

  testWidgets('a signed-in student sees their email and can sign out',
      (WidgetTester tester) async {
    final session = SupabaseSessionService(
      supabaseUrl: '',
      anonKey: '',
      prefs: await SharedPreferences.getInstance(),
    );
    session.adoptSession(
      SupabaseSession(
        accessToken: 'jwt',
        refreshToken: 'refresh',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        userId: 'user-1',
        email: 'riya@example.com',
        isAnonymous: false,
      ),
    );
    final services = await _services(session: session);
    await tester.pumpWidget(_wrap(services, const AuthScreen()));
    await tester.pumpAndSettle();

    expect(find.text('riya@example.com'), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(session.userId, 'user-1');
    await tester.tap(find.text('Keep cache & sign out'));
    await tester.pumpAndSettle();
    expect(find.text('riya@example.com'), findsNothing);
  });
}
