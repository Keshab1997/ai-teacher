import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart' as rx;

/// Renders only the selected page locally. No PDF is uploaded by this step.
Future<Uint8List> renderPdfPage(Uint8List bytes, int pageNumber) async {
  await rx.pdfrxFlutterInitialize();
  final document = await rx.PdfDocument.openData(bytes);
  try {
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
  } finally {
    await document.dispose();
  }
}
