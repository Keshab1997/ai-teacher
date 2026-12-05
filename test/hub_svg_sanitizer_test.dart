import 'package:ai_teacher/services/hub_svg_glyphs.dart';
import 'package:ai_teacher/services/hub_svg_sanitizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

/// One SVG with everything a model tends to add that must not survive — and
/// every shape that may.
const _messy = '''
<?xml version="1.0"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 420 240" width="800" height="400">
  <title>সূর্যগ্রহণ</title>
  <desc>ignore me</desc>
  <style>.a { fill: red; }</style>
  <script>alert(1)</script>
  <defs><marker id="m"><path d="M0,0"/></marker></defs>
  <circle cx="55" cy="120" r="34" fill="#FFB300" stroke="#F57F17" stroke-width="1.5" onclick="hack()" class="a"/>
  <rect x="0" y="0" width="10" height="10" fill="url(#g)" href="http://evil.example"/>
  <line x1="86" y1="96" x2="189" y2="111" stroke="#F9A825" stroke-width="1.2" marker-end="url(#m)"/>
  <polygon points="211,109 345,97 345,143 211,131" fill="rgb(176, 190, 197)" opacity="0.55"/>
  <path d="M10 10 C 20 20, 40 20, 50 10 Z" fill="none" stroke="#333" transform="translate(5, 5) scale(2)"/>
  <path d="M10 10 L NaN" fill="none"/>
  <g transform="translate(10 20)"><text x="0" y="0" font-size="12">সূর্য</text><circle cx="5" cy="5" r="2"/></g>
  <g transform="rotate(45)"><text x="100" y="100">ঘোরানো</text></g>
  <text x="60" y="60" font-family="sans-serif" font-size="12" font-weight="700" text-anchor="middle">A → B ∴ C</text>
  <text x="380" y="100" font-size="12">একটি লম্বা লেবেল যা ডান দিকে বেরিয়ে যায়</text>
  <text x="380" y="100" font-size="12">ওপরেরটার ঠিক ওপরে</text>
  <text x="10" y="238" font-size="12">একদম নিচে</text>
  <text x="10" y="238" font-size="12">নিচেরটার ওপরে</text>
  <text x="10" y="10" font-size="99">বড়</text>
  <foreignObject><div>html</div></foreignObject>
  <image href="x.png"/>
  <animate/>
</svg>
''';

void main() {
  group('HubSvgSanitizer.clean', () {
    late HubSvgClean out;
    setUp(() => out = HubSvgSanitizer.clean(_messy)!);

    test('the result is well-formed, sized by viewBox only', () {
      final root = XmlDocument.parse(out.svg).rootElement;
      expect(root.name.local, 'svg');
      expect(root.getAttribute('viewBox'), '0 0 420 240');
      expect(root.getAttribute('width'), isNull);
      expect(root.getAttribute('height'), isNull);
    });

    test('drops scripts, styles, markers, images, events and ids', () {
      for (final bad in <String>[
        '<script',
        '<style',
        '<marker',
        '<defs',
        'onclick',
        'class=',
        'href',
        'url(',
        'red',
        '<foreignObject',
        '<image',
        '<animate',
      ]) {
        expect(out.svg, isNot(contains(bad)), reason: bad);
      }
    });

    test('keeps the shapes with their paint, normalised', () {
      expect(
          out.svg,
          contains('<circle cx="55" cy="120" r="34" fill="#FFB300" '
              'stroke="#F57F17" stroke-width="1.5"/>'));
      // fill="url(#g)" is not a colour: gone, and with no stroke the shape
      // gets the plain default fill so it stays visible.
      expect(
          out.svg,
          contains(
              '<rect x="0" y="0" width="10" height="10" fill="#B0BEC5"/>'));
      expect(
          out.svg,
          contains('<line x1="86" y1="96" x2="189" y2="111" fill="none" '
              'stroke="#F9A825" stroke-width="1.2"/>'));
      expect(out.svg, contains('fill="#B0BEC5" opacity="0.55"/>'));
      expect(out.svg, contains('transform="translate(5,5) scale(2)"'));
      // "L NaN" is not a path.
      expect('<path'.allMatches(out.svg).length, 1);
    });

    test(
        'a group is flattened: shapes carry its transform, labels its '
        'offset, and a rotated group loses its labels', () {
      expect(out.svg, contains('<text x="10" y="20"'));
      expect(out.svg,
          contains('r="2" fill="#B0BEC5" transform="translate(10,20)"/>'));
      expect(out.svg, isNot(contains('ঘোরানো')));
      expect(out.svg, isNot(contains('<g')));
    });

    test(
        'text: bundled font forced, size bounded, arrows as ASCII, '
        'unknown signs dropped', () {
      final texts = XmlDocument.parse(out.svg)
          .rootElement
          .children
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'text')
          .toList();
      expect(texts, isNotEmpty);
      for (final t in texts) {
        expect(t.getAttribute('font-family'), kHubSvgFontFamily);
        expect(
            double.parse(t.getAttribute('font-size')!), lessThanOrEqualTo(16));
        expect(t.getAttribute('font-size'), isNotNull);
        expect(t.getAttribute('text-anchor'), isNull);
      }
      final mixed = texts.firstWhere((t) => t.innerText.startsWith('A'));
      expect(mixed.innerText, 'A -> B C');
      expect(mixed.getAttribute('font-weight'), 'bold');
      // text-anchor="middle" at x=60 became a left edge that keeps the
      // middle where it was.
      expect(double.parse(mixed.getAttribute('x')!), lessThan(60));
    });

    test(
        'labels that run off the canvas are pulled in, overlapping ones '
        'are moved down or dropped', () {
      final texts = XmlDocument.parse(out.svg)
          .rootElement
          .children
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'text')
          .toList();
      double x(XmlElement t) => double.parse(t.getAttribute('x')!);
      double y(XmlElement t) => double.parse(t.getAttribute('y')!);
      for (final t in texts) {
        expect(x(t), greaterThanOrEqualTo(2));
        expect(y(t), greaterThanOrEqualTo(11));
        expect(y(t), lessThanOrEqualTo(238));
      }
      final long =
          texts.firstWhere((t) => t.innerText.startsWith('একটি লম্বা'));
      final above = texts.firstWhere((t) => t.innerText.startsWith('ওপরেরটার'));
      expect(x(long), lessThan(380));
      expect(y(above), greaterThan(y(long)));
      // Both "নিচে" labels wanted the last line; one of them had to go.
      expect(texts.where((t) => t.innerText.contains('নিচ')).length, 1);
      expect(out.droppedLabels, 1);
    });

    test('the title element is kept as the title', () {
      expect(out.title, 'সূর্যগ্রহণ');
    });
  });

  group('HubSvgSanitizer.clean rejects', () {
    test('what is not a drawing', () {
      expect(HubSvgSanitizer.clean(''), isNull);
      expect(HubSvgSanitizer.clean('hello there'), isNull);
      expect(HubSvgSanitizer.clean('<html><body><h1>x</h1></body></html>'),
          isNull);
      expect(HubSvgSanitizer.clean('<svg><script>alert(1)</script></svg>'),
          isNull);
      expect(HubSvgSanitizer.clean('<svg><rect width="0" height="5"/></svg>'),
          isNull);
      expect(HubSvgSanitizer.clean('<svg><text x="5" y="5">∴</text></svg>'),
          isNull);
      expect(HubSvgSanitizer.clean('<svg>${'x' * 20000}</svg>'), isNull);
      expect(
          HubSvgSanitizer.clean('<svg><rect width="10" ${'x' * 20000}/></svg>'),
          isNull);
    });

    test('keeps a model viewBox and falls back on a broken one', () {
      expect(
          HubSvgSanitizer.clean('<svg viewBox="0 0 400 300"><rect width="10" '
                  'height="10"/></svg>')!
              .svg
              .contains('viewBox="0 0 400 300"'),
          isTrue);
      expect(
          HubSvgSanitizer.clean('<svg viewBox="0 0 0 0"><rect width="10" '
                  'height="10"/></svg>')!
              .svg
              .contains('viewBox="0 0 420 240"'),
          isTrue);
      expect(
          HubSvgSanitizer.clean('<svg><rect width="10" height="10"/></svg>')!
              .svg
              .contains('viewBox="0 0 420 240"'),
          isTrue);
    });

    test('survives prose around the svg, a bare ampersand and control bytes',
        () {
      final out = HubSvgSanitizer.clean(
          'এই ছবিটা দেখো:\n<svg viewBox="0 0 420 240"><text x="5" y="20">'
          'R&D \u0001 ও আরো</text></svg>\nউপরের ছবিতে দেখানো হয়েছে।')!;
      expect(out.svg, contains('R&amp;D ও আরো'));
    });

    test('caps the element count', () {
      final many = StringBuffer('<svg viewBox="0 0 420 240">');
      for (var i = 0; i < 450; i++) {
        many.write('<circle r="1"/>');
      }
      many.write('</svg>');
      final out = HubSvgSanitizer.clean(many.toString())!;
      expect('<circle'.allMatches(out.svg).length, HubSvgSanitizer.maxElements);
    });

    test('idempotent: cleaning the clean output changes nothing', () {
      final once = HubSvgSanitizer.clean(_messy)!;
      final twice = HubSvgSanitizer.clean(once.svg)!;
      expect(twice.svg, once.svg);
      expect(twice.title, '');
    });
  });

  group('glyph ranges', () {
    test('cover Bangla, Latin and the maths signs the library uses', () {
      for (final r in 'কখগঘঅআ ০১২৩ ABC abc 09 .,()%/-=+°×÷−≈√²³'.runes) {
        expect(hubSvgGlyphAvailable(r), isTrue, reason: String.fromCharCode(r));
      }
    });
    test('do not cover the arrows and signs that render as tofu', () {
      for (final r in <int>[0x2192, 0x2190, 0x21D2, 0x2234, 0x2261, 0x2082]) {
        expect(hubSvgGlyphAvailable(r), isFalse,
            reason: 'U+${r.toRadixString(16)}');
      }
    });
  });
}
