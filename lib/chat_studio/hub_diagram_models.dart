import 'dart:convert';

import 'package:smart_core/smart_core.dart';

import '../services/hub_diagram_library.dart';
import '../services/hub_svg_sanitizer.dart';

/// The kinds of picture Madam can draw. Each has a tiny JSON shape — small
/// enough that a model gets it right first time, strict enough that a wrong
/// one is simply not shown ([HubDiagram.fromJson] returns null).
enum HubDiagramKind {
  flow,
  cycle,
  tree,
  numberLine,
  barChart,
  geometry,
  library,
  svg,
  lineGraph,
  pieChart,
  venn,
  graph
}

HubDiagramKind? _kindFromWire(String? raw) {
  switch ((raw ?? '').trim().toLowerCase()) {
    case 'flow':
    case 'process':
      return HubDiagramKind.flow;
    case 'cycle':
      return HubDiagramKind.cycle;
    case 'tree':
    case 'hierarchy':
    case 'classification':
      return HubDiagramKind.tree;
    case 'numberline':
    case 'number_line':
      return HubDiagramKind.numberLine;
    case 'barchart':
    case 'bar_chart':
    case 'bar':
      return HubDiagramKind.barChart;
    case 'geometry':
    case 'figure':
      return HubDiagramKind.geometry;
    case 'library':
      return HubDiagramKind.library;
    case 'svg':
      return HubDiagramKind.svg;
    case 'linegraph':
    case 'line_graph':
    case 'line graph':
      return HubDiagramKind.lineGraph;
    case 'pie':
    case 'piechart':
    case 'pie_chart':
      return HubDiagramKind.pieChart;
    case 'venn':
    case 'venndiagram':
    case 'venn_diagram':
      return HubDiagramKind.venn;
    case 'graph':
    case 'function':
    case 'functiongraph':
    case 'parabola':
      return HubDiagramKind.graph;
  }
  return null;
}

String _clean(Object? raw, int max) {
  var s =
      '${raw ?? ''}'.replaceAll('`', '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.length > max) s = '${s.substring(0, max - 1).trimRight()}…';
  return s;
}

/// A number that may have arrived as Bangla numerals ("৫") or with a unit
/// glued on ("3 cm"); null when there is no number in it at all.
double? _num(Object? raw) {
  if (raw is num) return raw.toDouble();
  if (raw == null) return null;
  final s =
      BanglaDigits.toEnglish('$raw').replaceAll('−', '-').replaceAll(',', '');
  final m = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(s);
  if (m == null) return null;
  return double.tryParse(m.group(0)!);
}

/// One box in a flow / cycle / tree picture: a bold label, an optional
/// smaller second line, and (trees only) children.
class HubDiagramNode {
  const HubDiagramNode({
    required this.label,
    this.sub = '',
    this.children = const <HubDiagramNode>[],
  });

  factory HubDiagramNode.fromJson(Map<String, dynamic> json) {
    final kids = json['children'];
    var label = _clean(json['label'], 60);
    var sub = _clean(json['sub'] ?? json['detail'] ?? '', 70);
    // "সূর্য (Sun)" written as one label: the bracketed word is the second
    // line the card draws under it.
    if (sub.isEmpty) {
      final m = _trailingBracketRe.firstMatch(label);
      if (m != null) {
        final head = (m.group(1) ?? '').trim();
        final tail = (m.group(2) ?? '').trim();
        if (head.isNotEmpty && tail.isNotEmpty && tail.length <= 28) {
          label = head;
          sub = tail;
        }
      }
    }
    return HubDiagramNode(
      label: label,
      sub: sub,
      children: kids is List
          ? kids
              .whereType<Map<String, dynamic>>()
              .map(HubDiagramNode.fromJson)
              .where((n) => n.label.isNotEmpty)
              .toList()
          : const <HubDiagramNode>[],
    );
  }

  static final RegExp _trailingBracketRe =
      RegExp(r'^(.*?\S)\s*\(([^()]{1,28})\)\s*$');

  final String label;
  final String sub;
  final List<HubDiagramNode> children;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'label': label,
        if (sub.isNotEmpty) 'sub': sub,
        if (children.isNotEmpty)
          'children': children.map((c) => c.toJson()).toList(),
      };

  int get count => 1 + children.fold<int>(0, (n, c) => n + c.count);

  int get depth =>
      1 +
      (children.isEmpty
          ? 0
          : children.map((c) => c.depth).reduce((a, b) => a > b ? a : b));
}

class HubDiagramMark {
  const HubDiagramMark({required this.value, this.label = ''});
  final double value;
  final String label;
}

class HubDiagramBar {
  const HubDiagramBar({required this.label, required this.value});
  final String label;
  final double value;
}

/// The first labels of a sanitised SVG drawing — what the model is told the
/// picture shows on later turns.
List<String> _svgLabels(String svg) {
  final out = <String>[];
  for (final m in RegExp(r'<text[^>]*>([^<]*)</text>').allMatches(svg)) {
    final s = m.group(1)!.trim();
    if (s.isNotEmpty) out.add(s);
    if (out.length == 6) break;
  }
  return out;
}

/// A point of a line graph; [label] marks it on the chart when present.
class HubDiagramPoint {
  const HubDiagramPoint(this.x, this.y, {this.label = ''});
  final double x;
  final double y;
  final String label;
}

/// A slice of a pie chart: a name and a positive value.
class HubDiagramSlice {
  const HubDiagramSlice({required this.label, required this.value});
  final String label;
  final double value;
}

/// One set of a Venn diagram: its name and what belongs to it alone.
class HubDiagramSet {
  const HubDiagramSet({required this.title, this.items = const <String>[]});
  final String title;
  final List<String> items;
}

enum HubDiagramCurveType { line, parabola }

/// A curve on a function graph: y = m·x + c or y = a·x² + b·x + c.
class HubDiagramCurve {
  const HubDiagramCurve({
    required this.type,
    this.a = 0,
    this.b = 0,
    this.c = 0,
    this.m = 0,
    this.label = '',
  });

  double y(double x) =>
      type == HubDiagramCurveType.line ? m * x + c : a * x * x + b * x + c;

  final HubDiagramCurveType type;
  final double a;
  final double b;
  final double c;
  final double m;
  final String label;
}

/// A diagram as Madam specified it — and as it is stored with the turn.
class HubDiagram {
  const HubDiagram({
    required this.kind,
    required this.title,
    this.note = '',
    this.inputs = const <HubDiagramNode>[],
    this.steps = const <HubDiagramNode>[],
    this.outputs = const <HubDiagramNode>[],
    this.root,
    this.min = 0,
    this.max = 10,
    this.marks = const <HubDiagramMark>[],
    this.bars = const <HubDiagramBar>[],
    this.unit = '',
    this.points = const <String, List<double>>{},
    this.segments = const <List<String>>[],
    this.rightAngles = const <List<String>>[],
    this.polygon = const <String>[],
    this.libraryId = '',
    this.svg = '',
    this.series = const <HubDiagramPoint>[],
    this.slices = const <HubDiagramSlice>[],
    this.left,
    this.right,
    this.both = const <String>[],
    this.curves = const <HubDiagramCurve>[],
    this.xLabel = '',
    this.yLabel = '',
    this.xMin,
    this.xMax,
    this.yMin,
    this.yMax,
  });

  final HubDiagramKind kind;
  final String title;
  final String note;

  /// flow: inputs → steps (in order) → outputs. cycle: steps around a ring.
  /// tree: [root].
  final List<HubDiagramNode> inputs;
  final List<HubDiagramNode> steps;
  final List<HubDiagramNode> outputs;
  final HubDiagramNode? root;

  /// numberLine: [min] .. [max] with [marks] on it.
  final double min;
  final double max;
  final List<HubDiagramMark> marks;

  /// barChart.
  final List<HubDiagramBar> bars;
  final String unit;

  /// geometry: named points in any unit (drawn to scale), segments between
  /// them as [from, to, label?], right angles as [vertex, p1, p2], and an
  /// optional filled polygon (point names in order).
  final Map<String, List<double>> points;
  final List<List<String>> segments;
  final List<List<String>> rightAngles;
  final List<String> polygon;

  /// library: the id of a ready-made picture in [HubDiagramLibrary].
  final String libraryId;

  /// svg: Madam's own drawing, already through [HubSvgSanitizer].
  final String svg;

  /// flow, cycle or tree: boxes and arrows Madam laid out herself — the
  /// kinds a ready-made library picture replaces when one fits.
  bool get isShape =>
      kind == HubDiagramKind.flow ||
      kind == HubDiagramKind.cycle ||
      kind == HubDiagramKind.tree;

  /// lineGraph: [series] of (x, y) from the origin; axes titled
  /// [xLabel]/[yLabel]; [xMax]/[yMax] optional.
  final List<HubDiagramPoint> series;
  final String xLabel;
  final String yLabel;

  /// pieChart: [slices] with positive values (any unit, shown as percent).
  final List<HubDiagramSlice> slices;

  /// venn: two sets — what is only in [left], only in [right], in [both].
  final HubDiagramSet? left;
  final HubDiagramSet? right;
  final List<String> both;

  /// graph: [curves] over x in [[xMin], [xMax]], y in [[yMin], [yMax]].
  final List<HubDiagramCurve> curves;
  final double? xMin;
  final double? xMax;
  final double? yMin;
  final double? yMax;

  /// Builds from decoded JSON, or null when the shape is wrong for its kind —
  /// the one and only place that decides whether a picture is shown.
  static HubDiagram? fromJson(Map<String, dynamic> json) {
    final kind = _kindFromWire('${json['kind']}');
    if (kind == null) return null;
    final title = _clean(json['title'] ?? '', 60);
    final note = _clean(json['note'] ?? json['caption'] ?? '', 140);
    List<HubDiagramNode> nodes(String key) =>
        (json[key] is List ? json[key] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(HubDiagramNode.fromJson)
            .where((n) => n.label.isNotEmpty)
            .toList();
    switch (kind) {
      case HubDiagramKind.flow:
        final ins = nodes('inputs').take(3).toList();
        final sts = nodes('steps').take(3).toList();
        final outs = nodes('outputs').take(3).toList();
        if (ins.isEmpty || sts.isEmpty || outs.isEmpty) return null;
        return HubDiagram(
            kind: kind,
            title: title,
            note: note,
            inputs: ins,
            steps: sts,
            outputs: outs);
      case HubDiagramKind.cycle:
        final sts = nodes('steps').take(6).toList();
        if (sts.length < 2) return null;
        return HubDiagram(kind: kind, title: title, note: note, steps: sts);
      case HubDiagramKind.tree:
        final r = json['root'];
        if (r is! Map<String, dynamic>) return null;
        final root = HubDiagramNode.fromJson(r);
        if (root.label.isEmpty ||
            root.children.isEmpty ||
            root.count > 16 ||
            root.depth > 4) {
          return null;
        }
        return HubDiagram(kind: kind, title: title, note: note, root: root);
      case HubDiagramKind.numberLine:
        final lo = _num(json['min']);
        final hi = _num(json['max']);
        if (lo == null || hi == null || hi <= lo || hi - lo > 24) return null;
        final marks = <HubDiagramMark>[];
        for (final m
            in (json['marks'] is List ? json['marks'] as List : const [])) {
          if (m is! Map<String, dynamic>) continue;
          final v = _num(m['value'] ?? m['at']);
          if (v == null || v < lo || v > hi) continue;
          marks.add(
              HubDiagramMark(value: v, label: _clean(m['label'] ?? '', 30)));
          if (marks.length == 8) break;
        }
        return HubDiagram(
            kind: kind,
            title: title,
            note: note,
            min: lo,
            max: hi,
            marks: marks);
      case HubDiagramKind.barChart:
        final bars = <HubDiagramBar>[];
        for (final b
            in (json['bars'] is List ? json['bars'] as List : const [])) {
          if (b is! Map<String, dynamic>) continue;
          final v = _num(b['value']);
          final l = _clean(b['label'] ?? b['name'] ?? '', 24);
          if (v == null || v < 0 || l.isEmpty) continue;
          bars.add(HubDiagramBar(label: l, value: v));
          if (bars.length == 8) break;
        }
        if (bars.length < 2) return null;
        return HubDiagram(
            kind: kind,
            title: title,
            note: note,
            bars: bars,
            unit: _clean(json['unit'] ?? '', 16));
      case HubDiagramKind.geometry:
        final rawPts = json['points'];
        if (rawPts is! Map<String, dynamic> ||
            rawPts.length < 2 ||
            rawPts.length > 10) {
          return null;
        }
        final pts = <String, List<double>>{};
        rawPts.forEach((k, v) {
          final name = _clean(k, 3).toUpperCase();
          final xy = v is List ? v : const [];
          final x = _num(xy.isNotEmpty ? xy[0] : null);
          final y = _num(xy.length > 1 ? xy[1] : null);
          if (name.isNotEmpty && x != null && y != null) {
            pts[name] = <double>[x, y];
          }
        });
        if (pts.length < 2) return null;
        String up(Object? p) => '$p'.trim().toUpperCase();
        final segs = <List<String>>[];
        for (final s in (json['segments'] is List
            ? json['segments'] as List
            : const [])) {
          if (s is! List || s.length < 2) continue;
          if (!pts.containsKey(up(s[0])) || !pts.containsKey(up(s[1]))) {
            continue;
          }
          segs.add(
              <String>[up(s[0]), up(s[1]), if (s.length > 2) _clean(s[2], 40)]);
          if (segs.length == 14) break;
        }
        if (segs.isEmpty) return null;
        final ras = <List<String>>[];
        final rawRightAngles = json['rightAngles'] ?? json['right_angles'];
        final rawRightAngleList =
            rawRightAngles is List ? rawRightAngles : const <Object?>[];
        for (final s in rawRightAngleList) {
          if (s is List &&
              s.length == 3 &&
              s.every((p) => pts.containsKey(up(p)))) {
            ras.add(s.map(up).toList());
          }
        }
        final poly = <String>[];
        for (final p
            in (json['polygon'] is List ? json['polygon'] as List : const [])) {
          if (pts.containsKey(up(p))) poly.add(up(p));
        }
        return HubDiagram(
            kind: kind,
            title: title,
            note: note,
            points: pts,
            segments: segs,
            rightAngles: ras,
            polygon: poly);
      case HubDiagramKind.library:
        final id = HubDiagramLibrary.normaliseId(
            '${json['id'] ?? json['diagram'] ?? ''}');
        if (id == null) return null;
        return HubDiagram(kind: kind, title: title, note: note, libraryId: id);
      case HubDiagramKind.svg:
        final cleaned =
            HubSvgSanitizer.clean('${json['svg'] ?? json['code'] ?? ''}');
        if (cleaned == null) return null;
        return HubDiagram(
            kind: kind,
            title: title.isNotEmpty ? title : cleaned.title,
            note: note,
            svg: cleaned.svg);
      case HubDiagramKind.lineGraph:
        final pts = <HubDiagramPoint>[];
        for (final p
            in (json['points'] is List ? json['points'] as List : const [])) {
          if (p is! List || p.length < 2) continue;
          final x = _num(p[0]);
          final y = _num(p[1]);
          if (x == null || y == null) continue;
          pts.add(HubDiagramPoint(x, y,
              label: p.length > 2 ? _clean('${p[2]}', 24) : ''));
          if (pts.length == 12) break;
        }
        if (pts.length < 2) return null;
        return HubDiagram(
            kind: kind,
            title: title,
            note: note,
            series: pts,
            xLabel: _clean(json['xLabel'] ?? json['xlabel'] ?? '', 20),
            yLabel: _clean(json['yLabel'] ?? json['ylabel'] ?? '', 20),
            xMax: _num(json['xMax'] ?? json['xmax']),
            yMax: _num(json['yMax'] ?? json['ymax']));
      case HubDiagramKind.pieChart:
        final slices = <HubDiagramSlice>[];
        for (final s
            in (json['slices'] is List ? json['slices'] as List : const [])) {
          if (s is! Map<String, dynamic>) continue;
          final v = _num(s['value'] ?? s['percent']);
          final l = _clean(s['label'] ?? s['name'] ?? '', 24);
          if (v == null || v <= 0 || l.isEmpty) continue;
          slices.add(HubDiagramSlice(label: l, value: v));
          if (slices.length == 6) break;
        }
        if (slices.length < 2) return null;
        return HubDiagram(kind: kind, title: title, note: note, slices: slices);
      case HubDiagramKind.venn:
        HubDiagramSet? setOf(Object? raw) {
          if (raw is! Map<String, dynamic>) return null;
          final t = _clean(raw['title'] ?? raw['label'] ?? '', 20);
          if (t.isEmpty) return null;
          final items = (raw['items'] is List ? raw['items'] as List : const [])
              .map((e) => _clean('$e', 18))
              .where((s) => s.isNotEmpty)
              .take(4)
              .toList();
          return HubDiagramSet(title: t, items: items);
        }
        final l = setOf(json['left']);
        final r = setOf(json['right']);
        if (l == null || r == null) return null;
        final both = (json['both'] is List ? json['both'] as List : const [])
            .map((e) => _clean('$e', 18))
            .where((s) => s.isNotEmpty)
            .take(3)
            .toList();
        return HubDiagram(
            kind: kind,
            title: title,
            note: note,
            left: l,
            right: r,
            both: both);
      case HubDiagramKind.graph:
        final curves = <HubDiagramCurve>[];
        for (final c
            in (json['curves'] is List ? json['curves'] as List : const [])) {
          if (c is! Map<String, dynamic>) continue;
          final type = '${c['type'] ?? (c['a'] != null ? 'parabola' : 'line')}'
              .trim()
              .toLowerCase();
          final label = _clean(c['label'] ?? '', 30);
          if (type == 'parabola' || type == 'quadratic') {
            final a = _num(c['a']);
            if (a == null || a == 0) continue;
            curves.add(HubDiagramCurve(
                type: HubDiagramCurveType.parabola,
                a: a,
                b: _num(c['b']) ?? 0,
                c: _num(c['c']) ?? 0,
                label: label));
          } else {
            curves.add(HubDiagramCurve(
                type: HubDiagramCurveType.line,
                m: _num(c['m'] ?? c['slope']) ?? 1,
                c: _num(c['c'] ?? c['intercept']) ?? 0,
                label: label));
          }
          if (curves.length == 2) break;
        }
        if (curves.isEmpty) return null;
        var x0 = _num(json['xMin'] ?? json['xmin']) ?? -5;
        var x1 = _num(json['xMax'] ?? json['xmax']) ?? 5;
        var y0 = _num(json['yMin'] ?? json['ymin']) ?? -5;
        var y1 = _num(json['yMax'] ?? json['ymax']) ?? 5;
        if (x1 <= x0 || y1 <= y0 || x1 - x0 > 20 || y1 - y0 > 40) {
          x0 = -5;
          x1 = 5;
          y0 = -5;
          y1 = 5;
        }
        return HubDiagram(
            kind: kind,
            title: title,
            note: note,
            curves: curves,
            xMin: x0,
            xMax: x1,
            yMin: y0,
            yMax: y1);
    }
  }

  static Map<String, dynamic> _curveJson(HubDiagramCurve c) =>
      <String, dynamic>{
        'type': c.type == HubDiagramCurveType.line ? 'line' : 'parabola',
        if (c.type == HubDiagramCurveType.line) 'm': c.m else 'a': c.a,
        if (c.type == HubDiagramCurveType.parabola) 'b': c.b,
        'c': c.c,
        if (c.label.isNotEmpty) 'label': c.label,
      };

  /// Stored form — the parsed fields, not the model's raw text — so a
  /// re-opened chat draws the same picture without asking the model again.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'kind': kind.name,
        'title': title,
        if (note.isNotEmpty) 'note': note,
        if (inputs.isNotEmpty) 'inputs': inputs.map((n) => n.toJson()).toList(),
        if (steps.isNotEmpty) 'steps': steps.map((n) => n.toJson()).toList(),
        if (outputs.isNotEmpty)
          'outputs': outputs.map((n) => n.toJson()).toList(),
        if (root != null) 'root': root!.toJson(),
        if (kind == HubDiagramKind.numberLine) ...<String, dynamic>{
          'min': min,
          'max': max
        },
        if (marks.isNotEmpty)
          'marks': marks
              .map((m) => <String, dynamic>{
                    'value': m.value,
                    if (m.label.isNotEmpty) 'label': m.label
                  })
              .toList(),
        if (bars.isNotEmpty)
          'bars': bars
              .map((b) => <String, dynamic>{'label': b.label, 'value': b.value})
              .toList(),
        if (unit.isNotEmpty) 'unit': unit,
        if (points.isNotEmpty) 'points': points.map((k, v) => MapEntry(k, v)),
        if (segments.isNotEmpty) 'segments': segments,
        if (rightAngles.isNotEmpty) 'right_angles': rightAngles,
        if (polygon.isNotEmpty) 'polygon': polygon,
        if (libraryId.isNotEmpty) 'id': libraryId,
        if (svg.isNotEmpty) 'svg': svg,
        if (series.isNotEmpty)
          'points': series
              .map((p) => <Object?>[p.x, p.y, if (p.label.isNotEmpty) p.label])
              .toList(),
        if (xLabel.isNotEmpty) 'xLabel': xLabel,
        if (yLabel.isNotEmpty) 'yLabel': yLabel,
        if (kind == HubDiagramKind.lineGraph) ...<String, dynamic>{
          if (xMax != null) 'xMax': xMax,
          if (yMax != null) 'yMax': yMax,
        },
        if (slices.isNotEmpty)
          'slices': slices
              .map((s) => <String, dynamic>{'label': s.label, 'value': s.value})
              .toList(),
        if (left != null)
          'left': <String, dynamic>{
            'title': left!.title,
            'items': left!.items,
          },
        if (right != null)
          'right': <String, dynamic>{
            'title': right!.title,
            'items': right!.items,
          },
        if (both.isNotEmpty) 'both': both,
        if (curves.isNotEmpty) 'curves': curves.map(_curveJson).toList(),
        if (kind == HubDiagramKind.graph) ...<String, dynamic>{
          'xMin': xMin,
          'xMax': xMax,
          'yMin': yMin,
          'yMax': yMax,
        },
      };

  /// What the model is told on later turns, in place of the picture.
  String apiSummary() {
    String n(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
    switch (kind) {
      case HubDiagramKind.flow:
        return 'flow diagram "$title": ${inputs.map((e) => e.label).join(' + ')} → '
            '${steps.map((e) => e.label).join(' → ')} → ${outputs.map((e) => e.label).join(' + ')}';
      case HubDiagramKind.cycle:
        return 'cycle diagram "$title": ${steps.map((e) => e.label).join(' → ')} → (back to start)';
      case HubDiagramKind.tree:
        return 'tree diagram "$title" rooted at "${root?.label ?? ''}" (${root?.count ?? 0} boxes)';
      case HubDiagramKind.numberLine:
        return 'number line "$title" from ${n(min)} to ${n(max)}'
            '${marks.isEmpty ? '' : ', marks at ${marks.map((m) => n(m.value)).join(', ')}'}';
      case HubDiagramKind.barChart:
        return 'bar chart "$title": ${bars.map((b) => '${b.label}=${n(b.value)}').join(', ')}';
      case HubDiagramKind.geometry:
        return 'geometry figure "$title" with points ${points.keys.join(', ')} '
            'and ${segments.length} side(s)';
      case HubDiagramKind.library:
        final entry = HubDiagramLibrary.byId(libraryId);
        return 'picture "${entry?.titleBn ?? title}" (${entry?.titleEn ?? libraryId})';
      case HubDiagramKind.svg:
        final labels = _svgLabels(svg);
        return 'your own SVG drawing "$title"'
            '${labels.isEmpty ? '' : ' labelled ${labels.join(', ')}'}';
      case HubDiagramKind.lineGraph:
        return 'line graph "$title"'
            '${xLabel.isEmpty ? '' : ', x = $xLabel'}'
            '${yLabel.isEmpty ? '' : ', y = $yLabel'} through '
            '${series.map((p) => '(${n(p.x)}, ${n(p.y)})').join(', ')}';
      case HubDiagramKind.pieChart:
        final total = slices.fold<double>(0, (t, s) => t + s.value);
        return 'pie chart "$title": ${slices.map((s) => '${s.label} '
            '${total > 0 ? (s.value / total * 100).round() : 0}%').join(', ')}';
      case HubDiagramKind.venn:
        return 'Venn diagram "$title": ${left?.title ?? ''} '
            '{${left?.items.join(', ') ?? ''}}, ${right?.title ?? ''} '
            '{${right?.items.join(', ') ?? ''}}, both {${both.join(', ')}}';
      case HubDiagramKind.graph:
        final curvesText = curves.map(_curveText).join('; ');
        final fromX = _fmt(xMin ?? -5), toX = _fmt(xMax ?? 5);
        final fromY = _fmt(yMin ?? -5), toY = _fmt(yMax ?? 5);
        return 'function graph "$title" (x $fromX to $toX, '
            'y $fromY to $toY) with $curvesText';
    }
  }

  static String _fmt(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  static String _curveText(HubDiagramCurve c) {
    String term(num v, String sign) {
      final mag = _fmt(v.abs());
      return '${v < 0 ? '-' : sign} $mag';
    }

    if (c.type == HubDiagramCurveType.line) {
      final slope = _fmt(c.m);
      final offset = term(c.c, '+');
      return 'y = ${slope}x $offset';
    }
    final sq = _fmt(c.a);
    final lin = term(c.b, '+');
    final offset = term(c.c, '+');
    return 'y = ${sq}x^2 ${lin}x $offset';
  }

  /// Decodes a JSON string and builds the diagram; null when it is not one.
  static HubDiagram? parseJson(String raw) {
    final d = _decode(raw);
    return d == null ? null : fromJson(d);
  }

  // ---- extraction from the reply text --------------------------------------

  static bool _looksLikeDiagram(Object? decoded) =>
      decoded is Map<String, dynamic> &&
      _kindFromWire('${decoded['kind']}') != null;

  static Map<String, dynamic>? _decode(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    try {
      final d = jsonDecode(s);
      if (_looksLikeDiagram(d)) return Map<String, dynamic>.from(d as Map);
    } catch (_) {
      // Not JSON on its own — the outermost {...} slice below may still be.
    }
    final a = s.indexOf('{');
    final b = s.lastIndexOf('}');
    if (a < 0 || b <= a) return null;
    try {
      final d = jsonDecode(s.substring(a, b + 1));
      if (_looksLikeDiagram(d)) return Map<String, dynamic>.from(d as Map);
    } catch (_) {}
    return null;
  }

  static final RegExp _fenced =
      RegExp(r'```[ \t]*(diagram|json|jsonc)?[ \t]*\r?\n([\s\S]*?)\r?\n```');
  static final RegExp _anyDiagramFence =
      RegExp(r'```[ \t]*diagram[ \t]*\r?\n[\s\S]*?\r?\n```');
  static final RegExp _openDiagramFence =
      RegExp(r'```[ \t]*diagram[ \t]*(?:\r?\n[\s\S]*)?$');
  static final RegExp _svgFence = RegExp(
      r'```[ \t]*svg[ \t]*([^\n`]*)[ \t]*\r?\n([\s\S]*?)\r?\n```',
      caseSensitive: false);
  static final RegExp _openSvgFence =
      RegExp(r'```[ \t]*svg[ \t]*[^\n`]*\r?\n[\s\S]*$', caseSensitive: false);

  /// The outermost `{...}` object that starts at or before [from] and
  /// carries a "kind" — brace-counted so nested objects stay inside.
  static ({int start, int end})? _bareObject(String text) {
    final km = RegExp(r'"kind"\s*:').firstMatch(text);
    if (km == null) return null;
    var start = -1;
    for (var i = km.start; i >= 0; i--) {
      if (text[i] == '}') return null;
      if (text[i] == '{') {
        start = i;
        break;
      }
    }
    if (start < 0) return null;
    var depth = 0;
    var inStr = false;
    for (var i = start; i < text.length; i++) {
      final c = text[i];
      if (inStr) {
        if (c == '\\') {
          i++;
        } else if (c == '"') {
          inStr = false;
        }
        continue;
      }
      if (c == '"') {
        inStr = true;
      } else if (c == '{') {
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth == 0) return (start: start, end: i + 1);
      }
    }
    return null;
  }

  /// The title a model may put on the fence line itself (```svg সূর্যগ্রহণ),
  /// without quotes or `title=`.
  static String _fenceTitle(String info) {
    var s = info.trim();
    if (s.toLowerCase().startsWith('title=')) s = s.substring(6).trim();
    while (s.startsWith('"') || s.startsWith("'") || s.startsWith('`')) {
      s = s.substring(1);
    }
    while (s.endsWith('"') || s.endsWith("'") || s.endsWith('`')) {
      s = s.substring(0, s.length - 1);
    }
    return _clean(s, 60);
  }

  /// Splits a reply into what the student reads and the picture in it.
  ///
  /// Fenced blocks tagged `diagram` always leave the text (a half-arrived one
  /// during streaming too); the first one that decodes into a valid
  /// [HubDiagram] becomes the picture. A fenced `svg` block (free drawing,
  /// optionally titled on the fence line) becomes the picture when no diagram
  /// JSON did, and is sanitised first. A ```json block counts only when it
  /// is a diagram (quiz JSON stays untouched), and a bare object with a
  /// "kind" is picked up when the model forgot the fence altogether.
  static ({String text, HubDiagram? diagram}) extract(String raw) {
    // Free drawings leave first, so that their fences cannot be mistaken
    // for the opening of a plain ``` block around a diagram JSON.
    HubDiagram? svgDiagram;
    var stripped = raw;
    for (final m in _svgFence.allMatches(raw)) {
      stripped = stripped.replaceFirst(raw.substring(m.start, m.end), '');
      final cleaned = HubSvgSanitizer.clean(m.group(2) ?? '');
      if (cleaned != null) {
        final t = _fenceTitle(m.group(1) ?? '');
        svgDiagram ??= HubDiagram(
            kind: HubDiagramKind.svg,
            title: t.isNotEmpty ? t : cleaned.title,
            svg: cleaned.svg);
      }
    }
    stripped = stripped.replaceAll(_svgFence, '').replaceAll(_openSvgFence, '');

    var text = stripped;
    HubDiagram? diagram;
    void take(String block) {
      text = text.replaceFirst(block, '');
      final decoded = _decode(block);
      if (decoded != null) diagram ??= HubDiagram.fromJson(decoded);
    }

    for (final m in _fenced.allMatches(stripped)) {
      final tag = (m.group(1) ?? '').toLowerCase();
      if (tag == 'diagram') {
        take(stripped.substring(m.start, m.end));
      } else if (tag == 'json' || tag == 'jsonc') {
        final decoded = _decode(m.group(2) ?? '');
        if (decoded != null) take(raw.substring(m.start, m.end));
      }
    }
    text = text.replaceAll(_anyDiagramFence, '');
    text = text.replaceAll(_openDiagramFence, '');
    // A JSON shape beats a free drawing.
    diagram ??= svgDiagram;
    final bare = _bareObject(text);
    if (bare != null) {
      final block = text.substring(bare.start, bare.end);
      if (_decode(block) != null) {
        diagram ??= HubDiagram.fromJson(_decode(block)!);
        text = text.replaceFirst(block, '');
      }
    }
    // A fence that only held the picture leaves an empty ``` ``` pair.
    text =
        text.replaceAll(RegExp(r'```[ \t]*\r?\n[\t\r\n]*```[ \t]*\r?\n?'), '');
    text = text
        .replaceAll(RegExp(r'[ \t]+\n'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return (text: text, diagram: diagram);
  }
}
