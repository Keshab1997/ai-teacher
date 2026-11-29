import 'dart:async';

import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';

import '../models/scan_record.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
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
                const SizedBox(height: 28),
                Text(
                    config.homeTitle.isNotEmpty
                        ? config.homeTitle
                        : (bn
                            ? 'তোমার বই।\nতোমার গতিতে শেখা।'
                            : 'Your books.\nYour pace of learning.'),
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        height: 1.18)),
                const SizedBox(height: 10),
                Text(
                    config.homeTagline.isNotEmpty
                        ? config.homeTagline
                        : (bn
                            ? 'বইয়ের পাতা বা PDF দাও। শিক্ষক সহজ করে বোঝাবেন, আর তুমি প্রশ্ন করবে।'
                            : 'Bring a book page or PDF. Your teacher explains it simply, and you ask the questions.'),
                    style:
                        TextStyle(color: colors.onSurfaceVariant, height: 1.6)),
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
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: <Color>[AppColors.indigoDeep, AppColors.indigo],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight),
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const Align(
                          alignment: Alignment.centerLeft,
                          child: Icon(Icons.upload_file_rounded,
                              color: AppColors.marigold, size: 36)),
                      const SizedBox(height: 18),
                      Text(bn ? 'আজ কী পড়বে?' : 'What are we reading today?',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Text(
                          bn
                              ? 'PDF আপলোড করো, পাতা বেছে নাও, শেখা শুরু করো।'
                              : 'Upload a PDF, choose a page, and start learning.',
                          style: const TextStyle(
                              color: Color(0xFFDFE2FF), height: 1.5)),
                      const SizedBox(height: 22),
                      FilledButton.icon(
                        key: const ValueKey<String>('home-upload-pdf'),
                        style: FilledButton.styleFrom(
                            backgroundColor: AppColors.marigold,
                            foregroundColor: AppColors.ink,
                            padding: const EdgeInsets.symmetric(vertical: 16)),
                        onPressed: aiOn
                            ? () => _open(context, const PdfReaderScreen())
                            : null,
                        icon: const Icon(Icons.add_rounded),
                        label: Text(bn ? 'PDF আপলোড করো' : 'Upload PDF'),
                      ),
                    ],
                  ),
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
