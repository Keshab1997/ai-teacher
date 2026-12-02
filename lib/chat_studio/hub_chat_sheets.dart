import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:flutter/material.dart';

import '../services/pdf_import_service.dart';
import '../services/subject_catalog.dart';
import '../theme/app_theme.dart';
import '../widgets/lesson_rich_text.dart';
import 'hub_chat_controller.dart';
import 'hub_chat_engine.dart';
import 'hub_chat_models.dart';

/// Compact horizontal `ai_key_hub` status & token-saver strip shared by both
/// [ExplainScreen] and [ChatStudioScreen]. Never overflows on narrow screens.
class HubStatusAndEcoBar extends StatelessWidget {
  const HubStatusAndEcoBar({
    super.key,
    required this.isBangla,
    required this.streamEnabled,
    required this.ecoMode,
    required this.modelTier,
    required this.validPairs,
    required this.contextWindowTurns,
    required this.savedTokensPreview,
    required this.sending,
    required this.summarizing,
    required this.onToggleEco,
    required this.onOpenOptions,
    this.onSummarizeAndReset,
    this.notice,
    this.ecoKey,
    this.optionsKey,
    this.summarizeKey,
  });

  final bool isBangla;
  final bool streamEnabled;
  final bool ecoMode;
  final AiModelTier modelTier;
  final int validPairs;
  final int contextWindowTurns;
  final int savedTokensPreview;
  final bool sending;
  final bool summarizing;
  final VoidCallback onToggleEco;
  final VoidCallback onOpenOptions;
  final VoidCallback? onSummarizeAndReset;
  final String? notice;
  final Key? ecoKey;
  final Key? optionsKey;
  final Key? summarizeKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final ecoColor = isDark ? const Color(0xFF4BE0B0) : const Color(0xFF0E7A57);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: Row(
        children: <Widget>[
          InkWell(
            key: ecoKey,
            onTap: onToggleEco,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: ecoMode
                    ? ecoColor.withValues(alpha: 0.16)
                    : scheme.surfaceContainerHighest.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: ecoMode
                      ? ecoColor.withValues(alpha: 0.6)
                      : scheme.outlineVariant,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.bolt_rounded,
                    size: 14,
                    color: ecoMode ? ecoColor : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    'Eco',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: ecoMode ? ecoColor : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          _StatusPill(
            icon: Icons.sensors_rounded,
            color: scheme.primary,
            label: streamEnabled
                ? (isBangla ? 'লাইভ স্ট্রিম' : 'SSE Live')
                : 'JSON',
          ),
          const SizedBox(width: 6),
          _StatusPill(
            color: scheme.onSurfaceVariant,
            label: contextWindowTurns == 0
                ? 'Ctx $validPairs/∞'
                : 'Ctx ${validPairs.clamp(0, contextWindowTurns)}/$contextWindowTurns',
          ),
          if (ecoMode ||
              savedTokensPreview >= 20 ||
              modelTier != AiModelTier.balanced) ...<Widget>[
            const SizedBox(width: 6),
            _StatusPill(
              color: ecoColor,
              label: <String>[
                if (ecoMode) 'Eco',
                if (savedTokensPreview >= 20) '-$savedTokensPreview tok',
                if (modelTier != AiModelTier.balanced)
                  modelTier.studioLabel(isBangla),
              ].join(' · '),
            ),
          ],
          if (validPairs >= 2 && onSummarizeAndReset != null) ...<Widget>[
            const SizedBox(width: 6),
            InkWell(
              key: summarizeKey,
              onTap: (sending || summarizing) ? null : onSummarizeAndReset,
              borderRadius: BorderRadius.circular(9),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.plum.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: AppColors.plum.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (summarizing)
                      const SizedBox(
                        width: 11,
                        height: 11,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      )
                    else
                      const Icon(
                        Icons.compress_rounded,
                        size: 13,
                        color: AppColors.plum,
                      ),
                    const SizedBox(width: 4),
                    Text(
                      summarizing
                          ? (isBangla ? 'সংক্ষিপ্ত হচ্ছে…' : 'Compressing…')
                          : (isBangla
                              ? 'সারসংক্ষেপ ও রিসেট'
                              : 'Summarize & Reset'),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.plum,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(width: 6),
          InkWell(
            key: optionsKey,
            onTap: onOpenOptions,
            borderRadius: BorderRadius.circular(9),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.tune_rounded,
                    size: 13,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    isBangla ? 'টোকেন সেভার' : 'Options',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (notice != null && notice!.isNotEmpty) ...<Widget>[
            const SizedBox(width: 6),
            _StatusPill(
              color: AppColors.marigoldDeep,
              label: notice!,
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    this.icon,
    required this.color,
    required this.label,
  });

  final IconData? icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 11.5, color: color),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsible Local Document Vault dock (`0 vision tokens` + Unicode BM25 RAG).
class HubDocumentVaultBar extends StatefulWidget {
  const HubDocumentVaultBar({
    super.key,
    required this.controller,
    required this.isBangla,
    required this.currentDraft,
    required this.onRunStudyPreset,
    required this.onOpenVaultSheet,
  });

  final HubChatStudioController controller;
  final bool isBangla;
  final String currentDraft;
  final void Function(HubDocStudyPreset preset) onRunStudyPreset;
  final VoidCallback onOpenVaultSheet;

  @override
  State<HubDocumentVaultBar> createState() => _HubDocumentVaultBarState();
}

class _HubDocumentVaultBarState extends State<HubDocumentVaultBar> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final packet = ctrl.liveDocPacket(widget.currentDraft);
    if (ctrl.docPages.isEmpty || packet == null) {
      return const SizedBox.shrink();
    }
    final bn = widget.isBangla;
    final scheme = Theme.of(context).colorScheme;
    final selectedCount = ctrl.docPages.where((p) => p.selected).length;

    return Container(
      key: const ValueKey<String>('hub-doc-vault-bar'),
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: <Widget>[
                  Icon(Icons.menu_book_rounded,
                      size: 16, color: scheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      bn
                          ? 'ডক ভল্ট · $selectedCount/${ctrl.docPages.length} পাতা · ~${packet.usedTokens} tok'
                          : 'Doc Vault · $selectedCount/${ctrl.docPages.length} pages · ~${packet.usedTokens} tok',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  if (packet.savingsPercent > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.mint.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '-${packet.savingsPercent}%',
                        style: const TextStyle(
                          color: AppColors.mint,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.tune_rounded,
                        size: 16, color: scheme.primary),
                    onPressed: widget.onOpenVaultSheet,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    onPressed: ctrl.clearDocVault,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...<Widget>[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        ...HubDocContextMode.values.map((m) {
                          final active = ctrl.docMode == m;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(
                                m.label(bn),
                                style: const TextStyle(fontSize: 10.5),
                              ),
                              selected: active,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => ctrl.setDocMode(m),
                            ),
                          );
                        }),
                        ...[1000, 2000, 4000].map((budget) {
                          final active = ctrl.docTokenBudget == budget;
                          return Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: ChoiceChip(
                              label: Text(
                                '${budget ~/ 1000}k',
                                style: const TextStyle(fontSize: 10.5),
                              ),
                              selected: active,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => ctrl.setDocTokenBudget(budget),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: defaultHubStudyPresets.map((preset) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            avatar: Icon(
                              Icons.auto_awesome_rounded,
                              size: 13,
                              color: scheme.primary,
                            ),
                            label: Text(
                              preset.label(bn),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: ctrl.sending
                                ? null
                                : () => widget.onRunStudyPreset(preset),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Bottom sheet to import multi-page PDFs, paste study notes, and pick page ranges.
Future<void> showHubDocumentVaultSheet({
  required BuildContext context,
  required HubChatStudioController controller,
  required PdfImportService pdfService,
  required bool isBangla,
}) async {
  final titleCtrl = TextEditingController();
  final pasteCtrl = TextEditingController();
  final rangeCtrl = TextEditingController();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetCtx) {
      return ListenableBuilder(
        listenable: controller,
        builder: (ctx, _) {
          final scheme = Theme.of(ctx).colorScheme;
          return Padding(
            padding: EdgeInsets.only(
              left: 18,
              right: 18,
              bottom: MediaQuery.viewInsetsOf(ctx).bottom + 18,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(Icons.menu_book_rounded, color: scheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isBangla
                                ? 'লোকাল ডকুমেন্ট ভল্ট (BM25 RAG · ০ ভিশন টোকেন)'
                                : 'Local Document Vault (BM25 RAG · 0 Vision Tokens)',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      key: const ValueKey<String>('vault-import-pdf'),
                      onPressed: controller.pickingDocs
                          ? null
                          : () => controller.importPdfToVault(pdfService),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: Text(
                        controller.pickingDocs
                            ? (isBangla ? 'PDF খোলা হচ্ছে…' : 'Indexing PDF…')
                            : (isBangla
                                ? 'PDF বই যোগ করো (লোকাল ইনডেক্স)'
                                : 'Import PDF Textbook (Local Index)'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleCtrl,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: isBangla
                            ? 'নোট বা অধ্যায়ের নাম'
                            : 'Notes / Chapter Title',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey<String>('vault-paste-notes'),
                      controller: pasteCtrl,
                      minLines: 2,
                      maxLines: 4,
                      decoration: InputDecoration(
                        labelText: isBangla
                            ? 'পড়ার নোট বা অনুচ্ছেদ পেস্ট করো'
                            : 'Paste study notes or chapter text',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        key: const ValueKey<String>('vault-add-notes-btn'),
                        onPressed: () {
                          controller.addPastedDocument(
                            title: titleCtrl.text,
                            rawText: pasteCtrl.text,
                          );
                          pasteCtrl.clear();
                          titleCtrl.clear();
                        },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                          isBangla ? 'ভল্টে যোগ করো' : 'Add to Vault',
                        ),
                      ),
                    ),
                    if (controller.docPages.isNotEmpty) ...<Widget>[
                      const Divider(height: 20),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              key: const ValueKey<String>('vault-range-input'),
                              controller: rangeCtrl,
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: isBangla
                                    ? 'পৃষ্ঠা পরিসর (যেমন: 1-3, 5)'
                                    : 'Page range (e.g. 1-3, 5)',
                              ),
                              onSubmitted: controller.selectDocRange,
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () =>
                                controller.selectDocRange(rangeCtrl.text),
                            child: Text(isBangla ? 'বেছে নাও' : 'Apply'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ...controller.docPages.take(40).map(
                            (p) => CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              value: p.selected,
                              onChanged: (_) => controller.toggleDocPage(p.id),
                              title: Text(
                                p.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${p.wordCount} words · ~${p.tokens} tok',
                                style: const TextStyle(fontSize: 11),
                              ),
                              secondary: IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                ),
                                onPressed: () => controller.removeDocPage(p.id),
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
  Future<void>.delayed(const Duration(milliseconds: 300), () {
    titleCtrl.dispose();
    pasteCtrl.dispose();
    rangeCtrl.dispose();
  });
}

/// Token Saver & Model Tier configuration sheet (used in both Explain & Studio).
Future<void> showHubOptionsSheet({
  required BuildContext context,
  required bool isBangla,
  required bool ecoMode,
  required bool streamEnabled,
  required bool autoTrimHistory,
  required bool smartMemoryFilter,
  required AiModelTier modelTier,
  required int contextWindowTurns,
  required ValueChanged<bool> onEcoChanged,
  required ValueChanged<bool> onStreamChanged,
  required ValueChanged<bool> onAutoTrimChanged,
  required ValueChanged<bool>? onSmartMemoryChanged,
  required ValueChanged<AiModelTier> onTierChanged,
  required ValueChanged<int> onContextWindowChanged,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetCtx) {
      var curEco = ecoMode;
      var curStream = streamEnabled;
      var curTrim = autoTrimHistory;
      var curMem = smartMemoryFilter;
      var curTier = modelTier;
      var curWindow = contextWindowTurns;
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    isBangla
                        ? 'AI Key Hub স্ট্রিম ও টোকেন সেভার সেটিংস'
                        : 'AI Key Hub Stream & Token Saver Options',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isBangla
                        ? 'মডেল টিয়ার (Pool Tier)'
                        : 'Model Complexity Tier',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: AiModelTier.values.map((t) {
                      return ChoiceChip(
                        label: Text(t.studioLabel(isBangla)),
                        selected: curTier == t,
                        onSelected: (_) {
                          setModalState(() => curTier = t);
                          onTierChanged(t);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: curEco,
                    title: Text(
                      isBangla
                          ? '⚡ Eco Mode (কম টোকেন ও দ্রুত উত্তর)'
                          : '⚡ Eco Mode (Concise + 768 tok cap)',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onChanged: (v) {
                      setModalState(() {
                        curEco = v;
                        if (v) {
                          curTrim = true;
                          curMem = true;
                        }
                      });
                      onEcoChanged(v);
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: curStream,
                    title: Text(
                      isBangla
                          ? 'লাইভ SSE টোকেন স্ট্রিমিং'
                          : 'Real-time SSE Token Streaming',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onChanged: (v) {
                      setModalState(() => curStream = v);
                      onStreamChanged(v);
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: curTrim,
                    title: Text(
                      isBangla
                          ? 'পুরনো চ্যাট অটো-ট্রিম (Auto-Trim)'
                          : 'Auto-Trim Older Turns',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onChanged: (v) {
                      setModalState(() => curTrim = v);
                      onAutoTrimChanged(v);
                    },
                  ),
                  if (onSmartMemoryChanged != null)
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: curMem,
                      title: Text(
                        isBangla
                            ? 'স্মার্ট BM25 মেমরি ফিল্টার'
                            : 'Smart BM25 Memory Filter',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onChanged: (v) {
                        setModalState(() => curMem = v);
                        onSmartMemoryChanged(v);
                      },
                    ),
                  const SizedBox(height: 6),
                  Text(
                    isBangla
                        ? 'কনটেক্সট উইন্ডো: $curWindow জোড়া মেসেজ'
                        : 'Context Window: $curWindow turn pairs',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Slider(
                    value: curWindow.clamp(2, 20).toDouble(),
                    min: 2,
                    max: 20,
                    divisions: 9,
                    label: '$curWindow',
                    onChanged: (v) {
                      final next = v.round();
                      setModalState(() => curWindow = next);
                      onContextWindowChanged(next);
                    },
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Long-Term AI Memory sheet (`ai_key_hub` style).
Future<void> showHubMemorySheet({
  required BuildContext context,
  required HubChatStudioController controller,
  required bool isBangla,
}) async {
  final textCtrl = TextEditingController();
  var selectedCat = HubMemoryCategory.general;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return ListenableBuilder(
            listenable: controller,
            builder: (_, __) {
              return Padding(
                padding: EdgeInsets.only(
                  left: 18,
                  right: 18,
                  bottom: MediaQuery.viewInsetsOf(ctx).bottom + 18,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(Icons.psychology_rounded,
                              color: AppColors.plum),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isBangla
                                  ? 'লং-টার্ম AI মেমরি'
                                  : 'Long-Term AI Memory',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Switch.adaptive(
                            value: controller.memoryEnabled,
                            onChanged: controller.setMemoryEnabled,
                          ),
                        ],
                      ),
                      if (controller.turns.isNotEmpty)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: controller.extractingMemories
                                ? null
                                : controller.autoExtractMemoriesFromChat,
                            icon: const Icon(Icons.auto_awesome_rounded,
                                size: 16),
                            label: Text(
                              controller.extractingMemories
                                  ? (isBangla ? 'খুঁজছি…' : 'Extracting…')
                                  : (isBangla
                                      ? 'এই চ্যাট থেকে অটো-এক্সট্র্যাক্ট করো'
                                      : 'Auto-Extract from Chat'),
                            ),
                          ),
                        ),
                      Wrap(
                        spacing: 6,
                        children: HubMemoryCategory.values
                            .where((c) => c != HubMemoryCategory.activity)
                            .map((c) {
                          return ChoiceChip(
                            label: Text(
                              c.label(isBangla),
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: selectedCat == c,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) =>
                                setModalState(() => selectedCat = c),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              key: const ValueKey<String>('hub-memory-input'),
                              controller: textCtrl,
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: isBangla
                                    ? 'যেমন: আমি ক্লাস ১০ WBBSE ছাত্র…'
                                    : 'e.g. Explain with simple diagrams…',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            key: const ValueKey<String>('hub-memory-add-btn'),
                            onPressed: () {
                              if (textCtrl.text.trim().isEmpty) return;
                              controller.addMemory(
                                textCtrl.text,
                                category: selectedCat,
                              );
                              textCtrl.clear();
                            },
                            child: Text(isBangla ? 'যোগ' : 'Add'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Flexible(
                        child: controller.memories.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(20),
                                child: Text(
                                  isBangla
                                      ? 'এখনো কোনো মেমরি নেই। প্রতিটা ব্যাখ্যা ও quiz নিজে থেকে এখানে জমে — চাইলে পিন করো বা উপরে লেখো।'
                                      : 'No saved memories yet. Every explanation and quiz is logged here automatically; you can also pin a reply or add one above.',
                                  textAlign: TextAlign.center,
                                ),
                              )
                            : ListView.builder(
                                shrinkWrap: true,
                                itemCount: controller.memories.length,
                                itemBuilder: (_, i) {
                                  final m = controller.memories[i];
                                  return ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Checkbox(
                                      value: m.enabled,
                                      onChanged: (_) =>
                                          controller.toggleMemory(m.id),
                                    ),
                                    title: Text(
                                      m.content,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                    subtitle: Text(
                                      m.auto
                                          ? '${isBangla ? 'অটো লগ' : 'Auto log'} · '
                                              '${hubMemoryTimeStamp(m.createdAt)}'
                                              '${m.subject.isEmpty ? '' : ' · ${SubjectCatalog.label(m.subject, isBangla)}'}'
                                          : m.category.label(isBangla),
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    trailing: IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                      ),
                                      onPressed: () =>
                                          controller.deleteMemory(m.id),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
    },
  );
  Future<void>.delayed(const Duration(milliseconds: 300), textCtrl.dispose);
}

/// Persistent searchable Chat History sidebar / drawer (`ai_key_hub` style).
/// Full-height reader for a long Madam reply: same [LessonRichText] as the
/// bubble, but the whole screen and a larger line height, so a 600-word
/// explanation is read like a page instead of inside a 94%-wide bubble.
Future<void> showHubAnswerReaderSheet({
  required BuildContext context,
  required String title,
  required String content,
  required bool isBangla,
  VoidCallback? onReadAloud,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return DraggableScrollableSheet(
        initialChildSize: 0.92,
        minChildSize: 0.5,
        maxChildSize: 1,
        expand: false,
        builder: (BuildContext _, ScrollController controller) => Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 6, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (onReadAloud != null)
                    IconButton(
                      tooltip: isBangla ? 'পড়ে শোনাও' : 'Read aloud',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.volume_up_rounded,
                          size: 19, color: scheme.primary),
                      onPressed: onReadAloud,
                    ),
                  IconButton(
                    key: const ValueKey<String>('studio-reader-close'),
                    tooltip: isBangla ? 'বন্ধ করো' : 'Close',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.of(ctx).maybePop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                children: <Widget>[
                  LessonRichText(
                    content,
                    style: const TextStyle(fontSize: 15.5, height: 1.6),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class HubHistoryPanel extends StatefulWidget {
  const HubHistoryPanel({
    super.key,
    required this.controller,
    required this.isBangla,
    this.onCloseDrawer,
  });

  final HubChatStudioController controller;
  final bool isBangla;
  final VoidCallback? onCloseDrawer;

  @override
  State<HubHistoryPanel> createState() => _HubHistoryPanelState();
}

class _HubHistoryPanelState extends State<HubHistoryPanel> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final bn = widget.isBangla;
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final filtered = ctrl.filteredSessions(_searchCtrl.text);
        return SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        bn ? 'চ্যাট হিস্ট্রি' : 'Chat History',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        ctrl.newChat();
                        widget.onCloseDrawer?.call();
                      },
                      icon: const Icon(Icons.add_comment_rounded, size: 16),
                      label: Text(bn ? 'নতুন' : 'New'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: TextField(
                  key: const ValueKey<String>('hub-history-search'),
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    hintText: bn ? 'চ্যাট খুঁজুন…' : 'Search chats…',
                  ),
                ),
              ),
              const Divider(height: 12),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          bn ? 'কোনো সেভ করা চ্যাট নেই' : 'No saved chats yet',
                        ),
                      )
                    : ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final sess = filtered[index];
                          final selected = sess.id == ctrl.activeSessionId;
                          return ListTile(
                            selected: selected,
                            leading: Icon(
                              sess.pinned
                                  ? Icons.push_pin_rounded
                                  : Icons.chat_bubble_outline_rounded,
                              size: 18,
                            ),
                            title: Text(
                              sess.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
                            subtitle: Text(
                              '${sess.messageCount} msgs',
                              style: const TextStyle(fontSize: 11),
                            ),
                            onTap: () {
                              ctrl.selectSession(sess.id);
                              widget.onCloseDrawer?.call();
                            },
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    sess.pinned
                                        ? Icons.push_pin_rounded
                                        : Icons.push_pin_outlined,
                                    size: 16,
                                  ),
                                  onPressed: () =>
                                      ctrl.togglePinSession(sess.id),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 16,
                                  ),
                                  onPressed: () => ctrl.deleteSession(sess.id),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
