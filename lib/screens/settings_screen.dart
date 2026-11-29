import 'dart:async';
import 'dart:convert';

import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:bangla_kit/bangla_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_vault_backup/local_vault_backup.dart';
import 'package:smart_app_updater_kit/smart_app_updater_kit.dart';
import 'package:smart_crash_diagnostics_kit/smart_crash_diagnostics_kit.dart';
import 'package:smart_help_faq_kit/smart_help_faq_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_share_card/smart_share_card.dart';

import '../app_config.dart';
import '../services/teacher_services.dart';
import 'admin/admin_gate_screen.dart';
import 'auth_screen.dart';
import '../widgets/account_data_actions.dart';
import '../main.dart';
import '../services/app_preferences.dart';
import '../services/study_vault_backup.dart';
import '../services/teacher_faq_catalog.dart';
import '../services/teacher_strings.dart';

/// Ready-made Material 3 Settings screen with persistent ThemeMode,
/// EN / বাংলা toggle (`bangla_kit`), encrypted Backup & Restore
/// (`local_vault_backup`), Share Card preview (`smart_share_card`), App Tour
/// (`smart_onboarding_kit`), offline Crash Diagnostics
/// (`smart_crash_diagnostics_kit`), remote update check (`app_pulse_kit`),
/// Rate & Feedback (`smart_review_feedback`), Privacy Policy link, and a
/// hidden 5-tap version card opening `PulseDebugSheet` for QA.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.pulseController,
    required this.preferences,
    required this.reviewController,
    this.diagnosticsController,
    this.onboardingController,
    this.legalController,
  });

  final AppPulseController pulseController;
  final AppPreferences preferences;
  final SmartReviewController reviewController;
  final CrashDiagnosticsController? diagnosticsController;
  final OnboardingController? onboardingController;
  final LegalConsentController? legalController;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _versionTapCount = 0;

  void _handleVersionTap() {
    _versionTapCount++;
    if (_versionTapCount >= 5) {
      _versionTapCount = 0;
      unawaited(
        PulseDebugSheet.show(context, controller: widget.pulseController),
      );
    }
  }

  Future<void> _openVaultSheet(BuildContext context, bool bn) {
    final services = TeacherScope.of(context);
    final supabase = services.supabase;
    // Cloud builds must never write restored records into the shared
    // `account:signed_out` scope — require an active session first.
    if (supabase != null && supabase.isConfigured && supabase.userId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            bn
                ? 'সাইন ইন করুন — সাইন ইন হলে রেকর্ড restore করা যায়'
                : 'Sign in first — cloud is on, so study records only restore into a signed-in account.',
          ),
        ),
      );
      return Future<void>.value();
    }
    final engine = StudyVaultBackup.createEngine(services);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final sheetTheme = Theme.of(sheetContext);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            24 + MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  bn
                      ? 'ব্যাকআপ JSON-এ বর্তমান অ্যাকাউন্ট/ডিভাইসে সেভ করা পাঠ, হোমওয়ার্ক, Deepa মেমোরি ও সেটিংস থাকে। ফাইলটি আপনার নিজের — অ্যাপে অ্যাকাউন্ট মুছলে যায় না।'
                      : 'The encrypted backup includes saved lessons, homework, Deepa memory and app preferences for the current account/device. Backup files are user-managed — deleting the account in-app does not erase them.',
                  style: sheetTheme.textTheme.bodySmall?.copyWith(
                    color: sheetTheme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              VaultBackupCard(
                engine: engine,
                strings: bn ? const VaultStrings.bn() : const VaultStrings.en(),
                onSaveBackup: (Uint8List bytes, String fileName) async {
                  await Clipboard.setData(
                      ClipboardData(text: utf8.decode(bytes)));
                  if (sheetContext.mounted) {
                    ScaffoldMessenger.of(sheetContext).showSnackBar(
                      SnackBar(
                        content: Text(
                          bn
                              ? '$fileName ক্লিপবোর্ডে কপি হয়েছে'
                              : 'Copied $fileName JSON to clipboard',
                        ),
                      ),
                    );
                  }
                },
                onPickBackup: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  final raw = data?.text?.trim();
                  if (raw == null || raw.isEmpty) return null;
                  return Uint8List.fromList(utf8.encode(raw));
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openShareCardSheet(BuildContext context, bool bn) {
    final cardController = SmartShareCardController();
    const playUrl =
        'https://play.google.com/store/apps/details?id=${AppConfig.packageId}';
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SmartShareCardCanvas(
                controller: cardController,
                child: BrandedShareCardShell(
                  brand: ShareCardBrand(
                    appName: AppConfig.appName,
                    tagline: bn
                        ? 'দ্রুত, সুন্দর ও অফলাইন-ফার্স্ট'
                        : 'Fast, clean & offline-first',
                    playStoreUrl: playUrl,
                  ),
                  badgeText: TeacherScope.of(context).strings.ready,
                  body: Text(
                    bn
                        ? '${AppConfig.appName} ব্যবহার করে দেখুন — বাংলা ও English সাপোর্টসহ!'
                        : 'Try ${AppConfig.appName} on Google Play — built with EN & বাংলা support!',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  await cardController.capturePng(pixelRatio: 2.0);
                  final caption = ShareCardCaption.score(
                    appName: AppConfig.appName,
                    scoreText: '5★',
                    playStoreUrl: playUrl,
                    bangla: bn,
                  );
                  await Clipboard.setData(ClipboardData(text: caption));
                  if (sheetContext.mounted) {
                    ScaffoldMessenger.of(sheetContext).showSnackBar(
                      SnackBar(
                        content: Text(
                          bn
                              ? 'শেয়ার ক্যাপশন কপি হয়েছে!'
                              : 'Share caption copied to clipboard!',
                        ),
                      ),
                    );
                    Navigator.of(sheetContext).pop();
                  }
                },
                icon: const Icon(Icons.share_rounded, size: 18),
                label: Text(TeacherScope.of(context).strings.copyShareCaption),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        widget.preferences,
        widget.pulseController,
      ]),
      builder: (BuildContext context, Widget? _) {
        final bn = widget.preferences.isBangla;
        final services = TeacherScope.of(context);
        final TeacherStrings strings = services.strings;
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final rawVer =
            'v${widget.pulseController.currentVersion} (build ${widget.pulseController.currentBuildNumber ?? '-'})';
        final displayVer = bn ? BanglaDigits.toBangla(rawVer) : rawVer;

        return Scaffold(
          appBar: AppBar(title: Text(strings.navSettings)),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Text(
                strings.appearance,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              SegmentedButton<ThemeMode>(
                segments: <ButtonSegment<ThemeMode>>[
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.system,
                    icon: const Icon(Icons.brightness_auto_rounded, size: 18),
                    label: Text(strings.themeSystem),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.light,
                    icon: const Icon(Icons.light_mode_rounded, size: 18),
                    label: Text(strings.themeLight),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.dark,
                    icon: const Icon(Icons.dark_mode_rounded, size: 18),
                    label: Text(strings.themeDark),
                  ),
                ],
                selected: <ThemeMode>{widget.preferences.themeMode},
                onSelectionChanged: (Set<ThemeMode> next) {
                  if (next.isNotEmpty) {
                    unawaited(widget.preferences.setThemeMode(next.first));
                  }
                },
              ),
              const SizedBox(height: 16),
              Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                child: SwitchListTile(
                  secondary: const Icon(Icons.translate_rounded),
                  title: Text(strings.banglaLanguage),
                  subtitle: Text(
                    bn
                        ? 'ইংরেজিতে ফিরে যেতে বন্ধ করুন'
                        : 'Switch UI & update dialogs to বাংলা',
                  ),
                  value: bn,
                  onChanged: (bool value) {
                    unawaited(widget.preferences.setBangla(value));
                  },
                ),
              ),
              const SizedBox(height: 20),
              Text(
                strings.myAccount,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                child: ListenableBuilder(
                  listenable: TeacherScope.of(context).supabase ??
                      const AlwaysStoppedAnimation<double>(0),
                  builder: (BuildContext context, Widget? _) {
                    final session = TeacherScope.of(context).supabase;
                    final String email = session?.email ?? '';
                    final bool guest = email.isEmpty;
                    return ListTile(
                      leading: Icon(
                        guest
                            ? Icons.person_outline_rounded
                            : Icons.verified_user_rounded,
                        color: colors.primary,
                      ),
                      title: Text(guest ? (strings.guest) : email),
                      subtitle: Text(
                        guest
                            ? (bn
                                ? 'সাইন ইন বা অ্যাকাউন্ট খুলুন — পড়া ও প্ল্যান সেভ থাকবে'
                                : 'Sign in or create an account to keep your pages & plan')
                            : (bn
                                ? 'আপনার পড়া, প্ল্যান ও ব্যবহার এই অ্যাকাউন্টে জমা হচ্ছে'
                                : 'Pages, plan and usage are saved to this account'),
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        unawaited(
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (BuildContext _) => const AuthScreen(),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              const AccountDataActions(),
              const SizedBox(height: 20),
              Text(
                strings.admin,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                child: ListTile(
                  leading: Icon(
                    Icons.admin_panel_settings_rounded,
                    color: colors.primary,
                  ),
                  title: Text(strings.adminConsole),
                  subtitle: Text(
                    bn
                        ? 'AI Key Hub, ফ্রি-টিয়ার সীমা, নোটিশ, প্রোমো কোড'
                        : 'AI Key Hub, free-tier meters, notices, promo codes',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    unawaited(
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (BuildContext _) => const AdminGateScreen(),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 20),
              Text(
                strings.dataAndTools,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                child: Column(
                  children: <Widget>[
                    ListTile(
                      leading: const Icon(Icons.backup_outlined),
                      title: Text(
                        strings.backupRestore,
                      ),
                      subtitle: Text(
                        bn
                            ? 'পাসওয়ার্ডসহ অফলাইন JSON — পাঠ, হোমওয়ার্ক, মেমোরি ও সেটিংস'
                            : 'Encrypted offline JSON backup & restore',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => unawaited(_openVaultSheet(context, bn)),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.ios_share_rounded),
                      title: Text(strings.shareAppCard),
                      subtitle: Text(
                        bn
                            ? 'বন্ধুদের সাথে ব্র্যান্ডেড কার্ড শেয়ার করুন'
                            : 'Preview branded status card & copy caption',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => unawaited(_openShareCardSheet(context, bn)),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.auto_stories_outlined),
                      title: Text(strings.appTour),
                      subtitle: Text(
                        bn
                            ? 'শুরুর গাইড আবার দেখুন'
                            : 'Replay the welcome walkthrough',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        unawaited(
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (BuildContext routeCtx) =>
                                  SmartOnboardingFlow(
                                controller: widget.onboardingController,
                                initialBangla: bn,
                                slides: kTeacherOnboardingSlides,
                                onCompleted: (bool choseBangla) {
                                  unawaited(
                                    widget.preferences.setBangla(
                                      choseBangla,
                                    ),
                                  );
                                  Navigator.of(routeCtx).pop();
                                },
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    if (services.helpController != null) ...<Widget>[
                      const Divider(height: 1),
                      HelpSettingsTile(
                        controller: services.helpController!,
                        isBangla: bn,
                        supportConfig: buildTeacherSupportConfig(
                          appVersion:
                              widget.pulseController.currentVersion.toString(),
                        ),
                      ),
                    ],
                    if (widget.diagnosticsController != null) ...<Widget>[
                      const Divider(height: 1),
                      DiagnosticsSettingsTile(
                        controller: widget.diagnosticsController!,
                        strings: bn
                            ? const DiagnosticsStrings.bn()
                            : const DiagnosticsStrings.en(),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                strings.appAndUpdates,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                child: Column(
                  children: <Widget>[
                    ListTile(
                      leading: const Icon(Icons.system_update_rounded),
                      title: Text(strings.checkForUpdates),
                      subtitle: Text(
                        widget.pulseController.updateStatus == UpdateStatus.none
                            ? (bn
                                ? 'আপনি লেটেস্ট ভার্সনে আছেন'
                                : 'You are up to date')
                            : widget.pulseController.updateStatus.name,
                      ),
                      trailing: widget.pulseController.isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded),
                      onTap: () {
                        unawaited(widget.pulseController.refresh());
                      },
                    ),
                    if (services.updaterController != null) ...<Widget>[
                      const Divider(height: 1),
                      UpdateSettingsTile(
                        controller: services.updaterController!,
                        isBangla: bn,
                      ),
                    ],
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.star_rate_rounded),
                      title: Text(strings.rateAndFeedback),
                      subtitle: Text(
                        bn
                            ? 'অ্যাপটি কেমন লাগছে জানান'
                            : 'Share a rating or report an issue',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        unawaited(
                          widget.reviewController.showNow(
                            context,
                            strings: bn
                                ? const ReviewStrings.bn(
                                    appName: AppConfig.appName,
                                  )
                                : const ReviewStrings.en(
                                    appName: AppConfig.appName,
                                  ),
                            screenName: 'SettingsScreen',
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: Text(strings.privacyPolicy),
                      trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                      onTap: () {
                        unawaited(launchPulseUrl(AppConfig.privacyPolicyUrl));
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.info_outline_rounded),
                      title: const Text(AppConfig.appName),
                      subtitle: Text(displayVer),
                      onTap: _handleVersionTap,
                    ),
                  ],
                ),
              ),
              if (widget.legalController != null) ...<Widget>[
                const SizedBox(height: 20),
                Text(
                  strings.privacyAndData,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                LegalSettingsSection(
                  controller: widget.legalController!,
                  strings: bn ? const LegalStrings.bn() : const LegalStrings(),
                  privacyPolicySummary: bn
                      ? '${AppConfig.appName}-এ পড়ার ব্যাখ্যা, প্রশ্নোত্তর ও Homework activity স্বয়ংক্রিয়ভাবে Deepa Memory-তে জমে। Cloud থাকলে নিজের account-এ sync হয়; না থাকলে এই device-এ থাকে। Profile → Deepa Memory থেকে দেখুন বা মুছুন। মূল photo/PDF ফাইল memory-তে রাখা হয় না।'
                      : '${AppConfig.appName} automatically records lesson explanations, questions, answers and homework activity in Deepa Memory. Records sync privately to your account when cloud is configured, otherwise they stay on this device. Review or delete them under Profile → Deepa Memory. Original photo/PDF files are not stored in memory.',
                  onOpenExternalPrivacyUrl: () {
                    unawaited(launchPulseUrl(AppConfig.privacyPolicyUrl));
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
