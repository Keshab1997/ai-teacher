import 'dart:async';

import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_app_updater_kit/smart_app_updater_kit.dart';
import 'package:smart_crash_diagnostics_kit/smart_crash_diagnostics_kit.dart';
import 'package:smart_help_faq_kit/smart_help_faq_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_notify_kit/smart_notify_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_streaks_gamify_kit/smart_streaks_gamify_kit.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

import 'app_config.dart';
import 'screens/admin/admin_gate_screen.dart';
import 'screens/app_shell.dart';
import 'screens/auth_screen.dart';
import 'services/admin_service.dart';
import 'services/ai_teacher_service.dart';
import 'services/app_preferences.dart';
import 'services/billing_service.dart';
import 'services/entitlement_service.dart';
import 'services/oauth_links.dart';
import 'services/pdf_import_service.dart';
import 'services/remote_config_service.dart';
import 'services/scan_store.dart';
import 'services/homework_store.dart';
import 'services/study_memory_store.dart';
import 'services/study_shelf_service.dart';
import 'services/local_study_database.dart';
import 'services/supabase_session.dart';
import 'services/teacher_faq_catalog.dart';
import 'services/teacher_services.dart';
import 'services/voice_service.dart';
import 'theme/app_theme.dart';
import 'widgets/app_error_view.dart';

const List<OnboardingSlide> kTeacherOnboardingSlides = <OnboardingSlide>[
  OnboardingSlide(
    icon: Icons.document_scanner_rounded,
    titleEn: 'Scan any textbook page',
    bodyEn:
        'Point the camera at the page. Madam reads the text on-device in a second.',
    titleBn: 'যেকোনো বইয়ের পাতা স্ক্যান করুন',
    bodyBn: 'ক্যামেরা ধরে পাতাটা তুলুন। ম্যাডাম সেকেন্ডেই লেখাটা পড়ে নেবেন।',
  ),
  OnboardingSlide(
    icon: Icons.psychology_alt_rounded,
    titleEn: 'Madam explains step by step',
    bodyEn:
        'Simple বাংলা or English explanation, worked examples and one exam tip per page.',
    titleBn: 'ম্যাডাম ধাপে ধাপে বুঝিয়ে দেবেন',
    bodyBn:
        'সহজ বাংলা বা ইংরেজিতে ব্যাখ্যা, উদাহরণ এবং প্রতিটি পাতার জন্য একটি পরীক্ষার টিপস।',
  ),
  OnboardingSlide(
    icon: Icons.menu_book_rounded,
    titleEn: 'PDF, page-wise study, doubts by voice',
    bodyEn:
        'Import a PDF and study page by page. Ask your doubt by voice — Madam answers.',
    titleBn: 'PDF, পৃষ্ঠা ধরে পড়া, ভয়েসে প্রশ্ন',
    bodyBn:
        'PDF আনুন আর পৃষ্ঠা ধরে পড়ুন। ভয়েসে প্রশ্ন করুন — ম্যাডাম উত্তর দেবেন।',
  ),
];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installGlobalErrorWidget();

  final onboardingController = OnboardingController();
  // The device locale decides the first-run language; a stored choice wins after
  // that. Read it from the platform dispatcher before any widget exists.
  final List<Locale> deviceLocales =
      WidgetsBinding.instance.platformDispatcher.locales;
  final preferences = await AppPreferences.load(deviceLocales: deviceLocales);
  final sharedPrefs = await SharedPreferences.getInstance();

  final results = await Future.wait<Object>(<Future<Object>>[
    AppPulse.init(
      configUrl: AppConfig.pulseConfigUrl,
      fallbackConfig: const PulseConfig(
        flags: <String, dynamic>{
          'show_welcome_card': true,
          'welcome_video': true
        },
      ),
    ),
    SmartReview.init(
      feedbackSink: const EmailFeedbackSink(toEmail: AppConfig.supportEmail),
      appName: AppConfig.appName,
      androidPackageName: AppConfig.packageId,
    ),
    CrashDiagnosticsController.init(appName: AppConfig.appName),
    onboardingController.hasCompletedOnboarding(),
    LegalConsentController.create(),
    EntitlementService.init(
      billingBackend: PlayBillingBackend(),
      prefs: sharedPrefs,
    ),
    buildVoiceController(preferences: preferences, prefs: sharedPrefs),
    AdminService.init(prefs: sharedPrefs),
    SupabaseSessionService.init(prefs: sharedPrefs),
    RemoteConfigService.init(prefs: sharedPrefs),
  ]);

  final supabaseSession = results[8] as SupabaseSessionService;
  final remoteConfig = results[9] as RemoteConfigService;
  if (supabaseSession.isConfigured) {
    // Anonymous sign-in: the Edge Function needs a user JWT before it will
    // spend an AI token. Failure is non-fatal — the app still runs offline.
    unawaited(supabaseSession.ensureSession());
  }

  final studyDatabase = await LocalStudyDatabase.open(sharedPrefs);
  final studyShelf = await StudyShelfService.open(
    prefs: sharedPrefs,
    database: studyDatabase,
  );
  final helpController = HelpFaqController(items: buildTeacherFaqItems());
  await helpController.init(prefs: sharedPrefs);
  final streakController = await StreakController.init(prefs: sharedPrefs);
  final notifyController = SmartNotifyController();
  unawaited(notifyController.init());
  final updaterController = SmartAppUpdaterController(
    androidPackageId: AppConfig.packageId,
    githubRepo: 'Keshab1997/ai-teacher',
    mode: UpdateSourceMode.playThenGitHub,
    bundledChangelog: const <String, List<String>>{
      '1.0.0': <String>[
        'Scan any textbook page or import PDFs page by page with Deepa Madam',
        'Voice doubts, Homework MCQ practice & owner-scoped Deepa Memory',
        'Encrypted Study Vault backup, offline Help/FAQ & AI safety reporting',
      ],
    },
  );
  final services = TeacherServices(
    preferences: preferences,
    pulseController: results[0] as AppPulseController,
    reviewController: results[1] as SmartReviewController,
    diagnosticsController: results[2] as CrashDiagnosticsController,
    onboardingController: onboardingController,
    legalController: results[4] as LegalConsentController,
    helpController: helpController,
    updaterController: updaterController,
    streakController: streakController,
    notifyController: notifyController,
    entitlement: results[5] as EntitlementService,
    voice: results[6] as SmartVoiceController,
    admin: results[7] as AdminService,
    remoteConfig: remoteConfig,
    supabase: supabaseSession,
    ai: AiTeacherService(session: supabaseSession),
    scans: ScanStore(prefs: sharedPrefs, database: studyDatabase),
    homework: HomeworkStore(prefs: sharedPrefs, database: studyDatabase),
    memory: StudyMemoryStore(prefs: sharedPrefs, database: studyDatabase),
    shelf: studyShelf,
    pdf: PdfImportService(),
  );

  try {
    await services.recoverAccountCleanup();
  } catch (_) {
    /* Settings offers retry; no automatic new session while pending. */
  }
  final billing = services.entitlement.paywall.billingBackend;
  if (billing is PlayBillingBackend) billing.bindSession(supabaseSession);
  services.ai.onServerUsage = () {
    unawaited(streakController.recordActivity(xp: 10));
    return services.entitlement.refreshServerGate();
  };
  unawaited(updaterController.checkForUpdates(prefs: sharedPrefs));
  if (supabaseSession.isConfigured) {
    services.entitlement.bindServerGate(supabaseSession);
  }

  // Pull the admin-controlled switches before the first frame, so a limit or a
  // kill switch changed in the console applies to this launch. Failure is
  // non-fatal: the cached copy (or the built-in defaults) stays in place.
  remoteConfig.bindLanguage(isBangla: preferences.isBangla);
  services.entitlement.applyRemoteLimits(
    scans: remoteConfig.freeScansPerDay,
    doubts: remoteConfig.freeDoubtsPerDay,
  );
  remoteConfig.addListener(() {
    services.entitlement.applyRemoteLimits(
      scans: remoteConfig.freeScansPerDay,
      doubts: remoteConfig.freeDoubtsPerDay,
    );
  });
  unawaited(remoteConfig.refresh());

  // The email-verification page hands the fresh session to the app through
  // `…://login-callback?verified=1&access_token=…`; adopt it before the first
  // frame so the student lands already signed in.
  await _adoptLinkSession(supabaseSession);

  runApp(
    TeacherApp(
      services: services,
      initialShowOnboarding: !(results[3] as bool),
    ),
  );
}

Future<void> _adoptLinkSession(SupabaseSessionService? session) async {
  if (session == null || !session.isConfigured || session.isSignedIn) return;
  try {
    final Uri? uri = await OAuthLinks().initial();
    final String? token = uri?.queryParameters['access_token'];
    if (token == null || token.isEmpty) return;
    await session.signInWithTokens(
      accessToken: token,
      refreshToken: uri?.queryParameters['refresh_token'] ?? '',
    );
  } catch (error) {
    debugPrint('AI Teacher: deep-link sign-in skipped ($error)');
  }
}

class TeacherApp extends StatefulWidget {
  const TeacherApp({
    super.key,
    required this.services,
    this.initialShowOnboarding = false,
  });

  final TeacherServices services;
  final bool initialShowOnboarding;

  @override
  State<TeacherApp> createState() => _TeacherAppState();
}

class _TeacherAppState extends State<TeacherApp> {
  late bool _showOnboarding;
  late bool _showAccount;

  /// `…/preview/main/?admin=demo` (or `ADMIN_DEMO=true`) opens the admin
  /// console on sample data instead of the student app — the review link for
  /// people who have no admin account. Locking the console returns to the app.
  late bool _openAdmin;

  @override
  void initState() {
    super.initState();
    _showOnboarding = widget.initialShowOnboarding;
    _openAdmin = AdminService.webDemoRequested() || AdminService.demoBuild;
    if (_openAdmin) {
      widget.services.admin.enableDemoMode();
    }
    // First real launch (after onboarding) offers the account screen once; the
    // student can sign in, create an account or carry on as a guest.
    _showAccount = !_showOnboarding &&
        !widget.services.preferences.accountPromptSeen &&
        (widget.services.supabase?.isConfigured ?? false);
  }

  void _finishAccountStep() {
    unawaited(widget.services.preferences.markAccountPromptSeen());
    setState(() => _showAccount = false);
  }

  @override
  Widget build(BuildContext context) {
    final services = widget.services;
    return TeacherScope(
      services: services,
      child: ListenableBuilder(
        listenable: services.preferences,
        builder: (BuildContext context, Widget? _) {
          final strings = services.preferences.isBangla
              ? const PulseStrings.bn()
              : const PulseStrings.en();
          // Admin-written copy is stored per language; re-bind before building
          // so a language switch shows the right one immediately.
          services.remoteConfig.bindLanguage(
            isBangla: services.preferences.isBangla,
          );

          return MaterialApp(
            title: AppConfig.appName,
            debugShowCheckedModeBanner: false,
            // Global launch: the app ships Bangla and English, and every other
            // phone locale resolves to English rather than to nothing.
            locale: services.preferences.locale,
            supportedLocales: kTeacherLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            themeMode: services.preferences.themeMode,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: AppPulseGate(
              controller: services.pulseController,
              strings: strings,
              child: _openAdmin
                  ? AdminGateScreen(
                      onLocked: () => setState(() => _openAdmin = false),
                    )
                  : _showOnboarding
                      ? SmartOnboardingFlow(
                          controller: services.onboardingController!,
                          initialBangla: services.preferences.isBangla,
                          appVersion: services.pulseController.currentVersion
                              .toString(),
                          slides: kTeacherOnboardingSlides,
                          onCompleted: (bool choseBangla) {
                            unawaited(
                                services.preferences.setBangla(choseBangla));
                            setState(() {
                              _showOnboarding = false;
                              _showAccount = !services
                                      .preferences.accountPromptSeen &&
                                  (services.supabase?.isConfigured ?? false);
                            });
                          },
                        )
                      : _showAccount
                          ? AuthScreen(onFinished: _finishAccountStep)
                          : const AppShell(),
            ),
          );
        },
      ),
    );
  }
}
