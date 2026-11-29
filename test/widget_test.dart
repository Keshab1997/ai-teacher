import 'dart:async';

import 'package:ai_teacher/main.dart';
import 'package:ai_teacher/screens/explain_screen.dart';
import 'package:ai_teacher/screens/scan_screen.dart';
import 'package:ai_teacher/screens/pdf_reader_screen.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_crash_diagnostics_kit/smart_crash_diagnostics_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

Future<TeacherServices> _buildServices() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();

  final pulse = AppPulseController(
    source: MemoryPulseSource(
      const PulseConfig(flags: <String, dynamic>{'show_welcome_card': true}),
    ),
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

  final entitlement = await EntitlementService.init(
    prefs: prefs,
    billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
  );

  return TeacherServices(
    preferences: AppPreferences.inMemory(isBangla: false),
    entitlement: entitlement,
    ai: AiTeacherService(),
    scans: ScanStore(prefs: prefs),
    pdf: PdfImportService(),
    voice: await SmartVoiceController.init(prefs: prefs),
    admin: await AdminService.init(prefs: prefs),
    remoteConfig: await RemoteConfigService.init(prefs: prefs),
    pulseController: pulse,
    reviewController: review,
    diagnosticsController: await CrashDiagnosticsController.init(
      appName: 'AI Teacher',
      installErrorHooks: false,
    ),
    onboardingController: OnboardingController(),
    legalController: await LegalConsentController.create(),
  );
}

void main() {
  testWidgets('home shows the scan and PDF entries and opens the scanner',
      (WidgetTester tester) async {
    final services = await _buildServices();

    await tester.pumpWidget(
      TeacherApp(services: services, initialShowOnboarding: false),
    );
    await tester.pumpAndSettle();

    expect(find.text('Upload PDF'), findsOneWidget);
    expect(find.text('AI Madam'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);

    await tester.scrollUntilVisible(find.text('Reading a paper book?'), 180,
        scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(ListView).first, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reading a paper book?'));
    await tester.pumpAndSettle();

    expect(find.byType(ScanScreen), findsOneWidget);
    expect(find.text('Scan a textbook page'), findsOneWidget);
  });

  testWidgets('PDF entry opens the existing page-wise reader', (tester) async {
    final services = await _buildServices();
    await tester.pumpWidget(
        TeacherApp(services: services, initialShowOnboarding: false));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('home-upload-pdf')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('home-upload-pdf')));
    await tester.pumpAndSettle();
    expect(find.byType(PdfReaderScreen), findsOneWidget);
  });

  testWidgets('scan explanation opens as a themed Hub chat',
      (WidgetTester tester) async {
    final TeacherServices services = await _buildServices();
    await tester.pumpWidget(
      TeacherApp(services: services, initialShowOnboarding: false),
    );
    await tester.pumpAndSettle();

    final NavigatorState navigator =
        tester.state<NavigatorState>(find.byType(Navigator).last);
    unawaited(
      navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => const ExplainScreen(
            subject: 'Science',
            pageText: 'Plants use sunlight to make food.',
            pageNumber: 4,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ask about this page...'), findsOneWidget);
    expect(find.text('Explain this page.'), findsOneWidget);
    expect(
        find.textContaining('Plants use sunlight to make food.'), findsWidgets);
  });

  testWidgets('home switches to বাংলা copy', (WidgetTester tester) async {
    final services = await _buildServices();
    await services.preferences.setBangla(true);

    await tester.pumpWidget(
      TeacherApp(services: services, initialShowOnboarding: false),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('কাগজের বই থেকে পড়ো'), 150,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('কাগজের বই থেকে পড়ো'), findsOneWidget);
    expect(find.text('PDF আপলোড করো'), findsOneWidget);
  });
}
