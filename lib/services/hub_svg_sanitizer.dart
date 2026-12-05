import 'package:xml/xml.dart';

import 'hub_svg_glyphs.dart';

/// The safe remains of a free SVG drawing Madam wrote herself.
class HubSvgClean {
  const HubSvgClean({
    required this.svg,
    this.title = '',
    this.droppedLabels = 0,
  });

  /// The sanitised markup — the only thing `SvgPicture.string` ever sees.
  final String svg;

  /// The drawing's `<title>`, if it had one.
  final String title;

  /// Labels that could not be placed without sitting on another label.
  final int droppedLabels;
}

/// What Madam may draw when she writes the SVG herself.
///
/// The markup is untrusted input: it is parsed with the XML parser, rebuilt
/// from an allow-list of shapes and attributes, its labels are measured
/// (approximately, with the same fonts the app draws them in) so that none
/// runs off the canvas or sits on another label, and every character the
/// bundled fonts cannot draw is removed. Nothing else from the original
/// survives — no scripts, styles, markers, images, ids or event handlers.
class HubSvgSanitizer {
  HubSvgSanitizer._();

  static const int maxChars = 12000;
  static const int maxElements = 400;
  static const int maxLabels = 60;
  static const double defaultWidth = 420;
  static const double defaultHeight = 240;
  static const double margin = 2;

  static const String defaultText = '#263238';
  static const String defaultStroke = '#37474F';
  static const String defaultFill = '#B0BEC5';

  static const Set<String> _shapes = <String>{
    'g',
    'rect',
    'circle',
    'ellipse',
    'line',
    'polyline',
    'polygon',
    'path',
    'text',
  };

  /// Sanitises [raw]; null when nothing drawable is left.
  static HubSvgClean? clean(String raw) {
    final src = _trimToSvg(raw);
    if (src.isEmpty || src.length > maxChars) return null;
    XmlDocument doc;
    try {
      doc = XmlDocument.parse(_escapeAmpersands(src));
    } catch (_) {
      return null;
    }
    final root = doc.rootElement;
    if (root.name.local.toLowerCase() != 'svg') return null;
    final (w, h) = _viewBox(root);

    final shapes = <String>[];
    final labels = <_Label>[];
    final budget = _Budget();
    var title = '';
    for (final child in root.children.whereType<XmlElement>()) {
      final tag = child.name.local.toLowerCase();
      if (tag == 'title' && title.isEmpty) {
        title = _short(_text(child.innerText), 60);
        continue;
      }
      if (tag == 'desc' || tag == 'metadata') continue;
      _walk(child, const _Ctx(), shapes, labels, budget, w, h);
    }
    if (shapes.isEmpty && labels.isEmpty) return null;

    var dropped = 0;
    for (var i = 0; i < labels.length; i++) {
      final t = labels[i];
      t.fit(w, h);
      var guard = 0;
      while (guard++ < 10 && _hits(labels, i)) {
        t.y += t.size * 1.65;
      }
      if (_hits(labels, i) || t.bottom > h - margin) {
        t.alive = false;
        dropped++;
      }
    }
    if (shapes.isEmpty && labels.every((l) => !l.alive)) return null;

    final open = _f(w);
    final high = _f(h);
    final sb = StringBuffer()
      ..write(
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $open $high">');
    for (final s in shapes) {
      sb.write(s);
    }
    for (final t in labels) {
      if (!t.alive) continue;
      final body = _escape(t.text);
      final tx = _f(t.x);
      final ty = _f(t.y);
      final ts = _f(t.size);
      sb.write('<text x="$tx" y="$ty" font-family="$kHubSvgFontFamily" '
          'font-size="$ts"${t.bold ? ' font-weight="bold"' : ''} '
          'fill="${t.fill}">$body</text>');
    }
    sb.write('</svg>');
    return HubSvgClean(
        svg: sb.toString(), title: title, droppedLabels: dropped);
  }

  // ---- input preparation ---------------------------------------------------

  /// Everything from the first `<svg` to the last `</svg>`; XML forbids the
  /// control characters removed on the way.
  static String _trimToSvg(String raw) {
    var s = raw.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
    final a = s.indexOf('<svg');
    if (a < 0) return '';
    final b = s.lastIndexOf('</svg>');
    s = b >= a ? s.substring(a, b + 6) : s.substring(a);
    return s.trim();
  }

  /// A bare `&` (R&D) is not XML — escape only the ones that are not
  /// already entities.
  static String _escapeAmpersands(String s) => s.replaceAll(
        RegExp(r'&(?!amp;|lt;|gt;|quot;|apos;|#\d+;|#x[0-9A-Fa-f]+;)'),
        '&amp;',
      );

  static (double, double) _viewBox(XmlElement root) {
    final raw = root.getAttribute('viewBox') ?? root.getAttribute('viewbox');
    final parts = (raw ?? '')
        .split(RegExp(r'[\s,]+'))
        .where((p) => p.isNotEmpty)
        .toList();
    final w = parts.length > 2 ? _number(parts[2]) : null;
    final h = parts.length > 3 ? _number(parts[3]) : null;
    if (w == null ||
        h == null ||
        w < 40 ||
        h < 40 ||
        w > 2000 ||
        h > 2000 ||
        w / h > 4 ||
        h / w > 4) {
      return (defaultWidth, defaultHeight);
    }
    return (w, h);
  }

  // ---- attribute parsers ---------------------------------------------------

  static final RegExp _numRe = RegExp(r'^-?\d+(?:\.\d+)?$');

  /// A plain number, `px` allowed; null for anything else (%, em, auto…).
  static double? _number(String? raw) {
    if (raw == null) return null;
    var s = raw.trim();
    if (s.endsWith('px')) s = s.substring(0, s.length - 2).trim();
    if (!_numRe.hasMatch(s)) return null;
    final v = double.tryParse(s);
    if (v == null || !v.isFinite || v.abs() > 5000) return null;
    return v;
  }

  static final RegExp _hex3 = RegExp(r'^#([0-9A-Fa-f]{3})$');
  static final RegExp _hex6 = RegExp(r'^#([0-9A-Fa-f]{6})$');
  static final RegExp _hex8 = RegExp(r'^#([0-9A-Fa-f]{8})$');
  static final RegExp _rgb =
      RegExp(r'^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*'
          r'(?:,\s*(?:0|1|0?\.\d+)\s*)?\)$');

  /// `none`, a hex colour, or rgb() as hex; null for names, gradients, url().
  static String? _color(String? raw) {
    final s = (raw ?? '').trim();
    final low = s.toLowerCase();
    if (low == 'none' || low == 'transparent') return 'none';
    // Matched case-insensitively, kept as written.
    if (_hex6.hasMatch(low)) return s.substring(0, 7);
    if (_hex8.hasMatch(low)) return s.substring(0, 9);
    if (_hex3.hasMatch(low)) {
      final d = s.substring(1, 4);
      return '#${d[0]}${d[0]}${d[1]}${d[1]}${d[2]}${d[2]}';
    }
    final m = _rgb.firstMatch(low);
    if (m != null) {
      final r = _hexByte(int.parse(m[1]!));
      final g = _hexByte(int.parse(m[2]!));
      final b = _hexByte(int.parse(m[3]!));
      return '#$r$g$b';
    }
    return null;
  }

  static String _hexByte(int v) =>
      (v > 255 ? 255 : v).toRadixString(16).toUpperCase().padLeft(2, '0');

  static final RegExp _unitRe = RegExp(r'^(?:0|1|0?\.\d+)$');

  static String? _unit(String? raw) {
    final s = (raw ?? '').trim();
    if (!_unitRe.hasMatch(s)) return null;
    return _f(double.parse(s));
  }

  static final RegExp _tfCall = RegExp(r'([a-zA-Z]+)\s*\(([^)]*)\)');
  static final RegExp _tfFn =
      RegExp(r'^(translate|rotate|scale|skewX|skewY|matrix)$');

  /// A transform list made only of translate/rotate/scale/skew/matrix with
  /// numeric arguments — or null.
  static String? _transform(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty || s.length > 200) return null;
    if ('('.allMatches(s).length != ')'.allMatches(s).length) return null;
    final calls = _tfCall.allMatches(s).toList();
    if (calls.isEmpty) return null;
    // Nothing but the calls: no stray text, no second transform list.
    var rest = s;
    for (final m in calls.reversed) {
      rest = rest.replaceRange(m.start, m.end, '');
    }
    if (rest.trim().isNotEmpty) return null;
    final parts = <String>[];
    for (final m in calls) {
      final fn = m.group(1)!;
      if (!_tfFn.hasMatch(fn)) return null;
      final args = m
          .group(2)!
          .split(RegExp(r'[\s,]+'))
          .where((a) => a.isNotEmpty)
          .map(_number)
          .toList();
      if (args.any((a) => a == null)) return null;
      final n = args.length;
      final ok = (fn == 'translate' && (n == 1 || n == 2)) ||
          (fn == 'rotate' && n >= 1 && n <= 3) ||
          (fn == 'scale' && (n == 1 || n == 2)) ||
          ((fn == 'skewX' || fn == 'skewY') && n == 1) ||
          (fn == 'matrix' && n == 6);
      if (!ok) return null;
      final nums = args.map((a) => _f(a!)).join(',');
      parts.add('$fn($nums)');
    }
    return parts.join(' ');
  }

  static String? _points(String? raw, {required int min}) {
    final nums = (raw ?? '')
        .split(RegExp(r'[\s,]+'))
        .where((p) => p.isNotEmpty)
        .map(_number)
        .toList();
    if (nums.length < min * 2 || nums.length.isOdd || nums.length > 400) {
      return null;
    }
    if (nums.any((n) => n == null)) return null;
    final pts = <String>[];
    for (var i = 0; i + 1 < nums.length; i += 2) {
      final x = _f(nums[i]!);
      final y = _f(nums[i + 1]!);
      pts.add('$x,$y');
    }
    return pts.join(' ');
  }

  static final RegExp _pathChars = RegExp(r'^[MmLlHhVvCcSsQqTtAaZz0-9.,\s-]+$');

  static String? _path(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty || s.length > 2000) return null;
    if (!s.startsWith('M') && !s.startsWith('m')) return null;
    if (!_pathChars.hasMatch(s)) return null;
    return s.replaceAll(RegExp(r'\s+'), ' ');
  }

  static final RegExp _dashRe = RegExp(r'^[\d.,\s]{1,40}$');

  static String? _dash(String? raw) {
    final s = (raw ?? '').trim();
    if (!_dashRe.hasMatch(s) || !s.contains(RegExp(r'\d'))) return null;
    return s.replaceAll(RegExp(r'\s+'), ' ');
  }

  // ---- text ----------------------------------------------------------------

  /// Draw-able characters only: arrows become ASCII, special spaces are
  /// ordinary spaces, whitespace collapses, what the fonts lack is dropped.
  static String _text(String raw) {
    final sb = StringBuffer();
    for (final r in raw.runes) {
      if (r == 0xA0 || r == 0x2007 || r == 0x202F || r == 0x3000) {
        sb.write(' ');
        continue;
      }
      if (r == 0xFEFF) continue;
      switch (r) {
        case 0x2192:
          sb.write('->');
          continue;
        case 0x2190:
          sb.write('<-');
          continue;
        case 0x2194:
          sb.write('<->');
          continue;
        case 0x21D2:
          sb.write('=>');
          continue;
      }
      if (r == 0x200C || r == 0x200D || hubSvgGlyphAvailable(r)) {
        sb.writeCharCode(r);
      }
    }
    return _collapse(sb.toString());
  }

  static String _collapse(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _short(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max - 1).trimRight()}…';

  static String _escape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static bool _bnNarrow(int r) =>
      (r >= 0x09BE && r <= 0x09CC) ||
      r == 0x09CD ||
      r == 0x09D7 ||
      (r >= 0x09E2 && r <= 0x09E3) ||
      r == 0x09FE ||
      r == 0x093C ||
      r == 0x200C ||
      r == 0x200D;

  /// Width of [s] in SVG units, a little on the generous side so that a
  /// label is never judged to fit when it does not.
  static double _estimateWidth(String s, double size) {
    var em = 0.0;
    for (final r in s.runes) {
      if (r == 0x20) {
        em += 0.28;
      } else if (r >= 0x0980 && r <= 0x09FF) {
        em += _bnNarrow(r) ? 0.05 : 0.62;
      } else if (r >= 0x30 && r <= 0x39) {
        em += 0.56;
      } else if (r >= 0x41 && r <= 0x5A) {
        em += 0.66;
      } else if (r >= 0x61 && r <= 0x7A) {
        em += 0.54;
      } else if (r < 0x250) {
        em += 0.5;
      } else {
        em += 0.7;
      }
    }
    return em * size * 1.1;
  }

  // ---- the tree walk -------------------------------------------------------

  static void _walk(
    XmlElement el,
    _Ctx ctx,
    List<String> shapes,
    List<_Label> labels,
    _Budget budget,
    double w,
    double h,
  ) {
    final tag = el.name.local.toLowerCase();
    if (tag == 'title' || tag == 'desc' || tag == 'metadata') return;
    if (!_shapes.contains(tag)) return;
    if (tag == 'g') {
      final t = _transform(el.getAttribute('transform'));
      var next = ctx;
      if (t != null) {
        next = ctx.apply(t, chain: ctx.chain.isEmpty ? t : '${ctx.chain} $t');
      }
      next = next.copyWith(
        fill: _color(el.getAttribute('fill')) ?? next.fill,
        stroke: _color(el.getAttribute('stroke')) ?? next.stroke,
        strokeWidth:
            _number(el.getAttribute('stroke-width')) ?? next.strokeWidth,
      );
      for (final child in el.children.whereType<XmlElement>()) {
        _walk(child, next, shapes, labels, budget, w, h);
      }
      return;
    }
    if (tag == 'text') {
      if (!ctx.textAllowed || labels.length >= maxLabels) return;
      final label = _label(el, ctx);
      if (label != null) labels.add(label);
      return;
    }
    if (budget.elements >= maxElements) return;
    final line = _shape(el, tag, ctx, w, h);
    if (line != null) {
      budget.elements++;
      shapes.add(line);
    }
  }

  static _Label? _label(XmlElement el, _Ctx ctx) {
    final raw = el.descendants.whereType<XmlText>().map((t) => t.value).join();
    final s = _text(raw);
    if (s.isEmpty) return null;
    var size = _number(el.getAttribute('font-size')) ?? 11;
    // Never below 9: the card is about 300 px wide on a phone.
    size = size.clamp(9.0, 16.0).toDouble();
    final weight = (el.getAttribute('font-weight') ?? '').trim().toLowerCase();
    final bold = weight == 'bold' ||
        weight == 'bolder' ||
        (int.tryParse(weight) ?? 0) >= 600;
    final anchorIn =
        (el.getAttribute('text-anchor') ?? '').trim().toLowerCase();
    final anchor =
        anchorIn == 'middle' || anchorIn == 'end' ? anchorIn : 'start';
    return _Label(
      text: s,
      x: (_number(el.getAttribute('x')) ?? 0) * ctx.scale + ctx.tx,
      y: (_number(el.getAttribute('y')) ?? 12) * ctx.scale + ctx.ty,
      size: size * ctx.scale,
      bold: bold,
      anchor: anchor,
      fill: _readable(_color(el.getAttribute('fill')) ?? defaultText),
    );
  }

  /// Labels sit on the card's light background, so a colour chosen for a
  /// dark scene — white, pale grey, orange — becomes the default ink.
  static String _readable(String fill) {
    if (fill == 'none') return defaultText;
    if (fill.length < 7 || !fill.startsWith('#')) return fill;
    final r = int.tryParse(fill.substring(1, 3), radix: 16);
    final g = int.tryParse(fill.substring(3, 5), radix: 16);
    final b = int.tryParse(fill.substring(5, 7), radix: 16);
    if (r == null || g == null || b == null) return fill;
    final lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
    return lum > 0.55 ? defaultText : fill;
  }

  static String? _shape(
      XmlElement el, String tag, _Ctx ctx, double w, double h) {
    double? num(String k) => _number(el.getAttribute(k));
    final a = <String, String>{};
    switch (tag) {
      case 'rect':
        final width = num('width'), height = num('height');
        if (width == null || height == null || width <= 0 || height <= 0) {
          return null;
        }
        // A rectangle that is really the background — a navy "space" scene —
        // goes: the card is light, and everything else was drawn for dark.
        if (width * height >= 0.8 * w * h) return null;
        a['x'] = _f(num('x') ?? 0);
        a['y'] = _f(num('y') ?? 0);
        a['width'] = _f(width);
        a['height'] = _f(height);
        final rx = num('rx'), ry = num('ry');
        if (rx != null && rx > 0) a['rx'] = _f(rx);
        if (ry != null && ry > 0) a['ry'] = _f(ry);
      case 'circle':
        final r = num('r');
        if (r == null || r <= 0) return null;
        a['cx'] = _f(num('cx') ?? 0);
        a['cy'] = _f(num('cy') ?? 0);
        a['r'] = _f(r);
      case 'ellipse':
        final rx = num('rx'), ry = num('ry');
        if (rx == null || ry == null || rx <= 0 || ry <= 0) return null;
        a['cx'] = _f(num('cx') ?? 0);
        a['cy'] = _f(num('cy') ?? 0);
        a['rx'] = _f(rx);
        a['ry'] = _f(ry);
      case 'line':
        final x1 = num('x1'), y1 = num('y1'), x2 = num('x2'), y2 = num('y2');
        if (x1 == null || y1 == null || x2 == null || y2 == null) return null;
        a['x1'] = _f(x1);
        a['y1'] = _f(y1);
        a['x2'] = _f(x2);
        a['y2'] = _f(y2);
      case 'polyline':
      case 'polygon':
        final pts =
            _points(el.getAttribute('points'), min: tag == 'polygon' ? 3 : 2);
        if (pts == null) return null;
        a['points'] = pts;
      case 'path':
        final d = _path(el.getAttribute('d'));
        if (d == null) return null;
        a['d'] = d;
      default:
        return null;
    }

    // Paint: a group's fill/stroke is inherited; a line or polyline is
    // stroked, everything else is filled unless it says otherwise.
    final strokeOnly = tag == 'line' || tag == 'polyline';
    final fill = _color(el.getAttribute('fill')) ?? ctx.fill;
    final stroke = _color(el.getAttribute('stroke')) ?? ctx.stroke;
    final swRaw = _number(el.getAttribute('stroke-width')) ?? ctx.strokeWidth;
    final sw = swRaw == null
        ? (strokeOnly ? 1.5 : 1.0)
        : swRaw.clamp(0.3, 8.0).toDouble();
    final String fillOut;
    final String? strokeOut;
    if (strokeOnly) {
      fillOut = 'none';
      strokeOut = stroke ?? defaultStroke;
    } else if (fill == null && stroke == null) {
      fillOut = defaultFill;
      strokeOut = null;
    } else {
      fillOut = fill ?? 'none';
      strokeOut = stroke;
    }
    a['fill'] = fillOut;
    final inked = strokeOut != null && strokeOut != 'none';
    if (inked) {
      a['stroke'] = strokeOut;
      a['stroke-width'] = _f(sw);
    }
    final dash = _dash(el.getAttribute('stroke-dasharray'));
    if (dash != null && inked) {
      a['stroke-dasharray'] = dash;
    }
    for (final k in <String>['stroke-linecap', 'stroke-linejoin']) {
      final v = (el.getAttribute(k) ?? '').trim().toLowerCase();
      if (const <String>['butt', 'round', 'square', 'miter', 'bevel']
          .contains(v)) {
        a[k] = v;
      }
    }
    for (final k in <String>['opacity', 'fill-opacity', 'stroke-opacity']) {
      final v = _unit(el.getAttribute(k));
      if (v != null) a[k] = v;
    }
    final own = _transform(el.getAttribute('transform'));
    final full = ctx.chain.isEmpty
        ? (own ?? '')
        : own == null
            ? ctx.chain
            : '${ctx.chain} $own';
    if (full.isNotEmpty) a['transform'] = full;

    final attrs = a.entries.map((e) => '${e.key}="${e.value}"').join(' ');
    return '<$tag $attrs/>';
  }

  static bool _hits(List<_Label> all, int i) {
    final t = all[i];
    for (var j = 0; j < i; j++) {
      final o = all[j];
      if (!o.alive) continue;
      if (o.left < t.left + t.width - 0.5 &&
          t.left < o.left + o.width - 0.5 &&
          o.top < t.bottom - 0.5 &&
          t.top < o.bottom - 0.5) {
        return true;
      }
    }
    return false;
  }

  /// A number as SVG likes it: no trailing zeros, at most two decimals.
  static String _f(double v) {
    final r = v.roundToDouble();
    if (r == v) return r.toInt().toString();
    final one = v.toStringAsFixed(1);
    if ((double.parse(one) - v).abs() < 1e-6) return one;
    return v.toStringAsFixed(2);
  }
}

class _Budget {
  int elements = 0;
}

/// Where in the tree an element sits: the translate/scale of the groups
/// above it (for placing labels) and their transform text (so a shape can
/// carry the whole chain itself once the groups are flattened away).
class _Ctx {
  const _Ctx({
    this.tx = 0,
    this.ty = 0,
    this.scale = 1,
    this.textAllowed = true,
    this.chain = '',
    this.fill,
    this.stroke,
    this.strokeWidth,
  });

  final double tx;
  final double ty;
  final double scale;
  final bool textAllowed;
  final String chain;
  final String? fill;
  final String? stroke;
  final double? strokeWidth;

  /// Moved by a validated transform list. Labels cannot follow a rotate,
  /// skew, matrix or non-uniform scale, so they are switched off under one.
  _Ctx apply(String transform, {required String chain}) {
    var tx = this.tx, ty = this.ty, scale = this.scale, textOk = textAllowed;
    for (final m in RegExp(r'([a-zA-Z]+)\(([^)]*)\)').allMatches(transform)) {
      final args = m.group(2)!.split(',').map(double.parse).toList();
      switch (m.group(1)) {
        case 'translate':
          tx += args[0] * scale;
          if (args.length > 1) ty += args[1] * scale;
        case 'scale':
          if (args.length > 1 && args[0] != args[1]) {
            textOk = false;
          } else {
            scale *= args[0];
          }
        default:
          textOk = false;
      }
    }
    return _Ctx(
      tx: tx,
      ty: ty,
      scale: scale,
      textAllowed: textOk,
      chain: chain,
      fill: fill,
      stroke: stroke,
      strokeWidth: strokeWidth,
    );
  }

  _Ctx copyWith({
    required String? fill,
    required String? stroke,
    required double? strokeWidth,
  }) =>
      _Ctx(
        tx: tx,
        ty: ty,
        scale: scale,
        textAllowed: textAllowed,
        chain: chain,
        fill: fill,
        stroke: stroke,
        strokeWidth: strokeWidth,
      );
}

/// A label with its estimated box, moved by the sanitizer until it fits.
class _Label {
  _Label({
    required this.text,
    required this.x,
    required this.y,
    required this.size,
    required this.bold,
    required this.anchor,
    required this.fill,
  }) {
    if (text.length > 80) text = HubSvgSanitizer._short(text, 80);
    width = HubSvgSanitizer._estimateWidth(text, size);
    left = _leftFor(anchor);
  }

  String text;
  double x;
  double y;
  final double size;
  final bool bold;
  String anchor;
  final String fill;
  late double width;
  late double left;
  bool alive = true;

  /// Bangla glyphs are tall (matras above and below): the box is 1.6 em.
  double get top => y - size * 1.15;
  double get bottom => y + size * 0.45;

  double _leftFor(String a) => a == 'middle'
      ? x - width / 2
      : a == 'end'
          ? x - width
          : x;

  /// Keeps the label inside the canvas: too wide is cut, too far right or
  /// too low is pulled back in. Afterwards it is anchored at its left edge.
  void fit(double w, double h) {
    const margin = HubSvgSanitizer.margin;
    while (width > w - 2 * margin && text.length > 1) {
      text = HubSvgSanitizer._short(text, text.length - 1);
      width = HubSvgSanitizer._estimateWidth(text, size);
    }
    left = _leftFor(anchor);
    if (left + width > w - margin) left = w - margin - width;
    if (left < margin) left = margin;
    x = left;
    anchor = 'start';
    if (bottom > h - margin) y = h - margin - size * 0.45;
    if (top < 0) y = size * 1.15;
  }
}
