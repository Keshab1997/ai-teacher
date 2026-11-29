import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart' as rx;
import 'package:syncfusion_flutter_pdf/pdf.dart';

Uint8List makePdf({bool text = true}) {
  final pdf = PdfDocument();
  for (int i = 0; i < 2; i++) {
    final page = pdf.pages.add();
    page.graphics.drawRectangle(
        brush:
            PdfSolidBrush(i == 0 ? PdfColor(255, 0, 0) : PdfColor(0, 0, 255)),
        bounds: const ui.Rect.fromLTWH(0, 0, 600, 800));
    if (text) {
      page.graphics.drawString(i == 0 ? 'FIRST PAGE ONLY' : 'SECOND PAGE ONLY',
          PdfStandardFont(PdfFontFamily.helvetica, 18),
          brush: PdfBrushes.black);
    }
  }
  final bytes = Uint8List.fromList(pdf.saveSync());
  pdf.dispose();
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('PDF list preserves page order and exact per-page text', () {
    final pdf =
        PdfImportService().extractFromBytes(makePdf(), fileName: 'book.pdf');
    expect(pdf.pages.length, 2);
    expect(pdf.pages[0].pageNumber, 1);
    expect(pdf.pages[1].pageNumber, 2);
    expect(pdf.pages[0].text, contains('FIRST PAGE ONLY'));
    expect(pdf.pages[0].text, isNot(contains('SECOND PAGE ONLY')));
    expect(pdf.pages[1].text, contains('SECOND PAGE ONLY'));
    expect(
        () => PdfImportService()
            .extractFromBytes(makePdf(), fileName: 'book.pdf', maxPages: 1),
        throwsA(isA<PdfImportException>()));
  });

  test('selected scanned PDF page renders locally to PNG, not the full file',
      () async {
    rx.Pdfrx.cacheDirectoryPath = Directory.systemTemp.path;
    final service = PdfImportService();
    final pdf =
        service.extractFromBytes(makePdf(text: false), fileName: 'scan.pdf');
    expect(pdf.pages[1].hasText, isFalse);
    final png = await service.renderPage(pdf, 2);
    expect(png.take(4), <int>[137, 80, 78, 71]);
    final codec = await ui.instantiateImageCodec(png);
    final image = (await codec.getNextFrame()).image;
    try {
      final rgba =
          (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final center = ((image.height ~/ 2) * image.width + image.width ~/ 2) * 4;
      expect(rgba.getUint8(center), lessThan(30));
      expect(rgba.getUint8(center + 2), greaterThan(220));
      expect(image.width, lessThanOrEqualTo(1601));
      expect(image.height, lessThanOrEqualTo(1601));
    } finally {
      image.dispose();
      codec.dispose();
    }
  });

  test('renderer receives only the requested PDF index and failures propagate',
      () async {
    int? selected;
    final service = PdfImportService(renderer: (_, page) async {
      selected = page;
      return Uint8List.fromList(<int>[1, 2]);
    });
    final pdf = service.extractFromBytes(makePdf(), fileName: 'book.pdf');
    await service.renderPage(pdf, 2);
    expect(selected, 2);
    await expectLater(service.renderPage(pdf, 3), throwsRangeError);
  });
}
