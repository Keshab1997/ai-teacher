import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'pdf_page_renderer.dart';

/// Text extracted from one PDF page.
class PdfPageText {
  const PdfPageText({required this.pageNumber, required this.text});

  final int pageNumber;
  final String text;

  bool get hasText => text.trim().isNotEmpty;
}

/// A picked PDF with its per-page text, ready for page-wise AI study.
class ImportedPdf {
  const ImportedPdf({
    required this.fileName,
    required this.pageCount,
    required this.pages,
    this.bytes,
  });

  final String fileName;
  final int pageCount;
  final List<PdfPageText> pages;
  final Uint8List? bytes;
}

/// Picks a PDF and pulls out its text page by page with the pure-Dart
/// Syncfusion PDF parser (no native renderer, works on Android + web).
class PdfImportService {
  PdfImportService(
      {Future<List<PlatformFile>> Function()? picker,
      Future<Uint8List> Function(Uint8List, int)? renderer})
      : _renderer = renderer ?? renderPdfPage,
        _picker = picker ??
            (() => FilePicker.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: <String>['pdf'],
                ));

  final Future<List<PlatformFile>> Function() _picker;
  final Future<Uint8List> Function(Uint8List, int) _renderer;

  Future<Uint8List> renderPage(ImportedPdf pdf, int pageNumber) async {
    final bytes = pdf.bytes;
    if (bytes == null) {
      throw const PdfImportException(
          'PDF bytes are unavailable. Please import the file again.');
    }
    if (pageNumber < 1 || pageNumber > pdf.pageCount) {
      throw RangeError('Invalid PDF page');
    }
    return _renderer(bytes, pageNumber);
  }

  /// Returns `null` when the student cancels the picker.
  Future<ImportedPdf?> pickAndExtract({int maxPages = 500}) async {
    final files = await _picker();
    if (files.isEmpty) return null;
    final PlatformFile file = files.first;
    final Uint8List bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw const PdfImportException('The file could not be read.');
    }
    return extractFromBytes(
      bytes,
      fileName: file.name,
      maxPages: maxPages,
    );
  }

  ImportedPdf extractFromBytes(
    Uint8List bytes, {
    required String fileName,
    int maxPages = 500,
  }) {
    if (bytes.lengthInBytes > 30 * 1024 * 1024) {
      throw const PdfImportException('Please choose a PDF smaller than 30 MB.');
    }
    PdfDocument? document;
    try {
      document = PdfDocument(inputBytes: bytes);
      final int total = document.pages.count;
      if (total == 0 || total > maxPages) {
        throw PdfImportException(
            'Please choose a PDF with 1–$maxPages pages. This PDF has $total pages.');
      }
      final int limit = total;
      final PdfTextExtractor extractor = PdfTextExtractor(document);
      final pages = <PdfPageText>[];
      for (int i = 0; i < limit; i++) {
        final String text;
        try {
          text = extractor.extractText(startPageIndex: i, endPageIndex: i);
        } catch (_) {
          pages.add(PdfPageText(pageNumber: i + 1, text: ''));
          continue;
        }
        pages.add(PdfPageText(pageNumber: i + 1, text: text));
      }
      return ImportedPdf(
          fileName: fileName, pageCount: total, pages: pages, bytes: bytes);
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
