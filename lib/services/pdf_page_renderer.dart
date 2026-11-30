import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart' as rx;

Future<Uint8List> _renderDocumentPage(
  rx.PdfDocument document,
  int pageNumber, {
  double targetLongSide = 1600,
}) async {
  if (pageNumber < 1 || pageNumber > document.pages.length) {
    throw RangeError('Invalid PDF page');
  }
  final page = document.pages[pageNumber - 1];
  final longestSide = math.max(page.width, page.height);
  final scale = longestSide <= 0 ? 2.0 : targetLongSide / longestSide;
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

/// Reusable, serialized PDF page rendering session for one open book.
///
/// Keeps a single native PDFium document handle open while the student browses
/// pages so scrolling through a 300-page textbook renders crisp page previews
/// in milliseconds without reopening the file on every card.
abstract interface class PdfPageRenderSession {
  Future<Uint8List> renderPage(
    int pageNumber, {
    double targetLongSide = 1400,
    bool Function()? isCancelled,
  });

  Future<void> close();
}

/// Exception thrown when an off-screen page preview request is cancelled before
/// native rendering starts.
class PdfPreviewCancelledException implements Exception {
  const PdfPreviewCancelledException();
}

/// Native PDFium-backed [PdfPageRenderSession] supporting both in-memory bytes
/// and large streaming textbook files on disk.
class PdfiumRenderSession implements PdfPageRenderSession {
  PdfiumRenderSession({
    this.bytes,
    this.filePath,
  }) : assert(
          (bytes != null && bytes.isNotEmpty) ||
              (filePath != null && filePath.isNotEmpty),
          'Either bytes or filePath must be provided',
        );

  final Uint8List? bytes;
  final String? filePath;

  rx.PdfDocument? _document;
  bool _closed = false;
  Future<void> _queue = Future<void>.value();

  Future<rx.PdfDocument> _ensureOpen() async {
    if (_closed) {
      throw const PdfPreviewCancelledException();
    }
    final existing = _document;
    if (existing != null) return existing;
    await rx.pdfrxFlutterInitialize();
    if (_closed) {
      throw const PdfPreviewCancelledException();
    }
    final opened = (bytes != null && bytes!.isNotEmpty)
        ? await rx.PdfDocument.openData(bytes!)
        : await rx.PdfDocument.openFile(filePath!);
    if (_closed) {
      await opened.dispose();
      throw const PdfPreviewCancelledException();
    }
    _document = opened;
    return opened;
  }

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
        final doc = await _ensureOpen();
        if (_closed || (isCancelled != null && isCancelled())) {
          completer.completeError(const PdfPreviewCancelledException());
          return;
        }
        final rendered = await _renderDocumentPage(
          doc,
          pageNumber,
          targetLongSide: targetLongSide,
        );
        completer.complete(rendered);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _queue.catchError((_) {});
    final doc = _document;
    _document = null;
    if (doc != null) {
      await doc.dispose();
    }
  }
}

/// Renders only the selected page from in-memory PDF bytes.
Future<Uint8List> renderPdfPage(
  Uint8List bytes,
  int pageNumber, {
  double targetLongSide = 1600,
}) async {
  await rx.pdfrxFlutterInitialize();
  final document = await rx.PdfDocument.openData(bytes);
  try {
    return await _renderDocumentPage(
      document,
      pageNumber,
      targetLongSide: targetLongSide,
    );
  } finally {
    await document.dispose();
  }
}

/// Streams and renders only the selected page directly from a local file path,
/// enabling 100–300 MB+ textbook PDFs without loading the whole file into RAM.
Future<Uint8List> renderPdfPageFromFile(
  String filePath,
  int pageNumber, {
  double targetLongSide = 1600,
}) async {
  await rx.pdfrxFlutterInitialize();
  final document = await rx.PdfDocument.openFile(filePath);
  try {
    return await _renderDocumentPage(
      document,
      pageNumber,
      targetLongSide: targetLongSide,
    );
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
