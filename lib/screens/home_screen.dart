import 'dart:async';

import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';

import '../models/scan_record.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/madam_art.dart';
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

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        services.preferences,
        services.remoteConfig,
        services.scans,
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
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(Icons.auto_stories_rounded,
                          color: colors.onPrimaryContainer),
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
                            ? 'তোমার বই নিয়ে এসো, বাকিটা ম্যাডাম বোঝাবেন।'
                            : 'Bring your books. Let Madam make it simple.'),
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
                const SizedBox(height: 18),
                FilledButton.icon(
                  key: const ValueKey<String>('home-upload-pdf'),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.indigo,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 19),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20))),
                  onPressed: aiOn
                      ? () => _open(context, const PdfReaderScreen())
                      : null,
                  icon: const Icon(Icons.upload_file_rounded, size: 26),
                  label: Text(bn ? 'PDF আপলোড করো' : 'Upload PDF',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 16)),
                ),
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    enabled: aiOn,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    leading: Icon(Icons.document_scanner_outlined,
                        color: colors.primary),
                    title: Text(
                        bn ? 'কাগজের বই থেকে পড়ো' : 'Reading a paper book?',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(bn
                        ? 'পাতার ছবি তুলে শিক্ষককে দাও'
                        : 'Scan a page for your teacher'),
                    trailing: const Icon(Icons.arrow_forward_rounded),
                    onTap:
                        aiOn ? () => _open(context, const ScanScreen()) : null,
                  ),
                ),
                const SizedBox(height: 26),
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
                    title:
                        bn ? 'বুঝে বুঝে শেখো' : 'Understand, not just memorise',
                    detail: bn
                        ? 'পাতা বেছে নাও, শিক্ষক সহজ করে বোঝাবেন।'
                        : 'Choose a page for a simple explanation.'),
                _StudyStep(
                    number: '03',
                    icon: Icons.chat_bubble_outline_rounded,
                    title:
                        bn ? 'মন খুলে প্রশ্ন করো' : 'Ask until it makes sense',
                    detail: bn
                        ? 'সেই পাতার বিষয়ে লিখে বা বলে প্রশ্ন করো।'
                        : 'Type or speak your questions about that page.'),
                const SizedBox(height: 18),
                Row(children: <Widget>[
                  Expanded(
                      child: Text(
                          bn ? 'আবার পড়তে চাও?' : 'Back to your learning',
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
                          leading: Icon(
                              record.source == 'pdf'
                                  ? Icons.picture_as_pdf_outlined
                                  : Icons.menu_book_outlined,
                              color: colors.primary),
                          title: Text(record.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(bn
                              ? 'আবার বোঝো ও প্রশ্ন করো'
                              : 'Revisit and ask questions'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: aiOn
                              ? () => _open(
                                  context,
                                  ExplainScreen(
                                      subject: record.subject,
                                      pageText: record.extractedText,
                                      pageNumber: record.pageNumber,
                                      title: record.title))
                              : null,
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

/// Keeps the original illustrated teacher identity at the heart of the home.
class _IllustratedLesson extends StatelessWidget {
  const _IllustratedLesson({required this.bn});
  final bool bn;

  @override
  Widget build(BuildContext context) {
    // Grow the hero with accessibility text instead of clipping its copy.
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return Container(
      height: 280 * scale,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
            colors: <Color>[Color(0xFFFFF1D6), Color(0xFFF0EDFF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight),
      ),
      child: Stack(children: <Widget>[
        Positioned(
            right: -48,
            top: 12,
            child: Container(
                width: 215,
                height: 215,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.marigold.withValues(alpha: 0.20)))),
        const Positioned(
            right: -22,
            bottom: -5,
            top: 16,
            child: MadamImage(pose: MadamPose.hero, fit: BoxFit.contain)),
        Positioned(
            left: 20,
            top: 24,
            right: 156,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(Icons.auto_awesome_rounded,
                      color: AppColors.indigo, size: 24),
                  const SizedBox(height: 14),
                  Text(
                      bn
                          ? 'পড়ো, বোঝো,\nপ্রশ্ন করো।'
                          : 'Read.\nUnderstand.\nAsk away.',
                      style: const TextStyle(
                          color: AppColors.indigoDeep,
                          fontSize: 25,
                          height: 1.15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.7)),
                  const SizedBox(height: 12),
                  Text(
                      bn
                          ? 'প্রতি পাতায় পাশে\nতোমার AI ম্যাডাম'
                          : 'Your AI Madam,\nwith you on every page.',
                      style: const TextStyle(
                          color: AppColors.inkSoft, fontSize: 12, height: 1.5)),
                ])),
        Positioned(
            left: 18,
            bottom: 18,
            child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                    color: AppColors.indigo,
                    borderRadius: BorderRadius.circular(30)),
                child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                  const Icon(Icons.school_rounded,
                      color: Colors.white, size: 16),
                  const SizedBox(width: 7),
                  Text(bn ? 'AI ম্যাডাম' : 'AI Madam',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700)),
                ]))),
      ]),
    );
  }
}
