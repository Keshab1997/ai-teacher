import 'dart:async';

import 'package:ai_teacher/main.dart';
import 'package:ai_teacher/models/scan_record.dart';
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
    expect(find.text('Deepa Sarkar'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);

    await tester.scrollUntilVisible(find.text('Scan a book page'), 180,
        scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(ListView).first, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan a book page'));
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

  testWidgets('saved lesson replaces onboarding and resumes the correct page',
      (tester) async {
    final services = await _buildServices();
    await services.scans.add(const ScanRecord(
        id: 'lesson-1',
        title: 'Our Environment',
        subject: 'Science',
        source: 'pdf',
        extractedText: 'Plants use sunlight to make food.',
        explanation: 'A saved explanation',
        createdAtIso: '2026-11-29T12:00:00Z',
        pageNumber: 4));
    await tester.pumpWidget(
        TeacherApp(services: services, initialShowOnboarding: false));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey<String>('continue-lesson')), findsOneWidget);
    expect(find.text('A little help, every step'), findsNothing);
    expect(find.text('Science · Page 4'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Continue learning'), 120,
        scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(ListView).first, const Offset(0, -80));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue learning'));
    await tester.pumpAndSettle();
    final screen = tester.widget<ExplainScreen>(find.byType(ExplainScreen));
    expect(screen.pageNumber, 4);
    expect(screen.pageText, 'Plants use sunlight to make food.');
    expect(screen.title, 'Our Environment');
  });

  testWidgets('first study shows guidance without a fake continue lesson',
      (tester) async {
    final services = await _buildServices();
    await tester.pumpWidget(
        TeacherApp(services: services, initialShowOnboarding: false));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('continue-lesson')), findsNothing);
    await tester.scrollUntilVisible(find.text('A little help, every step'), 160,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('A little help, every step'), findsOneWidget);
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

  testWidgets('narrow Bangla home supports larger text without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final services = await _buildServices();
    await services.preferences.setBangla(true);
    await tester.pumpWidget(
        TeacherApp(services: services, initialShowOnboarding: false));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('home-scan-page')), 180,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'fourth destination layout opens Profile and Settings independently',
      (tester) async {
    final services = await _buildServices();
    await tester.pumpWidget(
        TeacherApp(services: services, initialShowOnboarding: false));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('My profile'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Attendance register'), 160,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Attendance register'), findsOneWidget);
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    expect(find.text('My profile'), findsNothing);
  });

  testWidgets('home switches to বাংলা copy', (WidgetTester tester) async {
    final services = await _buildServices();
    await services.preferences.setBangla(true);

    await tester.pumpWidget(
      TeacherApp(services: services, initialShowOnboarding: false),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('বইয়ের পাতা তোলো'), 150,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('বইয়ের পাতা তোলো'), findsOneWidget);
    expect(find.text('PDF আপলোড করো'), findsOneWidget);
  });
}
