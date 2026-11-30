import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:smart_image_prep_kit/smart_image_prep_kit.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'pdf_page_renderer.dart';

/// Text extracted from one PDF page.
class PdfPageText {
  const PdfPageText({required this.pageNumber, required this.text});

  final int pageNumber;
  final String text;

  bool get hasText => text.trim().isNotEmpty;
}

/// A picked or shelf-saved PDF ready for page-wise AI study.
///
/// Small/medium PDFs carry extracted [pages] text and optional [bytes];
/// large textbook PDFs (>15 MB) stream directly from [filePath] via native
/// PDFium so even 200+ MB textbooks open fast without RAM spikes.
class ImportedPdf {
  const ImportedPdf({
    required this.fileName,
    required this.pageCount,
    required this.pages,
    this.bytes,
    this.filePath,
    this.shelfBookId,
  });

  final String fileName;
  final int pageCount;
  final List<PdfPageText> pages;
  final Uint8List? bytes;
  final String? filePath;
  final String? shelfBookId;

  bool get canRenderPages =>
      (bytes != null && bytes!.isNotEmpty) ||
      (filePath != null && filePath!.isNotEmpty);

  ImportedPdf copyWith({
    String? fileName,
    int? pageCount,
    List<PdfPageText>? pages,
    Uint8List? bytes,
    String? filePath,
    String? shelfBookId,
  }) {
    return ImportedPdf(
      fileName: fileName ?? this.fileName,
      pageCount: pageCount ?? this.pageCount,
      pages: pages ?? this.pages,
      bytes: bytes ?? this.bytes,
      filePath: filePath ?? this.filePath,
      shelfBookId: shelfBookId ?? this.shelfBookId,
    );
  }
}

/// Picks or reopens a PDF and prepares it for page-by-page AI study.
///
/// There is NO 30 MB upload cap: only the single page the student selects is
/// ever rendered/sent to AI. Large files (>15 MB) stream directly from disk.
class PdfImportService {
  PdfImportService({
    Future<List<PlatformFile>> Function()? picker,
    Future<Uint8List> Function(Uint8List, int)? renderer,
    Future<Uint8List> Function(String, int)? fileRenderer,
    Future<Uint8List> Function(ImportedPdf, int)? previewRenderer,
    Future<int> Function(String)? filePageCounter,
  })  : _hasCustomBytesRenderer = renderer != null,
        _hasCustomFileRenderer = fileRenderer != null,
        _previewRenderer = previewRenderer,
        _renderer = renderer ??
            ((Uint8List data, int page) => renderPdfPage(data, page)),
        _fileRenderer = fileRenderer ??
            ((String path, int page) => renderPdfPageFromFile(path, page)),
        _filePageCounter = filePageCounter ?? readPdfPageCountFromFile,
        _picker = picker ??
            (() => FilePicker.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: <String>['pdf'],
                ));

  /// Threshold above which we stream from [PlatformFile.path] via PDFium
  /// instead of eagerly parsing every page in Dart memory.
  static const int kDirectParseThresholdBytes = 15 * 1024 * 1024;
  static const int kDefaultMaxPages = 2500;

  final bool _hasCustomBytesRenderer;
  final bool _hasCustomFileRenderer;
  final Future<Uint8List> Function(ImportedPdf, int)? _previewRenderer;
  final Future<List<PlatformFile>> Function() _picker;
  final Future<Uint8List> Function(Uint8List, int) _renderer;
  final Future<Uint8List> Function(String, int) _fileRenderer;
  final Future<int> Function(String) _filePageCounter;

  /// Whether visual page preview images can be rendered for [pdf].
  bool canRenderPreview(ImportedPdf pdf) {
    if (_previewRenderer != null) return true;
    return pdf.canRenderPages;
  }

  /// Opens a reusable page-preview rendering session for [pdf] so scrolling
  /// through pages reuses a single open PDF handle instead of reopening the
  /// textbook file on every card.
  PdfPageRenderSession? openRenderSession(ImportedPdf pdf) {
    final customPreview = _previewRenderer;
    if (customPreview != null) {
      return _CallbackRenderSession(
        (int pageNumber) => customPreview(pdf, pageNumber),
      );
    }
    final bytes = pdf.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      if (_hasCustomBytesRenderer) {
        return _CallbackRenderSession(
          (int pageNumber) => _renderer(bytes, pageNumber),
        );
      }
      return PdfiumRenderSession(bytes: bytes);
    }
    final path = pdf.filePath;
    if (path != null && path.isNotEmpty) {
      if (_hasCustomFileRenderer) {
        return _CallbackRenderSession(
          (int pageNumber) => _fileRenderer(path, pageNumber),
        );
      }
      return PdfiumRenderSession(filePath: path);
    }
    return null;
  }

  Future<Uint8List> renderPage(ImportedPdf pdf, int pageNumber) async {
    if (pageNumber < 1 || pageNumber > pdf.pageCount) {
      throw RangeError('Invalid PDF page');
    }
    Uint8List raw;
    final customPreview = _previewRenderer;
    if (customPreview != null && !pdf.canRenderPages) {
      raw = await customPreview(pdf, pageNumber);
    } else if (pdf.bytes != null && pdf.bytes!.isNotEmpty) {
      raw = await _renderer(pdf.bytes!, pageNumber);
    } else if (pdf.filePath != null && pdf.filePath!.isNotEmpty) {
      raw = await _fileRenderer(pdf.filePath!, pageNumber);
    } else {
      throw const PdfImportException(
        'PDF source is unavailable. Please import the file again.',
      );
    }
    return compressPageImageForAi(raw);
  }

  /// Extracts text for a single selected page on demand (including pages >120
  /// or medium-large textbook files) without touching AI quota.
  Future<String> extractSinglePageText(
    ImportedPdf pdf,
    int pageNumber,
  ) async {
    if (pageNumber < 1 || pageNumber > pdf.pageCount) return '';
    for (final p in pdf.pages) {
      if (p.pageNumber == pageNumber && p.hasText) {
        return p.text.trim();
      }
    }
    Uint8List? sourceBytes = pdf.bytes;
    if (sourceBytes == null &&
        !kIsWeb &&
        pdf.filePath != null &&
        pdf.filePath!.isNotEmpty) {
      try {
        final f = File(pdf.filePath!);
        if (await f.exists()) {
          final len = await f.length();
          // Extract single-page embedded text locally when file fits safely.
          if (len > 0 && len <= 45 * 1024 * 1024) {
            sourceBytes = await f.readAsBytes();
          }
        }
      } catch (_) {
        return '';
      }
    }
    if (sourceBytes == null || sourceBytes.isEmpty) return '';
    PdfDocument? doc;
    try {
      doc = PdfDocument(inputBytes: sourceBytes);
      if (pageNumber > doc.pages.count) return '';
      final text = PdfTextExtractor(doc)
          .extractText(
            startPageIndex: pageNumber - 1,
            endPageIndex: pageNumber - 1,
          )
          .trim();
      return text;
    } catch (_) {
      return '';
    } finally {
      doc?.dispose();
    }
  }

  /// Compresses a rendered page PNG into a fast, crisp AI-ready JPEG (~180 KB
  /// instead of 2–3 MB PNG) while preserving tiny placeholder test images.
  static Uint8List compressPageImageForAi(Uint8List rawBytes) {
    if (rawBytes.lengthInBytes < 32 * 1024) return rawBytes;
    try {
      final prepared = SmartImagePreprocessor.prepareBytes(
        rawBytes,
        preset: ImagePrepPreset.forMode(ImagePrepMode.aiFast),
      );
      if (prepared.width <= 1 && prepared.height <= 1) return rawBytes;
      return prepared.bytes.lengthInBytes < rawBytes.lengthInBytes
          ? prepared.bytes
          : rawBytes;
    } catch (_) {
      return rawBytes;
    }
  }

  /// Returns `null` when the student cancels the picker.
  Future<ImportedPdf?> pickAndExtract({
    int maxPages = kDefaultMaxPages,
  }) async {
    final files = await _picker();
    if (files.isEmpty) return null;
    final PlatformFile file = files.first;

    if (!kIsWeb && file.path != null && file.path!.isNotEmpty) {
      final diskFile = File(file.path!);
      if (await diskFile.exists()) {
        final len = await diskFile.length();
        if (len == 0) {
          throw const PdfImportException('The file could not be read.');
        }
        if (len > kDirectParseThresholdBytes) {
          return openFromFile(
            file.path!,
            fileName: file.name,
            maxPages: maxPages,
          );
        }
        final bytes = await diskFile.readAsBytes();
        return extractFromBytes(
          bytes,
          fileName: file.name,
          filePath: file.path,
          maxPages: maxPages,
        );
      }
    }

    final Uint8List bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw const PdfImportException('The file could not be read.');
    }
    return extractFromBytes(
      bytes,
      fileName: file.name,
      filePath: file.path,
      maxPages: maxPages,
    );
  }

  /// Reopens a PDF from a local path (including 100+ MB shelf-saved textbooks).
  Future<ImportedPdf> openFromFile(
    String filePath, {
    String? fileName,
    String? shelfBookId,
    int maxPages = kDefaultMaxPages,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw const PdfImportException('Saved PDF file was not found on device.');
    }
    final size = await file.length();
    if (size <= 0) {
      throw const PdfImportException('The file could not be read.');
    }
    final resolvedName = fileName ??
        filePath.split(Platform.pathSeparator).lastWhere(
              (s) => s.isNotEmpty,
              orElse: () => 'book.pdf',
            );

    if (size <= kDirectParseThresholdBytes) {
      final bytes = await file.readAsBytes();
      return extractFromBytes(
        bytes,
        fileName: resolvedName,
        filePath: filePath,
        shelfBookId: shelfBookId,
        maxPages: maxPages,
      );
    }

    final total = await _filePageCounter(filePath);
    if (total <= 0 || total > maxPages) {
      throw PdfImportException(
        'Please choose a PDF with 1–$maxPages pages. This PDF has $total pages.',
      );
    }
    final pages = List<PdfPageText>.generate(
      total,
      (i) => PdfPageText(pageNumber: i + 1, text: ''),
      growable: false,
    );
    return ImportedPdf(
      fileName: resolvedName,
      pageCount: total,
      pages: pages,
      filePath: filePath,
      shelfBookId: shelfBookId,
    );
  }

  ImportedPdf extractFromBytes(
    Uint8List bytes, {
    required String fileName,
    String? filePath,
    String? shelfBookId,
    int maxPages = kDefaultMaxPages,
  }) {
    // For huge byte buffers (>15 MB, e.g. on Web), skip eager full-document
    // text extraction after page 120 so UI never freezes.
    PdfDocument? document;
    try {
      document = PdfDocument(inputBytes: bytes);
      final int total = document.pages.count;
      if (total == 0 || total > maxPages) {
        throw PdfImportException(
          'Please choose a PDF with 1–$maxPages pages. This PDF has $total pages.',
        );
      }
      final int textExtractLimit =
          bytes.lengthInBytes > kDirectParseThresholdBytes
              ? (total < 120 ? total : 120)
              : total;
      final PdfTextExtractor extractor = PdfTextExtractor(document);
      final pages = <PdfPageText>[];
      for (int i = 0; i < total; i++) {
        if (i >= textExtractLimit) {
          pages.add(PdfPageText(pageNumber: i + 1, text: ''));
          continue;
        }
        try {
          final text =
              extractor.extractText(startPageIndex: i, endPageIndex: i);
          pages.add(PdfPageText(pageNumber: i + 1, text: text));
        } catch (_) {
          pages.add(PdfPageText(pageNumber: i + 1, text: ''));
        }
      }
      return ImportedPdf(
        fileName: fileName,
        pageCount: total,
        pages: pages,
        bytes: bytes,
        filePath: filePath,
        shelfBookId: shelfBookId,
      );
    } finally {
      document?.dispose();
    }
  }
}

class _CallbackRenderSession implements PdfPageRenderSession {
  _CallbackRenderSession(this._callback);

  final Future<Uint8List> Function(int pageNumber) _callback;
  bool _closed = false;
  Future<void> _queue = Future<void>.value();

  @override
  Future<Uint8List> renderPage(
    int pageNumber, {
    double targetLongSide = 1400,
    bool Function()? isCancelled,
  }) {
    final completer = Completer<Uint8List>();
    _queue = _queue.then((_) async {
      if (_closed || (isCancelled != null && isCancelled())) {
        completer.completeError(const PdfPreviewCancelledException());
        return;
      }
      try {
        completer.complete(await _callback(pageNumber));
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  @override
  Future<void> close() async {
    _closed = true;
    await _queue.catchError((_) {});
  }
}

/// Thrown when a picked file cannot be parsed as a PDF.
class PdfImportException implements Exception {
  const PdfImportException(this.message);

  final String message;

  @override
  String toString() => 'PdfImportException: $message';
}
