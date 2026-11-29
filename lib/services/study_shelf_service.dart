import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_study_database.dart';
import 'pdf_import_service.dart';
import 'scan_store.dart';
import 'supabase_session.dart';

/// Locally saved textbook PDF entry with per-page `Studied ✓` progress and
/// lightweight topic context per page.
@immutable
class SavedBookEntry {
  const SavedBookEntry({
    required this.id,
    required this.fileName,
    required this.pageCount,
    required this.updatedAtIso,
    this.subject = '',
    this.localFilePath,
    this.fileSizeBytes = 0,
    this.lastStudiedPage,
    this.studiedPages = const <int>{},
    this.pageTopics = const <int, String>{},
  });

  final String id;
  final String fileName;
  final String subject;
  final int pageCount;
  final String? localFilePath;
  final int fileSizeBytes;
  final int? lastStudiedPage;
  final Set<int> studiedPages;
  final Map<int, String> pageTopics;
  final String updatedAtIso;

  bool isPageStudied(int pageNumber) => studiedPages.contains(pageNumber);

  double get progressFraction =>
      pageCount <= 0 ? 0 : (studiedPages.length / pageCount).clamp(0.0, 1.0);

  SavedBookEntry copyWith({
    String? fileName,
    String? subject,
    int? pageCount,
    String? localFilePath,
    int? fileSizeBytes,
    int? lastStudiedPage,
    Set<int>? studiedPages,
    Map<int, String>? pageTopics,
    String? updatedAtIso,
  }) {
    return SavedBookEntry(
      id: id,
      fileName: fileName ?? this.fileName,
      subject: subject ?? this.subject,
      pageCount: pageCount ?? this.pageCount,
      localFilePath: localFilePath ?? this.localFilePath,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      lastStudiedPage: lastStudiedPage ?? this.lastStudiedPage,
      studiedPages: studiedPages ?? this.studiedPages,
      pageTopics: pageTopics ?? this.pageTopics,
      updatedAtIso: updatedAtIso ?? this.updatedAtIso,
    );
  }

  Map<String, dynamic> toJson() {
    final sortedPages = studiedPages.toList()..sort();
    return <String, dynamic>{
      'id': id,
      'file_name': fileName,
      'subject': subject,
      'page_count': pageCount,
      if (localFilePath != null) 'local_file_path': localFilePath,
      'file_size_bytes': fileSizeBytes,
      if (lastStudiedPage != null) 'last_studied_page': lastStudiedPage,
      'studied_pages': sortedPages,
      'page_topics': pageTopics.map((k, v) => MapEntry('$k', v)),
      'updated_at': updatedAtIso,
    };
  }

  factory SavedBookEntry.fromJson(Map<String, dynamic> json) {
    final rawStudied = (json['studied_pages'] as List<dynamic>? ?? const [])
        .map((e) => (e as num).toInt())
        .toSet();
    final rawTopics = json['page_topics'];
    final parsedTopics = <int, String>{};
    if (rawTopics is Map) {
      for (final entry in rawTopics.entries) {
        final page = int.tryParse('${entry.key}');
        final value = '${entry.value}'.trim();
        if (page != null && value.isNotEmpty) {
          parsedTopics[page] = value;
        }
      }
    }
    return SavedBookEntry(
      id: '${json['id'] ?? ''}',
      fileName: '${json['file_name'] ?? 'book.pdf'}',
      subject: '${json['subject'] ?? ''}',
      pageCount: (json['page_count'] as num?)?.toInt() ?? 1,
      localFilePath: json['local_file_path'] as String?,
      fileSizeBytes: (json['file_size_bytes'] as num?)?.toInt() ?? 0,
      lastStudiedPage: (json['last_studied_page'] as num?)?.toInt(),
      studiedPages: rawStudied,
      pageTopics: parsedTopics,
      updatedAtIso:
          '${json['updated_at'] ?? DateTime.now().toUtc().toIso8601String()}',
    );
  }
}

/// Locally saved scanned textbook page photo so students never have to re-shoot
/// or hunt through gallery folders again.
@immutable
class SavedScanImageEntry {
  const SavedScanImageEntry({
    required this.id,
    required this.updatedAtIso,
    this.title = '',
    this.subject = '',
    this.localImagePath,
    this.studied = false,
    this.topic = '',
    this.linkedRecordId,
  });

  final String id;
  final String title;
  final String subject;
  final String? localImagePath;
  final bool studied;
  final String topic;
  final String? linkedRecordId;
  final String updatedAtIso;

  SavedScanImageEntry copyWith({
    String? title,
    String? subject,
    String? localImagePath,
    bool? studied,
    String? topic,
    String? linkedRecordId,
    String? updatedAtIso,
  }) {
    return SavedScanImageEntry(
      id: id,
      title: title ?? this.title,
      subject: subject ?? this.subject,
      localImagePath: localImagePath ?? this.localImagePath,
      studied: studied ?? this.studied,
      topic: topic ?? this.topic,
      linkedRecordId: linkedRecordId ?? this.linkedRecordId,
      updatedAtIso: updatedAtIso ?? this.updatedAtIso,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'subject': subject,
        if (localImagePath != null) 'local_image_path': localImagePath,
        'studied': studied,
        'topic': topic,
        if (linkedRecordId != null) 'linked_record_id': linkedRecordId,
        'updated_at': updatedAtIso,
      };

  factory SavedScanImageEntry.fromJson(Map<String, dynamic> json) {
    return SavedScanImageEntry(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      subject: '${json['subject'] ?? ''}',
      localImagePath: json['local_image_path'] as String?,
      studied: json['studied'] == true,
      topic: '${json['topic'] ?? ''}',
      linkedRecordId: json['linked_record_id'] as String?,
      updatedAtIso:
          '${json['updated_at'] ?? DateTime.now().toUtc().toIso8601String()}',
    );
  }
}

/// Owner-scoped local Study Shelf storing imported textbook PDFs, photographed
/// page images, `Studied ✓` page checkmarks, and compact book/chapter context.
class StudyShelfService extends ChangeNotifier {
  StudyShelfService({
    SharedPreferences? prefs,
    LocalStudyDatabase? database,
    this.rootDirectoryPath,
  }) : _db = database ?? LocalStudyDatabase(prefs: prefs) {
    _loadCurrentScope();
  }

  StudyShelfService.inMemory({
    SharedPreferences? prefs,
    LocalStudyDatabase? database,
  })  : _db = database ?? LocalStudyDatabase(prefs: prefs),
        rootDirectoryPath = null {
    _loadCurrentScope();
  }

  static Future<StudyShelfService> open({
    required SharedPreferences prefs,
    LocalStudyDatabase? database,
  }) async {
    String? rootPath;
    if (!kIsWeb) {
      try {
        final dir = await getApplicationSupportDirectory();
        rootPath = '${dir.path}${Platform.pathSeparator}study_shelf';
      } catch (_) {
        rootPath = null;
      }
    }
    return StudyShelfService(
      prefs: prefs,
      database: database,
      rootDirectoryPath: rootPath,
    );
  }

  final LocalStudyDatabase _db;
  final String? rootDirectoryPath;

  SupabaseSessionService? _session;
  String _ownerScope = 'device';

  final List<SavedBookEntry> _books = <SavedBookEntry>[];
  final List<SavedScanImageEntry> _scanImages = <SavedScanImageEntry>[];

  // In-memory binary store used in tests / Web when [rootDirectoryPath] is null.
  final Map<String, Uint8List> _memoryBookBytes = <String, Uint8List>{};
  final Map<String, List<PdfPageText>> _memoryBookPages =
      <String, List<PdfPageText>>{};
  final Map<String, Uint8List> _memoryScanBytes = <String, Uint8List>{};

  List<SavedBookEntry> get books => List<SavedBookEntry>.unmodifiable(_books);
  List<SavedScanImageEntry> get scanImages =>
      List<SavedScanImageEntry>.unmodifiable(_scanImages);

  String get activeOwnerScope => _ownerScope;

  void bindSession(SupabaseSessionService? session) {
    if (identical(_session, session)) return;
    _session?.removeListener(_onSessionChanged);
    _session = session;
    _ownerScope = _resolveScope(session);
    _session?.addListener(_onSessionChanged);
    _loadCurrentScope();
  }

  String _resolveScope(SupabaseSessionService? s) {
    final uid = s?.userId?.trim();
    if (uid == null || uid.isEmpty) return 'device';
    return uid;
  }

  String _safePathSegment(String scope) =>
      scope.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  String _storageKeyFor(String scope) => 'study_shelf_v1:$scope';

  void _onSessionChanged() {
    final next = _resolveScope(_session);
    if (next == _ownerScope) return;
    _ownerScope = next;
    _loadCurrentScope();
    notifyListeners();
  }

  void _loadCurrentScope() {
    _books.clear();
    _scanImages.clear();
    final raw = _db.read(_storageKeyFor(_ownerScope));
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final rawBooks = decoded['books'] as List<dynamic>? ?? const [];
      final rawImages = decoded['scan_images'] as List<dynamic>? ?? const [];
      for (final row in rawBooks) {
        if (row is Map) {
          _books.add(
            SavedBookEntry.fromJson(Map<String, dynamic>.from(row)),
          );
        }
      }
      for (final row in rawImages) {
        if (row is Map) {
          _scanImages.add(
            SavedScanImageEntry.fromJson(Map<String, dynamic>.from(row)),
          );
        }
      }
      _sortAll();
    } catch (_) {
      // Corrupted local metadata should never crash launch.
    }
  }

  void _sortAll() {
    _books.sort((a, b) => b.updatedAtIso.compareTo(a.updatedAtIso));
    _scanImages.sort((a, b) => b.updatedAtIso.compareTo(a.updatedAtIso));
  }

  Future<void> _persistCurrentScope() async {
    _sortAll();
    final payload = jsonEncode(<String, dynamic>{
      'books': _books.map((b) => b.toJson()).toList(),
      'scan_images': _scanImages.map((s) => s.toJson()).toList(),
    });
    await _db.write(_storageKeyFor(_ownerScope), payload);
    notifyListeners();
  }

  SavedBookEntry? findBook(String? bookId) {
    if (bookId == null || bookId.isEmpty) return null;
    for (final b in _books) {
      if (b.id == bookId) return b;
    }
    return null;
  }

  SavedScanImageEntry? findScanImage(String? imageId) {
    if (imageId == null || imageId.isEmpty) return null;
    for (final s in _scanImages) {
      if (s.id == imageId) return s;
    }
    return null;
  }

  bool isBookPageStudied(String? bookId, int? pageNumber) {
    if (bookId == null || pageNumber == null) return false;
    return findBook(bookId)?.isPageStudied(pageNumber) ?? false;
  }

  /// Saves an imported PDF onto the current owner's local bookshelf, deduplicating
  /// by `(fileName, pageCount)` so re-importing preserves `studiedPages`.
  Future<SavedBookEntry> saveBook(
    ImportedPdf pdf, {
    String subject = '',
  }) async {
    final scopeAtStart = _ownerScope;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final existingIndex = _books.indexWhere(
      (b) =>
          b.id == pdf.shelfBookId ||
          (b.fileName.toLowerCase() == pdf.fileName.toLowerCase() &&
              b.pageCount == pdf.pageCount),
    );
    final String id =
        existingIndex >= 0 ? _books[existingIndex].id : ScanStore.newId();

    String? savedPath =
        existingIndex >= 0 ? _books[existingIndex].localFilePath : null;
    int fileSize = pdf.bytes?.lengthInBytes ?? 0;

    if (!kIsWeb && rootDirectoryPath != null) {
      final safeScope = _safePathSegment(scopeAtStart);
      final dir = Directory(
        '$rootDirectoryPath${Platform.pathSeparator}$safeScope${Platform.pathSeparator}books',
      );
      await dir.create(recursive: true);
      final targetPath = '${dir.path}${Platform.pathSeparator}$id.pdf';
      if (pdf.filePath != null &&
          pdf.filePath!.isNotEmpty &&
          pdf.filePath != targetPath &&
          await File(pdf.filePath!).exists()) {
        final copied = await File(pdf.filePath!).copy(targetPath);
        fileSize = await copied.length();
        savedPath = targetPath;
      } else if (pdf.bytes != null) {
        await File(targetPath).writeAsBytes(pdf.bytes!, flush: true);
        fileSize = pdf.bytes!.lengthInBytes;
        savedPath = targetPath;
      } else if (pdf.filePath == targetPath) {
        fileSize = await File(targetPath).length();
        savedPath = targetPath;
      }
    } else {
      final memKey = '$scopeAtStart:$id';
      if (pdf.bytes != null) {
        _memoryBookBytes[memKey] = pdf.bytes!;
      }
      _memoryBookPages[memKey] = List<PdfPageText>.unmodifiable(pdf.pages);
      savedPath = pdf.filePath;
      if (fileSize == 0 &&
          pdf.filePath != null &&
          !kIsWeb &&
          await File(pdf.filePath!).exists()) {
        fileSize = await File(pdf.filePath!).length();
      }
    }

    if (scopeAtStart != _ownerScope) {
      throw StateError('Account changed during shelf write');
    }

    final SavedBookEntry updated;
    if (existingIndex >= 0) {
      final prev = _books[existingIndex];
      updated = prev.copyWith(
        fileName: pdf.fileName,
        subject: subject.trim().isNotEmpty ? subject.trim() : prev.subject,
        pageCount: pdf.pageCount,
        localFilePath: savedPath ?? prev.localFilePath,
        fileSizeBytes: fileSize > 0 ? fileSize : prev.fileSizeBytes,
        updatedAtIso: nowIso,
      );
      _books[existingIndex] = updated;
    } else {
      updated = SavedBookEntry(
        id: id,
        fileName: pdf.fileName,
        subject: subject.trim(),
        pageCount: pdf.pageCount,
        localFilePath: savedPath,
        fileSizeBytes: fileSize,
        updatedAtIso: nowIso,
      );
      _books.add(updated);
    }
    await _persistCurrentScope();
    return updated;
  }

  /// Reopens a saved book directly from local storage without opening FilePicker.
  Future<ImportedPdf> reopenBook(
    SavedBookEntry entry,
    PdfImportService pdfService,
  ) async {
    final memKey = '$_ownerScope:${entry.id}';
    if (!kIsWeb &&
        entry.localFilePath != null &&
        entry.localFilePath!.isNotEmpty &&
        await File(entry.localFilePath!).exists()) {
      return pdfService.openFromFile(
        entry.localFilePath!,
        fileName: entry.fileName,
        shelfBookId: entry.id,
      );
    }
    final memBytes = _memoryBookBytes[memKey];
    if (memBytes != null) {
      final pages = _memoryBookPages[memKey];
      if (pages != null && pages.length == entry.pageCount) {
        return ImportedPdf(
          fileName: entry.fileName,
          pageCount: entry.pageCount,
          pages: pages,
          bytes: memBytes,
          shelfBookId: entry.id,
        );
      }
      return pdfService.extractFromBytes(
        memBytes,
        fileName: entry.fileName,
        shelfBookId: entry.id,
      );
    }
    final memPages = _memoryBookPages[memKey];
    if (memPages != null) {
      return ImportedPdf(
        fileName: entry.fileName,
        pageCount: entry.pageCount,
        pages: memPages,
        filePath: entry.localFilePath,
        shelfBookId: entry.id,
      );
    }
    throw const PdfImportException(
      'Saved PDF is no longer on this device. Please import it once again.',
    );
  }

  Future<void> markBookPageStudied(
    String bookId,
    int pageNumber, {
    bool studied = true,
    String? subject,
    String? topic,
  }) async {
    final idx = _books.indexWhere((b) => b.id == bookId);
    if (idx < 0) return;
    final current = _books[idx];
    if (pageNumber < 1 || pageNumber > current.pageCount) return;

    final nextPages = Set<int>.from(current.studiedPages);
    if (studied) {
      nextPages.add(pageNumber);
    } else {
      nextPages.remove(pageNumber);
    }
    final nextTopics = Map<int, String>.from(current.pageTopics);
    if (topic != null && topic.trim().isNotEmpty) {
      nextTopics[pageNumber] = topic.trim();
    }
    _books[idx] = current.copyWith(
      subject: (subject != null && subject.trim().isNotEmpty)
          ? subject.trim()
          : current.subject,
      lastStudiedPage: studied ? pageNumber : current.lastStudiedPage,
      studiedPages: nextPages,
      pageTopics: nextTopics,
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
    );
    await _persistCurrentScope();
  }

  Future<void> toggleBookPageStudied(String bookId, int pageNumber) async {
    final book = findBook(bookId);
    if (book == null) return;
    await markBookPageStudied(
      bookId,
      pageNumber,
      studied: !book.isPageStudied(pageNumber),
    );
  }

  Future<void> removeBook(String bookId) async {
    final idx = _books.indexWhere((b) => b.id == bookId);
    if (idx < 0) return;
    final removed = _books.removeAt(idx);
    _memoryBookBytes.remove('$_ownerScope:$bookId');
    _memoryBookPages.remove('$_ownerScope:$bookId');
    if (!kIsWeb &&
        rootDirectoryPath != null &&
        removed.localFilePath != null &&
        removed.localFilePath!.startsWith(rootDirectoryPath!)) {
      try {
        final f = File(removed.localFilePath!);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await _persistCurrentScope();
  }

  /// Saves a photographed/picked textbook page image locally so the student can
  /// revisit and mark it `Studied ✓` without re-picking from camera/gallery.
  Future<SavedScanImageEntry> saveScanImage(
    Uint8List bytes, {
    String title = '',
    String subject = '',
    bool studied = false,
    String topic = '',
    String? linkedRecordId,
  }) async {
    final scopeAtStart = _ownerScope;
    final id = ScanStore.newId();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    String? savedPath;

    if (!kIsWeb && rootDirectoryPath != null) {
      final safeScope = _safePathSegment(scopeAtStart);
      final dir = Directory(
        '$rootDirectoryPath${Platform.pathSeparator}$safeScope${Platform.pathSeparator}pages',
      );
      await dir.create(recursive: true);
      final targetPath = '${dir.path}${Platform.pathSeparator}$id.img';
      await File(targetPath).writeAsBytes(bytes, flush: true);
      savedPath = targetPath;
    } else {
      _memoryScanBytes['$scopeAtStart:$id'] = bytes;
    }

    if (scopeAtStart != _ownerScope) {
      throw StateError('Account changed during scan shelf write');
    }

    final entry = SavedScanImageEntry(
      id: id,
      title: title.trim(),
      subject: subject.trim(),
      localImagePath: savedPath,
      studied: studied,
      topic: topic.trim(),
      linkedRecordId: linkedRecordId,
      updatedAtIso: nowIso,
    );
    _scanImages.insert(0, entry);
    await _persistCurrentScope();
    return entry;
  }

  Future<Uint8List?> readScanImageBytes(SavedScanImageEntry entry) async {
    final mem = _memoryScanBytes['$_ownerScope:${entry.id}'];
    if (mem != null) return mem;
    if (!kIsWeb &&
        entry.localImagePath != null &&
        entry.localImagePath!.isNotEmpty) {
      final file = File(entry.localImagePath!);
      if (await file.exists()) {
        return file.readAsBytes();
      }
    }
    return null;
  }

  Future<void> markScanImageStudied(
    String imageId, {
    bool studied = true,
    String? title,
    String? subject,
    String? topic,
    String? linkedRecordId,
  }) async {
    final idx = _scanImages.indexWhere((s) => s.id == imageId);
    if (idx < 0) return;
    final current = _scanImages[idx];
    _scanImages[idx] = current.copyWith(
      studied: studied,
      title: (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : current.title,
      subject: (subject != null && subject.trim().isNotEmpty)
          ? subject.trim()
          : current.subject,
      topic: (topic != null && topic.trim().isNotEmpty)
          ? topic.trim()
          : current.topic,
      linkedRecordId: linkedRecordId ?? current.linkedRecordId,
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
    );
    await _persistCurrentScope();
  }

  Future<void> toggleScanImageStudied(String imageId) async {
    final item = findScanImage(imageId);
    if (item == null) return;
    await markScanImageStudied(imageId, studied: !item.studied);
  }

  Future<void> removeScanImage(String imageId) async {
    final idx = _scanImages.indexWhere((s) => s.id == imageId);
    if (idx < 0) return;
    final removed = _scanImages.removeAt(idx);
    _memoryScanBytes.remove('$_ownerScope:$imageId');
    if (!kIsWeb &&
        rootDirectoryPath != null &&
        removed.localImagePath != null &&
        removed.localImagePath!.startsWith(rootDirectoryPath!)) {
      try {
        final f = File(removed.localImagePath!);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await _persistCurrentScope();
  }

  /// Compact summary of already-studied pages in [bookId] so Deepa Madam knows
  /// where the student is in the textbook when continuity is enabled.
  String bookContextSummary(
    String? bookId, {
    int? currentPage,
    int maxChars = 500,
  }) {
    final book = findBook(bookId);
    if (book == null || book.studiedPages.isEmpty) return '';
    final pages = book.studiedPages.toList()..sort();
    if (currentPage != null) {
      pages.sort(
        (a, b) => (a - currentPage).abs().compareTo((b - currentPage).abs()),
      );
    }
    final lines = <String>[
      'Book: ${book.fileName} (${book.studiedPages.length}/${book.pageCount} pages studied)',
    ];
    for (final p in pages.take(6)) {
      final topic = book.pageTopics[p];
      lines.add(topic != null && topic.isNotEmpty
          ? '- Page $p: $topic'
          : '- Page $p studied');
    }
    final joined = lines.join('\n');
    return joined.length > maxChars ? joined.substring(0, maxChars) : joined;
  }

  /// Purges ONLY [owner]'s shelf metadata and files; never touches `device` or
  /// another account's shelf.
  Future<void> purgeAccount(String owner) async {
    final trimmed = owner.trim();
    if (trimmed.isEmpty) return;
    await _db.removeKeys(<String>[_storageKeyFor(trimmed)]);
    _memoryBookBytes.removeWhere((k, _) => k.startsWith('$trimmed:'));
    _memoryBookPages.removeWhere((k, _) => k.startsWith('$trimmed:'));
    _memoryScanBytes.removeWhere((k, _) => k.startsWith('$trimmed:'));
    if (!kIsWeb && rootDirectoryPath != null) {
      final safeScope = _safePathSegment(trimmed);
      final dir = Directory(
        '$rootDirectoryPath${Platform.pathSeparator}$safeScope',
      );
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    }
    if (_ownerScope == trimmed) {
      _books.clear();
      _scanImages.clear();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _session?.removeListener(_onSessionChanged);
    super.dispose();
  }
}
