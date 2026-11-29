import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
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
    Future<int> Function(String)? filePageCounter,
  })  : _renderer = renderer ?? renderPdfPage,
        _fileRenderer = fileRenderer ?? renderPdfPageFromFile,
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

  final Future<List<PlatformFile>> Function() _picker;
  final Future<Uint8List> Function(Uint8List, int) _renderer;
  final Future<Uint8List> Function(String, int) _fileRenderer;
  final Future<int> Function(String) _filePageCounter;

  Future<Uint8List> renderPage(ImportedPdf pdf, int pageNumber) async {
    if (pageNumber < 1 || pageNumber > pdf.pageCount) {
      throw RangeError('Invalid PDF page');
    }
    final bytes = pdf.bytes;
    if (bytes != null) {
      return _renderer(bytes, pageNumber);
    }
    final path = pdf.filePath;
    if (path != null && path.isNotEmpty) {
      return _fileRenderer(path, pageNumber);
    }
    throw const PdfImportException(
      'PDF source is unavailable. Please import the file again.',
    );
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

/// Thrown when a picked file cannot be parsed as a PDF.
class PdfImportException implements Exception {
  const PdfImportException(this.message);

  final String message;

  @override
  String toString() => 'PdfImportException: $message';
}
