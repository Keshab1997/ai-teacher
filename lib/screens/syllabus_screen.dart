import 'package:flutter/material.dart';

import '../services/subject_catalog.dart';
import '../services/syllabus_catalog.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/study_surfaces.dart';
import 'chat_studio_screen.dart';

/// What happens when a student taps a chapter row. The default opens Chat
/// Studio with the request waiting in the composer (nothing is sent, no credit
/// is spent, until the student presses send); tests inject a recorder.
typedef SyllabusChapterOpener = void Function(
  SyllabusBook book,
  SyllabusChapter chapter,
);

/// A subject's textbook contents — the chapter list of the student's board
/// (WBBSE by default, NCTB for NCTB profiles) for their class, each row
/// leading to Deepa. Opened from the profile subject chips.
class SyllabusScreen extends StatefulWidget {
  const SyllabusScreen({
    super.key,
    required this.subject,
    this.classLevel = '',
    this.board = '',
    this.isBangla,
    this.catalog,
    this.readStore,
    this.openChapter,
  });

  final String subject;
  final String classLevel;

  /// The profile's education board — picks the bundled book set.
  final String board;

  /// Language override (tests). Defaults to Madam's language.
  final bool? isBangla;

  /// Pre-parsed catalog (tests). Defaults to the bundled asset + the admin
  /// override from the live control plane.
  final SyllabusCatalog? catalog;
  final SyllabusReadStore? readStore;
  final SyllabusChapterOpener? openChapter;

  static Future<void> open(
    BuildContext context, {
    required String subject,
    String classLevel = '',
    String board = '',
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SyllabusScreen(
          subject: subject,
          classLevel: classLevel,
          board: board,
        ),
      ),
    );
  }

  /// The request placed in the composer for a chapter.
  static String chapterDraft(
    SyllabusBook book,
    SyllabusChapter chapter, {
    required bool bn,
  }) {
    final word = chapterWord(book, chapter, bn: bn);
    final name = bn || chapter.nameEn.isEmpty ? chapter.nameBn : chapter.nameEn;
    final bookTitle = bn
        ? book.titleBn
        : (book.titleEn.isEmpty ? book.titleBn : book.titleEn);
    final number = bn ? SyllabusCatalog.bnDigits(chapter.no) : '${chapter.no}';
    if (bn) {
      return '$bookTitle — $word $number: $name। সহজ করে বুঝিয়ে দাও।';
    }
    return '$bookTitle — $word $number: $name. Explain it in simple words.';
  }

  /// "অধ্যায় ৩" in Bangla, "Chapter 3" in English; a book's own word
  /// (Unit / গদ্য / পদ্য) and a chapter's own kind (নির্মিতি) are kept as is.
  static String chapterWord(SyllabusBook book, SyllabusChapter chapter,
      {required bool bn}) {
    final word = chapter.wordOf(book);
    if (bn || word != 'অধ্যায়') return word;
    return 'Chapter';
  }

  @override
  State<SyllabusScreen> createState() => _SyllabusScreenState();
}

class _SyllabusScreenState extends State<SyllabusScreen> {
  SyllabusCatalog? _catalog;
  SyllabusReadStore? _read;
  bool _failed = false;
  bool _resolved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_resolved) return;
    _resolved = true;
    _load();
  }

  Future<void> _load() async {
    try {
      final override = widget.catalog == null
          ? TeacherScope.of(context).remoteConfig.settings.syllabusOverride
          : null;
      final catalog = widget.catalog ??
          await SyllabusCatalog.load(
            board: widget.board,
            overrideJson: override,
          );
      final read = widget.readStore ?? await SyllabusReadStore.load();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _read = read;
      });
    } catch (error) {
      debugPrint('SyllabusScreen: load failed ($error)');
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  Future<void> _toggle(SyllabusBook book, SyllabusChapter chapter) async {
    final store = _read;
    if (store == null) return;
    await store.toggle(book.id, chapter.no);
    if (!mounted) return;
    setState(() {});
  }

  /// `'NCTB'` or `'WBBSE'` — the board whose books this screen lists.
  String get boardKey => SyllabusCatalog.boardKey(widget.board);

  @override
  Widget build(BuildContext context) {
    final bn = widget.isBangla ?? TeacherScope.of(context).isBangla;
    final style = StudySubjectStyle.of(widget.subject,
        isDark: Theme.of(context).brightness == Brightness.dark);
    final subjectLabel = SubjectCatalog.label(widget.subject, bn);
    return Scaffold(
      appBar: AppBar(
        title: Text(bn ? 'সূচিপত্র' : 'Contents'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: StudyPageBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: <Widget>[
              StudyHeroBanner(
                key: const ValueKey<String>('syllabus-hero'),
                title: bn ? '$subjectLabel সূচিপত্র' : '$subjectLabel contents',
                subtitle: bn
                    ? '${SyllabusCatalog.boardNameBn(boardKey)} পাঠ্যবই • অধ্যায় ট্যাপ করলে দীপা বুঝিয়ে দেবে'
                    : '$boardKey textbook • tap a chapter and Deepa explains it',
                badge: _progressBadge(bn),
                badgeIcon: Icons.menu_book_rounded,
                gradientColors: <Color>[style.accent, style.tint],
              ),
              const SizedBox(height: 16),
              ..._body(bn, style),
            ],
          ),
        ),
      ),
    );
  }

  String? _progressBadge(bool bn) {
    final catalog = _catalog;
    final read = _read;
    if (catalog == null || read == null) return null;
    final books = _books;
    final total =
        books.fold<int>(0, (int p, SyllabusBook b) => p + b.chapters.length);
    if (total == 0) return null;
    final done =
        books.fold<int>(0, (int p, SyllabusBook b) => p + read.countFor(b));
    return bn
        ? '${SyllabusCatalog.bnDigits(done)}/${SyllabusCatalog.bnDigits(total)} অধ্যায় পড়া হয়েছে'
        : '$done/$total chapters read';
  }

  /// "৯ শ্রেণি" / "Class 9" for the ask-Deepa draft when no book matched.
  String _classLabel(bool bn) {
    final level = SyllabusCatalog.classLevelOf(widget.classLevel);
    if (level == null) return '';
    return bn ? '${SyllabusCatalog.bnDigits(level)} শ্রেণি' : 'Class $level';
  }

  List<SyllabusBook> get _books {
    final catalog = _catalog;
    if (catalog == null) return const <SyllabusBook>[];
    return catalog.forClassSubject(
        classLevel: widget.classLevel, subject: widget.subject);
  }

  List<Widget> _body(bool bn, StudySubjectStyle style) {
    if (_failed) {
      return <Widget>[
        _notice(
            bn,
            bn
                ? 'সূচিপত্র লোড করা যায়নি। আবার চেষ্টা করো।'
                : 'Could not load the contents. Try again.', action: () {
          setState(() {
            _failed = false;
            _resolved = false;
          });
        })
      ];
    }
    final catalog = _catalog;
    final read = _read;
    if (catalog == null || read == null) {
      return <Widget>[
        StudySurfaceCard(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const CircularProgressIndicator(strokeWidth: 2.5),
                  const SizedBox(height: 10),
                  Text(bn ? 'সূচিপত্র খোলা হচ্ছে…' : 'Opening contents…'),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    final books = _books;
    if (books.isEmpty) {
      return <Widget>[
        _notice(
          bn,
          bn
              ? 'এই শ্রেণি ও বিষয়ের জন্য ${SyllabusCatalog.boardNameBn(boardKey)} সূচিপত্র এখনো যোগ হয়নি। বইয়ের অধ্যায়গুলো দীপাকে জিজ্ঞেস করতে পারো।'
              : 'No $boardKey contents for this class and subject yet. Ask Deepa for the chapters of the book.',
          key: 'syllabus-none',
          actionLabel: bn ? 'দীপাকে জিজ্ঞেস করো' : 'Ask Deepa',
          action: () {
            // Named first so the preflight's text scan sees the reference.
            final classLabel = _classLabel(bn);
            final subjectLabel = SubjectCatalog.label(widget.subject, bn);
            _openChat(
              widget.subject,
              bn
                  ? '$subjectLabel ($classLabel) বইয়ের সব অধ্যায়ের নাম বলো।'
                  : 'List every chapter of the $subjectLabel book for $classLabel.',
            );
          },
        ),
      ];
    }

    final widgets = <Widget>[];
    for (final book in books) {
      final done = read.countFor(book);
      widgets.add(
        StudySectionHeader(
          key: ValueKey<String>('syllabus-book-${book.id}'),
          title: book.titleBn,
          subtitle: <String>[
            if (!bn && book.titleEn.isNotEmpty) book.titleEn,
            book.classLevelsLabel(bn),
            if (book.edition.isNotEmpty) book.edition,
            if (book.chapters.isNotEmpty)
              bn
                  ? '${SyllabusCatalog.bnDigits(done)}/${SyllabusCatalog.bnDigits(book.chapters.length)} পড়া হয়েছে'
                  : '$done/${book.chapters.length} read',
          ].join(' • '),
          icon: Icons.auto_stories_rounded,
          accentColor: style.accent,
        ),
      );
      widgets.add(const SizedBox(height: 8));
      widgets.add(_bookCard(book, bn, read, style));
      widgets.add(const SizedBox(height: 18));
    }
    return widgets;
  }

  Widget _bookCard(
    SyllabusBook book,
    bool bn,
    SyllabusReadStore read,
    StudySubjectStyle style,
  ) {
    final cs = Theme.of(context).colorScheme;
    if (book.chapters.isEmpty) {
      return StudySurfaceCard(
        key: ValueKey<String>('syllabus-empty-${book.id}'),
        accentColor: AppColors.coral,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const StudyIconBadge(
                    icon: Icons.hourglass_top_rounded, color: AppColors.coral),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    bn
                        ? 'এই বইয়ের অধ্যায় তালিকা এখনো যোগ হয়নি। ততদিন অধ্যায়ের নাম লিখে দীপাকে জিজ্ঞেস করো।'
                        : 'The chapter list for this book is not in yet. Until then, type a chapter name and ask Deepa.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                key: ValueKey<String>('syllabus-ask-${book.id}'),
                onPressed: () => _openChat(
                  book.subject,
                  bn
                      ? '${book.titleBn} (${book.classLevelsLabel(true)}) বইয়ের সব অধ্যায়ের নাম বলো।'
                      : 'List every chapter of the ${book.titleEn.isEmpty ? book.titleBn : book.titleEn} book (${book.classLevelsLabel(false)}).',
                ),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                label: Text(bn ? 'দীপাকে জিজ্ঞেস করো' : 'Ask Deepa'),
              ),
            ),
          ],
        ),
      );
    }

    return StudySurfaceCard(
      key: ValueKey<String>('syllabus-card-${book.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Column(
        children: <Widget>[
          for (final chapter in book.chapters)
            ListTile(
              key:
                  ValueKey<String>('syllabus-chapter-${book.id}-${chapter.no}'),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              leading: Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: style.tint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  bn ? SyllabusCatalog.bnDigits(chapter.no) : '${chapter.no}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: cs.onSurface,
                  ),
                ),
              ),
              title: Text(
                chapter.nameBn,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                <String>[
                  SyllabusScreen.chapterWord(book, chapter, bn: bn),
                  if (!bn && chapter.nameEn.isNotEmpty) chapter.nameEn,
                  if (bn &&
                      chapter.nameEn.isNotEmpty &&
                      chapter.nameEn != chapter.nameBn)
                    chapter.nameEn,
                  if (read.isRead(book.id, chapter.no))
                    (bn ? 'পড়া হয়েছে ✓' : 'Read ✓'),
                ].join(' • '),
              ),
              trailing: IconButton(
                key: ValueKey<String>('syllabus-read-${book.id}-${chapter.no}'),
                tooltip: bn ? 'পড়া হয়েছে' : 'Mark as read',
                icon: Icon(
                  read.isRead(book.id, chapter.no)
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color:
                      read.isRead(book.id, chapter.no) ? AppColors.mint : null,
                ),
                onPressed: () => _toggle(book, chapter),
              ),
              onTap: () => _openChapter(book, chapter),
            ),
        ],
      ),
    );
  }

  Widget _notice(
    bool bn,
    String text, {
    String? key,
    String? actionLabel,
    VoidCallback? action,
  }) {
    return StudySurfaceCard(
      key: ValueKey<String>(key ?? 'syllabus-notice'),
      accentColor: AppColors.coral,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const StudyIconBadge(
                  icon: Icons.info_outline_rounded, color: AppColors.coral),
              const SizedBox(width: 12),
              Expanded(
                  child: Text(text,
                      style: Theme.of(context).textTheme.bodyMedium)),
            ],
          ),
          if (action != null) ...<Widget>[
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: action,
              icon: Icon(
                  actionLabel == null
                      ? Icons.refresh_rounded
                      : Icons.chat_bubble_outline_rounded,
                  size: 18),
              label: Text(actionLabel ?? (bn ? 'আবার চেষ্টা' : 'Try again')),
            ),
          ],
        ],
      ),
    );
  }

  void _openChapter(SyllabusBook book, SyllabusChapter chapter) {
    final opener = widget.openChapter;
    if (opener != null) {
      opener(book, chapter);
      return;
    }
    _openChat(
      book.subject,
      SyllabusScreen.chapterDraft(
        book,
        chapter,
        bn: TeacherScope.of(context).isBangla,
      ),
    );
  }

  void _openChat(String subject, String draft) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ChatStudioScreen(initialSubject: subject, initialDraft: draft),
      ),
    );
  }
}
