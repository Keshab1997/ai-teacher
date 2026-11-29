import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart' as rx;

Future<Uint8List> _renderDocumentPage(
  rx.PdfDocument document,
  int pageNumber,
) async {
  if (pageNumber < 1 || pageNumber > document.pages.length) {
    throw RangeError('Invalid PDF page');
  }
  final page = document.pages[pageNumber - 1];
  final scale = 1600 / math.max(page.width, page.height);
  final image = await page.renderForDisplay(
    fullWidth: page.width * scale,
    fullHeight: page.height * scale,
    backgroundColor: 0xFFFFFFFF,
  );
  if (image == null) throw StateError('Page rendering failed');
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw StateError('Page encoding failed');
    return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  } finally {
    image.dispose();
  }
}

/// Renders only the selected page from in-memory PDF bytes.
Future<Uint8List> renderPdfPage(Uint8List bytes, int pageNumber) async {
  await rx.pdfrxFlutterInitialize();
  final document = await rx.PdfDocument.openData(bytes);
  try {
    return await _renderDocumentPage(document, pageNumber);
  } finally {
    await document.dispose();
  }
}

/// Streams and renders only the selected page directly from a local file path,
/// enabling 100–300 MB+ textbook PDFs without loading the whole file into RAM.
Future<Uint8List> renderPdfPageFromFile(
  String filePath,
  int pageNumber,
) async {
  await rx.pdfrxFlutterInitialize();
  final document = await rx.PdfDocument.openFile(filePath);
  try {
    return await _renderDocumentPage(document, pageNumber);
  } finally {
    await document.dispose();
  }
}

/// Reads total page count directly from a local PDF file via native PDFium
/// without copying the file into Dart heap memory.
Future<int> readPdfPageCountFromFile(String filePath) async {
  await rx.pdfrxFlutterInitialize();
  final document = await rx.PdfDocument.openFile(filePath);
  try {
    return document.pages.length;
  } finally {
    await document.dispose();
  }
}
