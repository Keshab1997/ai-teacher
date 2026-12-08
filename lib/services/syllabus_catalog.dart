import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'subject_catalog.dart';

/// One row of a textbook's table of contents — an "অধ্যায়" for most books, a
/// prose piece / poem / unit / grammar part for the others ([kind] says which
/// word the UI puts in front of the number; [nameBn] is what the student reads).
class SyllabusChapter {
  const SyllabusChapter({
    required this.no,
    required this.nameBn,
    this.nameEn = '',
    this.kind = '',
    this.page,
  });

  final int no;
  final String nameBn;
  final String nameEn;
  final String kind;
  final int? page;

  factory SyllabusChapter.fromJson(Map<String, dynamic> json) {
    final page = json['page'];
    return SyllabusChapter(
      no: _readInt(json['no'], 0),
      nameBn: '${json['nameBn'] ?? json['name'] ?? ''}'.trim(),
      nameEn: '${json['nameEn'] ?? ''}'.trim(),
      kind: '${json['kind'] ?? ''}'.trim(),
      page: page is num ? page.toInt() : null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'no': no,
        'nameBn': nameBn,
        'nameEn': nameEn,
        if (kind.isNotEmpty) 'kind': kind,
        if (page != null) 'page': page,
      };

  /// The word shown before the number: the chapter's own kind (নির্মিতি),
  /// else the book's default (অধ্যায় / Unit / গদ্য …).
  String wordOf(SyllabusBook book) => kind.isNotEmpty ? kind : book.chapterWord;
}

/// A textbook with its chapter list. Books for classes 9–10 are shared by both
/// years, hence [classLevels] is a list.
class SyllabusBook {
  const SyllabusBook({
    required this.id,
    required this.classLevels,
    required this.subject,
    required this.titleBn,
    this.titleEn = '',
    this.chapterWord = 'অধ্যায়',
    this.edition = '',
    this.chapters = const <SyllabusChapter>[],
  });

  final String id;
  final List<int> classLevels;
  final String subject;
  final String titleBn;
  final String titleEn;
  final String chapterWord;
  final String edition;
  final List<SyllabusChapter> chapters;

  factory SyllabusBook.fromJson(Map<String, dynamic> json) {
    String readString(String key) => '${json[key] ?? ''}'.trim();

    final levels = <int>[];
    final rawLevels = json['classLevels'] ?? json['class'];
    if (rawLevels is List) {
      for (final level in rawLevels) {
        final parsed = _readInt(level, 0);
        if (parsed > 0 && !levels.contains(parsed)) levels.add(parsed);
      }
    } else if (rawLevels != null) {
      final parsed = _readInt(rawLevels, 0);
      if (parsed > 0) levels.add(parsed);
    }

    final id = readString('id');
    final subject = readString('subject');
    final titleBn = readString('titleBn');
    final titleEn = readString('titleEn');
    // A book without an id, subject or Bangla title cannot be shown or
    // overridden — drop it rather than render an empty card.
    if (id.isEmpty || subject.isEmpty || titleBn.isEmpty) {
      return SyllabusBook(
        id: '',
        classLevels: const <int>[],
        subject: subject,
        titleBn: titleBn,
      );
    }

    final chapters = <SyllabusChapter>[];
    final seen = <int>{};
    for (final raw in (json['chapters'] as List? ?? const <dynamic>[])) {
      if (raw is! Map<String, dynamic>) continue;
      final chapter = SyllabusChapter.fromJson(raw);
      if (chapter.nameBn.isEmpty || chapter.no <= 0) continue;
      if (!seen.add(chapter.no)) continue;
      chapters.add(chapter);
    }
    chapters
        .sort((SyllabusChapter a, SyllabusChapter b) => a.no.compareTo(b.no));

    return SyllabusBook(
      id: id,
      classLevels: levels,
      subject: subject,
      titleBn: titleBn,
      titleEn: titleEn,
      chapterWord: readString('chapterWord').isEmpty
          ? 'অধ্যায়'
          : readString('chapterWord'),
      edition: readString('edition'),
      chapters: chapters,
    );
  }

  bool get isValid => id.isNotEmpty && titleBn.isNotEmpty && subject.isNotEmpty;
  bool coversClass(int level) => classLevels.contains(level);

  /// "৯ম–১০ম" / "৬ষ্ঠ" in Bangla, "Class 9–10" / "Class 6" in English.
  String classLevelsLabel(bool bn) {
    if (classLevels.isEmpty) return '';
    if (bn) {
      String ordinal(int level) => switch (level) {
            6 => '৬ষ্ঠ',
            7 => '৭ম',
            8 => '৮ম',
            9 => '৯ম',
            10 => '১০ম',
            _ => SyllabusCatalog.bnDigits(level),
          };
      final first = classLevels.first;
      final last = classLevels.last;
      if (first == last) return ordinal(first);
      return '${ordinal(first)}–${ordinal(last)}';
    }
    final first = classLevels.first;
    final last = classLevels.last;
    return first == last ? 'Class $first' : 'Class $first–$last';
  }
}

/// The in-app NCTB table of contents (`assets/syllabus/nctb.json`) plus the
/// admin override (`app_config.syllabus_override`, same JSON shape — a book
/// with the same `id` replaces the bundled one, a new `id` is added,
/// `{"remove": ["id"]}` drops one). Nothing here is generated at runtime: the
/// student sees exactly what the asset or the admin wrote.
class SyllabusCatalog {
  const SyllabusCatalog({required this.books, this.source = ''});

  final List<SyllabusBook> books;
  final String source;

  /// The bundled set every other profile reads — West Bengal's, the app's
  /// home board. The Bangladeshi set stays bundled for NCTB profiles.
  static const String wbbseAssetPath = 'assets/syllabus/wbbse.json';
  static const String nctbAssetPath = 'assets/syllabus/nctb.json';

  /// The default asset (tests, admin tooling).
  static const String assetPath = wbbseAssetPath;

  /// Which bundled set a profile's board selects: NCTB keeps the
  /// Bangladeshi books; anything else (WBBSE, blank, another Indian board)
  /// reads the West Bengal set.
  static String boardKey(String? board) {
    final key = (board ?? '').trim().toUpperCase();
    return key == 'NCTB' ? 'NCTB' : 'WBBSE';
  }

  static String assetPathFor(String? board) =>
      boardKey(board) == 'NCTB' ? nctbAssetPath : wbbseAssetPath;

  /// The board as the hero line names it in Bangla.
  static String boardNameBn(String boardKey) =>
      boardKey == 'NCTB' ? 'এনসিটিবি' : 'পশ্চিমবঙ্গ মধ্যশিক্ষা পর্ষদের';

  static const String _bnDigits = '০১২৩৪৫৬৭৮৯';

  static String bnDigits(Object value) {
    final text = '$value';
    return String.fromCharCodes(
      text.codeUnits.map((int unit) {
        if (unit >= 0x30 && unit <= 0x39) {
          return _bnDigits.codeUnitAt(unit - 0x30);
        }
        return unit;
      }),
    );
  }

  /// The reverse of [bnDigits] — "১২" → "12" (used to read numbers an admin
  /// may have typed in Bangla digits inside the override JSON).
  static String asciiDigits(String value) {
    final buffer = StringBuffer();
    for (final rune in value.runes) {
      final index = _bnDigits.runes.toList().indexOf(rune);
      buffer.writeCharCode(index >= 0 ? 0x30 + index : rune);
    }
    return buffer.toString();
  }

  /// Reads the bundled catalog, then folds the admin override in. A broken
  /// override never takes the screen down: the bundled list is shown as is.
  /// [board] picks the bundled set (see [boardKey]); null = the default.
  static Future<SyllabusCatalog> load({
    String? board,
    String? overrideJson,
  }) async {
    final raw = await rootBundle.loadString(assetPathFor(board));
    return parse(raw, overrideJson: overrideJson);
  }

  static SyllabusCatalog parse(String raw, {String? overrideJson}) {
    var books = _booksFrom(jsonDecode(raw));
    var source = 'asset';
    final override = overrideJson?.trim() ?? '';
    if (override.isNotEmpty) {
      try {
        books = applyOverride(books, override);
        source = 'asset+override';
      } catch (error) {
        debugPrint('SyllabusCatalog: override ignored ($error)');
      }
    }
    return SyllabusCatalog(books: books, source: source);
  }

  static List<SyllabusBook> _booksFrom(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) {
      return const <SyllabusBook>[];
    }
    final rawBooks = decoded['books'];
    if (rawBooks is! List) return const <SyllabusBook>[];
    final books = <SyllabusBook>[];
    for (final raw in rawBooks) {
      if (raw is! Map<String, dynamic>) continue;
      final book = SyllabusBook.fromJson(raw);
      if (book.isValid) books.add(book);
    }
    return books;
  }

  /// `{"books":[…], "remove":["id"]}` — or a bare list of books.
  static List<SyllabusBook> applyOverride(
    List<SyllabusBook> base,
    String overrideJson,
  ) {
    final decoded = jsonDecode(overrideJson);
    final List<dynamic> rawBooks;
    final Set<String> removed = <String>{};
    if (decoded is List) {
      rawBooks = decoded;
    } else if (decoded is Map<String, dynamic>) {
      rawBooks = (decoded['books'] as List? ?? const <dynamic>[]);
      final remove = decoded['remove'];
      if (remove is List) {
        removed.addAll(remove.map((dynamic id) => '$id'.trim()));
      }
    } else {
      throw const FormatException('override must be a list or {books:[…]}');
    }

    final result = List<SyllabusBook>.from(base);
    for (final raw in rawBooks) {
      if (raw is! Map<String, dynamic>) continue;
      final book = SyllabusBook.fromJson(raw);
      if (!book.isValid) continue;
      final index = result.indexWhere((SyllabusBook b) => b.id == book.id);
      if (index >= 0) {
        result[index] = book;
      } else {
        result.add(book);
      }
    }
    result.removeWhere((SyllabusBook b) => removed.contains(b.id));
    return result;
  }

  /// Bangla/English spellings a student may have typed for a subject, mapped
  /// to the catalog key the books are filed under. Keys are lower-cased.
  static const Map<String, String> _aliases = <String, String>{
    'bangla': 'Bengali',
    'বাংলা': 'Bengali',
    'বাংলা সাহিত্যমেলা': 'Bengali',
    'bengali': 'Bengali',
    'ইংরেজি': 'English',
    'গণিত': 'Mathematics',
    'গণিতপ্রভা': 'Mathematics',
    'গণিতপ্রকাশ': 'Mathematics',
    'পরিবেশ ও বিজ্ঞান': 'Science',
    'পরিবেশ বিজ্ঞান': 'Science',
    'ভৌতবিজ্ঞান': 'Physical Science',
    'ভৌত বিজ্ঞান': 'Physical Science',
    'physical science': 'Physical Science',
    'জীবনবিজ্ঞান': 'Life Science',
    'জীবন বিজ্ঞান': 'Life Science',
    'life science': 'Life Science',
    'অতীত ও ঐতিহ্য': 'History',
    'ইতিহাস ও পরিবেশ': 'History',
    'আমাদের পৃথিবী': 'Geography & Environment',
    'ভূগোল ও পরিবেশ': 'Geography & Environment',
    'bangla 1st paper': 'Bengali',
    'bangla 2nd paper': 'Bengali',
    'বাংলা সাহিত্য': 'Bengali',
    'বাংলা ব্যাকরণ': 'Bengali',
    'english 1st paper': 'English',
    'english 2nd paper': 'English',
    'general math': 'Mathematics',
    'general mathematics': 'Mathematics',
    'সাধারণ গণিত': 'Mathematics',
    'higher math': 'Higher Mathematics',
    'পদার্থবিজ্ঞান': 'Physics',
    'পদার্থ বিজ্ঞান': 'Physics',
    'জীববিজ্ঞান': 'Biology',
    'জীব বিজ্ঞান': 'Biology',
    'ইতিহাস ও বিশ্বসভ্যতা': 'History',
    'history of bangladesh & world civilization': 'History',
    'geography': 'Geography & Environment',
    'ভূগোল': 'Geography & Environment',
    'bgs': 'Bangladesh & Global Studies',
    'bangladesh and global studies': 'Bangladesh & Global Studies',
    'bangladesh & global studies': 'Bangladesh & Global Studies',
    'bangladesh and global': 'Bangladesh & Global Studies',
    'আইসিটি': 'ICT',
    'ict ': 'ICT',
    'digital technology': 'ICT',
    'ডিজিটাল প্রযুক্তি': 'ICT',
    'ধর্ম': 'Religion & Moral Education',
    'religion': 'Religion & Moral Education',
    'ইসলাম': 'Religion & Moral Education',
    'ইসলাম শিক্ষা': 'Religion & Moral Education',
    'হিন্দুধর্ম': 'Religion & Moral Education',
    'বৌদ্ধধর্ম': 'Religion & Moral Education',
    'খ্রিস্টধর্ম': 'Religion & Moral Education',
    'physical education': 'Physical Education',
    'শারীরশিক্ষা': 'Physical Education',
    'শারীরিক শিক্ষা': 'Physical Education',
    'স্বাস্থ্য ও শারীরশিক্ষা': 'Physical Education',
    'অর্থনীতি': 'Economics',
    'পৌরনীতি': 'Civics',
    'হিসাববিজ্ঞান': 'Accountancy',
    'ফিন্যান্স ও ব্যাংকিং': 'Finance & Banking',
    'ব্যবসায় উদ্যোগ': 'Business Entrepreneurship',
    'কৃষিশিক্ষা': 'Agriculture',
    'গার্হস্থ্যবিজ্ঞান': 'Home Science',
    'গার্হস্থ্য বিজ্ঞান': 'Home Science',
  };

  /// "গণিত", "Mathematics", "General Math" → the catalog key, so the books
  /// filed under `Mathematics` are found whichever way the student wrote it.
  static String resolveSubject(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final canonical = SubjectCatalog.canonical(trimmed);
    final direct =
        _aliases[canonical.toLowerCase()] ?? _aliases[trimmed.toLowerCase()];
    if (direct != null) return direct;
    // Labels such as "Physics"/"Chemistry" already canonicalise; a Bangla
    // label the catalog does not know stays as typed and simply matches nothing.
    return canonical;
  }

  /// The first number in a class field: "৯", "Class 9", "৯ম দশম", "9-10".
  static int? classLevelOf(String raw) {
    final text = raw.replaceAllMapped(
      RegExp('[$_bnDigits]'),
      (Match m) => '${_bnDigits.indexOf(m.group(0)!)}',
    );
    final match = RegExp(r'\d+').firstMatch(text);
    if (match == null) return null;
    final level = int.parse(match.group(0)!);
    return level >= 1 && level <= 12 ? level : null;
  }

  /// Books for one class year and one subject, in catalog order. For a class
  /// the catalog has no book for (or another board) the list is empty and the
  /// screen says so instead of inventing chapters.
  List<SyllabusBook> forClassSubject({
    required String classLevel,
    required String subject,
  }) {
    final level = classLevelOf(classLevel);
    final key = resolveSubject(subject);
    if (level == null || key.isEmpty) return const <SyllabusBook>[];
    return books
        .where((SyllabusBook b) => b.subject == key && b.coversClass(level))
        .toList(growable: false);
  }
}

/// "পড়া হয়েছে" marks — one per book chapter, kept on the device
/// (`syllabus_read`, a JSON list of `<bookId>/<no>`). A manual mark: it does
/// not claim anything about saved lessons.
class SyllabusReadStore {
  SyllabusReadStore({Set<String>? read})
      : _read = Set<String>.from(read ?? const <String>{});

  static const String prefsKey = 'syllabus_read';

  final Set<String> _read;

  Set<String> get read => Set<String>.unmodifiable(_read);

  static String keyFor(String bookId, int no) => '$bookId/$no';

  static Future<SyllabusReadStore> load({SharedPreferences? prefs}) async {
    final resolved = prefs ?? await SharedPreferences.getInstance();
    final raw = resolved.getString(prefsKey);
    if (raw == null || raw.isEmpty) return SyllabusReadStore();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return SyllabusReadStore(
          read: decoded
              .map((dynamic e) => '$e')
              .where((String e) => e.contains('/'))
              .toSet(),
        );
      }
    } catch (error) {
      debugPrint('SyllabusReadStore: bad cache ($error)');
    }
    return SyllabusReadStore();
  }

  bool isRead(String bookId, int no) => _read.contains(keyFor(bookId, no));

  int countFor(SyllabusBook book) =>
      book.chapters.where((SyllabusChapter c) => isRead(book.id, c.no)).length;

  Future<void> toggle(String bookId, int no, {SharedPreferences? prefs}) async {
    final key = keyFor(bookId, no);
    if (!_read.remove(key)) _read.add(key);
    final resolved = prefs ?? await SharedPreferences.getInstance();
    await resolved.setString(prefsKey, jsonEncode(_read.toList()..sort()));
  }
}

int _readInt(dynamic value, int fallback) {
  if (value is num) return value.toInt();
  if (value is String) {
    return int.tryParse(SyllabusCatalog.asciiDigits(value.trim())) ?? fallback;
  }
  return fallback;
}
