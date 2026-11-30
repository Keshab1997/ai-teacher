import 'package:smart_pdf_export_kit/smart_pdf_export_kit.dart';

import '../widgets/lesson_rich_text.dart';

PdfFontPack? _cachedPdfFontPack;

/// Loads bundled static `NotoSansBengali` TTFs for PDF export so Bangla notes
/// render properly instead of turning into `????`, falling back safely to
/// [PdfFontPack.standard] in headless unit tests where font assets aren't mounted.
Future<PdfFontPack> loadTeacherPdfFontPack() async {
  if (_cachedPdfFontPack != null) return _cachedPdfFontPack!;
  try {
    final pack = await PdfFontPack.fromAssets(
      regularAssetPath: 'assets/fonts/NotoSansBengali-Regular.ttf',
      boldAssetPath: 'assets/fonts/NotoSansBengali-Bold.ttf',
    );
    _cachedPdfFontPack = pack;
    return pack;
  } catch (_) {
    return const PdfFontPack.standard();
  }
}

/// Converts LaTeX math spans and Markdown markers into clean Unicode text
/// suitable for tabular PDF cells.
String cleanLessonTextForPdf(String raw) {
  var s = raw.replaceAll('\r\n', '\n');
  s = s.replaceAllMapped(
    RegExp(r'\\\[([\s\S]+?)\\\]|\$\$([\s\S]+?)\$\$'),
    (Match m) => LessonRichText.formatIndicMathToUnicode(
      m.group(1) ?? m.group(2) ?? '',
    ),
  );
  s = s.replaceAllMapped(
    RegExp(r'\\\(([\s\S]+?)\\\)|(?<![\\\$])\$(?!\s|\$)([^\$\n]*?\S)\$(?!\d)'),
    (Match m) => LessonRichText.formatIndicMathToUnicode(
      m.group(1) ?? m.group(2) ?? '',
    ),
  );
  return s.replaceAll('**', '').trim();
}
