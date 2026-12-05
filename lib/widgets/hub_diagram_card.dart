import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:smart_share_card/smart_share_card.dart';

import '../app_config.dart';
import '../chat_studio/hub_diagram_models.dart';
import '../services/hub_diagram_library.dart';
import '../services/hub_svg_sanitizer.dart';
import '../theme/app_theme.dart';
import 'hub_diagram_painters.dart';
import 'hub_quiz_card.dart'
    show
        HubQuizCardCapture,
        HubQuizShareSender,
        captureHubQuizCard,
        shareHubQuizPng;

/// A picture under Madam's answer: a process, a cycle, a classification, a
/// number line, a bar chart, a geometry figure — drawn from the JSON she
/// wrote — one of the ready-made drawings from [HubDiagramLibrary], or an
/// SVG she drew herself (sanitised, see [HubSvgSanitizer]).
///
/// Zoom opens it full screen; share sends it as a PNG. The same widget is
/// what gets rasterised, so what the student sees is what gets shared.
class HubDiagramCard extends StatelessWidget {
  const HubDiagramCard({
    super.key,
    required this.diagram,
    required this.isBangla,
    this.onZoom,
    this.onShare,
    this.showActions = true,
  });

  final HubDiagram diagram;
  final bool isBangla;
  final VoidCallback? onZoom;
  final VoidCallback? onShare;
  final bool showActions;

  String get title {
    if (diagram.title.trim().isNotEmpty) return diagram.title;
    if (diagram.kind == HubDiagramKind.library) {
      final e = HubDiagramLibrary.byId(diagram.libraryId);
      return isBangla ? (e?.titleBn ?? '') : (e?.titleEn ?? '');
    }
    return isBangla ? 'ছবি দিয়ে বোঝানো' : 'Shown as a picture';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey<String>('hub-diagram-card'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(_iconFor(diagram.kind), size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall!.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
              if (showActions) ...<Widget>[
                IconButton(
                  key: const ValueKey<String>('hub-diagram-zoom'),
                  visualDensity: VisualDensity.compact,
                  tooltip: isBangla ? 'বড় করে দেখো' : 'Zoom',
                  icon: const Icon(Icons.zoom_out_map_rounded, size: 19),
                  onPressed: onZoom,
                ),
                IconButton(
                  key: const ValueKey<String>('hub-diagram-share'),
                  visualDensity: VisualDensity.compact,
                  tooltip: isBangla ? 'শেয়ার করো' : 'Share',
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  onPressed: onShare,
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Container(
            key: const ValueKey<String>('hub-diagram-body'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
            ),
            child: DiagramBody(diagram: diagram, isBangla: isBangla),
          ),
          if (diagram.note.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
              child: Text(
                diagram.note,
                style: Theme.of(context).textTheme.bodySmall!.copyWith(
                      fontSize: 11.5,
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ),
        ],
      ),
    );
  }

  static IconData _iconFor(HubDiagramKind kind) {
    switch (kind) {
      case HubDiagramKind.flow:
        return Icons.account_tree_outlined;
      case HubDiagramKind.cycle:
        return Icons.sync_rounded;
      case HubDiagramKind.tree:
        return Icons.lan_outlined;
      case HubDiagramKind.numberLine:
        return Icons.linear_scale_rounded;
      case HubDiagramKind.barChart:
        return Icons.bar_chart_rounded;
      case HubDiagramKind.geometry:
        return Icons.straighten_rounded;
      case HubDiagramKind.library:
        return Icons.image_outlined;
      case HubDiagramKind.svg:
        return Icons.brush_outlined;
      case HubDiagramKind.lineGraph:
        return Icons.show_chart_rounded;
      case HubDiagramKind.pieChart:
        return Icons.pie_chart_outline_rounded;
      case HubDiagramKind.venn:
        return Icons.circle_outlined;
      case HubDiagramKind.graph:
        return Icons.timeline_rounded;
    }
  }
}

/// The drawing itself, laid out for the width it is given.
class DiagramBody extends StatelessWidget {
  const DiagramBody({super.key, required this.diagram, required this.isBangla});

  final HubDiagram diagram;
  final bool isBangla;

  @override
  Widget build(BuildContext context) {
    final ts = DiagramText.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
        switch (diagram.kind) {
          case HubDiagramKind.flow:
            return _FlowView(diagram: diagram, width: width, ts: ts);
          case HubDiagramKind.cycle:
            return _CycleView(diagram: diagram, width: width, ts: ts);
          case HubDiagramKind.tree:
            return _TreeView(diagram: diagram, width: width, ts: ts);
          case HubDiagramKind.numberLine:
            return SizedBox(
              height: 84,
              child: CustomPaint(
                size: Size(width, 84),
                painter: NumberLinePainter(
                    diagram, Theme.of(context).colorScheme, ts, isBangla),
              ),
            );
          case HubDiagramKind.barChart:
            return SizedBox(
              height: BarChartPainter.top + 130 + BarChartPainter.bottomLabel,
              child: CustomPaint(
                size: Size(width,
                    BarChartPainter.top + 130 + BarChartPainter.bottomLabel),
                painter: BarChartPainter(
                    diagram, Theme.of(context).colorScheme, ts, isBangla),
              ),
            );
          case HubDiagramKind.geometry:
            return _GeometryView(diagram: diagram, width: width);
          case HubDiagramKind.library:
            return _LibraryView(diagram: diagram);
          case HubDiagramKind.svg:
            return _SvgView(diagram: diagram);
          case HubDiagramKind.lineGraph:
            return SizedBox(
              height: LineGraphPainter.top + 140 + LineGraphPainter.bottom,
              child: CustomPaint(
                size: Size(width,
                    LineGraphPainter.top + 140 + LineGraphPainter.bottom),
                painter: LineGraphPainter(
                    diagram, Theme.of(context).colorScheme, ts, isBangla),
              ),
            );
          case HubDiagramKind.pieChart:
            return SizedBox(
              height: 180,
              child: CustomPaint(
                size: Size(width, 180),
                painter: PieChartPainter(
                    diagram, Theme.of(context).colorScheme, ts, isBangla),
              ),
            );
          case HubDiagramKind.venn:
            return SizedBox(
              height: 204,
              child: CustomPaint(
                size: Size(width, 204),
                painter:
                    VennPainter(diagram, Theme.of(context).colorScheme, ts),
              ),
            );
          case HubDiagramKind.graph:
            return SizedBox(
              height: 230,
              child: CustomPaint(
                size: Size(width, 230),
                painter: GraphPainter(
                    diagram, Theme.of(context).colorScheme, ts, isBangla),
              ),
            );
        }
      },
    );
  }
}

// ---- shared pieces ---------------------------------------------------------

enum _Tone { input, step, output, root, child }

class _NodeBox extends StatelessWidget {
  const _NodeBox({required this.node, required this.tone, required this.ts});

  final HubDiagramNode node;
  final _Tone tone;
  final DiagramText ts;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Color accent;
    switch (tone) {
      case _Tone.input:
        accent = AppColors.mint;
      case _Tone.step:
        accent = AppColors.indigo;
      case _Tone.output:
        accent = AppColors.coral;
      case _Tone.root:
        accent = AppColors.plum;
      case _Tone.child:
        accent = scheme.primary;
    }
    // Padding and border are the constants DiagramText.nodeHeight measures
    // with; changing one without the other makes boxes overflow.
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: DiagramText.nodePadH, vertical: DiagramText.nodePadV),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: tone == _Tone.child ? 0.07 : 0.13),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            width: DiagramText.nodeBorder,
            color: accent.withValues(alpha: 0.45)),
      ),
      // RichText, not Text: the box height was measured with exactly these
      // styles, and Text would merge in the ambient default style.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          RichText(
            text: TextSpan(
                text: node.label,
                style: ts.label.copyWith(color: scheme.onSurface)),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textScaler: ts.scaler,
          ),
          if (node.sub.isNotEmpty) ...<Widget>[
            const SizedBox(height: 2),
            RichText(
              text: TextSpan(
                  text: node.sub,
                  style: ts.sub.copyWith(color: scheme.onSurfaceVariant)),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textScaler: ts.scaler,
            ),
          ],
        ],
      ),
    );
  }
}

// ---- flow ------------------------------------------------------------------

class _FlowView extends StatelessWidget {
  const _FlowView(
      {required this.diagram, required this.width, required this.ts});

  final HubDiagram diagram;
  final double width;
  final DiagramText ts;

  @override
  Widget build(BuildContext context) {
    final layout = FlowLayout.compute(diagram, width, ts);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      height: layout.height,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(
              painter: DiagramConnectorPainter(
                arrows: layout.arrows,
                arcs: const <DiagramArc>[],
                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
          ),
          ..._boxes(layout),
        ],
      ),
    );
  }

  List<Widget> _boxes(FlowLayout layout) => <Widget>[
        for (final b in layout.inputs)
          Positioned.fromRect(
              rect: b.rect,
              child: _NodeBox(node: b.node, tone: _Tone.input, ts: ts)),
        for (final b in layout.steps)
          Positioned.fromRect(
              rect: b.rect,
              child: _NodeBox(node: b.node, tone: _Tone.step, ts: ts)),
        for (final b in layout.outputs)
          Positioned.fromRect(
              rect: b.rect,
              child: _NodeBox(node: b.node, tone: _Tone.output, ts: ts)),
      ];
}

// ---- cycle -----------------------------------------------------------------

class _CycleView extends StatelessWidget {
  const _CycleView(
      {required this.diagram, required this.width, required this.ts});

  final HubDiagram diagram;
  final double width;
  final DiagramText ts;

  @override
  Widget build(BuildContext context) {
    final layout = CycleLayout.compute(diagram, width, ts);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      height: layout.height,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(
              painter: DiagramConnectorPainter(
                arrows: const <DiagramArrow>[],
                arcs: layout.arcs,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
          ),
          Positioned(
            left: width / 2 - 14,
            top: layout.height / 2 - 14,
            child: Icon(Icons.sync_rounded,
                size: 28, color: scheme.outlineVariant),
          ),
          for (final b in layout.boxes)
            Positioned.fromRect(
              rect: b.rect,
              child: _NodeBox(node: b.node, tone: _Tone.step, ts: ts),
            ),
        ],
      ),
    );
  }
}

// ---- tree ------------------------------------------------------------------

class _TreeView extends StatelessWidget {
  const _TreeView(
      {required this.diagram, required this.width, required this.ts});

  final HubDiagram diagram;
  final double width;
  final DiagramText ts;

  @override
  Widget build(BuildContext context) {
    final layout = TreeLayout.compute(diagram, width, ts);
    final scheme = Theme.of(context).colorScheme;
    final canvas = SizedBox(
      width: layout.width,
      height: layout.height,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(
              painter: DiagramConnectorPainter(
                arrows: layout.arrows,
                arcs: const <DiagramArc>[],
                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
          ),
          for (final b in layout.boxes)
            Positioned.fromRect(
              rect: b.rect,
              child: _NodeBox(
                node: b.node,
                tone:
                    identical(b.node, diagram.root) ? _Tone.root : _Tone.child,
                ts: ts,
              ),
            ),
        ],
      ),
    );
    if (layout.width <= width + 0.5) return canvas;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: canvas,
    );
  }
}

// ---- geometry --------------------------------------------------------------

class _GeometryView extends StatelessWidget {
  const _GeometryView({required this.diagram, required this.width});

  final HubDiagram diagram;
  final double width;

  @override
  Widget build(BuildContext context) {
    final layout = GeometryLayout.compute(diagram, width);
    return SizedBox(
      width: width,
      height: layout.height,
      child: CustomPaint(
        size: Size(width, layout.height),
        painter: GeometryPainter(diagram, layout, Theme.of(context).colorScheme,
            DiagramText.of(context)),
      ),
    );
  }
}

// ---- library ---------------------------------------------------------------

class _LibraryView extends StatelessWidget {
  const _LibraryView({required this.diagram});

  final HubDiagram diagram;

  @override
  Widget build(BuildContext context) {
    final entry = HubDiagramLibrary.byId(diagram.libraryId);
    final scheme = Theme.of(context).colorScheme;
    if (entry == null) {
      return const SizedBox.shrink();
    }
    return SvgPicture.asset(
      entry.asset,
      key: ValueKey<String>('hub-diagram-svg-${entry.id}'),
      fit: BoxFit.contain,
      semanticsLabel: entry.titleBn,
      placeholderBuilder: (_) => SizedBox(
        height: 220,
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: scheme.primary),
          ),
        ),
      ),
    );
  }
}

// ---- Madam's own drawing ---------------------------------------------------

/// A free SVG drawing, already sanitised by [HubSvgSanitizer] when the
/// diagram was built — this only draws it.
class _SvgView extends StatelessWidget {
  const _SvgView({required this.diagram});

  final HubDiagram diagram;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SvgPicture.string(
      diagram.svg,
      key: const ValueKey<String>('hub-diagram-svg-ai'),
      fit: BoxFit.contain,
      semanticsLabel: diagram.title,
      placeholderBuilder: (_) => SizedBox(
        height: 220,
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: scheme.primary),
          ),
        ),
      ),
    );
  }
}

// ---- sheets ----------------------------------------------------------------

/// The picture on its own, pinch-zoomable.
Future<void> showHubDiagramSheet(
  BuildContext context, {
  required HubDiagram diagram,
  required bool isBangla,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetCtx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    isBangla
                        ? 'ছবি — চেপে ধরে বড় করো'
                        : 'Picture — pinch to zoom',
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall!
                        .copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('hub-diagram-sheet-close'),
                  tooltip: isBangla ? 'বন্ধ করো' : 'Close',
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            InteractiveViewer(
              maxScale: 4,
              child: HubDiagramCard(
                  diagram: diagram, isBangla: isBangla, showActions: false),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Share sheet: WhatsApp/Status get the PNG, the clipboard gets the caption.
Future<void> showHubDiagramShareSheet(
  BuildContext context, {
  required HubDiagram diagram,
  required bool isBangla,
  HubQuizShareSender? sender,
  HubQuizCardCapture? capture,
}) {
  final controller = SmartShareCardController();
  final card =
      HubDiagramCard(diagram: diagram, isBangla: isBangla, showActions: false);
  final caption = isBangla
      ? '${AppConfig.appName} — দীপা ম্যাডামের ডায়াগ্রাম: ${card.title}'
      : '${AppConfig.appName} — Deepa Madam\'s diagram: ${card.title}';
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetCtx) => StatefulBuilder(
      builder: (ctx, setModalState) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SmartShareCardCanvas(
                key: const ValueKey<String>('hub-diagram-share-canvas'),
                controller: controller,
                child: card,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey<String>('hub-diagram-share-send'),
                onPressed: () async {
                  final png = await (capture ?? captureHubQuizCard)(controller);
                  if (!sheetCtx.mounted) return;
                  if (png == null) {
                    ScaffoldMessenger.of(sheetCtx).showSnackBar(SnackBar(
                      content: Text(isBangla
                          ? 'ছবি তৈরি করা যায়নি'
                          : 'Could not render the picture'),
                    ));
                    return;
                  }
                  try {
                    await (sender ?? shareHubQuizPng)(png, caption);
                  } catch (_) {
                    await Clipboard.setData(ClipboardData(text: caption));
                  }
                  if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                },
                icon: const Icon(Icons.share_rounded, size: 18),
                label: Text(isBangla
                    ? 'WhatsApp / Status-এ পাঠাও'
                    : 'Share to WhatsApp / Status'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('hub-diagram-share-copy'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: caption));
                  if (!sheetCtx.mounted) return;
                  Navigator.of(sheetCtx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(isBangla
                        ? 'শেয়ার ক্যাপশন কপি হয়েছে'
                        : 'Share caption copied'),
                  ));
                },
                icon: const Icon(Icons.copy_rounded, size: 17),
                label: Text(isBangla ? 'ক্যাপশন কপি' : 'Copy caption'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
