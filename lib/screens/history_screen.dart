import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_pdf_export_kit/smart_pdf_export_kit.dart';
import 'package:smart_search_filter_kit/smart_search_filter_kit.dart';

import '../models/scan_record.dart';
import '../services/teacher_services.dart';
import '../widgets/clay_icon.dart';
import '../widgets/lesson_rich_text.dart';

/// Only lessons explicitly saved from chat appear here.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _query = '';
  String? _subject;
  bool _newestFirst = true;

  Future<void> _delete(ScanRecord record) async {
    final services = TeacherScope.of(context);
    final bn = services.isBangla;
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text(bn ? 'সেভ করা পাঠ মুছবে?' : 'Delete saved lesson?'),
              content: Text(record.title),
              actions: <Widget>[
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(bn ? 'না' : 'Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(bn ? 'মুছে দাও' : 'Delete')),
              ],
            ));
    if (yes != true) return;
    try {
      await services.scans.remove(record.id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(bn
                ? 'মোছা হয়নি। সংযোগ দেখে আবার চেষ্টা করো।'
                : 'Could not delete. Check your connection and retry.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final store = services.scans;
    final bn = services.isBangla;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(bn ? 'সেভ করা পড়াশোনা' : 'Saved lessons')),
      body: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final subjects = store.records
                .map((r) => r.subject)
                .where((s) => s.isNotEmpty)
                .toSet()
                .toList()
              ..sort();
            final selected = subjects.contains(_subject) ? _subject : null;
            final subjectFiltered = store.records
                .where((r) => selected == null || r.subject == selected)
                .toList()
              ..sort((a, b) => _newestFirst
                  ? b.createdAt.compareTo(a.createdAt)
                  : a.createdAt.compareTo(b.createdAt));
            final records = SmartQueryMatcher.filterAndRank<ScanRecord>(
              items: subjectFiltered,
              query: _query,
              fieldsOf: (ScanRecord r) => <String>[
                r.title,
                r.subject,
                r.pageNumber?.toString() ?? '',
                r.extractedText,
                r.explanation,
                ...r.messages.map((m) => m['text'] ?? ''),
              ],
            );
            final hasQuery = _query.trim().isNotEmpty;
            return Column(children: <Widget>[
              Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                            bn
                                ? 'তুমি যেগুলো সেভ করেছ, শুধু সেগুলোই এখানে।'
                                : 'Only the lessons you choose to save live here.',
                            style: TextStyle(
                                color: colors.onSurfaceVariant, height: 1.5)),
                        const SizedBox(height: 14),
                        TextField(
                            key: const ValueKey<String>('saved-lesson-search'),
                            onChanged: (value) =>
                                setState(() => _query = value),
                            decoration: InputDecoration(
                                prefixIcon: const Icon(Icons.search_rounded),
                                hintText: bn
                                    ? 'বই, পাঠ, পাতা বা প্রশ্ন খোঁজো…'
                                    : 'Search books, lessons, pages or questions…',
                                filled: true,
                                fillColor: colors.surface,
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(18),
                                    borderSide: BorderSide.none))),
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(children: <Widget>[
                              ActionChip(
                                key:
                                    const ValueKey<String>('saved-lesson-sort'),
                                avatar: Icon(
                                  _newestFirst
                                      ? Icons.arrow_downward_rounded
                                      : Icons.arrow_upward_rounded,
                                  size: 16,
                                ),
                                label: Text(_newestFirst
                                    ? (bn ? 'নতুন আগে' : 'Newest')
                                    : (bn ? 'পুরোনো আগে' : 'Oldest')),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => setState(
                                    () => _newestFirst = !_newestFirst),
                              ),
                              const SizedBox(width: 8),
                              ChoiceChip(
                                  label: Text(bn ? 'সব বিষয়' : 'All subjects'),
                                  selected: selected == null,
                                  onSelected: (_) =>
                                      setState(() => _subject = null)),
                              ...subjects.map((subject) => Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: ChoiceChip(
                                      label: Text(subject),
                                      selected: selected == subject,
                                      onSelected: (_) =>
                                          setState(() => _subject = subject)))),
                            ])),
                      ])),
              if (store.busy) const LinearProgressIndicator(),
              if (store.hasPending)
                Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(bn
                        ? 'ফোনে সেভ হয়েছে · Cloud sync বাকি'
                        : 'Saved on device · Cloud sync pending')),
              if (store.error != null)
                ListTile(
                    title: Text(bn
                        ? 'Cloud sync হয়নি। আবার চেষ্টা করো।'
                        : 'Cloud sync failed. Please retry.'),
                    trailing: IconButton(
                        tooltip: bn ? 'আবার চেষ্টা' : 'Retry',
                        onPressed: () => unawaited(store.refresh()),
                        icon: const Icon(Icons.refresh))),
              Expanded(
                child: RefreshIndicator(
                    onRefresh: store.refresh,
                    child: records.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(32),
                            children: <Widget>[
                                const SizedBox(height: 32),
                                const Center(
                                    child: ClayIcon('books', size: 80)),
                                const SizedBox(height: 18),
                                Text(
                                    hasQuery || selected != null
                                        ? (bn
                                            ? 'মেলানো পাঠ পাওয়া যায়নি।'
                                            : 'No matching lessons.')
                                        : (bn
                                            ? 'প্রথম পাঠটি সেভ করো'
                                            : 'Your saved learning starts here'),
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(
                                            fontWeight: FontWeight.w800)),
                                const SizedBox(height: 8),
                                Text(
                                    bn
                                        ? 'AI chat-এ “পাঠ সেভ করো” চাপলে ব্যাখ্যা ও প্রশ্নোত্তর এখানে থাকবে।'
                                        : 'Tap “Save lesson” in AI chat to keep the explanation and conversation here.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        color: colors.onSurfaceVariant,
                                        height: 1.5)),
                              ])
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                            itemCount: records.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final record = records[index];
                              return Card(
                                  child: ListTile(
                                contentPadding:
                                    const EdgeInsets.fromLTRB(14, 8, 6, 8),
                                leading: ClayIcon(
                                    record.source == 'pdf' ? 'pdf' : 'books',
                                    size: 44),
                                title: Text(record.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14)),
                                subtitle: Text(lessonMetadata(record, bn),
                                    style: const TextStyle(
                                        fontSize: 11, height: 1.6)),
                                onTap: () => unawaited(Navigator.of(context)
                                    .push<void>(MaterialPageRoute<void>(
                                        builder: (_) => SavedLessonScreen(
                                            record: record)))),
                                trailing: IconButton(
                                    tooltip: bn ? 'পাঠ মুছবে' : 'Delete lesson',
                                    onPressed: () => unawaited(_delete(record)),
                                    icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 21)),
                              ));
                            },
                          )),
              ),
            ]);
          }),
    );
  }
}

String lessonMetadata(ScanRecord record, bool bn) {
  final date = record.createdAt;
  return <String>[
    if (record.subject.isNotEmpty) record.subject,
    if (record.pageNumber != null)
      '${bn ? 'পাতা' : 'Page'} ${record.pageNumber}',
    '${date.day}/${date.month}/${date.year}',
  ].join(' · ');
}

/// Formats a saved lesson snapshot as clean plain-text/Markdown study notes.
String formatSavedLessonNotes(ScanRecord record, {required bool bangla}) {
  final buffer = StringBuffer()..writeln('# ${record.title}');
  final meta = lessonMetadata(record, bangla);
  if (meta.isNotEmpty) {
    buffer.writeln(meta);
  }
  buffer.writeln();
  if (record.extractedText.trim().isNotEmpty) {
    buffer
      ..writeln('## ${bangla ? 'মূল পাতার লেখা' : 'Original page text'}')
      ..writeln(record.extractedText.trim())
      ..writeln();
  }
  if (record.messages.isEmpty) {
    if (record.explanation.trim().isNotEmpty) {
      buffer
        ..writeln('## Deepa Sarkar')
        ..writeln(record.explanation.trim());
    }
  } else {
    for (final message in record.messages) {
      final text = (message['text'] ?? '').trim();
      if (text.isEmpty) continue;
      final speaker = message['role'] == 'user'
          ? (bangla ? 'তুমি' : 'You')
          : 'Deepa Sarkar';
      buffer
        ..writeln('### $speaker')
        ..writeln(text)
        ..writeln();
    }
  }
  return buffer.toString().trim();
}

List<List<String>> _chunkPdfEntry(String speaker, String text) {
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

PdfLedgerReportSpec _savedLessonPdfSpec(ScanRecord record) {
  final date = record.createdAt;
  final dateText = '${date.day}/${date.month}/${date.year}';
  final rows = <List<String>>[
    if (record.extractedText.trim().isNotEmpty)
      ..._chunkPdfEntry('Page text', record.extractedText),
    if (record.messages.isEmpty)
      ..._chunkPdfEntry('Deepa Sarkar', record.explanation)
    else
      for (final message in record.messages)
        ..._chunkPdfEntry(
          message['role'] == 'user' ? 'Student' : 'Deepa Sarkar',
          message['text'] ?? '',
        ),
  ];
  if (rows.isEmpty) {
    rows.add(<String>['Notes', record.title]);
  }
  return PdfLedgerReportSpec(
    title: record.title.isEmpty ? 'Saved Lesson' : record.title,
    subtitle: lessonMetadata(record, false),
    appName: 'AI Teacher',
    generatedAtText: 'Saved study sheet · $dateText',
    summaryMetrics: <PdfSummaryMetric>[
      if (record.subject.isNotEmpty)
        PdfSummaryMetric(label: 'Subject', value: record.subject),
      if (record.pageNumber != null)
        PdfSummaryMetric(label: 'Page', value: '${record.pageNumber}'),
      PdfSummaryMetric(
        label: 'Entries',
        value: '${record.messages.isEmpty ? 1 : record.messages.length}',
      ),
    ],
    headers: const <String>['Section', 'Study Notes'],
    rows: rows,
  );
}

String _safePdfFileName(String raw) {
  final slug = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return '${slug.isEmpty ? 'study_notes' : slug}.pdf';
}

/// A read-only snapshot. Opening or exporting never calls AI or saves a copy.
class SavedLessonScreen extends StatelessWidget {
  const SavedLessonScreen({
    super.key,
    required this.record,
    this.onPdfExported,
  });

  final ScanRecord record;
  final Future<void> Function(Uint8List bytes, String fileName)? onPdfExported;

  Future<void> _copyNotes(BuildContext context, bool bn) async {
    final notes = formatSavedLessonNotes(record, bangla: bn);
    await Clipboard.setData(ClipboardData(text: notes));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(bn ? 'পড়ার নোট কপি হয়েছে।' : 'Study notes copied.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return ListenableBuilder(
        listenable: services.scans,
        builder: (context, _) {
          // Do not retain a previous account's content on an open detail route.
          final available =
              services.scans.records.any((r) => r.id == record.id);
          final bn = services.isBangla;
          final colors = Theme.of(context).colorScheme;
          return Scaffold(
            appBar: AppBar(
              title: Text(bn ? 'সেভ করা পাঠ' : 'Saved lesson'),
              actions: <Widget>[
                if (available)
                  IconButton(
                    key: const ValueKey<String>('saved-lesson-copy-notes'),
                    tooltip: bn ? 'নোট কপি করো' : 'Copy study notes',
                    onPressed: () => unawaited(_copyNotes(context, bn)),
                    icon: const Icon(Icons.copy_all_rounded),
                  ),
              ],
            ),
            body: !available
                ? Center(
                    child: Text(bn
                        ? 'এই পাঠ আর পাওয়া যাচ্ছে না।'
                        : 'This lesson is no longer available.'))
                : ListView(
                    padding: const EdgeInsets.all(20),
                    children: <Widget>[
                        Text(record.title,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        Text(lessonMetadata(record, bn),
                            style: TextStyle(color: colors.onSurfaceVariant)),
                        const SizedBox(height: 10),
                        Text(
                            bn
                                ? 'তোমার সেভ করা কপি · এখানে খুললে বা PDF তৈরি করলে নতুন AI request হয় না।'
                                : 'Your saved snapshot · Opening or exporting does not make a new AI request.',
                            style: TextStyle(
                                color: colors.onSurfaceVariant, fontSize: 11)),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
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
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              child: PdfExportButton(
                                key: const ValueKey<String>(
                                  'saved-lesson-export-pdf',
                                ),
                                fileName: _safePdfFileName(record.title),
                                buildPdfBytes: () =>
                                    SmartPdfExporter.buildLedgerReport(
                                  _savedLessonPdfSpec(record),
                                ),
                                onExported:
                                    (Uint8List bytes, String fileName) async {
                                  final kb =
                                      (bytes.length / 1024).toStringAsFixed(1);
                                  final summary =
                                      '${formatSavedLessonNotes(record, bangla: bn)}\n\n[PDF: $fileName ($kb KB)]';
                                  await Clipboard.setData(
                                    ClipboardData(text: summary),
                                  );
                                  if (onPdfExported != null) {
                                    await onPdfExported!(bytes, fileName);
                                  }
                                },
                                strings: bn
                                    ? const PdfStrings.bn()
                                    : const PdfStrings.en(),
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  unawaited(_copyNotes(context, bn)),
                              icon: const Icon(Icons.copy_rounded, size: 17),
                              label: Text(bn ? 'নোট কপি' : 'Copy notes'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        if (record.extractedText.isNotEmpty)
                          ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              title: Text(
                                  bn ? 'মূল পাতার লেখা' : 'Original page text'),
                              children: <Widget>[
                                Padding(
                                    padding: const EdgeInsets.only(bottom: 16),
                                    child: SelectableText(record.extractedText))
                              ]),
                        if (record.messages.isEmpty)
                          LessonRichText(record.explanation,
                              style: const TextStyle(height: 1.6))
                        else
                          ...record.messages.map((message) {
                            final student = message['role'] == 'user';
                            return Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                    color: student
                                        ? colors.primaryContainer
                                        : colors.surface,
                                    borderRadius: BorderRadius.circular(20)),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                          student
                                              ? (bn ? 'তুমি' : 'You')
                                              : 'Deepa Sarkar',
                                          style: TextStyle(
                                              color: student
                                                  ? colors.onPrimaryContainer
                                                  : colors.primary,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800)),
                                      const SizedBox(height: 8),
                                      LessonRichText(message['text'] ?? '',
                                          style: TextStyle(
                                              height: 1.6,
                                              color: student
                                                  ? colors.onPrimaryContainer
                                                  : colors.onSurface)),
                                    ]));
                          }),
                      ]),
          );
        });
  }
}
