import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_pdf_export_kit/smart_pdf_export_kit.dart';
import 'package:smart_search_filter_kit/smart_search_filter_kit.dart';
import 'package:smart_state_views_kit/smart_state_views_kit.dart';

import '../models/scan_record.dart';
import '../services/study_shelf_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../utils/chat_ux_helpers.dart';
import '../utils/pdf_font_helper.dart';
import '../widgets/clay_icon.dart';
import '../widgets/lesson_rich_text.dart';
import '../widgets/study_surfaces.dart';
import 'lesson_reading_screen.dart';

/// Only lessons explicitly saved from chat appear here.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _subject;
  bool _newestFirst = true;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _subject = null;
    });
  }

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

  void _openReadingPreview(ScanRecord record, TeacherServices services) {
    final messages = record.messages.isNotEmpty
        ? record.messages
        : <Map<String, String>>[
            if (record.explanation.trim().isNotEmpty)
              <String, String>{'role': 'assistant', 'text': record.explanation},
          ];
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => LessonReadingScreen(
            messages: messages,
            subject: record.subject.isNotEmpty ? record.subject : record.title,
            topic: record.title,
            owner: services.supabase?.userId,
          ),
        ),
      ),
    );
  }

  bool _isRecordStudied(ScanRecord record, StudyShelfService shelf) {
    if (record.id.isNotEmpty) return true;
    for (final scan in shelf.scanImages) {
      if (scan.studied && scan.linkedRecordId == record.id) return true;
    }
    if (record.pageNumber != null) {
      for (final book in shelf.books) {
        if (book.isPageStudied(record.pageNumber!)) return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final store = services.scans;
    final shelf = services.shelf;
    final bn = services.isBangla;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: Text(bn ? 'সেভ করা পড়াশোনা' : 'Saved lessons')),
      body: StudyPageBackground(
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[store, shelf]),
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
            final hasActiveFilters = hasQuery || selected != null;

            return RefreshIndicator(
              onRefresh: store.refresh,
              child: ListView(
                cacheExtent: 600,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: <Widget>[
                  StudyHeroBanner(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    badge: bn ? 'ব্যক্তিগত পাঠাগার' : 'SAVED LIBRARY',
                    badgeIcon: Icons.bookmarks_rounded,
                    title: bn ? 'তোমার সেভ করা খাতা' : 'Your saved study shelf',
                    trailing: const ClayIcon('books', size: 46),
                    bottom: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        StudyStatPill(
                          label: bn ? 'সেভ পাঠ' : 'Lessons',
                          value: '${store.records.length}',
                          icon: Icons.auto_stories_rounded,
                          color: AppColors.indigo,
                        ),
                        StudyStatPill(
                          label: bn ? 'বিষয়' : 'Subjects',
                          value: '${subjects.length}',
                          icon: Icons.category_rounded,
                          color: AppColors.marigoldDeep,
                        ),
                        _HistorySyncPill(
                          key: const ValueKey<String>('history-sync-pill'),
                          pending: store.hasPending,
                          bn: bn,
                          onDarkBanner: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  StudySurfaceCard(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                    borderRadius: 18,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        TextField(
                          key: const ValueKey<String>('saved-lesson-search'),
                          controller: _searchController,
                          onChanged: (value) => setState(() => _query = value),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: hasQuery
                                ? IconButton(
                                    tooltip: bn ? 'মুছো' : 'Clear',
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _query = '');
                                    },
                                    icon: const Icon(Icons.close_rounded),
                                  )
                                : null,
                            hintText: bn
                                ? 'বই, পাঠ, পাতা বা প্রশ্ন খোঁজো…'
                                : 'Search books, lessons, pages or questions…',
                          ),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: <Widget>[
                            ActionChip(
                              key: const ValueKey<String>('saved-lesson-sort'),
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
                              onPressed: () =>
                                  setState(() => _newestFirst = !_newestFirst),
                            ),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: Text(bn ? 'সব বিষয়' : 'All subjects'),
                              selected: selected == null,
                              onSelected: (_) =>
                                  setState(() => _subject = null),
                            ),
                            ...subjects.map((subject) => Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: ChoiceChip(
                                    label: Text(subject),
                                    selected: selected == subject,
                                    onSelected: (_) =>
                                        setState(() => _subject = subject),
                                  ),
                                )),
                          ]),
                        ),
                      ],
                    ),
                  ),
                  if (store.busy) ...<Widget>[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(),
                  ],
                  if (store.hasPending)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.cloud_upload_outlined,
                            size: 16,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              bn
                                  ? 'ফোনে সেভ হয়েছে · Cloud sync বাকি'
                                  : 'Saved on device · Cloud sync pending',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (store.error != null) ...<Widget>[
                    const SizedBox(height: 10),
                    StudySurfaceCard(
                      accentColor: colors.error,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              bn
                                  ? 'Cloud sync হয়নি। আবার চেষ্টা করো।'
                                  : 'Cloud sync failed. Please retry.',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          IconButton(
                            tooltip: bn ? 'আবার চেষ্টা' : 'Retry',
                            onPressed: () => unawaited(store.refresh()),
                            icon: const Icon(Icons.refresh_rounded),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (records.isEmpty)
                    hasActiveFilters
                        ? StudySurfaceCard(
                            padding: const EdgeInsets.all(8),
                            child: SmartEmptyStateView.noSearchResults(
                              onClearFilters: _clearFilters,
                              strings: StateViewStrings.of(isBangla: bn),
                              title: bn
                                  ? 'মেলানো পাঠ পাওয়া যায়নি।'
                                  : 'No matching lessons.',
                              subtitle: bn
                                  ? 'অন্য শব্দ বা পাতা নম্বর দিয়ে খোঁজো, অথবা ফিল্টার মুছে দাও।'
                                  : 'Try another keyword or page number, or clear the active filters.',
                            ),
                          )
                        : StudySurfaceCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 28,
                            ),
                            child: Column(
                              children: <Widget>[
                                const ClayIcon('books', size: 72),
                                const SizedBox(height: 16),
                                Text(
                                  bn
                                      ? 'প্রথম পাঠটি সেভ করো'
                                      : 'Your saved learning starts here',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  bn
                                      ? 'AI chat-এ “পাঠ সেভ করো” চাপলে ব্যাখ্যা ও প্রশ্নোত্তর এখানে থাকবে।'
                                      : 'Tap “Save lesson” in AI chat to keep the explanation and conversation here.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          )
                  else
                    for (final record in records) ...<Widget>[
                      _SavedLessonCard(
                        record: record,
                        studied: _isRecordStudied(record, shelf),
                        bn: bn,
                        isDark: isDark,
                        onOpen: () => unawaited(
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => SavedLessonScreen(record: record),
                            ),
                          ),
                        ),
                        onRead: () => _openReadingPreview(record, services),
                        onDelete: () => unawaited(_delete(record)),
                      ),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HistorySyncPill extends StatelessWidget {
  const _HistorySyncPill({
    super.key,
    required this.pending,
    required this.bn,
    this.onDarkBanner = false,
  });

  final bool pending;
  final bool bn;
  final bool onDarkBanner;

  @override
  Widget build(BuildContext context) {
    final Color accent = pending ? AppColors.marigold : AppColors.mint;
    final IconData icon =
        pending ? Icons.cloud_upload_outlined : Icons.cloud_done_rounded;
    final String label = pending
        ? (bn ? 'অফলাইন কিউতে অপেক্ষমাণ' : 'Queued offline')
        : (bn ? 'ক্লাউড সিঙ্কড' : 'All synced');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: onDarkBanner
            ? accent.withValues(alpha: 0.24)
            : accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: accent.withValues(alpha: onDarkBanner ? 0.6 : 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            icon,
            size: 14,
            color: onDarkBanner ? Colors.white : accent,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: onDarkBanner ? Colors.white : accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SavedLessonCard extends StatelessWidget {
  const _SavedLessonCard({
    required this.record,
    required this.studied,
    required this.bn,
    required this.isDark,
    required this.onOpen,
    required this.onRead,
    required this.onDelete,
  });

  final ScanRecord record;
  final bool studied;
  final bool bn;
  final bool isDark;
  final VoidCallback onOpen;
  final VoidCallback onRead;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = StudySubjectStyle.of(record.subject, isDark: isDark);
    final date = record.createdAt;
    final dateText = '${date.day}/${date.month}/${date.year}';
    final turnCount = record.messages.isEmpty ? 1 : record.messages.length;
    final subjectPillLabel = '${record.subject} · $dateText';

    return StudySurfaceCard(
      accentColor: style.accent,
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          StudyIconBadge(
            icon: record.source == 'pdf'
                ? Icons.picture_as_pdf_rounded
                : style.icon,
            color: style.accent,
            size: 38,
            iconSize: 19,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  record.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (studied)
                      Container(
                        key: ValueKey<String>('lesson-studied-${record.id}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.mint.withValues(
                            alpha: isDark ? 0.24 : 0.14,
                          ),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AppColors.mint.withValues(
                              alpha: isDark ? 0.45 : 0.35,
                            ),
                          ),
                        ),
                        child: Text(
                          bn ? 'পড়া হয়েছে ✓' : 'Studied ✓',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.mint,
                          ),
                        ),
                      ),
                    if (record.pageNumber != null)
                      _StudioMetaPill(
                        icon: Icons.auto_stories_outlined,
                        text: bn
                            ? 'পাতা ${record.pageNumber}'
                            : 'Page ${record.pageNumber}',
                      ),
                    if (record.subject.isNotEmpty)
                      SubjectAccentBadge(
                        subject: subjectPillLabel,
                        compact: true,
                      )
                    else
                      _StudioMetaPill(
                        icon: Icons.calendar_today_rounded,
                        text: dateText,
                      ),
                    _StudioMetaPill(
                      icon: Icons.chat_bubble_outline_rounded,
                      text: bn
                          ? '$turnCount নোট'
                          : '$turnCount ${turnCount == 1 ? 'note' : 'turns'}',
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: bn ? 'পড়ার প্রিভিউ' : 'Reading preview',
            visualDensity: VisualDensity.compact,
            onPressed: onRead,
            icon: Icon(
              Icons.menu_book_rounded,
              size: 19,
              color: style.accent,
            ),
          ),
          IconButton(
            tooltip: bn ? 'পাঠ মুছবে' : 'Delete lesson',
            visualDensity: VisualDensity.compact,
            onPressed: onDelete,
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 19,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _StudioMetaPill extends StatelessWidget {
  const _StudioMetaPill({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 11.5, color: colors.onSurfaceVariant),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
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
  final normalized = cleanLessonTextForPdf(text);
  if (normalized.isEmpty) return const <List<String>>[];
  final rows = <List<String>>[];
  var first = true;
  for (final paragraph in normalized.split(RegExp(r'\n{2,}'))) {
    final clean = paragraph.trim();
    if (clean.isEmpty) continue;
    for (final chunk in ChatUxHelpers.chunkGraphemes(clean, 420)) {
      rows.add(<String>[first ? speaker : '', chunk]);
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
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final style = StudySubjectStyle.of(record.subject, isDark: isDark);
          final date = record.createdAt;
          final turnCount =
              record.messages.isEmpty ? 1 : record.messages.length;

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
            body: StudyPageBackground(
              child: !available
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: StudySurfaceCard(
                          child: Text(
                            bn
                                ? 'এই পাঠ আর পাওয়া যাচ্ছে না।'
                                : 'This lesson is no longer available.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                      children: <Widget>[
                        StudySurfaceCard(
                          accentColor: style.accent,
                          padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: <Widget>[
                                  if (record.subject.isNotEmpty)
                                    SubjectAccentBadge(subject: record.subject),
                                  _StudioMetaPill(
                                    icon: Icons.calendar_today_rounded,
                                    text: <String>[
                                      if (record.pageNumber != null)
                                        '${bn ? 'পাতা' : 'Page'} ${record.pageNumber}',
                                      '${date.day}/${date.month}/${date.year}',
                                    ].join(' · '),
                                  ),
                                  _StudioMetaPill(
                                    icon: Icons.chat_bubble_outline_rounded,
                                    text: bn
                                        ? '$turnCount নোট'
                                        : '$turnCount ${turnCount == 1 ? 'note' : 'turns'}',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                record.title,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w900),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                bn
                                    ? 'তোমার সেভ করা কপি · এখানে খুললে বা PDF তৈরি করলে নতুন AI request হয় না।'
                                    : 'Your saved snapshot · Opening or exporting does not make a new AI request.',
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                  fontSize: 12,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: <Widget>[
                                  FilledButtonTheme(
                                    data: FilledButtonThemeData(
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(0, 42),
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
                                        'saved-lesson-export-pdf',
                                      ),
                                      fileName: _safePdfFileName(record.title),
                                      buildPdfBytes: () async {
                                        final fontPack =
                                            await loadTeacherPdfFontPack();
                                        return SmartPdfExporter
                                            .buildLedgerReport(
                                          _savedLessonPdfSpec(record),
                                          fontPack: fontPack,
                                        );
                                      },
                                      onExported: (
                                        Uint8List bytes,
                                        String fileName,
                                      ) async {
                                        final kb = (bytes.length / 1024)
                                            .toStringAsFixed(1);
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
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 42),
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
                                    onPressed: () =>
                                        unawaited(_copyNotes(context, bn)),
                                    icon: const Icon(
                                      Icons.copy_rounded,
                                      size: 17,
                                    ),
                                    label: Text(bn ? 'নোট কপি' : 'Copy notes'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (record.extractedText.isNotEmpty) ...<Widget>[
                          StudySurfaceCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            child: ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              shape: const Border(),
                              collapsedShape: const Border(),
                              leading: StudyIconBadge(
                                icon: Icons.article_outlined,
                                color: style.accent,
                                size: 34,
                                iconSize: 17,
                              ),
                              title: Text(
                                bn ? 'মূল পাতার লেখা' : 'Original page text',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                              children: <Widget>[
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 14),
                                  child: SelectableText(record.extractedText),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (record.messages.isEmpty)
                          StudySurfaceCard(
                            accentColor: AppColors.marigoldDeep,
                            child: LessonRichText(
                              record.explanation,
                              style: const TextStyle(height: 1.65),
                            ),
                          )
                        else
                          for (final message in record.messages) ...<Widget>[
                            _SavedTurnCard(
                              message: message,
                              bn: bn,
                              isDark: isDark,
                            ),
                            const SizedBox(height: 12),
                          ],
                      ],
                    ),
            ),
          );
        });
  }
}

class _SavedTurnCard extends StatelessWidget {
  const _SavedTurnCard({
    required this.message,
    required this.bn,
    required this.isDark,
  });

  final Map<String, String> message;
  final bool bn;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final student = message['role'] == 'user';
    final accent = student ? AppColors.plum : AppColors.marigoldDeep;
    return StudySurfaceCard(
      accentColor: accent,
      backgroundColor: student
          ? colors.primaryContainer.withValues(alpha: isDark ? 0.45 : 0.6)
          : colors.surface,
      padding: const EdgeInsets.fromLTRB(18, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              StudyIconBadge(
                icon: student
                    ? Icons.person_outline_rounded
                    : Icons.school_rounded,
                color: student ? colors.primary : accent,
                size: 28,
                iconSize: 15,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  student ? (bn ? 'তুমি' : 'You') : 'Deepa Sarkar',
                  style: TextStyle(
                    color: student ? colors.onPrimaryContainer : colors.primary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LessonRichText(
            message['text'] ?? '',
            style: TextStyle(
              height: 1.65,
              color: student ? colors.onPrimaryContainer : colors.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
