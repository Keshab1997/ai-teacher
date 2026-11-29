import 'dart:async';

import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:smart_app_updater_kit/smart_app_updater_kit.dart';
import 'package:smart_help_faq_kit/smart_help_faq_kit.dart';
import 'package:smart_streaks_gamify_kit/smart_streaks_gamify_kit.dart';

import '../models/scan_record.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/clay_icon.dart';
import 'explain_screen.dart';
import 'history_screen.dart';
import 'pdf_reader_screen.dart';
import 'scan_screen.dart';

/// A quiet study desk: bring a page, understand it, then ask questions.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.onOpenTab});

  final ValueChanged<int>? onOpenTab;

  void _open(BuildContext context, Widget page) {
    unawaited(Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => page),
    ));
  }

  void _resume(BuildContext context, ScanRecord record) {
    if (record.extractedText.trim().isEmpty) {
      _open(context, const HistoryScreen());
      return;
    }
    _open(
        context,
        ExplainScreen(
            subject: record.subject,
            pageText: record.extractedText,
            pageNumber: record.pageNumber,
            title: record.title));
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
        if (services.updaterController != null) services.updaterController!,
        if (services.streakController != null) services.streakController!,
      ]),
      builder: (context, _) {
        final bn = services.isBangla;
        final colors = Theme.of(context).colorScheme;
        final config = services.remoteConfig;
        final records = services.scans.records;
        final aiOn = config.aiEnabled;
        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
              children: <Widget>[
                PulseNoticeBanner(
                  controller: services.pulseController,
                  strings:
                      bn ? const PulseStrings.bn() : const PulseStrings.en(),
                ),
                if (services.updaterController != null) ...<Widget>[
                  SmartUpdateBanner(
                    controller: services.updaterController!,
                    isBangla: bn,
                    margin: const EdgeInsets.only(bottom: 12),
                  ),
                ],
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const ClayIcon('books', size: 28),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('AI Teacher',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800)),
                          Text(
                              bn
                                  ? 'তোমার নিজের পড়ার সঙ্গী'
                                  : 'Your personal study companion',
                              style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                  fontSize: 12)),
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
                const SizedBox(height: 24),
                Text(
                    config.homeTitle.isNotEmpty
                        ? config.homeTitle
                        : (bn ? 'আজ কী পড়বে?' : 'What shall we study today?'),
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                    config.homeTagline.isNotEmpty
                        ? config.homeTagline
                        : (bn
                            ? 'তোমার বই নিয়ে এসো, দীপা সরকার বুঝিয়ে দেবেন।'
                            : 'Bring your books. Deepa makes it simple.'),
                    style:
                        TextStyle(color: colors.onSurfaceVariant, height: 1.5)),
                if (config.notice.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  _Notice(text: config.notice),
                ],
                if (!aiOn) ...<Widget>[
                  const SizedBox(height: 16),
                  _Notice(
                      text: config.aiNotice.isNotEmpty
                          ? config.aiNotice
                          : services.strings.aiPaused),
                ],
                const SizedBox(height: 24),
                _IllustratedLesson(bn: bn),
                if (services.studentProfile.configured &&
                    !services.studentProfile.busy &&
                    (services.studentProfile.profile?.name.isEmpty ??
                        true)) ...<Widget>[
                  const SizedBox(height: 12),
                  Card(
                      child: ListTile(
                    leading: const Icon(Icons.person_add_alt_1_rounded),
                    title: Text(bn
                        ? 'তোমার সঙ্গে পরিচয় হোক'
                        : 'Let Deepa get to know you'),
                    subtitle: Text(bn
                        ? 'নাম, ক্লাস, বোর্ড ও বিষয়গুলো দাও'
                        : 'Add your name, class, board and subjects'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => onOpenTab?.call(2),
                  )),
                ],
                if (records.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 16),
                  _ContinueLesson(
                      record: records.first,
                      bn: bn,
                      onTap:
                          aiOn ? () => _resume(context, records.first) : null),
                ],
                const SizedBox(height: 18),
                LayoutBuilder(builder: (context, constraints) {
                  final cards = <Widget>[
                    _ImportCard(
                        key: const ValueKey<String>('home-upload-pdf'),
                        art: 'pdf',
                        label: bn ? 'PDF আপলোড করো' : 'Upload PDF',
                        detail: bn
                            ? 'বই থেকে শেখা শুরু'
                            : 'A whole book of possibilities',
                        color: AppColors.indigo,
                        foreground: Colors.white,
                        onTap: aiOn
                            ? () => _open(context, const PdfReaderScreen())
                            : null),
                    _ImportCard(
                        key: const ValueKey<String>('home-scan-page'),
                        art: 'camera',
                        label: bn ? 'বইয়ের পাতা তোলো' : 'Scan a book page',
                        detail: bn
                            ? 'ছবি দাও, বুঝে নাও'
                            : 'One photo. A clearer idea.',
                        color: AppColors.marigold,
                        foreground: AppColors.ink,
                        onTap: aiOn
                            ? () => _open(context, const ScanScreen())
                            : null),
                  ];
                  if (MediaQuery.textScalerOf(context).scale(1) > 1.4) {
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          cards[0],
                          const SizedBox(height: 12),
                          cards[1]
                        ]);
                  }
                  return IntrinsicHeight(
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                        Expanded(child: cards[0]),
                        const SizedBox(width: 12),
                        Expanded(child: cards[1])
                      ]));
                }),
                const SizedBox(height: 26),
                if (records.isEmpty) ...<Widget>[
                  if (services.helpController != null) ...<Widget>[
                    QuickTipBanner(
                      controller: services.helpController!,
                      tipId: 'home_first_scan_tip',
                      isBangla: bn,
                      title: bn
                          ? 'প্রথম সক্যানের টিপস'
                          : 'Start with a sharp page',
                      message: bn
                          ? 'একটি পরিষ্কার ও ভালো আলোতে তোলা একটি পাতা সক্যান করো — তারপর দীপাকে যেকননো প্রশ্ন করো।'
                          : 'Scan or upload one well-lit page, then ask Deepa anything about it. Your lessons stay saved on this device.',
                    ),
                    const SizedBox(height: 14),
                  ],
                  Text(bn ? 'যেভাবে পড়বে' : 'A little help, every step',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 14),
                  _StudyStep(
                      number: '01',
                      icon: Icons.menu_book_rounded,
                      title: bn ? 'বই বা PDF দাও' : 'Bring your material',
                      detail: bn
                          ? 'PDF আপলোড করো বা পাতার ছবি তোলো।'
                          : 'Upload a PDF or photograph a book page.'),
                  _StudyStep(
                      number: '02',
                      icon: Icons.auto_awesome_rounded,
                      title: bn
                          ? 'বুঝে বুঝে শেখো'
                          : 'Understand, not just memorise',
                      detail: bn
                          ? 'পাতা বেছে নাও, শিক্ষক সহজ করে বোঝাবেন।'
                          : 'Choose a page for a simple explanation.'),
                  _StudyStep(
                      number: '03',
                      icon: Icons.chat_bubble_outline_rounded,
                      title: bn
                          ? 'মন খুলে প্রশ্ন করো'
                          : 'Ask until it makes sense',
                      detail: bn
                          ? 'সেই পাতার বিষয়ে লিখে বা বলে প্রশ্ন করো।'
                          : 'Type or speak your questions about that page.'),
                ],
                const SizedBox(height: 18),
                Row(children: <Widget>[
                  Expanded(
                      child: Text(bn ? 'সাম্প্রতিক পাঠ' : 'Recent lessons',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800))),
                  if (records.isNotEmpty)
                    TextButton(
                        onPressed: () {
                          if (onOpenTab != null) {
                            onOpenTab!(1);
                          } else {
                            _open(context, const HistoryScreen());
                          }
                        },
                        child: Text(services.strings.seeAll)),
                ]),
                if (records.isEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: colors.outlineVariant)),
                    child: Text(
                        bn
                            ? 'প্রথম পাঠের অপেক্ষায়! পড়া শুরু করলে তোমার সেভ করা পাঠ এখানে থাকবে।'
                            : 'Your first lesson starts with a page. Saved lessons will appear here.',
                        style: TextStyle(
                            color: colors.onSurfaceVariant, height: 1.5)),
                  )
                else
                  ...records.take(3).map((ScanRecord record) => Card(
                        child: ListTile(
                          leading: ClayIcon(
                              record.source == 'pdf' ? 'pdf' : 'books',
                              size: 40),
                          title: Text(record.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(_pageLabel(record, bn)),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: aiOn ? () => _resume(context, record) : null,
                        ),
                      )),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(16)),
        child: Text(text,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSecondaryContainer)),
      );
}

class _StudyStep extends StatelessWidget {
  const _StudyStep(
      {required this.number,
      required this.icon,
      required this.title,
      required this.detail});
  final String number;
  final IconData icon;
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child:
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: colors.onPrimaryContainer, size: 22)),
        const SizedBox(width: 14),
        Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(detail,
                  style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                      height: 1.5)),
            ])),
        const SizedBox(width: 8),
        Text(number,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
      ]),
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

class _IllustratedLesson extends StatelessWidget {
  const _IllustratedLesson({required this.bn});
  final bool bn;
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
        builder: (context, constraints) => Container(
              constraints: const BoxConstraints(minHeight: 228),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                  color: const Color(0xFFFFF2DF),
                  borderRadius: BorderRadius.circular(28)),
              child: Stack(children: <Widget>[
                Positioned.fill(
                    child: Image.asset('assets/madam/study_desk.jpg',
                        fit: BoxFit.cover,
                        alignment: Alignment.centerRight,
                        excludeFromSemantics: true,
                        errorBuilder: (_, __, ___) =>
                            const ColoredBox(color: Color(0xFFFFF2DF)))),
                const Positioned.fill(
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            gradient: LinearGradient(colors: <Color>[
                  Color(0xFFFFF4E4),
                  Color(0xEFFFF4E4),
                  Color(0x00FFF4E4)
                ], stops: <double>[
                  0,
                  0.33,
                  0.66
                ])))),
                Padding(
                    padding: EdgeInsets.fromLTRB(
                        18, 24, constraints.maxWidth * 0.52, 24),
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Row(children: <Widget>[
                            Icon(Icons.auto_awesome_rounded,
                                size: 14, color: AppColors.indigo),
                            SizedBox(width: 5),
                            Flexible(
                                child: Text('Deepa Sarkar',
                                    style: TextStyle(
                                        color: AppColors.indigo,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800))),
                          ]),
                          const SizedBox(height: 18),
                          Text(
                              bn
                                  ? 'আজ কোন পাতাটা বুঝিয়ে দেব?'
                                  : 'Which page shall we explore?',
                              style: const TextStyle(
                                  color: AppColors.indigoDeep,
                                  fontSize: 23,
                                  fontWeight: FontWeight.w800,
                                  height: 1.2,
                                  letterSpacing: -0.6)),
                          const SizedBox(height: 12),
                          Text(
                              bn
                                  ? 'তুমি প্রশ্ন করো, আমি সহজ করে বোঝাই।'
                                  : 'You ask. I’ll make it simple.',
                              style: const TextStyle(
                                  color: AppColors.inkSoft,
                                  height: 1.5,
                                  fontSize: 12)),
                        ])),
              ]),
            ));
  }
}

class _ImportCard extends StatelessWidget {
  const _ImportCard(
      {super.key,
      required this.art,
      required this.label,
      required this.detail,
      required this.color,
      required this.foreground,
      this.onTap});
  final String art;
  final String label;
  final String detail;
  final Color color;
  final Color foreground;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: onTap == null
            ? Theme.of(context).colorScheme.surfaceContainerHighest
            : color,
        borderRadius: BorderRadius.circular(23),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Opacity(
                        opacity: onTap == null ? 0.4 : 1,
                        child: ClayIcon(art, size: 52)),
                    const SizedBox(height: 16),
                    Text(label,
                        style: TextStyle(
                            color: onTap == null
                                ? Theme.of(context).disabledColor
                                : foreground,
                            fontWeight: FontWeight.w800,
                            fontSize: 15)),
                    const SizedBox(height: 6),
                    Text(detail,
                        style: TextStyle(
                            color: onTap == null
                                ? Theme.of(context).disabledColor
                                : foreground,
                            fontSize: 11,
                            height: 1.4)),
                  ])),
        ),
      );
}

class _ContinueLesson extends StatelessWidget {
  const _ContinueLesson({required this.record, required this.bn, this.onTap});
  final ScanRecord record;
  final bool bn;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey<String>('continue-lesson'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colors.outlineVariant)),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(children: <Widget>[
              Icon(Icons.bookmark_rounded, size: 16, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(
                      bn ? 'যেখান থেকে পড়ছিলে' : 'Pick up where you left off',
                      style: TextStyle(
                          color: colors.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 14),
            Row(children: <Widget>[
              Container(
                  width: 44,
                  height: 58,
                  decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(10)),
                  child: const ClayIcon('books', size: 40)),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                    Text(record.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(_pageLabel(record, bn),
                        style: TextStyle(
                            color: colors.onSurfaceVariant, fontSize: 12)),
                  ])),
            ]),
            const SizedBox(height: 14),
            SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                    onPressed: onTap,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(bn ? 'আবার পড়ো' : 'Continue learning'))),
          ]),
    );
  }
}
