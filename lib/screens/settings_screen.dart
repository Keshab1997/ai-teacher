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
import 'package:smart_notify_kit/smart_notify_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_share_card/smart_share_card.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

import '../app_config.dart';
import '../main.dart';
import '../services/app_preferences.dart';
import '../services/study_vault_backup.dart';
import '../services/teacher_faq_catalog.dart';
import '../services/teacher_services.dart';
import '../services/teacher_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/account_data_actions.dart';
import '../widgets/study_surfaces.dart';
import 'admin/admin_gate_screen.dart';
import 'auth_screen.dart';

/// Studio-styled Settings screen organized into grouped surface cards for
/// Study & Appearance, Help/Updates/Feedback, and Privacy/Backup/Account.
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
  bool _syncing = false;

  void _handleVersionTap() {
    _versionTapCount++;
    if (_versionTapCount >= 5) {
      _versionTapCount = 0;
      unawaited(
        PulseDebugSheet.show(context, controller: widget.pulseController),
      );
    }
  }

  Future<void> _syncAllStores(TeacherServices services, bool bn) async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      await Future.wait<void>(<Future<void>>[
        services.scans.refresh(),
        services.homework.refresh(),
        services.memory.refresh(),
      ]);
      if (mounted) {
        final pending = services.hasUnsyncedAccountData;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              pending
                  ? (bn
                      ? 'কিছু তথ্য এখনো অফলাইন কিউতে অপেক্ষমাণ।'
                      : 'Some items are still queued offline.')
                  : (bn
                      ? 'ক্লাউড সিঙ্ক সম্পন্ন হয়েছে।'
                      : 'Cloud sync completed.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _openVaultSheet(
    BuildContext context,
    TeacherServices services,
    bool bn,
  ) {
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
                    ClipboardData(text: utf8.decode(bytes)),
                  );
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

  Future<void> _openShareCardSheet(
    BuildContext context,
    TeacherStrings strings,
    bool bn,
  ) {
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
                  badgeText: strings.ready,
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
                label: Text(strings.copyShareCaption),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _segmentLabel(String text) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, maxLines: 1),
    );
  }

  Widget _divider(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Divider(
      height: 1,
      indent: 68,
      endIndent: 16,
      color: dark ? AppColors.darkBorder : AppColors.borderWarm,
    );
  }

  Widget _buildSyncShelfRow(
    BuildContext context,
    TeacherServices services,
    bool bn,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        services.shelf,
        services.scans,
        services.homework,
        services.memory,
      ]),
      builder: (BuildContext context, Widget? _) {
        final int bookCount = services.shelf.books.length;
        final int pageCount = services.shelf.scanImages.length;
        final bool pending = services.hasUnsyncedAccountData;
        final String shelfSummary = bn
            ? '${BanglaDigits.toBangla('$bookCount')} বই · ${BanglaDigits.toBangla('$pageCount')} পাতা'
            : '$bookCount ${bookCount == 1 ? 'book' : 'books'} · $pageCount ${pageCount == 1 ? 'page' : 'pages'}';
        final String statusLabel = pending
            ? (bn ? 'অফলাইন কিউতে অপেক্ষমাণ' : 'Queued offline')
            : (bn ? 'ক্লাউড সিঙ্কড' : 'All synced');
        final Color statusColor =
            pending ? AppColors.marigoldDeep : AppColors.mint;
        final IconData statusIcon =
            pending ? Icons.cloud_upload_outlined : Icons.cloud_done_rounded;

        return Padding(
          key: const ValueKey<String>('settings-sync-status'),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  StudyIconBadge(
                    icon: statusIcon,
                    color: statusColor,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          bn
                              ? 'বুকশেল্ফ ও ক্লাউড সিঙ্ক'
                              : 'Bookshelf & cloud sync',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          shelfSummary,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(
                                  alpha: dark ? 0.24 : 0.14,
                                ),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: statusColor.withValues(
                                    alpha: dark ? 0.45 : 0.35,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    statusIcon,
                                    size: 13.5,
                                    color: statusColor,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      statusLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: statusColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  key: const ValueKey<String>('settings-sync-now'),
                  onPressed: _syncing
                      ? null
                      : () => unawaited(_syncAllStores(services, bn)),
                  icon: _syncing
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 17),
                  label: Text(bn ? 'সিঙ্ক করো' : 'Sync Now'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final TeacherScope? scope =
        context.dependOnInheritedWidgetOfExactType<TeacherScope>();
    final TeacherServices? services = scope?.services;
    final SmartNotifyController? notifyController = services?.notifyController;

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        widget.preferences,
        widget.pulseController,
      ]),
      builder: (BuildContext context, Widget? _) {
        final bn = widget.preferences.isBangla;
        final TeacherStrings strings =
            services?.strings ?? (bn ? TeacherStrings.bn : TeacherStrings.en);
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final rawVer =
            'v${widget.pulseController.currentVersion} (build ${widget.pulseController.currentBuildNumber ?? '-'})';
        final displayVer = bn ? BanglaDigits.toBangla(rawVer) : rawVer;

        return Scaffold(
          appBar: AppBar(title: Text(strings.navSettings)),
          body: StudyPageBackground(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
              children: <Widget>[
                // ── 1. Study & Appearance ─────────────────────────────────
                StudySectionHeader(
                  title: strings.appearance,
                  subtitle: bn
                      ? 'থিম, ভাষা, পড়ার গতি এবং রিমাইন্ডার'
                      : 'Theme, language, voice pace & daily reminders',
                  icon: Icons.palette_outlined,
                  accentColor: AppColors.indigo,
                ),
                const SizedBox(height: 10),
                StudySurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                const StudyIconBadge(
                                  icon: Icons.contrast_rounded,
                                  color: AppColors.indigo,
                                  size: 36,
                                  iconSize: 18,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    bn ? 'রঙের মোড' : 'Theme mode',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<ThemeMode>(
                                showSelectedIcon: false,
                                segments: <ButtonSegment<ThemeMode>>[
                                  ButtonSegment<ThemeMode>(
                                    value: ThemeMode.system,
                                    icon: const Icon(
                                      Icons.brightness_auto_rounded,
                                      size: 16,
                                    ),
                                    label: _segmentLabel(strings.themeSystem),
                                  ),
                                  ButtonSegment<ThemeMode>(
                                    value: ThemeMode.light,
                                    icon: const Icon(
                                      Icons.light_mode_rounded,
                                      size: 16,
                                    ),
                                    label: _segmentLabel(strings.themeLight),
                                  ),
                                  ButtonSegment<ThemeMode>(
                                    value: ThemeMode.dark,
                                    icon: const Icon(
                                      Icons.dark_mode_rounded,
                                      size: 16,
                                    ),
                                    label: _segmentLabel(strings.themeDark),
                                  ),
                                ],
                                selected: <ThemeMode>{
                                  widget.preferences.themeMode,
                                },
                                onSelectionChanged: (Set<ThemeMode> next) {
                                  if (next.isNotEmpty) {
                                    unawaited(
                                      widget.preferences
                                          .setThemeMode(next.first),
                                    );
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      _divider(context),
                      SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        secondary: const StudyIconBadge(
                          icon: Icons.translate_rounded,
                          color: AppColors.indigo,
                        ),
                        title: Text(
                          strings.banglaLanguage,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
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
                      if (services != null) ...<Widget>[
                        _divider(context),
                        ListenableBuilder(
                          listenable: services.voice,
                          builder: (BuildContext context, Widget? _) {
                            return Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 14, 16, 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      const StudyIconBadge(
                                        icon: Icons.record_voice_over_rounded,
                                        color: AppColors.plum,
                                        size: 36,
                                        iconSize: 18,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              bn
                                                  ? 'পড়ে শোনানোর গতি'
                                                  : 'Read-aloud speed',
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              bn
                                                  ? 'বাংলা ও ইংরেজি ভয়েসের গতি ঠিক করুন'
                                                  : 'Adjust EN & বাংলা voice pace',
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  SizedBox(
                                    width: double.infinity,
                                    child: SegmentedButton<VoiceSpeedPreset>(
                                      showSelectedIcon: false,
                                      segments: <ButtonSegment<
                                          VoiceSpeedPreset>>[
                                        ButtonSegment<VoiceSpeedPreset>(
                                          value: VoiceSpeedPreset.slow,
                                          label: _segmentLabel(
                                            bn ? 'ধীরে' : 'Slow',
                                          ),
                                        ),
                                        ButtonSegment<VoiceSpeedPreset>(
                                          value: VoiceSpeedPreset.normal,
                                          label: _segmentLabel(
                                            bn ? 'স্বাভাবিক' : 'Normal',
                                          ),
                                        ),
                                        ButtonSegment<VoiceSpeedPreset>(
                                          value: VoiceSpeedPreset.fast,
                                          label: _segmentLabel(
                                            bn ? 'দ্রুত' : 'Fast',
                                          ),
                                        ),
                                      ],
                                      selected: <VoiceSpeedPreset>{
                                        services.voice.speedPreset,
                                      },
                                      onSelectionChanged:
                                          (Set<VoiceSpeedPreset> next) {
                                        if (next.isNotEmpty) {
                                          unawaited(
                                            services.voice
                                                .setSpeedPreset(next.first),
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                      if (notifyController != null) ...<Widget>[
                        _divider(context),
                        Theme(
                          data: theme.copyWith(
                            cardTheme: const CardThemeData(
                              elevation: 0,
                              color: Colors.transparent,
                              margin: EdgeInsets.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.zero,
                              ),
                            ),
                          ),
                          child: ReminderSettingsTile(
                            key: const Key('settings-daily-reminder'),
                            controller: notifyController,
                            strings: bn
                                ? const NotifyStrings.bn()
                                : const NotifyStrings.en(),
                            reminderTitle: bn
                                ? 'দীপা ম্যাডামের পড়ার রিমাইন্ডার'
                                : 'Study time with Deepa Madam',
                            reminderBody: bn
                                ? 'আজকের এক পাতা পড়া ও স্ট্রিক বজায় রাখো!'
                                : 'Read one page today and keep your study streak alive!',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // ── 2. Help, Updates & Feedback ───────────────────────────
                const SizedBox(height: 22),
                StudySectionHeader(
                  title: strings.appAndUpdates,
                  subtitle: bn
                      ? 'সাহায্য, আপডেট, অ্যাপ গাইড ও মতামত'
                      : 'Help center, updates, app tour & feedback',
                  icon: Icons.support_agent_rounded,
                  accentColor: AppColors.sky,
                ),
                const SizedBox(height: 10),
                StudySurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[
                      if (services?.updaterController != null) ...<Widget>[
                        UpdateSettingsTile(
                          controller: services!.updaterController!,
                          isBangla: bn,
                        ),
                        _divider(context),
                      ],
                      if (services?.helpController != null) ...<Widget>[
                        HelpSettingsTile(
                          controller: services!.helpController!,
                          isBangla: bn,
                          supportConfig: buildTeacherSupportConfig(
                            appVersion: widget.pulseController.currentVersion
                                .toString(),
                          ),
                        ),
                        _divider(context),
                      ],
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        leading: const StudyIconBadge(
                          icon: Icons.system_update_rounded,
                          color: AppColors.sky,
                        ),
                        title: Text(strings.checkForUpdates),
                        subtitle: Text(
                          widget.pulseController.updateStatus ==
                                  UpdateStatus.none
                              ? (bn
                                  ? 'আপনি লেটেস্ট ভার্সনে আছেন'
                                  : 'You are up to date')
                              : widget.pulseController.updateStatus.name,
                        ),
                        trailing: widget.pulseController.isLoading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh_rounded),
                        onTap: () {
                          unawaited(widget.pulseController.refresh());
                        },
                      ),
                      _divider(context),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        leading: const StudyIconBadge(
                          icon: Icons.auto_stories_outlined,
                          color: AppColors.plum,
                        ),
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
                                      widget.preferences.setBangla(choseBangla),
                                    );
                                    Navigator.of(routeCtx).pop();
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      _divider(context),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        leading: const StudyIconBadge(
                          icon: Icons.star_rate_rounded,
                          color: AppColors.marigoldDeep,
                        ),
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
                      _divider(context),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        leading: const StudyIconBadge(
                          icon: Icons.ios_share_rounded,
                          color: AppColors.mint,
                        ),
                        title: Text(strings.shareAppCard),
                        subtitle: Text(
                          bn
                              ? 'বন্ধুদের সাথে ব্র্যান্ডেড কার্ড শেয়ার করুন'
                              : 'Preview branded status card & copy caption',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => unawaited(
                          _openShareCardSheet(context, strings, bn),
                        ),
                      ),
                      _divider(context),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        leading: const StudyIconBadge(
                          icon: Icons.info_outline_rounded,
                          color: AppColors.indigo,
                        ),
                        title: const Text(AppConfig.appName),
                        subtitle: Text(displayVer),
                        onTap: _handleVersionTap,
                      ),
                    ],
                  ),
                ),

                // ── 3. Privacy, Backup & Account ──────────────────────────
                const SizedBox(height: 22),
                StudySectionHeader(
                  title: bn
                      ? 'গোপনীয়তা, ব্যাকআপ ও অ্যাকাউন্ট'
                      : 'Privacy, backup & account',
                  subtitle: bn
                      ? 'অ্যাকাউন্ট, ক্লাউড সিঙ্ক, ব্যাকআপ ও ডেটা নিয়ন্ত্রণ'
                      : 'Account access, cloud sync, backup & controls',
                  icon: Icons.shield_outlined,
                  accentColor: AppColors.mint,
                ),
                const SizedBox(height: 10),
                StudySurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: <Widget>[
                      if (services != null) ...<Widget>[
                        ListenableBuilder(
                          listenable: services.supabase ??
                              const AlwaysStoppedAnimation<double>(0),
                          builder: (BuildContext context, Widget? _) {
                            final session = services.supabase;
                            final String email = session?.email ?? '';
                            final bool guest = email.isEmpty;
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 4,
                              ),
                              leading: StudyIconBadge(
                                icon: guest
                                    ? Icons.person_outline_rounded
                                    : Icons.verified_user_rounded,
                                color:
                                    guest ? AppColors.indigo : AppColors.mint,
                              ),
                              title: Text(
                                guest ? strings.guest : email,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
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
                                      builder: (BuildContext _) =>
                                          const AuthScreen(),
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                        const AccountDataActions(),
                        _divider(context),
                        _buildSyncShelfRow(context, services, bn),
                        _divider(context),
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          leading: const StudyIconBadge(
                            icon: Icons.backup_outlined,
                            color: AppColors.indigo,
                          ),
                          title: Text(strings.backupRestore),
                          subtitle: Text(
                            bn
                                ? 'পাসওয়ার্ডসহ অফলাইন JSON — পাঠ, হোমওয়ার্ক, মেমোরি ও সেটিংস'
                                : 'Encrypted offline JSON backup & restore',
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => unawaited(
                            _openVaultSheet(context, services, bn),
                          ),
                        ),
                        _divider(context),
                      ],
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        leading: const StudyIconBadge(
                          icon: Icons.privacy_tip_outlined,
                          color: AppColors.mint,
                        ),
                        title: Text(strings.privacyPolicy),
                        trailing: const Icon(
                          Icons.open_in_new_rounded,
                          size: 18,
                        ),
                        onTap: () {
                          unawaited(launchPulseUrl(AppConfig.privacyPolicyUrl));
                        },
                      ),
                      if (widget.diagnosticsController != null) ...<Widget>[
                        _divider(context),
                        DiagnosticsSettingsTile(
                          controller: widget.diagnosticsController!,
                          strings: bn
                              ? const DiagnosticsStrings.bn()
                              : const DiagnosticsStrings.en(),
                        ),
                      ],
                      if (services != null) ...<Widget>[
                        _divider(context),
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          leading: const StudyIconBadge(
                            icon: Icons.admin_panel_settings_rounded,
                            color: AppColors.coral,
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
                                  builder: (BuildContext _) =>
                                      const AdminGateScreen(),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),

                // ── 4. Legal & Data Controls (when enabled) ───────────────
                if (widget.legalController != null) ...<Widget>[
                  const SizedBox(height: 22),
                  StudySectionHeader(
                    title: strings.privacyAndData,
                    icon: Icons.gavel_rounded,
                    accentColor: AppColors.plum,
                  ),
                  const SizedBox(height: 10),
                  StudySurfaceCard(
                    padding: EdgeInsets.zero,
                    child: LegalSettingsSection(
                      controller: widget.legalController!,
                      strings:
                          bn ? const LegalStrings.bn() : const LegalStrings(),
                      privacyPolicySummary: bn
                          ? '${AppConfig.appName}-এ পড়ার ব্যাখ্যা, প্রশ্নোত্তর ও Homework activity স্বয়ংক্রিয়ভাবে Deepa Memory-তে জমে। Cloud থাকলে নিজের account-এ sync হয়; না থাকলে এই device-এ থাকে। Profile → Deepa Memory থেকে দেখুন বা মুছুন। মূল photo/PDF ফাইল memory-তে রাখা হয় না।'
                          : '${AppConfig.appName} automatically records lesson explanations, questions, answers and homework activity in Deepa Memory. Records sync privately to your account when cloud is configured, otherwise they stay on this device. Review or delete them under Profile → Deepa Memory. Original photo/PDF files are not stored in memory.',
                      onOpenExternalPrivacyUrl: () {
                        unawaited(launchPulseUrl(AppConfig.privacyPolicyUrl));
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
