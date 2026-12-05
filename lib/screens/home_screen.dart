import 'dart:async';

import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:smart_app_updater_kit/smart_app_updater_kit.dart';
import 'package:smart_help_faq_kit/smart_help_faq_kit.dart';
import 'package:smart_state_views_kit/smart_state_views_kit.dart';
import 'package:smart_streaks_gamify_kit/smart_streaks_gamify_kit.dart';

import '../models/scan_record.dart';
import '../services/study_shelf_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/clay_icon.dart';
import '../widgets/madam_art.dart';
import '../widgets/study_surfaces.dart';
import '../widgets/today_plan_card.dart';

import '../chat_studio/hub_chat_models.dart';
import 'chat_studio_screen.dart';
import 'history_screen.dart';
import 'pdf_reader_screen.dart';
import 'scan_screen.dart';

/// A warm study studio desk: bring a page, understand it, then ask questions.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.onOpenTab});

  final ValueChanged<int>? onOpenTab;

  void _open(BuildContext context, Widget page) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => page),
      ),
    );
  }

  void _resume(BuildContext context, ScanRecord record) {
    if (record.extractedText.trim().isEmpty) {
      _open(context, const HistoryScreen());
      return;
    }
    _open(
      context,
      ChatStudioScreen(
        initialSubject: record.subject,
        sourcePage: HubSourcePage(
          pageText: record.extractedText,
          pageNumber: record.pageNumber,
          title: record.title,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        services.preferences,
        services.remoteConfig,
        services.scans,
        services.studentProfile,
        services.entitlement,
        services.shelf,
        if (services.updaterController != null) services.updaterController!,
        if (services.streakController != null) services.streakController!,
      ]),
      builder: (context, _) {
        final bn = services.isBangla;
        final scheme = Theme.of(context).colorScheme;
        final isDark = scheme.brightness == Brightness.dark;
        final config = services.remoteConfig;
        final records = services.scans.records;
        final aiOn = config.aiEnabled;
        final hasPro = services.entitlement.hasAiAccess;
        final quotaText = hasPro
            ? (bn ? 'প্রো অ্যাক্সেস সক্রিয়' : 'Pro active')
            : services.entitlement.hasUnlimitedScans
                ? (bn ? 'আনলিমিটেড ফ্রি স্ক্যান' : 'Unlimited free scans')
                : '${services.entitlement.scansLeftToday} ${services.strings.freeLeft}';

        return Scaffold(
          body: StudyPageBackground(
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                children: <Widget>[
                  PulseNoticeBanner(
                    controller: services.pulseController,
                    strings:
                        bn ? const PulseStrings.bn() : const PulseStrings.en(),
                  ),
                  if (services.updaterController != null)
                    SmartUpdateBanner(
                      controller: services.updaterController!,
                      isBangla: bn,
                      margin: const EdgeInsets.only(bottom: 12),
                    ),
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color:
                              isDark ? AppColors.darkElevated : AppColors.paper,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark
                                ? AppColors.darkBorder
                                : AppColors.borderWarm,
                          ),
                        ),
                        child: const ClayIcon('books', size: 26),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'AI Teacher',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w900),
                            ),
                            Text(
                              bn
                                  ? 'তোমার নিজের পড়ার সঙ্গী'
                                  : 'Your personal study studio',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (services.streakController != null) ...<Widget>[
                        const SizedBox(width: 8),
                        StreakCompactChip(
                          controller: services.streakController!,
                          strings: bn
                              ? const StreakStrings.bn()
                              : const StreakStrings.en(),
                          onTap: onOpenTab != null ? () => onOpenTab!(2) : null,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      _StudioPillButton(
                        key: const ValueKey<String>('home-language-toggle'),
                        icon: Icons.translate_rounded,
                        label: bn ? 'বাংলা · EN' : 'EN · বাংলা',
                        accentColor: scheme.primary,
                        onTap: () => unawaited(
                          services.preferences.setBangla(!bn),
                        ),
                      ),
                      _StudioQuotaPill(
                        key: const ValueKey<String>('home-quota-pill'),
                        icon: hasPro
                            ? Icons.workspace_premium_rounded
                            : Icons.bolt_rounded,
                        label: quotaText,
                        accentColor:
                            hasPro ? AppColors.mint : AppColors.marigoldDeep,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    config.homeTitle.isNotEmpty
                        ? config.homeTitle
                        : (bn
                            ? 'আজ কোন পাতাটা পড়বে?'
                            : 'What shall we study today?'),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                          height: 1.18,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    config.homeTagline.isNotEmpty
                        ? config.homeTagline
                        : (bn
                            ? 'তোমার বই নিয়ে এসো, দীপা সরকার সহজ করে বুঝিয়ে দেবেন।'
                            : 'Bring your books. Deepa makes every page simple.'),
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  StudyHeroBanner(
                    badge: 'Deepa Sarkar',
                    badgeIcon: Icons.auto_awesome_rounded,
                    title: bn
                        ? 'দীপা সরকারের পড়ার টেবিল'
                        : 'Calm, step-by-step study',
                    subtitle: bn
                        ? 'একটি পাতা দেখাও — সহজ ভাষায় বুঝিয়ে দিয়ে সব প্রশ্নের উত্তর দেবেন।'
                        : 'Share one page at a time for clear explanations and friendly Q&A.',
                    padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
                    trailing: const MadamImage(
                      pose: MadamPose.namaskar,
                      width: 96,
                      height: 96,
                    ),
                  ),
                  if (config.notice.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 14),
                    _Notice(text: config.notice),
                  ],
                  if (!aiOn) ...<Widget>[
                    const SizedBox(height: 14),
                    _Notice(
                      text: config.aiNotice.isNotEmpty
                          ? config.aiNotice
                          : services.strings.aiPaused,
                    ),
                  ],
                  if (services.studentProfile.configured &&
                      !services.studentProfile.busy &&
                      (services.studentProfile.profile?.name.isEmpty ??
                          true)) ...<Widget>[
                    const SizedBox(height: 14),
                    StudySurfaceCard(
                      accentColor: AppColors.plum,
                      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
                      onTap: () => onOpenTab?.call(2),
                      child: Row(
                        children: <Widget>[
                          const StudyIconBadge(
                            icon: Icons.person_add_alt_1_rounded,
                            color: AppColors.plum,
                            size: 40,
                            iconSize: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  bn
                                      ? 'তোমার সঙ্গে পরিচয় হোক'
                                      : 'Let Deepa get to know you',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  bn
                                      ? 'নাম, ক্লাস, বোর্ড ও বিষয়গুলো দাও'
                                      : 'Add your name, class, board and subjects',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (records.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 16),
                    _ContinueLesson(
                      record: records.first,
                      bn: bn,
                      onTap:
                          aiOn ? () => _resume(context, records.first) : null,
                    ),
                  ],
                  // "আজ কী পড়ব?" — the day's plan from what is already on the
                  // device. It renders nothing for a student with no history,
                  // so a fresh home is unchanged.
                  if (aiOn) ...<Widget>[
                    const SizedBox(height: 14),
                    TodayPlanCard(
                      services: services,
                      onPick: (step) => _open(
                        context,
                        ChatStudioScreen(
                          initialSubject: step.subject,
                          initialDraft: step.prompt,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = <Widget>[
                        _StudioActionCard(
                          key: const ValueKey<String>('home-upload-pdf'),
                          art: 'pdf',
                          label: bn ? 'PDF আপলোড করো' : 'Upload PDF',
                          detail: bn
                              ? 'বই থেকে পাতা বেছে শেখা'
                              : 'Pick any page from your book',
                          accentColor: AppColors.indigo,
                          tintColor: isDark
                              ? const Color(0xFF21295E)
                              : const Color(0xFFEDEFFF),
                          onTap: aiOn
                              ? () => _open(context, const PdfReaderScreen())
                              : null,
                        ),
                        _StudioActionCard(
                          key: const ValueKey<String>('home-scan-page'),
                          art: 'camera',
                          label: bn ? 'বইয়ের পাতা তোলো' : 'Scan a book page',
                          detail: bn
                              ? 'ছবি দাও, সহজ ব্যাখ্যা পাও'
                              : 'One photo. A clearer idea.',
                          accentColor: AppColors.marigoldDeep,
                          tintColor: isDark
                              ? const Color(0xFF3A301A)
                              : const Color(0xFFFFF4D6),
                          onTap: aiOn
                              ? () => _open(context, const ScanScreen())
                              : null,
                        ),
                      ];
                      final stackCards = constraints.maxWidth < 310 ||
                          MediaQuery.textScalerOf(context).scale(1) > 1.35;
                      if (stackCards) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            cards[0],
                            const SizedBox(height: 12),
                            cards[1],
                          ],
                        );
                      }
                      return IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Expanded(child: cards[0]),
                            const SizedBox(width: 12),
                            Expanded(child: cards[1]),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  StudySurfaceCard(
                    key: const ValueKey<String>('home-chat-studio'),
                    accentColor: AppColors.plum,
                    padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
                    onTap: aiOn
                        ? () => _open(context, const ChatStudioScreen())
                        : null,
                    child: Row(
                      children: <Widget>[
                        const StudyIconBadge(
                          icon: Icons.forum_rounded,
                          color: AppColors.plum,
                          size: 42,
                          iconSize: 21,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                bn
                                    ? 'দীপা AI চ্যাট স্টুডিও'
                                    : 'Deepa AI Chat Studio',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                bn
                                    ? 'লাইভ স্ট্রিম · ডক ভল্ট RAG · চ্যাট হিস্ট্রি ও মেমরি'
                                    : 'Live SSE stream · Doc Vault RAG · History & Memory',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                  if (services.shelf.books.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 16),
                    _BookshelfResumeCard(
                      book: services.shelf.books.first,
                      bn: bn,
                    ),
                  ],
                  const SizedBox(height: 22),
                  if (records.isEmpty) ...<Widget>[
                    if (services.helpController != null) ...<Widget>[
                      QuickTipBanner(
                        controller: services.helpController!,
                        tipId: 'home_first_scan_tip',
                        isBangla: bn,
                        title: bn
                            ? 'প্রথম স্ক্যানের টিপস'
                            : 'Start with a sharp page',
                        message: bn
                            ? 'একটি পরিষ্কার ও ভালো আলোতে তোলা একটি পাতা স্ক্যান করো — তারপর দীপাকে যেকোনো প্রশ্ন করো।'
                            : 'Scan or upload one well-lit page, then ask Deepa anything about it. Your lessons stay saved on this device.',
                      ),
                      const SizedBox(height: 16),
                    ],
                    StudySectionHeader(
                      title: bn ? 'যেভাবে পড়বে' : 'A little help, every step',
                      icon: Icons.auto_awesome_rounded,
                      accentColor: AppColors.indigo,
                    ),
                    const SizedBox(height: 12),
                    StudySurfaceCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Column(
                        children: <Widget>[
                          _StudyStep(
                            number: '01',
                            icon: Icons.menu_book_rounded,
                            color: AppColors.indigo,
                            title: bn ? 'বই বা PDF দাও' : 'Bring your material',
                            detail: bn
                                ? 'PDF আপলোড করো বা পাতার ছবি তোলো।'
                                : 'Upload a PDF or photograph a book page.',
                          ),
                          const Divider(),
                          _StudyStep(
                            number: '02',
                            icon: Icons.auto_awesome_rounded,
                            color: AppColors.marigoldDeep,
                            title: bn
                                ? 'বুঝে বুঝে শেখো'
                                : 'Understand, not just memorise',
                            detail: bn
                                ? 'পাতা বেছে নাও, শিক্ষক সহজ করে বোঝাবেন।'
                                : 'Choose a page for a simple explanation.',
                          ),
                          const Divider(),
                          _StudyStep(
                            number: '03',
                            icon: Icons.chat_bubble_outline_rounded,
                            color: AppColors.mint,
                            title: bn
                                ? 'মন খুলে প্রশ্ন করো'
                                : 'Ask until it makes sense',
                            detail: bn
                                ? 'সেই পাতার বিষয়ে লিখে বা বলে প্রশ্ন করো।'
                                : 'Type or speak your questions about that page.',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                  ],
                  StudySectionHeader(
                    title: bn ? 'সাম্প্রতিক পাঠ' : 'Recent lessons',
                    icon: Icons.history_edu_rounded,
                    accentColor: AppColors.plum,
                    trailing: records.isNotEmpty
                        ? TextButton(
                            onPressed: () {
                              if (onOpenTab != null) {
                                onOpenTab!(1);
                              } else {
                                _open(context, const HistoryScreen());
                              }
                            },
                            child: Text(services.strings.seeAll),
                          )
                        : null,
                  ),
                  const SizedBox(height: 12),
                  if (records.isEmpty)
                    StudySurfaceCard(
                      padding: const EdgeInsets.all(6),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: SmartEmptyStateView(
                          icon: Icons.auto_stories_outlined,
                          title: bn
                              ? 'প্রথম পাঠের অপেক্ষায়'
                              : 'Ready for your first lesson',
                          subtitle: bn
                              ? 'পড়া শুরু করলে তোমার সেভ করা পাঠ এখানে থাকবে।'
                              : 'Your first lesson starts with a page. Saved lessons will appear here.',
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 18,
                          ),
                          strings: bn
                              ? const StateViewStrings.bn()
                              : const StateViewStrings.en(),
                        ),
                      ),
                    )
                  else
                    ...records.take(3).map((ScanRecord record) {
                      final style = StudySubjectStyle.of(
                        record.subject,
                        isDark: isDark,
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: StudySurfaceCard(
                          accentColor: style.accent,
                          padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
                          onTap: aiOn ? () => _resume(context, record) : null,
                          child: Row(
                            children: <Widget>[
                              ClayIcon(
                                record.source == 'pdf' ? 'pdf' : 'books',
                                size: 38,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      record.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _pageLabel(record, bn),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: scheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StudioPillButton extends StatelessWidget {
  const _StudioPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Material(
      color: isDark ? AppColors.darkElevated : AppColors.paper,
      shape: StadiumBorder(
        side: BorderSide(
          color: accentColor.withValues(alpha: isDark ? 0.42 : 0.28),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 15, color: accentColor),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudioQuotaPill extends StatelessWidget {
  const _StudioQuotaPill({
    super.key,
    required this.icon,
    required this.label,
    required this.accentColor,
  });

  final IconData icon;
  final String label;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: isDark ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: accentColor.withValues(alpha: isDark ? 0.4 : 0.28),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: accentColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StudySurfaceCard(
      accentColor: AppColors.marigoldDeep,
      backgroundColor: scheme.secondaryContainer.withValues(alpha: 0.72),
      padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.campaign_outlined,
            size: 18,
            color: scheme.onSecondaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: scheme.onSecondaryContainer,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StudyStep extends StatelessWidget {
  const _StudyStep({
    required this.number,
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
  });

  final String number;
  final IconData icon;
  final Color color;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          StudyIconBadge(icon: icon, color: color, size: 42, iconSize: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              number,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _pageLabel(ScanRecord record, bool bn) {
  final page = record.pageNumber;
  return <String>[
    if (record.subject.isNotEmpty) record.subject,
    if (page != null) bn ? 'পাতা $page' : 'Page $page',
    if (page == null && record.subject.isEmpty) record.source.toUpperCase(),
  ].join(' · ');
}

class _StudioActionCard extends StatelessWidget {
  const _StudioActionCard({
    super.key,
    required this.art,
    required this.label,
    required this.detail,
    required this.accentColor,
    required this.tintColor,
    this.onTap,
  });

  final String art;
  final String label;
  final String detail;
  final Color accentColor;
  final Color tintColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final fg = enabled ? scheme.onSurface : Theme.of(context).disabledColor;
    final subFg =
        enabled ? scheme.onSurfaceVariant : Theme.of(context).disabledColor;

    return StudySurfaceCard(
      onTap: onTap,
      accentColor: enabled ? accentColor : null,
      backgroundColor: enabled ? tintColor : scheme.surfaceContainerHighest,
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: accentColor.withValues(alpha: 0.25),
                  ),
                ),
                child: Opacity(
                  opacity: enabled ? 1 : 0.4,
                  child: ClayIcon(art, size: 42),
                ),
              ),
              const Spacer(),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: enabled ? 0.16 : 0.08),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 16,
                  color:
                      enabled ? accentColor : Theme.of(context).disabledColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w900,
              fontSize: 15,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            detail,
            style: TextStyle(
              color: subFg,
              fontSize: 11.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _ContinueLesson extends StatelessWidget {
  const _ContinueLesson({required this.record, required this.bn, this.onTap});
  final ScanRecord record;
  final bool bn;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final style = StudySubjectStyle.of(record.subject, isDark: isDark);
    return StudySurfaceCard(
      key: const ValueKey<String>('continue-lesson'),
      accentColor: style.accent,
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.bookmark_rounded, size: 16, color: style.accent),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      bn ? 'যেখান থেকে পড়ছিলে' : 'Pick up where you left off',
                      style: TextStyle(
                        color: style.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              if (record.subject.isNotEmpty)
                SubjectAccentBadge(
                  subject: record.subject,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Container(
                width: 46,
                height: 56,
                decoration: BoxDecoration(
                  color: style.tint,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: style.accent.withValues(alpha: 0.25),
                  ),
                ),
                alignment: Alignment.center,
                child: const ClayIcon('books', size: 36),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      record.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _pageLabel(record, bn),
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onTap,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(bn ? 'আবার পড়ো' : 'Continue learning'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Quick-resume card for the most recently updated book on the local shelf.
class _BookshelfResumeCard extends StatelessWidget {
  const _BookshelfResumeCard({required this.book, required this.bn});

  final SavedBookEntry book;
  final bool bn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StudySurfaceCard(
      key: const ValueKey<String>('home-bookshelf-resume'),
      accentColor: AppColors.marigoldDeep,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      onTap: () {
        unawaited(
          Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => PdfReaderScreen(
                subject: book.subject,
                initialBookId: book.id,
              ),
            ),
          ),
        );
      },
      child: Row(
        children: <Widget>[
          const StudyIconBadge(
            icon: Icons.library_books_rounded,
            color: AppColors.marigoldDeep,
            size: 42,
            iconSize: 21,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  bn ? 'আমার বিই' : 'My Bookshelf',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  book.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: book.progressFraction,
                    minHeight: 6,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  bn
                      ? '${book.studiedPages.length}/${book.pageCount} পঢ়া \u2713'
                      : '${book.studiedPages.length}/${book.pageCount} studied \u2713',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}
