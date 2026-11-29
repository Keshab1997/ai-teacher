import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_pdf_export_kit/smart_pdf_export_kit.dart';

import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/lesson_rich_text.dart';

/// A read-only local snapshot. No AI calls, metering or persistence here.
class LessonReadingScreen extends StatefulWidget {
  const LessonReadingScreen({
    super.key,
    required this.messages,
    required this.subject,
    this.topic = '',
    this.owner,
    this.onPdfExported,
  });

  final List<Map<String, String>> messages;
  final String subject;
  final String topic;
  final String? owner;
  final Future<void> Function(Uint8List bytes, String fileName)? onPdfExported;

  @override
  State<LessonReadingScreen> createState() => _LessonReadingScreenState();
}

class _LessonReadingScreenState extends State<LessonReadingScreen> {
  double _fontSize = 17;

  String _formatNotes(bool bn) {
    final buffer = StringBuffer()
      ..writeln('# ${widget.subject.isEmpty ? 'AI Teacher' : widget.subject}');
    if (widget.topic.trim().isNotEmpty) {
      buffer.writeln('## ${widget.topic.trim()}');
    }
    buffer.writeln();
    for (final message in widget.messages) {
      final text = (message['text'] ?? '').trim();
      if (text.isEmpty) continue;
      final speaker =
          message['role'] == 'user' ? (bn ? 'তুমি' : 'You') : 'Deepa Sarkar';
      buffer
        ..writeln('### $speaker')
        ..writeln(text)
        ..writeln();
    }
    return buffer.toString().trim();
  }

  List<List<String>> _chunkEntry(String speaker, String text) {
    final normalized = text.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return const <List<String>>[];
    final rows = <List<String>>[];
    var first = true;
    for (final paragraph in normalized.split(RegExp(r'\n{2,}'))) {
      final clean = paragraph.trim();
      if (clean.isEmpty) continue;
      for (var start = 0; start < clean.length; start += 420) {
        final end = (start + 420) < clean.length ? start + 420 : clean.length;
        rows.add(<String>[first ? speaker : '', clean.substring(start, end)]);
        first = false;
      }
    }
    return rows;
  }

  PdfLedgerReportSpec _pdfSpec() {
    final rows = <List<String>>[
      for (final message in widget.messages)
        ..._chunkEntry(
          message['role'] == 'user' ? 'Student' : 'Deepa Sarkar',
          message['text'] ?? '',
        ),
    ];
    if (rows.isEmpty) {
      rows.add(<String>[
        'Notes',
        widget.topic.isNotEmpty ? widget.topic : widget.subject,
      ]);
    }
    final title = widget.topic.trim().isNotEmpty
        ? widget.topic.trim()
        : (widget.subject.trim().isNotEmpty
            ? widget.subject.trim()
            : 'Lesson Notes');
    return PdfLedgerReportSpec(
      title: title,
      subtitle: widget.subject.trim().isNotEmpty ? widget.subject.trim() : null,
      appName: 'AI Teacher',
      generatedAtText: 'Offline reading snapshot',
      summaryMetrics: <PdfSummaryMetric>[
        if (widget.subject.trim().isNotEmpty)
          PdfSummaryMetric(label: 'Subject', value: widget.subject.trim()),
        PdfSummaryMetric(label: 'Entries', value: '${widget.messages.length}'),
      ],
      headers: const <String>['Section', 'Study Notes'],
      rows: rows,
    );
  }

  String _fileName() {
    final source = widget.topic.trim().isNotEmpty
        ? widget.topic.trim()
        : widget.subject.trim();
    final slug = source
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return '${slug.isEmpty ? 'lesson_reading' : slug}.pdf';
  }

  Future<void> _copyNotes(bool bn) async {
    final services = TeacherScope.of(context);
    if (services.supabase?.userId != widget.owner) return;
    await Clipboard.setData(ClipboardData(text: _formatNotes(bn)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(bn ? 'পড়ার নোট কপি হয়েছে।' : 'Reading notes copied.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final bn = services.isBangla;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: services.supabase ?? services.preferences,
      builder: (context, _) {
        final ownerMatches = services.supabase?.userId == widget.owner;
        return Scaffold(
          backgroundColor: dark ? colors.surface : const Color(0xFFECE3D4),
          appBar: AppBar(
            title: Text(bn ? 'পড়ার প্রিভিউ' : 'Reading preview'),
            actions: <Widget>[
              if (ownerMatches)
                IconButton(
                  key: const ValueKey('reading-copy-notes'),
                  tooltip: bn ? 'নোট কপি করো' : 'Copy reading notes',
                  onPressed: () => unawaited(_copyNotes(bn)),
                  icon: const Icon(Icons.copy_all_rounded),
                ),
            ],
          ),
          bottomNavigationBar: SafeArea(
              top: false,
              child: Material(
                color: colors.surface,
                child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    child: Row(children: [
                      const Icon(Icons.menu_book_rounded, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(
                              bn ? 'তোমার পাঠের বই' : 'Your lesson book',
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w700))),
                      IconButton(
                          key: const ValueKey('reading-smaller'),
                          tooltip: bn ? 'ছোট লেখা' : 'Smaller text',
                          onPressed: _fontSize <= 14
                              ? null
                              : () => setState(() => _fontSize--),
                          icon: const Icon(Icons.text_decrease_rounded)),
                      Text('${_fontSize.toInt()}',
                          style: const TextStyle(fontSize: 12)),
                      IconButton(
                          key: const ValueKey('reading-larger'),
                          tooltip: bn ? 'বড় লেখা' : 'Larger text',
                          onPressed: _fontSize >= 24
                              ? null
                              : () => setState(() => _fontSize++),
                          icon: const Icon(Icons.text_increase_rounded)),
                    ])),
              )),
          body: !ownerMatches
              ? Center(
                  child: Text(bn
                      ? 'অ্যাকাউন্ট বদলেছে। পাঠটি আবার খোলো।'
                      : 'Account changed. Please reopen the lesson.'))
              : SelectionArea(
                  child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 30),
                  itemCount: widget.messages.length + 1,
                  itemBuilder: (context, index) => Center(
                      child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: index == 0
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 22),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    Icon(Icons.auto_stories_rounded,
                                        color: colors.primary, size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                          bn
                                              ? 'দীপা ম্যাডামের সঙ্গে শেখা'
                                              : 'LEARN WITH DEEPA',
                                          style: TextStyle(
                                              fontSize: 10,
                                              letterSpacing: 1.1,
                                              fontWeight: FontWeight.w800,
                                              color: colors.primary)),
                                    ),
                                  ]),
                                  const SizedBox(height: 12),
                                  Text(widget.subject,
                                      style: const TextStyle(
                                          fontSize: 30,
                                          height: 1.2,
                                          fontWeight: FontWeight.w800)),
                                  if (widget.topic.isNotEmpty)
                                    Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Text(widget.topic,
                                            style: TextStyle(
                                                fontSize: 16,
                                                height: 1.4,
                                                color:
                                                    colors.onSurfaceVariant))),
                                  const SizedBox(height: 12),
                                  Text(
                                      bn
                                          ? 'শুধু পড়ার কপি · নতুন AI request বা automatic save নয়'
                                          : 'Read-only snapshot · No new AI request or automatic save',
                                      style: TextStyle(
                                          fontSize: 10,
                                          height: 1.5,
                                          color: colors.onSurfaceVariant)),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: <Widget>[
                                      FilledButtonTheme(
                                        data: FilledButtonThemeData(
                                          style: FilledButton.styleFrom(
                                            minimumSize: const Size(0, 40),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                            textStyle: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        child: PdfExportButton(
                                          key: const ValueKey<String>(
                                            'reading-export-pdf',
                                          ),
                                          fileName: _fileName(),
                                          buildPdfBytes: () => SmartPdfExporter
                                              .buildLedgerReport(
                                            _pdfSpec(),
                                          ),
                                          onExported: (Uint8List bytes,
                                              String fileName) async {
                                            final kb = (bytes.length / 1024)
                                                .toStringAsFixed(1);
                                            final summary =
                                                '${_formatNotes(bn)}\n\n[PDF: $fileName ($kb KB)]';
                                            await Clipboard.setData(
                                              ClipboardData(text: summary),
                                            );
                                            if (widget.onPdfExported != null) {
                                              await widget.onPdfExported!(
                                                bytes,
                                                fileName,
                                              );
                                            }
                                          },
                                          strings: bn
                                              ? const PdfStrings.bn()
                                              : const PdfStrings.en(),
                                        ),
                                      ),
                                    ],
                                  ),
                                ]))
                        : _paper(context, widget.messages[index - 1], index, bn,
                            dark),
                  )),
                )),
        );
      },
    );
  }

  Widget _paper(BuildContext context, Map<String, String> message, int index,
      bool bn, bool dark) {
    final user = message['role'] == 'user';
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
      decoration: BoxDecoration(
          color: dark ? colors.surfaceContainer : AppColors.paper,
          borderRadius: BorderRadius.circular(4),
          border: Border(
              left: BorderSide(
                  width: 3,
                  color: user
                      ? AppColors.plum.withValues(alpha: .5)
                      : AppColors.marigold)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: .05),
                blurRadius: 12,
                offset: const Offset(0, 4))
          ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Text(
                  user
                      ? (bn ? 'তোমার প্রশ্ন' : 'YOUR QUESTION')
                      : (bn ? 'বোঝা যাক' : 'LET’S UNDERSTAND'),
                  style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w800,
                      color: colors.primary))),
          Text(index.toString().padLeft(2, '0'),
              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant))
        ]),
        const SizedBox(height: 14),
        LessonRichText(message['text'] ?? '',
            style: TextStyle(
                fontSize: _fontSize, height: 1.8, color: colors.onSurface)),
        const SizedBox(height: 18),
        Divider(color: colors.outlineVariant.withValues(alpha: .6)),
        Text(
            user
                ? (bn
                    ? 'ভালো প্রশ্ন থেকেই শেখা শুরু'
                    : 'Every discovery begins with a question')
                : 'DEEPA · AI TEACHER',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 9,
                letterSpacing: .8,
                color: colors.onSurfaceVariant)),
      ]),
    );
  }
}
