import 'dart:async';

import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:smart_app_updater_kit/smart_app_updater_kit.dart';
import 'package:smart_crash_diagnostics_kit/smart_crash_diagnostics_kit.dart';
import 'package:smart_help_faq_kit/smart_help_faq_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_notify_kit/smart_notify_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_streaks_gamify_kit/smart_streaks_gamify_kit.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

import '../app_config.dart';
import '../models/ai_language.dart';
import 'local_first_store.dart';
import 'admin_service.dart';
import 'ai_teacher_service.dart';
import 'app_preferences.dart';
import 'entitlement_service.dart';
import 'pdf_import_service.dart';
import 'remote_config_service.dart';
import 'scan_store.dart';
import 'homework_store.dart';
import 'study_memory_store.dart';
import 'study_shelf_service.dart';
import '../models/study_memory.dart';
import 'supabase_session.dart';
import 'teacher_faq_catalog.dart';
import 'teacher_strings.dart';
import 'student_profile_service.dart';
import 'voice_service.dart';

/// Everything a screen may need, in one object, so the widget tree stays
/// constructor-light and every screen is trivially testable with fakes.
class TeacherServices {
  TeacherServices({
    required this.preferences,
    required this.entitlement,
    required this.ai,
    required this.scans,
    HomeworkStore? homework,
    StudyMemoryStore? memory,
    StudyShelfService? shelf,
    required this.pdf,
    required this.voice,
    required this.admin,
    required this.remoteConfig,
    this.supabase,
    required this.pulseController,
    required this.reviewController,
    this.diagnosticsController,
    this.onboardingController,
    this.legalController,
    this.helpController,
    this.updaterController,
    this.streakController,
    this.notifyController,
  })  : homework = homework ?? HomeworkStore(),
        memory = memory ?? StudyMemoryStore(),
        shelf = shelf ?? StudyShelfService.inMemory() {
    scans.bindSession(supabase);
    this.homework.bindSession(supabase);
    this.memory.bindSession(supabase);
    this.shelf.bindSession(supabase);
    this.homework.onRecorded = (task) {
      unawaited(streakController?.recordActivity(xp: 15));
      return this.memory.capture(StudyMemory(
            id: ScanStore.newId(),
            subject: task.subject,
            title: task.title,
            kind: 'homework',
            createdAtIso: DateTime.now().toUtc().toIso8601String(),
            content:
                'Profile at activity: ${task.studentContext}\nLesson: ${task.lessonContext}\nStatus: ${task.status}\n'
                '${task.questions.map((q) => '${q.id}. ${q.prompt} ${q.options.isEmpty ? '' : q.options.asMap()}').join('\n')}\n'
                '${task.isMcq && task.status == 'reviewed' ? 'Practice score: ${task.score}/5. Selected answers (zero-based): ${task.answers}. AI-generated practice key; not a school grade.\n${task.questions.map((q) => '${q.id}: correct index ${q.correctIndex}; ${q.explanation}').join('\n')}' : ''}'
                '${task.review?.toJson() ?? ''}\n${task.submission}\n'
                '${task.suggestions.map((s) => '${s.question}: ${s.keyPoints.join('; ')}; ${s.revise}').join('\n')}',
          ));
    };
  }

  /// Local cleanup never emits cloud DELETE operations or clears device-only
  /// / other-account data. Session lock blocks anonymous re-creation meanwhile.
  Future<void> _purgeAccount(String owner) async {
    for (final store in <LocalFirstStore<dynamic>>[scans, homework, memory]) {
      await store.purgeAccount(owner);
    }
    await shelf.purgeAccount(owner);
  }

  Future<void> recoverAccountCleanup() async {
    await supabase?.finishPendingCleanup(_purgeAccount);
  }

  bool get hasUnsyncedAccountData =>
      scans.hasPending || homework.hasPending || memory.hasPending;
  Future<void> closeAccount({required bool deleteCloud}) async {
    final session = supabase;
    final owner = session?.userId;
    if (session == null || owner == null) throw StateError('Sign in required');
    final stores = <LocalFirstStore<dynamic>>[scans, homework, memory];
    await session.closeAccount(
        expectedOwner: owner,
        deleteCloud: deleteCloud,
        pause: () async {
          try {
            await voice.stop();
          } catch (_) {/* Optional speech backend. */}
          for (final store in stores) {
            await store.pauseAccount(owner);
          }
        },
        purge: () => _purgeAccount(owner),
        resume: () {
          for (final store in stores) {
            store.resumeAccount(owner);
          }
        });
  }

  late final StudentProfileService studentProfile =
      StudentProfileService(session: supabase);

  final AppPreferences preferences;
  final EntitlementService entitlement;
  final AiTeacherService ai;
  final ScanStore scans;
  final HomeworkStore homework;
  final StudyMemoryStore memory;
  final StudyShelfService shelf;
  final PdfImportService pdf;
  final SmartVoiceController voice;
  final AdminService admin;

  /// Admin-controlled runtime switches, meters and copy (`app_config`). Every
  /// screen that gates on a limit or shows admin-written copy reads this.
  final RemoteConfigService remoteConfig;

  /// Anonymous Supabase session (JWT for the Edge Functions). `null` in tests
  /// and in builds without Supabase.
  final SupabaseSessionService? supabase;

  final AppPulseController pulseController;
  final SmartReviewController reviewController;
  final CrashDiagnosticsController? diagnosticsController;
  final OnboardingController? onboardingController;
  final LegalConsentController? legalController;
  final HelpFaqController? helpController;
  final SmartAppUpdaterController? updaterController;
  final StreakController? streakController;
  final SmartNotifyController? notifyController;

  /// In-memory wiring used by the offline screenshot harness and widget tests.
  static Future<TeacherServices> forShots({
    required AppPreferences preferences,
    required AppPulseController pulseController,
    required SmartReviewController reviewController,
    AiTeacherService? ai,
    PdfImportService? pdf,
    ScanStore? scans,
    StudyShelfService? shelf,
  }) async {
    // In-memory prefs: the screenshot harness runs outside a real plugin host.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final helpController = HelpFaqController(items: buildTeacherFaqItems());
    await helpController.init(prefs: prefs);
    final notifyController = SmartNotifyController(
      backend: FakeNotificationBackend(),
    );
    await notifyController.init();
    final updaterController = SmartAppUpdaterController(
      androidPackageId: AppConfig.packageId,
      mode: UpdateSourceMode.playOnly,
      playAdapter: FakePlayStoreUpdateAdapter(),
      installedVersionOverride: '1.0.0',
      installedBuildOverride: 1,
    );
    return TeacherServices(
      preferences: preferences,
      entitlement: await EntitlementService.init(
        prefs: prefs,
        billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
      ),
      ai: ai ?? AiTeacherService(),
      scans: scans ?? ScanStore(prefs: prefs),
      homework: HomeworkStore(prefs: prefs),
      memory: StudyMemoryStore(prefs: prefs),
      shelf: shelf ?? StudyShelfService.inMemory(prefs: prefs),
      pdf: pdf ?? PdfImportService(),
      voice: TeacherVoiceController(
        prefs: prefs,
        preferences: preferences,
      ),
      admin: await AdminService.init(prefs: prefs),
      remoteConfig: await RemoteConfigService.init(prefs: prefs),
      supabase: await SupabaseSessionService.init(prefs: prefs),
      pulseController: pulseController,
      reviewController: reviewController,
      legalController: await LegalConsentController.create(prefs: prefs),
      helpController: helpController,
      updaterController: updaterController,
      streakController: await StreakController.init(prefs: prefs),
      notifyController: notifyController,
    );
  }

  bool get isBangla => preferences.isBangla;

  /// Resolved language code in which Deepa Madam explains, generates homework,
  /// answers memory doubts, and speaks — independent of [isBangla] UI locale!
  String get languageCode => preferences.resolvedAiLanguageCode;

  AiLanguageOption get aiLanguage => preferences.resolvedAiLanguage;

  TeacherStrings get strings =>
      preferences.isBangla ? TeacherStrings.bn : TeacherStrings.en;
}

/// Inherited access to [TeacherServices].
class TeacherScope extends InheritedWidget {
  const TeacherScope({
    super.key,
    required this.services,
    required super.child,
  });

  final TeacherServices services;

  static TeacherServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<TeacherScope>();
    assert(scope != null, 'TeacherScope is missing above this widget');
    return scope!.services;
  }

  @override
  bool updateShouldNotify(TeacherScope oldWidget) =>
      oldWidget.services != services;
}
