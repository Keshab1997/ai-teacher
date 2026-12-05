import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../chat_studio/hub_diagram_models.dart';
import '../theme/app_theme.dart';

/// Text styles that carry the theme's font family (and its Bangla fallback),
/// so painter-drawn labels and widget-drawn labels look the same — in the
/// app and in the screenshot harness, which loads the same fonts.
class DiagramText {
  const DiagramText(this.label, this.sub, this.small, this.tiny, this.scaler);

  factory DiagramText.of(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return DiagramText(
      t.bodyMedium!.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700),
      t.bodySmall!.copyWith(fontSize: 10.5),
      t.bodySmall!.copyWith(fontSize: 11, fontWeight: FontWeight.w700),
      t.bodySmall!.copyWith(fontSize: 10.5, fontWeight: FontWeight.w600),
      MediaQuery.textScalerOf(context),
    );
  }

  final TextStyle label;
  final TextStyle sub;
  final TextStyle small;
  final TextStyle tiny;
  final TextScaler scaler;

  /// Laid-out size of [text] in [style], wrapped at [maxWidth].
  Size measure(String text, TextStyle style, double maxWidth,
      {int maxLines = 2}) {
    if (text.isEmpty) {
      return Size.zero;
    }
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: maxLines,
      ellipsis: '…',
    )..layout(maxWidth: math.max(1, maxWidth));
    final size = tp.size;
    tp.dispose();
    return size;
  }

  /// Box chrome of `_NodeBox` in hub_diagram_card.dart: the measurement
  /// below and the widget must agree to the pixel, or a label that just
  /// fits when measured wraps one line more when drawn and the box overflows.
  static const double nodePadH = 8;
  static const double nodePadV = 10;
  static const double nodeBorder = 1;

  /// Height of a box [width] wide holding [node] (padding and border
  /// included).
  double nodeHeight(HubDiagramNode node, double width) {
    final inner = width - 2 * (nodePadH + nodeBorder);
    final l = measure(node.label, label, inner);
    final s = node.sub.isEmpty ? Size.zero : measure(node.sub, sub, inner);
    // +2: the TextPainter used by `measure` and RenderParagraph round line
    // boxes to whole pixels independently; a pixel either way must not
    // turn into yellow stripes.
    return 2 * (nodePadV + nodeBorder) +
        l.height +
        (node.sub.isEmpty ? 0 : 2 + s.height) +
        2;
  }

  /// Paints [text] centred on [center], one line, ellipsised at [maxWidth].
  void paint(Canvas canvas, String text, Offset center, TextStyle style,
      {double maxWidth = 140}) {
    if (text.isEmpty) {
      return;
    }
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
      ellipsis: '…',
      textAlign: TextAlign.center,
    )..layout(maxWidth: math.max(1, maxWidth));
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }
}

/// A polyline with an arrowhead at its end.
class DiagramArrow {
  const DiagramArrow(this.points);
  final List<Offset> points;
}

/// An arc (clockwise, radians from the +x axis) with an arrowhead at its end.
class DiagramArc {
  const DiagramArc(this.center, this.radius, this.start, this.sweep);
  final Offset center;
  final double radius;
  final double start;
  final double sweep;
}

/// A node box placed on the canvas: drawn as a widget over the connectors.
class DiagramBox {
  const DiagramBox(this.node, this.rect);
  final HubDiagramNode node;
  final Rect rect;
}

/// Draws every connector of a picture in one pass; the boxes go on top.
class DiagramConnectorPainter extends CustomPainter {
  const DiagramConnectorPainter({
    required this.arrows,
    required this.arcs,
    required this.color,
    this.stroke = 1.6,
  });

  final List<DiagramArrow> arrows;
  final List<DiagramArc> arcs;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final head = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    void arrowhead(Offset tip, Offset dir) {
      if (dir == Offset.zero || dir.distance < 0.01) {
        return;
      }
      final d = dir / dir.distance;
      final n = Offset(-d.dy, d.dx);
      final back = tip - d * 7;
      canvas.drawPath(
        Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(back.dx + n.dx * 4, back.dy + n.dy * 4)
          ..lineTo(back.dx - n.dx * 4, back.dy - n.dy * 4)
          ..close(),
        head,
      );
    }

    for (final a in arrows) {
      final p = a.points;
      if (p.length < 2) {
        continue;
      }
      final path = Path()..moveTo(p.first.dx, p.first.dy);
      for (var i = 1; i < p.length; i++) {
        path.lineTo(p[i].dx, p[i].dy);
      }
      canvas.drawPath(path, line);
      arrowhead(p.last, p.last - p[p.length - 2]);
    }
    for (final a in arcs) {
      if (a.sweep <= 0) {
        continue;
      }
      canvas.drawArc(
        Rect.fromCircle(center: a.center, radius: a.radius),
        a.start,
        a.sweep,
        false,
        line,
      );
      final end = a.start + a.sweep;
      final tip = a.center + Offset(math.cos(end), math.sin(end)) * a.radius;
      arrowhead(tip, Offset(-math.sin(end), math.cos(end)));
    }
  }

  @override
  bool shouldRepaint(DiagramConnectorPainter old) =>
      old.arrows != arrows || old.arcs != arcs || old.color != color;
}

// ---- flow ------------------------------------------------------------------

/// inputs → steps (top to bottom) → outputs, with converging and fanning
/// connectors; every column vertically centred on the tallest one.
class FlowLayout {
  FlowLayout.compute(HubDiagram d, double width, DiagramText ts) {
    const gap = 18.0;
    final wIn = (width - 2 * gap) * 0.29;
    final wStep = width - 2 * gap - 2 * wIn;
    final xStep = wIn + gap;
    final xOut = wIn + gap + wStep + gap;
    double stack(List<HubDiagramNode> nodes, double w, double spacing) =>
        nodes.fold<double>(0, (h, n) => h + ts.nodeHeight(n, w)) +
        spacing * (nodes.length - 1);
    final hIn = stack(d.inputs, wIn, 8);
    final hStep = stack(d.steps, wStep, 16);
    final hOut = stack(d.outputs, wIn, 8);
    height = math.max(hIn, math.max(hStep, hOut));

    List<DiagramBox> place(
      List<HubDiagramNode> nodes,
      double x,
      double w,
      double total,
      double spacing,
    ) {
      var y = (height - total) / 2;
      final out = <DiagramBox>[];
      for (final n in nodes) {
        final h = ts.nodeHeight(n, w);
        out.add(DiagramBox(n, Rect.fromLTWH(x, y, w, h)));
        y += h + spacing;
      }
      return out;
    }

    inputs = place(d.inputs, 0, wIn, hIn, 8);
    steps = place(d.steps, xStep, wStep, hStep, 16);
    outputs = place(d.outputs, xOut, wIn, hOut, 8);

    final jx = wIn + gap / 2;
    final midY = height / 2;
    final out = <DiagramArrow>[];
    for (final b in inputs) {
      final yc = b.rect.center.dy;
      out.add(DiagramArrow(<Offset>[Offset(b.rect.right, yc), Offset(jx, yc)]));
    }
    final inTop = inputs.map((b) => b.rect.center.dy).reduce(math.min);
    final inBot = inputs.map((b) => b.rect.center.dy).reduce(math.max);
    if (inBot > inTop) {
      out.add(DiagramArrow(<Offset>[Offset(jx, inTop), Offset(jx, inBot)]));
    }
    out.add(DiagramArrow(<Offset>[Offset(jx, midY), Offset(xStep, midY)]));
    for (var i = 0; i < steps.length - 1; i++) {
      final a = steps[i].rect;
      final b = steps[i + 1].rect;
      out.add(DiagramArrow(<Offset>[
        Offset(a.center.dx, a.bottom),
        Offset(b.center.dx, b.top),
      ]));
    }
    final last = steps.last.rect;
    final jx2 = xOut - gap / 2;
    out.add(DiagramArrow(<Offset>[
      Offset(last.right, last.center.dy),
      Offset(jx2, last.center.dy),
    ]));
    final outTop = outputs.map((b) => b.rect.center.dy).reduce(math.min);
    final outBot = outputs.map((b) => b.rect.center.dy).reduce(math.max);
    if (outBot > outTop) {
      out.add(DiagramArrow(<Offset>[Offset(jx2, outTop), Offset(jx2, outBot)]));
    }
    for (final b in outputs) {
      final yc = b.rect.center.dy;
      out.add(DiagramArrow(<Offset>[Offset(jx2, yc), Offset(b.rect.left, yc)]));
    }
    arrows = out;
  }

  late final double height;
  late final List<DiagramBox> inputs;
  late final List<DiagramBox> steps;
  late final List<DiagramBox> outputs;
  late final List<DiagramArrow> arrows;
}

// ---- cycle -----------------------------------------------------------------

/// Steps evenly around a ring, arrows clockwise between them.
class CycleLayout {
  CycleLayout.compute(HubDiagram d, double width, DiagramText ts) {
    final n = d.steps.length;
    boxW = math.min(124.0, width * 0.36);
    boxH = d.steps.map((s) => ts.nodeHeight(s, boxW)).reduce(math.max);
    radius = math.max(56.0, width / 2 - boxW / 2 - 4);
    height = 2 * (radius + boxH / 2) + 10;
    final c = Offset(width / 2, height / 2);
    final b = <DiagramBox>[];
    final a = <DiagramArc>[];
    final delta = math.atan((boxW / 2 + 6) / radius);
    for (var i = 0; i < n; i++) {
      final ang = -math.pi / 2 + i * 2 * math.pi / n;
      final center = c + Offset(math.cos(ang), math.sin(ang)) * radius;
      b.add(DiagramBox(d.steps[i],
          Rect.fromCenter(center: center, width: boxW, height: boxH)));
      if (n < 2) {
        continue;
      }
      final next = -math.pi / 2 + (i + 1) * 2 * math.pi / n;
      var start = ang + delta;
      var end = next - delta;
      if (end <= start) {
        start = ang + (next - ang) * 0.25;
        end = next - (next - ang) * 0.25;
      }
      a.add(DiagramArc(c, radius, start, end - start));
    }
    boxes = b;
    arcs = a;
  }

  late final double boxW;
  late final double boxH;
  late final double radius;
  late final double height;
  late final List<DiagramBox> boxes;
  late final List<DiagramArc> arcs;
}

// ---- tree ------------------------------------------------------------------

/// Leaves get equal slots left to right; a parent sits over the middle of
/// its children. Width follows from the leaf count (the card scrolls
/// sideways if a wide tree meets a narrow phone).
class TreeLayout {
  TreeLayout.compute(HubDiagram d, double width, DiagramText ts) {
    final root = d.root!;
    int leaves(HubDiagramNode n) => n.children.isEmpty
        ? 1
        : n.children.fold<int>(0, (s, c) => s + leaves(c));
    leafCount = leaves(root);
    unit = math.max(78.0, math.min(150.0, (width - 4) / leafCount));
    boxW = unit - 8;
    var maxH = 0.0;
    void walk(HubDiagramNode n) {
      maxH = math.max(maxH, ts.nodeHeight(n, boxW));
      for (final c in n.children) {
        walk(c);
      }
    }

    walk(root);
    boxH = maxH;
    const levelGap = 42.0;
    depthCount = root.depth;
    height = depthCount * boxH + (depthCount - 1) * levelGap + 4;
    this.width = leafCount * unit;

    final b = <DiagramBox>[];
    final a = <DiagramArrow>[];
    var leafCursor = 0;
    double place(HubDiagramNode n, int depth) {
      final y = depth * (boxH + levelGap) + 2;
      double cx;
      if (n.children.isEmpty) {
        cx = leafCursor * unit + unit / 2;
        leafCursor++;
      } else {
        final kids = n.children.map((c) => place(c, depth + 1)).toList();
        cx = (kids.first + kids.last) / 2;
        final midY = y + boxH + levelGap / 2;
        for (final kx in kids) {
          a.add(DiagramArrow(<Offset>[
            Offset(cx, y + boxH),
            Offset(cx, midY),
            Offset(kx, midY),
            Offset(kx, y + boxH + levelGap),
          ]));
        }
      }
      b.add(DiagramBox(
          n, Rect.fromLTWH(cx - boxW / 2, y, boxW, ts.nodeHeight(n, boxW))));
      return cx;
    }

    place(root, 0);
    boxes = b;
    arrows = a;
  }

  late final int leafCount;
  late final double unit;
  late final double boxW;
  late final double boxH;
  late final int depthCount;
  late final double height;
  late final double width;
  late final List<DiagramBox> boxes;
  late final List<DiagramArrow> arrows;
}

// ---- numbers ---------------------------------------------------------------

/// `3` / `৩`, `2.5` / `২.৫`; a true minus sign when [minusSign].
String diagramNumber(double v, {required bool bn, bool minusSign = false}) {
  final isInt = v == v.roundToDouble();
  final s = isInt ? '${v.toInt()}' : v.toStringAsFixed(1);
  final neg = s.startsWith('-');
  final body = neg ? s.substring(1) : s;
  final sign = neg ? (minusSign ? '−' : '-') : '';
  final digits = bn ? _bnDigits(body) : body;
  return '$sign$digits';
}

String _bnDigits(String s) {
  const en = '0123456789';
  const bn = '০১২৩৪৫৬৭৮৯';
  return s.split('').map((ch) {
    final i = en.indexOf(ch);
    return i < 0 ? ch : bn[i];
  }).join();
}

// ---- number line -----------------------------------------------------------

class NumberLinePainter extends CustomPainter {
  const NumberLinePainter(this.d, this.scheme, this.ts, this.bn);

  final HubDiagram d;
  final ColorScheme scheme;
  final DiagramText ts;
  final bool bn;

  static const double pad = 18;
  static const double lineY = 46;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    double xOf(double v) =>
        pad + (v - d.min) / (d.max - d.min) * (width - 2 * pad);
    final line = Paint()
      ..color = scheme.onSurface
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    const y = lineY;
    const x0 = pad - 6;
    final x1 = width - pad + 6;
    canvas.drawLine(const Offset(x0, y), Offset(x1, y), line);
    final head = Paint()..color = scheme.onSurface;
    canvas.drawPath(
      Path()
        ..moveTo(x1 + 3, y)
        ..lineTo(x1 - 5, y - 4.5)
        ..lineTo(x1 - 5, y + 4.5)
        ..close(),
      head,
    );
    canvas.drawPath(
      Path()
        ..moveTo(x0 - 3, y)
        ..lineTo(x0 + 5, y - 4.5)
        ..lineTo(x0 + 5, y + 4.5)
        ..close(),
      head,
    );
    final tick = Paint()
      ..color = scheme.onSurfaceVariant
      ..strokeWidth = 1.2;
    for (var k = d.min.ceil(); k <= d.max.floor(); k++) {
      final x = xOf(k.toDouble());
      canvas.drawLine(Offset(x, y - 5), Offset(x, y + 5), tick);
      ts.paint(
        canvas,
        diagramNumber(k.toDouble(), bn: bn, minusSign: true),
        Offset(x, y + 19),
        ts.tiny.copyWith(color: scheme.onSurfaceVariant),
        maxWidth: 44,
      );
    }
    for (final m in d.marks) {
      final x = xOf(m.value);
      canvas.drawCircle(Offset(x, y), 5.5, Paint()..color = scheme.primary);
      canvas.drawCircle(
        Offset(x, y),
        5.5,
        Paint()
          ..color = scheme.surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      final text = m.label.isNotEmpty
          ? m.label
          : diagramNumber(m.value, bn: bn, minusSign: true);
      final w = ts.measure(text, ts.small, 90, maxLines: 1).width + 16;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, 17), width: w, height: 22),
          const Radius.circular(11),
        ),
        Paint()..color = scheme.primary.withValues(alpha: 0.12),
      );
      ts.paint(
          canvas, text, Offset(x, 17), ts.small.copyWith(color: scheme.primary),
          maxWidth: 90);
    }
  }

  @override
  bool shouldRepaint(NumberLinePainter old) => old.d != d || old.bn != bn;
}

// ---- bar chart -------------------------------------------------------------

class BarChartPainter extends CustomPainter {
  const BarChartPainter(this.d, this.scheme, this.ts, this.bn);

  final HubDiagram d;
  final ColorScheme scheme;
  final DiagramText ts;
  final bool bn;

  static const double top = 30;
  static const double bottomLabel = 34;

  @override
  void paint(Canvas canvas, Size size) {
    final chartH = size.height - top - bottomLabel;
    const pad = 10.0;
    final n = d.bars.length;
    final slot = (size.width - 2 * pad) / n;
    final barW = math.min(40.0, slot - 12);
    final maxV = math.max(1.0, d.bars.map((b) => b.value).reduce(math.max));
    final base = top + chartH;
    canvas.drawLine(
      Offset(pad, base),
      Offset(size.width - pad, base),
      Paint()
        ..color = scheme.outlineVariant
        ..strokeWidth = 1,
    );
    if (d.unit.isNotEmpty) {
      ts.paint(
        canvas,
        d.unit,
        Offset(size.width - pad - 30, 12),
        ts.tiny.copyWith(color: scheme.onSurfaceVariant),
        maxWidth: 70,
      );
    }
    for (var i = 0; i < n; i++) {
      final b = d.bars[i];
      final x = pad + slot * i + (slot - barW) / 2;
      final h = math.max(3.0, b.value / maxV * (chartH - 8));
      final rect = Rect.fromLTWH(x, base - h, barW, h);
      final isMax = b.value == maxV;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          rect,
          topLeft: const Radius.circular(6),
          topRight: const Radius.circular(6),
        ),
        Paint()
          ..color =
              isMax ? scheme.primary : scheme.primary.withValues(alpha: 0.45),
      );
      ts.paint(
        canvas,
        diagramNumber(b.value, bn: bn),
        Offset(rect.center.dx, rect.top - 12),
        ts.small.copyWith(color: scheme.onSurface),
        maxWidth: slot,
      );
      ts.paint(
        canvas,
        b.label,
        Offset(rect.center.dx, base + 17),
        ts.tiny.copyWith(color: scheme.onSurfaceVariant),
        maxWidth: slot,
      );
    }
  }

  @override
  bool shouldRepaint(BarChartPainter old) => old.d != d || old.bn != bn;
}

// ---- geometry --------------------------------------------------------------

/// Maps the figure's own coordinates onto the canvas, to scale, centred,
/// with room for labels around it.
class GeometryLayout {
  GeometryLayout.compute(HubDiagram d, double width) {
    double minx = double.infinity, miny = double.infinity;
    double maxx = -double.infinity, maxy = -double.infinity;
    for (final p in d.points.values) {
      minx = math.min(minx, p[0]);
      maxx = math.max(maxx, p[0]);
      miny = math.min(miny, p[1]);
      maxy = math.max(maxy, p[1]);
    }
    final spanX = math.max(maxx - minx, 1e-6);
    final spanY = math.max(maxy - miny, 1e-6);
    const pad = 38.0;
    final availW = math.max(60.0, width - 2 * pad);
    const availH = 230.0 - 2 * pad;
    scale = math.min(availW / spanX, availH / spanY);
    height = (spanY * scale + 2 * pad).clamp(150.0, 300.0);
    final ox = (width - spanX * scale) / 2 - minx * scale;
    final oy = height / 2 + (miny + maxy) / 2 * scale;
    final pts = d.points;
    screen =
        (String k) => Offset(ox + pts[k]![0] * scale, oy - pts[k]![1] * scale);
    final list = pts.keys.map(screen).toList();
    // Labels and side captions point away from the centroid.
    centroid = Offset(
      list.map((o) => o.dx).reduce((a, b) => a + b) / list.length,
      list.map((o) => o.dy).reduce((a, b) => a + b) / list.length,
    );
  }

  late final double scale;
  late final double height;
  late final Offset Function(String) screen;
  late final Offset centroid;
}

class GeometryPainter extends CustomPainter {
  const GeometryPainter(this.d, this.layout, this.scheme, this.ts);

  final HubDiagram d;
  final GeometryLayout layout;
  final ColorScheme scheme;
  final DiagramText ts;

  @override
  void paint(Canvas canvas, Size size) {
    final p = layout.screen;
    final c = layout.centroid;
    Offset away(Offset from) {
      final v = from - c;
      return v.distance < 0.5 ? const Offset(0, -1) : v / v.distance;
    }

    if (d.polygon.length >= 3) {
      final path = Path()..moveTo(p(d.polygon.first).dx, p(d.polygon.first).dy);
      for (final k in d.polygon.skip(1)) {
        path.lineTo(p(k).dx, p(k).dy);
      }
      path.close();
      canvas.drawPath(
          path, Paint()..color = scheme.primary.withValues(alpha: 0.10));
    }
    final stroke = Paint()
      ..color = scheme.onSurface
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final s in d.segments) {
      final a = p(s[0]);
      final b = p(s[1]);
      canvas.drawLine(a, b, stroke);
      if (s.length > 2 && s[2].trim().isNotEmpty) {
        final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
        final dir = away(mid);
        canvas.drawLine(
            mid,
            mid + dir * 7,
            Paint()
              ..color = scheme.outline
              ..strokeWidth = 1);
        ts.paint(canvas, s[2], mid + dir * 18,
            ts.small.copyWith(color: scheme.primary),
            maxWidth: 96);
      }
    }
    for (final r in d.rightAngles) {
      final v = p(r[0]);
      Offset unit(Offset to) {
        final dv = to - v;
        return dv.distance < 0.5 ? const Offset(1, 0) : dv / dv.distance;
      }

      final u = unit(p(r[1]));
      final w = unit(p(r[2]));
      canvas.drawPath(
        Path()
          ..moveTo(v.dx + u.dx * 10, v.dy + u.dy * 10)
          ..lineTo(v.dx + (u.dx + w.dx) * 10, v.dy + (u.dy + w.dy) * 10)
          ..lineTo(v.dx + w.dx * 10, v.dy + w.dy * 10),
        Paint()
          ..color = scheme.onSurfaceVariant
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3,
      );
    }
    for (final e in d.points.entries) {
      final o = p(e.key);
      canvas.drawCircle(o, 3.5, Paint()..color = scheme.onSurface);
      ts.paint(
        canvas,
        e.key,
        o + away(o) * 13,
        ts.label.copyWith(color: scheme.onSurface, fontSize: 12),
        maxWidth: 30,
      );
    }
  }

  @override
  bool shouldRepaint(GeometryPainter old) => old.d != d;
}

// ---- shared axis pieces ----------------------------------------------------

/// A filled arrowhead at [tip] pointing along (dx, dy).
void _arrowHead(Canvas canvas, Offset tip, double dx, double dy, Color color) {
  var n = math.sqrt(dx * dx + dy * dy);
  if (n == 0) n = 1;
  final ux = dx / n, uy = dy / n;
  canvas.drawPath(
    Path()
      ..moveTo(tip.dx + ux * 3, tip.dy + uy * 3)
      ..lineTo(tip.dx - ux * 5 - uy * 4.5, tip.dy - uy * 5 + ux * 4.5)
      ..lineTo(tip.dx - ux * 5 + uy * 4.5, tip.dy - uy * 5 - ux * 4.5)
      ..close(),
    Paint()..color = color,
  );
}

const List<double> _steps = <double>[
  0.1,
  0.2,
  0.5,
  1,
  2,
  5,
  10,
  20,
  25,
  50,
  100,
  200,
  250,
  500,
  1000,
  2000,
  5000,
];

/// The smallest round step that splits [range] into about [parts] ticks.
double _stepFor(double range, {int parts = 4}) {
  final raw = range / parts;
  for (final s in _steps) {
    if (s >= raw - 1e-9) return s;
  }
  return _steps.last;
}

/// A round ceiling of [v] (84 -> 100, 3.1 -> 5) so an axis ends on a tick.
double _niceMax(double v) {
  if (v <= 0) return 1;
  final step = _stepFor(v, parts: 2);
  return (v / step).ceil() * step;
}

// ---- line graph ------------------------------------------------------------

class LineGraphPainter extends CustomPainter {
  const LineGraphPainter(this.d, this.scheme, this.ts, this.bn);

  final HubDiagram d;
  final ColorScheme scheme;
  final DiagramText ts;
  final bool bn;

  static const double left = 38;
  static const double top = 26;
  static const double bottom = 44;
  static const double right = 16;

  @override
  void paint(Canvas canvas, Size size) {
    if (d.series.length < 2) return;
    final plotW = size.width - left - right;
    final plotH = size.height - top - bottom;
    final dataX = d.series.map((p) => p.x).reduce(math.max);
    final dataY = d.series.map((p) => p.y).reduce(math.max);
    final xMax = d.xMax ?? _niceMax(dataX * 1.05);
    final yMax = d.yMax ?? _niceMax(dataY * 1.05);
    if (xMax <= 0 || yMax <= 0) return;
    double xOf(double v) => left + v / xMax * plotW;
    double yOf(double v) => top + plotH - v / yMax * plotH;
    final origin = Offset(left, top + plotH);
    final ink = Paint()
      ..color = scheme.onSurface
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final grid = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 0.8;
    final xEnd = Offset(left + plotW + 6, origin.dy);
    const yEnd = Offset(left, top - 8);
    canvas.drawLine(origin, xEnd, ink);
    canvas.drawLine(origin, yEnd, ink);
    _arrowHead(canvas, xEnd, 1, 0, scheme.onSurface);
    _arrowHead(canvas, yEnd, 0, -1, scheme.onSurface);
    final tickStyle = ts.tiny.copyWith(color: scheme.onSurfaceVariant);
    final xStep = _stepFor(xMax, parts: 5);
    final yStep = _stepFor(yMax, parts: 4);
    for (var v = xStep; v <= xMax + 1e-9; v += xStep) {
      final x = xOf(v);
      canvas.drawLine(Offset(x, top), Offset(x, origin.dy), grid);
      ts.paint(canvas, diagramNumber(v, bn: bn), Offset(x, origin.dy + 13),
          tickStyle,
          maxWidth: 40);
    }
    for (var v = 0.0; v <= yMax + 1e-9; v += yStep) {
      final y = yOf(v);
      if (v > 0) {
        canvas.drawLine(Offset(left, y), Offset(left + plotW, y), grid);
      }
      ts.paint(
          canvas, diagramNumber(v, bn: bn), Offset(left - 14, y), tickStyle,
          maxWidth: 28);
    }
    final path = Path()..moveTo(xOf(d.series.first.x), yOf(d.series.first.y));
    for (final p in d.series.skip(1)) {
      path.lineTo(xOf(p.x), yOf(p.y));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = scheme.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );
    for (final p in d.series) {
      final c = Offset(xOf(p.x), yOf(p.y));
      canvas.drawCircle(c, 4, Paint()..color = scheme.primary);
      canvas.drawCircle(
        c,
        4,
        Paint()
          ..color = scheme.surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      if (p.label.isNotEmpty) {
        ts.paint(
            canvas,
            p.label,
            Offset(c.dx.clamp(left + 40, left + plotW - 40), c.dy - 14),
            ts.tiny
                .copyWith(color: scheme.primary, fontWeight: FontWeight.w700),
            maxWidth: 90);
      }
    }
    if (d.xLabel.isNotEmpty) {
      ts.paint(canvas, d.xLabel, Offset(left + plotW - 50, origin.dy + 30),
          ts.tiny.copyWith(color: scheme.onSurfaceVariant),
          maxWidth: 110);
    }
    if (d.yLabel.isNotEmpty) {
      ts.paint(canvas, d.yLabel, const Offset(left + 50, 10),
          ts.tiny.copyWith(color: scheme.onSurfaceVariant),
          maxWidth: 110);
    }
  }

  @override
  bool shouldRepaint(LineGraphPainter old) => old.d != d || old.bn != bn;
}

// ---- pie chart -------------------------------------------------------------

class PieChartPainter extends CustomPainter {
  const PieChartPainter(this.d, this.scheme, this.ts, this.bn);

  final HubDiagram d;
  final ColorScheme scheme;
  final DiagramText ts;
  final bool bn;

  @override
  void paint(Canvas canvas, Size size) {
    final total = d.slices.fold<double>(0, (t, s) => t + s.value);
    if (total <= 0) return;
    final r = math.min(size.height / 2 - 10, size.width * 0.3);
    final center = Offset(r + 14, size.height / 2);
    final colors = <Color>[
      scheme.primary,
      AppColors.coral,
      AppColors.mint,
      AppColors.indigo,
      AppColors.plum,
      scheme.tertiary,
    ];
    final edge = Paint()
      ..color = scheme.surface
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final pctStyle =
        ts.tiny.copyWith(color: Colors.white, fontWeight: FontWeight.w700);
    var start = -math.pi / 2;
    for (var i = 0; i < d.slices.length; i++) {
      final s = d.slices[i];
      final sweep = s.value / total * 2 * math.pi;
      final path = Path()
        ..moveTo(center.dx, center.dy)
        ..arcTo(Rect.fromCircle(center: center, radius: r), start, sweep, false)
        ..close();
      canvas.drawPath(path, Paint()..color = colors[i % colors.length]);
      canvas.drawPath(path, edge);
      final pct = s.value / total * 100;
      if (pct >= 9) {
        final mid = start + sweep / 2;
        ts.paint(
            canvas,
            '${diagramNumber(pct.roundToDouble(), bn: bn)}%',
            center + Offset(math.cos(mid) * r * 0.62, math.sin(mid) * r * 0.62),
            pctStyle,
            maxWidth: r * 0.8);
      }
      start += sweep;
    }
    final lx = center.dx + r + 18;
    final maxW = math.max(40.0, size.width - lx - 18);
    final legendStyle = ts.tiny.copyWith(color: scheme.onSurface);
    final rowH = 19.0 * (ts.scaler.scale(12) / 12);
    var y = center.dy - (d.slices.length - 1) * rowH / 2;
    for (var i = 0; i < d.slices.length; i++) {
      final s = d.slices[i];
      canvas.drawRect(Rect.fromLTWH(lx, y - 5, 10, 10),
          Paint()..color = colors[i % colors.length]);
      final pct = (s.value / total * 100).round();
      final text = '${s.label} - ${diagramNumber(pct.toDouble(), bn: bn)}%';
      final w = ts.measure(text, legendStyle, maxW, maxLines: 1).width;
      ts.paint(canvas, text, Offset(lx + 14 + w / 2, y), legendStyle,
          maxWidth: maxW);
      y += rowH;
    }
  }

  @override
  bool shouldRepaint(PieChartPainter old) => old.d != d || old.bn != bn;
}

// ---- Venn diagram ----------------------------------------------------------

class VennPainter extends CustomPainter {
  const VennPainter(this.d, this.scheme, this.ts);

  final HubDiagram d;
  final ColorScheme scheme;
  final DiagramText ts;

  @override
  void paint(Canvas canvas, Size size) {
    final left = d.left, right = d.right;
    if (left == null || right == null) return;
    final r = math.min(66.0, size.width * 0.24);
    final cy = r + 36.0;
    final gap = r * 0.58;
    final lc = Offset(size.width / 2 - gap, cy);
    final rc = Offset(size.width / 2 + gap, cy);
    final fill = Paint()..color = scheme.primary.withValues(alpha: 0.10);
    final stroke = Paint()
      ..color = scheme.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawCircle(lc, r, fill);
    canvas.drawCircle(rc, r, fill);
    canvas.drawCircle(lc, r, stroke);
    canvas.drawCircle(rc, r, stroke);
    final title = ts.small.copyWith(color: scheme.onSurface);
    ts.paint(canvas, left.title, Offset(lc.dx, cy - r - 12), title,
        maxWidth: r * 1.7);
    ts.paint(canvas, right.title, Offset(rc.dx, cy - r - 12), title,
        maxWidth: r * 1.7);
    final itemStyle = ts.tiny.copyWith(color: scheme.onSurface);
    final rowH = 15.0 * (ts.scaler.scale(12) / 12);
    void items(List<String> list, Offset at, double maxW) {
      var y = at.dy - (list.length - 1) * rowH / 2;
      for (final s in list) {
        ts.paint(canvas, s, Offset(at.dx, y), itemStyle, maxWidth: maxW);
        y += rowH;
      }
    }

    items(left.items, Offset(lc.dx - gap * 0.95, cy), r * 1.05);
    items(right.items, Offset(rc.dx + gap * 0.95, cy), r * 1.05);
    items(d.both, Offset(size.width / 2, cy), gap * 1.3);
  }

  @override
  bool shouldRepaint(VennPainter old) => old.d != d;
}

// ---- function graph --------------------------------------------------------

class GraphPainter extends CustomPainter {
  const GraphPainter(this.d, this.scheme, this.ts, this.bn);

  final HubDiagram d;
  final ColorScheme scheme;
  final DiagramText ts;
  final bool bn;

  static const double pad = 26;

  @override
  void paint(Canvas canvas, Size size) {
    if (d.curves.isEmpty) return;
    final x0 = d.xMin ?? -5, x1 = d.xMax ?? 5;
    final y0 = d.yMin ?? -5, y1 = d.yMax ?? 5;
    if (x1 <= x0 || y1 <= y0) return;
    double sx(double x) => pad + (x - x0) / (x1 - x0) * (size.width - 2 * pad);
    double sy(double y) => pad + (y1 - y) / (y1 - y0) * (size.height - 2 * pad);
    final plot = Rect.fromLTRB(pad, pad, size.width - pad, size.height - pad);
    final grid = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 0.7;
    final step = (x1 - x0) > 10 || (y1 - y0) > 12 ? 2.0 : 1.0;
    for (var v = (x0 / step).ceil() * step; v <= x1 + 1e-9; v += step) {
      canvas.drawLine(
          Offset(sx(v), plot.top), Offset(sx(v), plot.bottom), grid);
    }
    for (var v = (y0 / step).ceil() * step; v <= y1 + 1e-9; v += step) {
      canvas.drawLine(
          Offset(plot.left, sy(v)), Offset(plot.right, sy(v)), grid);
    }
    final axis = Paint()
      ..color = scheme.onSurface
      ..strokeWidth = 1.4;
    final ox = sx(0).clamp(plot.left, plot.right);
    final oy = sy(0).clamp(plot.top, plot.bottom);
    canvas.drawLine(Offset(plot.left, oy), Offset(plot.right + 4, oy), axis);
    canvas.drawLine(Offset(ox, plot.top - 4), Offset(ox, plot.bottom), axis);
    _arrowHead(canvas, Offset(plot.right + 4, oy), 1, 0, scheme.onSurface);
    _arrowHead(canvas, Offset(ox, plot.top - 4), 0, -1, scheme.onSurface);
    final tickStyle = ts.tiny.copyWith(color: scheme.onSurfaceVariant);
    for (var v = (x0 / step).ceil() * step; v <= x1 + 1e-9; v += step) {
      // No label under the arrowheads at the ends of the axis.
      if (v == 0 || sx(v) > plot.right - 10) continue;
      ts.paint(canvas, diagramNumber(v, bn: bn, minusSign: true),
          Offset(sx(v), oy + 10), tickStyle,
          maxWidth: 26);
    }
    for (var v = (y0 / step).ceil() * step; v <= y1 + 1e-9; v += step) {
      if (v == 0 || sy(v) < plot.top + 10) continue;
      ts.paint(canvas, diagramNumber(v, bn: bn, minusSign: true),
          Offset(ox - 12, sy(v)), tickStyle,
          maxWidth: 22);
    }
    ts.paint(canvas, 'x', Offset(plot.right - 6, oy - 10), tickStyle,
        maxWidth: 12);
    ts.paint(canvas, 'y', Offset(ox + 10, plot.top + 2), tickStyle,
        maxWidth: 12);
    final colors = <Color>[scheme.primary, AppColors.coral];
    canvas.save();
    canvas.clipRect(plot);
    for (var i = 0; i < d.curves.length; i++) {
      final c = d.curves[i];
      final path = Path();
      const n = 80;
      for (var k = 0; k <= n; k++) {
        final x = x0 + (x1 - x0) * k / n;
        if (k == 0) {
          path.moveTo(sx(x), sy(c.y(x)));
        } else {
          path.lineTo(sx(x), sy(c.y(x)));
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = colors[i % colors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }
    canvas.restore();
    // Labels: the first curve's on the right half, the second's on the
    // left, each where the curve is well away from the x axis, nudged to
    // the outer side of that half so it does not sit on the curve; a label
    // below a curve that is itself below the axis.
    for (var i = 0; i < d.curves.length; i++) {
      final c = d.curves[i];
      if (c.label.isEmpty) continue;
      final halves =
          i == 0 ? const <double>[0.5, 0.0] : const <double>[0.0, 0.5];
      double? bx, by, bh;
      for (final h in halves) {
        double? fx, fy;
        for (final f in const <double>[0.5, 0.3, 0.7, 0.15, 0.85]) {
          final x = x0 + (x1 - x0) * (h + f * 0.5);
          final y = c.y(x);
          if (y < y0 + 0.5 || y > y1 - 0.5) continue;
          fx ??= x;
          fy ??= y;
          if (y.abs() >= 0.6) {
            fx = x;
            fy = y;
            break;
          }
        }
        if (fx != null && (fy!.abs() >= 0.6 || h == halves.last)) {
          bx = fx;
          by = fy;
          bh = h;
          break;
        }
      }
      if (bx == null || by == null) continue;
      final x = bx, y = by, h = bh!;
      ts.paint(
          canvas,
          c.label,
          Offset(
              (sx(x) + (h == 0 ? -44 : 44))
                  .clamp(plot.left + 50, plot.right - 50),
              sy(y) + (y < 0 ? 16 : -12)),
          ts.tiny.copyWith(
              color: colors[i % colors.length], fontWeight: FontWeight.w700),
          maxWidth: 100);
    }
  }

  @override
  bool shouldRepaint(GraphPainter old) => old.d != d || old.bn != bn;
}
