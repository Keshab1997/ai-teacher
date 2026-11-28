import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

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
  });

  final String fileName;
  final int pageCount;
  final List<PdfPageText> pages;
}

/// Picks a PDF and pulls out its text page by page with the pure-Dart
/// Syncfusion PDF parser (no native renderer, works on Android + web).
class PdfImportService {
  PdfImportService({Future<FilePickerResult?> Function()? picker})
      : _picker = picker ??
            (() => FilePicker.platform.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: <String>['pdf'],
                  withData: true,
                ));

  final Future<FilePickerResult?> Function() _picker;

  /// Returns `null` when the student cancels the picker.
  Future<ImportedPdf?> pickAndExtract({int maxPages = 80}) async {
    final result = await _picker();
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final Uint8List? bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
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
    int maxPages = 80,
  }) {
    PdfDocument? document;
    try {
      document = PdfDocument(inputBytes: bytes);
      final int total = document.pages.count;
      final int limit = total < maxPages ? total : maxPages;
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
      return ImportedPdf(fileName: fileName, pageCount: total, pages: pages);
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
