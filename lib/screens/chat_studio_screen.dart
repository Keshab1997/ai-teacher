import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smart_image_prep_kit/smart_image_prep_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

import '../chat_studio/hub_chat_controller.dart';
import '../chat_studio/hub_chat_engine.dart';
import '../chat_studio/hub_chat_models.dart';
import '../chat_studio/hub_chat_sheets.dart';
import '../models/ai_language.dart';
import '../services/entitlement_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../utils/chat_ux_helpers.dart';
import '../widgets/hub_quiz_card.dart';
import '../widgets/lesson_rich_text.dart';
import '../widgets/premium_gate.dart';
import '../widgets/study_surfaces.dart';

/// Standalone `ai_key_hub`-style AI Chat Studio screen for AI Teacher:
/// Real-time SSE streaming, Red Stop button, `⚡ Eco` Mode, Local Document Vault
/// BM25 RAG (0 Vision Tokens), Persistent Chat History Drawer, Long-Term Memory,
/// Markdown + LaTeX, and Deepa Madam 13-language Voice!
class ChatStudioScreen extends StatefulWidget {
  const ChatStudioScreen({
    super.key,
    this.initialSubject = '',
    this.picker,
  });

  final String initialSubject;
  final ImagePicker? picker;

  @override
  State<ChatStudioScreen> createState() => _ChatStudioScreenState();
}

class _ChatStudioScreenState extends State<ChatStudioScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  late final ImagePicker _picker = widget.picker ?? ImagePicker();

  HubChatStudioController? _ctrl;
  SmartVoiceController? _voiceRef;
  String? _speakingTurnId;
  bool _desktopRailOpen = true;
  int _lastTurnCount = 0;
  int _lastTailLen = 0;
  int _lastQuizSig = -1;

  /// Turns whose long bubble the student has opened with "আরও পড়ো".
  final Set<String> _expandedTurnIds = <String>{};
  bool _showJumpToLatest = false;

  /// Above this many characters a finished bubble collapses to a preview.
  static const int _collapseThresholdChars = 450;
  static const double _collapsedHeight = 230;

  TeacherServices get _services => TeacherScope.of(context);

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final show = pos.maxScrollExtent - pos.pixels > 420;
    if (show != _showJumpToLatest && mounted) {
      setState(() => _showJumpToLatest = show);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = _services;
    _voiceRef = services.voice;
    if (_ctrl == null) {
      final ctrl = HubChatStudioController(
        ai: services.ai,
        languageResolver: () => services.languageCode,
        isBanglaResolver: () => services.isBangla,
        studentContextResolver: () =>
            services.studentProfile.profile?.aiContext,
        initialSubject: widget.initialSubject,
      );
      _ctrl = ctrl;
      ctrl.addListener(_onControllerChanged);
      unawaited(ctrl.init());
    }
  }

  void _onControllerChanged() {
    final c = _ctrl;
    if (!mounted || c == null) return;
    final count = c.turns.length;
    final tail = count > 0 ? c.turns.last : null;
    final tailLen = tail?.content.length ?? 0;
    // A quiz tap changes neither the turn count nor `content`, so follow the
    // card's own cursor (question index + answered count) as well.
    final quizSig = tail?.quiz == null
        ? -1
        : tail!.quiz!.index * 100 +
            tail.quiz!.answers.length +
            (tail.quiz!.resultsShown ? 1000 : 0);
    final newTurn = count != _lastTurnCount;
    final quizMoved = quizSig != _lastQuizSig;
    final streamGrew = c.sending && (tailLen - _lastTailLen).abs() >= 28;
    _lastTurnCount = count;
    _lastTailLen = tailLen;
    _lastQuizSig = quizSig;
    if (newTurn || quizMoved || streamGrew) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollCtrl.hasClients) return;
        final pos = _scrollCtrl.position;
        // Always follow a new turn or a quiz advance; follow the stream only
        // while the student is already near the bottom (so they can scroll
        // back and read a long answer without being yanked down).
        final nearBottom = pos.maxScrollExtent - pos.pixels < 260;
        if (newTurn || quizMoved || nearBottom) {
          _scrollCtrl.jumpTo(pos.maxScrollExtent);
        }
      });
    }
  }

  @override
  void dispose() {
    if (_voiceRef?.isSpeaking == true) {
      unawaited(_voiceRef!.stop());
    }
    _ctrl?.removeListener(_onControllerChanged);
    _ctrl?.dispose();
    _scrollCtrl.removeListener(_onScroll);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<bool> _checkEntitlementGate() async {
    final services = _services;
    if (!services.remoteConfig.aiEnabled) {
      await showAiPausedSheet(context);
      return false;
    }
    final allowed = await services.entitlement.consume(MeteredFeature.doubt);
    if (!mounted) return false;
    if (!allowed) {
      await showUpgradeSheet(context);
      return false;
    }
    return true;
  }

  Future<void> _send(
      [String? presetText, HubDocContextMode? modeOverride]) async {
    final ctrl = _ctrl;
    if (ctrl == null || ctrl.sending) return;
    final text = presetText ?? _inputCtrl.text;
    if (presetText == null) _inputCtrl.clear();
    await ctrl.sendMessage(
      text,
      docModeOverride: modeOverride,
      beforeSendGate: _checkEntitlementGate,
    );
  }

  Future<void> _pickImage() async {
    final ctrl = _ctrl;
    if (ctrl == null || ctrl.sending) return;
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
        maxWidth: 1800,
      );
      if (file == null || !mounted) return;
      final raw = await file.readAsBytes();
      Uint8List outbound = raw;
      try {
        final prep = SmartImagePreprocessor.prepareBytes(
          raw,
          preset: ImagePrepPreset.forMode(ImagePrepMode.aiFast),
        );
        if (prep.width > 1 || prep.height > 1) outbound = prep.bytes;
      } catch (_) {}
      ctrl.attachImage(HubAttachedImage(bytes: outbound, name: file.name));
    } catch (_) {}
  }

  Future<void> _listenVoice() async {
    final services = _services;
    final heard = await services.voice.listenOnce(bangla: services.isBangla);
    if (!mounted || heard == null || heard.trim().isEmpty) return;
    await _send(heard);
  }

  void _speakTurn(String id, String rawText) {
    final voice = _services.voice;
    final cleaned = ChatUxHelpers.cleanForSpeech(rawText);
    setState(() => _speakingTurnId = id);
    unawaited(voice.speak(cleaned.isEmpty ? rawText : cleaned));
  }

  void _stopSpeak() {
    setState(() => _speakingTurnId = null);
    unawaited(_services.voice.stop());
  }

  Future<void> _copyTranscript() async {
    final ctrl = _ctrl;
    if (ctrl == null || ctrl.turns.isEmpty) return;
    final session = ctrl.activeSession ??
        HubChatSession(
          id: ctrl.activeSessionId,
          title: 'AI Teacher Chat',
          messages: ctrl.turns,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
    await Clipboard.setData(
      ClipboardData(text: exportHubSessionToMarkdown(session)),
    );
    ctrl.showNotice(
      _services.isBangla ? 'চ্যাট কপি হয়েছে' : 'Markdown transcript copied',
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = _services;
    final ctrl = _ctrl;
    if (ctrl == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        ctrl,
        services.preferences,
        services.voice,
      ]),
      builder: (context, _) {
        final bn = services.isBangla;
        final isWide = MediaQuery.sizeOf(context).width >= 880;
        final preview = ctrl.liveSaverPreview(_inputCtrl.text);
        final legalStrings =
            bn ? const LegalStrings.bn() : const LegalStrings();

        return Scaffold(
          key: _scaffoldKey,
          drawer: !isWide
              ? Drawer(
                  child: HubHistoryPanel(
                    controller: ctrl,
                    isBangla: bn,
                    onCloseDrawer: () => Navigator.of(context).maybePop(),
                  ),
                )
              : null,
          appBar: AppBar(
            titleSpacing: 0,
            leading:
                BackButton(onPressed: () => Navigator.of(context).maybePop()),
            title: Row(
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.marigold.withValues(alpha: 0.6),
                      width: 1.5,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    'assets/madam/madam_chat_avatar.png',
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        bn ? 'দীপা AI চ্যাট স্টুডিও' : 'Deepa AI Chat Studio',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        bn
                            ? 'SSE স্ট্রিম · ডক ভল্ট RAG · মেমরি'
                            : 'SSE Live · Doc Vault RAG · Memory',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              IconButton(
                key: const ValueKey<String>('studio-history-btn'),
                visualDensity: VisualDensity.compact,
                tooltip: bn ? 'চ্যাট হিস্ট্রি' : 'Chat History',
                icon: Icon(
                  isWide
                      ? (_desktopRailOpen
                          ? Icons.menu_open_rounded
                          : Icons.menu_rounded)
                      : Icons.history_rounded,
                  size: 20,
                ),
                onPressed: () {
                  if (isWide) {
                    setState(() => _desktopRailOpen = !_desktopRailOpen);
                  } else {
                    _scaffoldKey.currentState?.openDrawer();
                  }
                },
              ),
              IconButton(
                key: const ValueKey<String>('studio-memory-btn'),
                visualDensity: VisualDensity.compact,
                tooltip: bn ? 'লং-টার্ম মেমরি' : 'Long-Term Memory',
                icon: Badge(
                  isLabelVisible:
                      ctrl.memoryEnabled && ctrl.activeMemoriesCount > 0,
                  label: Text('${ctrl.activeMemoriesCount}'),
                  child: const Icon(Icons.psychology_rounded, size: 20),
                ),
                onPressed: () => showHubMemorySheet(
                  context: context,
                  controller: ctrl,
                  isBangla: bn,
                ),
              ),
              if (ctrl.turns.isNotEmpty)
                IconButton(
                  key: const ValueKey<String>('studio-export-btn'),
                  visualDensity: VisualDensity.compact,
                  tooltip: bn ? 'চ্যাট কপি করো' : 'Copy Transcript',
                  icon: const Icon(Icons.download_rounded, size: 19),
                  onPressed: _copyTranscript,
                ),
              IconButton(
                key: const ValueKey<String>('studio-new-chat-btn'),
                visualDensity: VisualDensity.compact,
                tooltip: bn ? 'নতুন চ্যাট' : 'New Chat',
                icon: const Icon(Icons.add_comment_rounded, size: 19),
                onPressed: ctrl.sending ? null : ctrl.newChat,
              ),
            ],
          ),
          body: StudyPageBackground(
            child: SafeArea(
              child: Row(
                children: <Widget>[
                  if (isWide && _desktopRailOpen)
                    SizedBox(
                      width: 270,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          border: Border(
                            right: BorderSide(
                              color:
                                  Theme.of(context).colorScheme.outlineVariant,
                            ),
                          ),
                        ),
                        child: HubHistoryPanel(
                          controller: ctrl,
                          isBangla: bn,
                        ),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        HubStatusAndEcoBar(
                          ecoKey: const ValueKey<String>('studio-eco-toggle'),
                          optionsKey:
                              const ValueKey<String>('studio-options-btn'),
                          summarizeKey:
                              const ValueKey<String>('studio-summarize-reset'),
                          isBangla: bn,
                          streamEnabled: ctrl.streamEnabled,
                          ecoMode: ctrl.ecoMode,
                          modelTier: ctrl.modelTier,
                          validPairs: ctrl.validMessagePairs,
                          contextWindowTurns: ctrl.contextWindowTurns,
                          savedTokensPreview: preview.totalSavedTokens,
                          sending: ctrl.sending,
                          summarizing: ctrl.summarizing,
                          notice: ctrl.notice,
                          onToggleEco: ctrl.toggleEcoMode,
                          onSummarizeAndReset: ctrl.summarizeAndResetHistory,
                          onOpenOptions: () => showHubOptionsSheet(
                            context: context,
                            isBangla: bn,
                            ecoMode: ctrl.ecoMode,
                            streamEnabled: ctrl.streamEnabled,
                            autoTrimHistory: ctrl.autoTrimHistory,
                            smartMemoryFilter: ctrl.smartMemoryFilter,
                            modelTier: ctrl.modelTier,
                            contextWindowTurns: ctrl.contextWindowTurns,
                            onEcoChanged: ctrl.setEcoMode,
                            onStreamChanged: ctrl.setStreamEnabled,
                            onAutoTrimChanged: ctrl.setAutoTrimHistory,
                            onSmartMemoryChanged: ctrl.setSmartMemoryFilter,
                            onTierChanged: ctrl.setModelTier,
                            onContextWindowChanged: ctrl.setContextWindowTurns,
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            children: <Widget>[
                              Positioned.fill(
                                child: ctrl.turns.isEmpty
                                    ? _buildEmptyState(
                                        context, bn, legalStrings)
                                    : ListView.builder(
                                        controller: _scrollCtrl,
                                        padding: const EdgeInsets.fromLTRB(
                                            16, 10, 16, 14),
                                        itemCount: ctrl.turns.length + 1,
                                        itemBuilder: (context, index) {
                                          if (index == 0) {
                                            return Padding(
                                              padding: const EdgeInsets.only(
                                                  bottom: 10),
                                              child: DomainDisclaimerBanner(
                                                domain: LegalDomain.aiGenerated,
                                                strings: legalStrings,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 6,
                                                ),
                                              ),
                                            );
                                          }
                                          return _buildTurnBubble(
                                            context,
                                            ctrl,
                                            ctrl.turns[index - 1],
                                            bn,
                                          );
                                        },
                                      ),
                              ),
                              if (_showJumpToLatest)
                                Positioned(
                                  right: 14,
                                  bottom: 10,
                                  child: Material(
                                    color:
                                        Theme.of(context).colorScheme.surface,
                                    elevation: 3,
                                    shape: const CircleBorder(),
                                    child: IconButton(
                                      key: const ValueKey<String>(
                                          'studio-jump-latest'),
                                      tooltip: bn
                                          ? 'একদম নিচে যাও'
                                          : 'Jump to latest',
                                      icon: const Icon(
                                          Icons.arrow_downward_rounded,
                                          size: 20),
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                      onPressed: () {
                                        if (!_scrollCtrl.hasClients) return;
                                        _scrollCtrl.animateTo(
                                          _scrollCtrl.position.maxScrollExtent,
                                          duration:
                                              const Duration(milliseconds: 220),
                                          curve: Curves.easeOut,
                                        );
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        HubDocumentVaultBar(
                          controller: ctrl,
                          isBangla: bn,
                          currentDraft: _inputCtrl.text,
                          onRunStudyPreset: (preset) =>
                              _send(preset.prompt(bn), preset.mode),
                          onOpenVaultSheet: () => showHubDocumentVaultSheet(
                            context: context,
                            controller: ctrl,
                            pdfService: services.pdf,
                            isBangla: bn,
                          ),
                        ),
                        if (ctrl.attachment != null)
                          _buildAttachmentDock(context, ctrl, bn),
                        _buildVoiceStatusStrip(context, services, bn),
                        _buildComposer(context, ctrl, services, bn),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    bool bn,
    LegalStrings legalStrings,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final starters = bn
        ? const <(String, String)>[
            (
              'বিজ্ঞান তুলনা ছক',
              'সালোকসংশ্লেষ এবং শ্বসনের মধ্যে পার্থক্য একটি সুন্দর Markdown টেবিলে সহজ বাংলায় বুঝিয়ে দাও।'
            ),
            (
              'ইতিহাস কুইজ (MCQ)',
              'ভারতের ইতিহাস থেকে ৫টি গুরুত্বপূর্ণ MCQ প্রশ্ন ও উত্তরসহ সংক্ষিপ্ত ব্যাখ্যা দাও।'
            ),
            (
              'ভৌতবিজ্ঞান সূত্র',
              'ওহমের সূত্রটি সহজ উদাহরণ ও ধাপে ধাপে ব্যাখ্যা করো।'
            ),
            (
              'ইংরেজি গ্রামার',
              'Active থেকে Passive Voice করার সহজ নিয়মগুলো উদাহরণসহ বাংলায় বোঝাও।'
            ),
          ]
        : const <(String, String)>[
            (
              'Science Comparison Table',
              'Explain the difference between Photosynthesis and Respiration in a clean Markdown table.'
            ),
            (
              'History Practice MCQs',
              'Give me 5 important History MCQ questions with options and short explanations.'
            ),
            (
              'Physics Formula Step-by-Step',
              "Explain Ohm's Law step by step with a simple everyday example."
            ),
            (
              'English Grammar Guide',
              'Explain Active to Passive Voice rules with clear, student-friendly examples.'
            ),
          ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: <Widget>[
        DomainDisclaimerBanner(
          domain: LegalDomain.aiGenerated,
          strings: legalStrings,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        ),
        const SizedBox(height: 14),
        StudySurfaceCard(
          accentColor: AppColors.indigo,
          padding: const EdgeInsets.all(18),
          child: Column(
            children: <Widget>[
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: <Color>[AppColors.indigo, AppColors.plum],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                bn
                    ? 'যেকোনো অধ্যায় বা প্রশ্ন নিয়ে দীপা ম্যাডামের সাথে চ্যাট করো'
                    : 'Ask Deepa Madam anything — live streaming & study RAG',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                bn
                    ? 'নিচের বই আইকন থেকে পুরো PDF বা নোট যোগ করে ০ ভিশন টোকেনে প্রশ্ন করতে পারো।'
                    : 'Tap the book icon below to index PDFs or notes locally at 0 vision tokens.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: starters.map((item) {
                  return ActionChip(
                    avatar: Icon(
                      Icons.bolt_rounded,
                      size: 15,
                      color: scheme.primary,
                    ),
                    label: Text(item.$1),
                    onPressed: () => _send(item.$2),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTurnBubble(
    BuildContext context,
    HubChatStudioController ctrl,
    HubChatTurn turn,
    bool bn,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final isUser = turn.role == HubTurnRole.user;
    final isError = turn.role == HubTurnRole.error;
    final meta = turn.meta;
    final isSpeaking = _services.voice.isSpeaking && _speakingTurnId == turn.id;
    final streaming = meta?.streaming == true;
    final bubbleBg = isUser
        ? AppColors.indigo
        : (isDark ? AppColors.darkElevated : Colors.white);

    final Widget body = isUser
        ? SelectableText(
            turn.content,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14.5,
              height: 1.45,
            ),
          )
        : isError
            ? Text(
                turn.content,
                style: const TextStyle(
                  color: AppColors.coral,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              )
            : (turn.content.isEmpty && streaming)
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        bn
                            ? 'দীপা ম্যাডাম লিখছেন…'
                            : 'Deepa Madam is streaming…',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  )
                : LessonRichText(
                    streaming ? '${turn.content} ▍' : turn.content,
                  );

    // Long finished bubbles open collapsed: a 12-line pasted question or a
    // 700-word answer should not own the whole screen until asked to.
    final collapsible =
        !streaming && !isError && turn.content.length > _collapseThresholdChars;
    final expanded = _expandedTurnIds.contains(turn.id);
    final quiz = (!isUser && !isError && !streaming) ? turn.quiz : null;
    // Suggestions live under Madam's newest reply only — older turns are
    // history, and a chip row under every bubble is noise.
    final isLastTurn = ctrl.turns.isNotEmpty && ctrl.turns.last.id == turn.id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * (isUser ? 0.85 : 0.94),
          ),
          child: Column(
            crossAxisAlignment:
                isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: <Widget>[
              if (turn.badge != null && turn.badge!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      turn.badge!,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: isUser
                      ? AppColors.indigo
                      : isError
                          ? AppColors.coral.withValues(alpha: 0.14)
                          : bubbleBg,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(isUser ? 18 : 4),
                    bottomRight: Radius.circular(isUser ? 4 : 18),
                  ),
                  border: Border.all(
                    color: isUser
                        ? Colors.transparent
                        : isError
                            ? AppColors.coral.withValues(alpha: 0.45)
                            : scheme.outlineVariant,
                  ),
                ),
                child: collapsible
                    ? _CollapsibleBubble(
                        key: ValueKey<String>('studio-collapsible-${turn.id}'),
                        collapsed: !expanded,
                        maxHeight: _collapsedHeight,
                        fadeColor: isUser ? AppColors.indigo : bubbleBg,
                        labelColor: isUser ? Colors.white : scheme.primary,
                        isBangla: bn,
                        onToggle: () => setState(() {
                          if (!_expandedTurnIds.remove(turn.id)) {
                            _expandedTurnIds.add(turn.id);
                          }
                        }),
                        child: body,
                      )
                    : body,
              ),
              if (quiz != null)
                HubQuizCard(
                  quiz: quiz,
                  isBangla: bn,
                  onAnswer: (i) => ctrl.answerQuizOption(turn.id, i),
                  onNext: () => ctrl.nextQuizQuestion(turn.id),
                  onRestart: () => ctrl.restartQuiz(turn.id),
                  onExplainMissed: () => ctrl.explainQuizMisses(
                    turn.id,
                    beforeSendGate: _checkEntitlementGate,
                  ),
                  onRetryMissed: () => ctrl.retryMissedQuiz(
                    turn.id,
                    beforeSendGate: _checkEntitlementGate,
                  ),
                  onShare: () => showHubQuizShareSheet(
                    context,
                    quiz: quiz,
                    isBangla: bn,
                  ),
                ),
              if (!isUser && !isError && !streaming)
                Padding(
                  padding: const EdgeInsets.only(top: 5, left: 2),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      if (meta?.model != null && meta!.model!.isNotEmpty)
                        _metaTag(scheme.onSurfaceVariant, meta.model!),
                      if (meta?.ttftMs != null)
                        _metaTag(scheme.primary, 'TTFT ${meta!.ttftMs}ms'),
                      if (meta?.promptTokens != null ||
                          meta?.completionTokens != null)
                        _metaTag(
                          scheme.onSurfaceVariant,
                          '${meta?.promptTokens ?? 0}→${meta?.completionTokens ?? 0} tok',
                        ),
                      if (meta?.savingsLabel != null)
                        _metaTag(AppColors.mint, meta!.savingsLabel!),
                      if (meta?.aborted == true)
                        _metaTag(
                          AppColors.coral,
                          bn ? 'থামানো হয়েছে' : 'Stopped',
                        ),
                      if (turn.content.length > 300)
                        IconButton(
                          key: ValueKey<String>('studio-expand-${turn.id}'),
                          visualDensity: VisualDensity.compact,
                          constraints:
                              const BoxConstraints(minWidth: 28, minHeight: 28),
                          padding: EdgeInsets.zero,
                          tooltip: bn ? 'পুরো উত্তর পড়ো' : 'Read full answer',
                          icon: Icon(
                            Icons.open_in_full_rounded,
                            size: 15,
                            color: scheme.onSurfaceVariant,
                          ),
                          onPressed: () => showHubAnswerReaderSheet(
                            context: context,
                            title: bn
                                ? 'দীপা ম্যাডামের উত্তর'
                                : 'Deepa Madam\'s answer',
                            content: turn.content,
                            isBangla: bn,
                            onReadAloud: () =>
                                _speakTurn(turn.id, turn.content),
                          ),
                        ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        padding: EdgeInsets.zero,
                        tooltip: isSpeaking
                            ? (bn ? 'থামাও' : 'Stop voice')
                            : (bn ? 'পড়ে শোনাও' : 'Read aloud'),
                        icon: Icon(
                          isSpeaking
                              ? Icons.stop_circle_rounded
                              : Icons.volume_up_rounded,
                          size: 16,
                          color: isSpeaking ? AppColors.coral : scheme.primary,
                        ),
                        onPressed: () => isSpeaking
                            ? _stopSpeak()
                            : _speakTurn(turn.id, turn.content),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        padding: EdgeInsets.zero,
                        tooltip: bn ? 'কপি করো' : 'Copy',
                        icon: Icon(
                          Icons.copy_rounded,
                          size: 15,
                          color: scheme.onSurfaceVariant,
                        ),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: turn.content),
                          );
                          ctrl.showNotice(
                            bn ? 'উত্তর কপি হয়েছে' : 'Reply copied',
                          );
                        },
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        padding: EdgeInsets.zero,
                        tooltip: bn ? 'আবার তৈরি করো' : 'Regenerate',
                        icon: Icon(
                          Icons.refresh_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                        onPressed: () => ctrl.regenerateFromAssistantTurn(
                          turn.id,
                          beforeSendGate: _checkEntitlementGate,
                        ),
                      ),
                      IconButton(
                        key: ValueKey<String>('studio-pin-mem-${turn.id}'),
                        visualDensity: VisualDensity.compact,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        padding: EdgeInsets.zero,
                        tooltip: bn ? 'মেমরিতে রাখো' : 'Pin to Memory',
                        icon: Icon(
                          Icons.psychology_alt_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                        onPressed: () => ctrl.pinTurnToMemory(turn),
                      ),
                    ],
                  ),
                ),
              if (!isUser &&
                  !isError &&
                  !streaming &&
                  isLastTurn &&
                  !ctrl.sending)
                _buildQuickReplies(context, ctrl, bn,
                    turnHasQuiz: quiz != null),
            ],
          ),
        ),
      ),
    );
  }

  /// "Explain simpler / example / exam tip / quiz" one-tap follow-ups under
  /// the latest reply; each sends a normal turn (the quiz chip routes to the
  /// quiz card through the same intent check as typed text).
  Widget _buildQuickReplies(
    BuildContext context,
    HubChatStudioController ctrl,
    bool bn, {
    required bool turnHasQuiz,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final replies = hubQuickReplies(bn: bn, turnHasQuiz: turnHasQuiz);
    return Padding(
      key: const ValueKey<String>('studio-quick-replies'),
      padding: const EdgeInsets.only(top: 2, left: 2),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: <Widget>[
          for (var i = 0; i < replies.length; i++)
            ActionChip(
              key: ValueKey<String>('studio-quick-reply-$i'),
              visualDensity: VisualDensity.compact,
              avatar: Icon(
                Icons.auto_awesome_rounded,
                size: 13,
                color: scheme.primary,
              ),
              label: Text(
                replies[i].label,
                style: const TextStyle(fontSize: 11),
              ),
              onPressed: () => _send(replies[i].prompt),
            ),
        ],
      ),
    );
  }

  Widget _metaTag(Color color, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildAttachmentDock(
    BuildContext context,
    HubChatStudioController ctrl,
    bool bn,
  ) {
    final att = ctrl.attachment!;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.image_rounded, color: scheme.primary, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${att.name} · Direct Vision',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded, size: 17),
            onPressed: ctrl.clearAttachment,
          ),
        ],
      ),
    );
  }

  Widget _buildVoiceStatusStrip(
    BuildContext context,
    TeacherServices services,
    bool bn,
  ) {
    final voice = services.voice;
    return ListenableBuilder(
      listenable: voice,
      builder: (BuildContext context, Widget? _) {
        if (!voice.isSpeaking) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        final speedLabel = switch (voice.speedPreset) {
          VoiceSpeedPreset.slow => bn ? 'ধীরে' : 'Slow',
          VoiceSpeedPreset.normal => bn ? 'স্বাভাবিক' : 'Normal',
          VoiceSpeedPreset.fast => bn ? 'দ্রুত' : 'Fast',
        };
        return Padding(
          key: const ValueKey<String>('studio-tts-active-bar'),
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.28),
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.record_voice_over_rounded,
                  size: 16,
                  color: scheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    bn
                        ? 'দীপা ম্যাডাম শান্তভাবে পড়ে শোনাচ্ছেন…'
                        : 'Deepa Madam is reading aloud…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey<String>('studio-tts-speed-cycle'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(44, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  onPressed: () {
                    final next = switch (voice.speedPreset) {
                      VoiceSpeedPreset.slow => VoiceSpeedPreset.normal,
                      VoiceSpeedPreset.normal => VoiceSpeedPreset.fast,
                      VoiceSpeedPreset.fast => VoiceSpeedPreset.slow,
                    };
                    unawaited(voice.setSpeedPreset(next));
                  },
                  child: Text(speedLabel),
                ),
                TextButton.icon(
                  key: const ValueKey<String>('studio-tts-stop'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.coral,
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(52, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  onPressed: _stopSpeak,
                  icon: const Icon(Icons.stop_circle_rounded, size: 15),
                  label: Text(bn ? 'থামাও' : 'Stop'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildComposer(
    BuildContext context,
    HubChatStudioController ctrl,
    TeacherServices services,
    bool bn,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                ActionChip(
                  key: const ValueKey<String>('studio-open-vault-chip'),
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                    Icons.menu_book_rounded,
                    size: 15,
                    color: scheme.primary,
                  ),
                  label: Text(
                    ctrl.docPages.isEmpty
                        ? (bn ? 'ডক ভল্ট (PDF/নোট)' : 'Doc Vault (PDF/Notes)')
                        : (bn
                            ? 'ডক ভল্ট (${ctrl.docPages.length})'
                            : 'Doc Vault (${ctrl.docPages.length})'),
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: () => showHubDocumentVaultSheet(
                    context: context,
                    controller: ctrl,
                    pdfService: services.pdf,
                    isBangla: bn,
                  ),
                ),
                const SizedBox(width: 6),
                const SizedBox(width: 6),
                ActionChip(
                  key: const ValueKey<String>('studio-quiz-chip'),
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                    Icons.sports_esports_rounded,
                    size: 15,
                    color: scheme.primary,
                  ),
                  label: Text(
                    bn ? 'কুইজ খেলো' : 'Play quiz',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: ctrl.sending
                      ? null
                      : () => ctrl.startQuiz(
                            beforeSendGate: _checkEntitlementGate,
                          ),
                ),
                ActionChip(
                  key: const ValueKey<String>('studio-attach-image-chip'),
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 15,
                    color: scheme.primary,
                  ),
                  label: Text(
                    bn ? 'ছবি যুক্ত করো' : 'Attach photo',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: ctrl.sending ? null : _pickImage,
                ),
                const SizedBox(width: 6),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                    Icons.translate_rounded,
                    size: 14,
                    color: scheme.primary,
                  ),
                  label: Text(
                    AiLanguages.byCode(services.languageCode).nativeName,
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: () async {
                    final next = bn ? 'en' : 'bn';
                    await services.preferences.setAiLanguage(next);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              IconButton(
                tooltip: services.strings.askDoubt,
                onPressed: ctrl.sending ? null : _listenVoice,
                icon: Icon(Icons.mic_none_rounded, color: scheme.primary),
              ),
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('studio-composer-input'),
                  controller: _inputCtrl,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) {
                    if (!ctrl.sending) unawaited(_send());
                  },
                  decoration: InputDecoration(
                    hintText: ctrl.docPages.isNotEmpty
                        ? (bn
                            ? 'ইনডেক্স করা বই/নোট থেকে প্রশ্ন করো…'
                            : 'Ask anything about your indexed document…')
                        : (bn
                            ? 'যেকোনো প্রশ্ন লেখো (বাংলা বা English)…'
                            : 'Ask anything (Science, History, English, Notes)…'),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (ctrl.sending)
                FilledButton(
                  key: const ValueKey<String>('studio-stop-btn'),
                  onPressed: ctrl.stopGenerating,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.coral,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.all(11),
                  ),
                  child: const Icon(Icons.stop_rounded, size: 20),
                )
              else
                FilledButton(
                  key: const ValueKey<String>('studio-send-btn'),
                  onPressed: () => unawaited(_send()),
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.all(11),
                  ),
                  child: const Icon(Icons.send_rounded, size: 19),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shows a long bubble clipped to [maxHeight] with a fade + "আরও পড়ো" button
/// until the student opens it. The child keeps its natural height (OverflowBox)
/// so expanding is a pure animate, not a re-layout surprise.
class _CollapsibleBubble extends StatelessWidget {
  const _CollapsibleBubble({
    super.key,
    required this.child,
    required this.collapsed,
    required this.maxHeight,
    required this.fadeColor,
    required this.labelColor,
    required this.isBangla,
    required this.onToggle,
  });

  final Widget child;
  final bool collapsed;
  final double maxHeight;
  final Color fadeColor;
  final Color labelColor;
  final bool isBangla;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: !collapsed
          ? child
          : Stack(
              children: <Widget>[
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight),
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      maxHeight: double.infinity,
                      child: child,
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(0, 26, 0, 2),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          fadeColor.withValues(alpha: 0),
                          fadeColor,
                        ],
                      ),
                    ),
                    alignment: Alignment.center,
                    child: TextButton(
                      key: const ValueKey<String>('studio-show-more'),
                      style: TextButton.styleFrom(
                        foregroundColor: labelColor,
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(64, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      onPressed: onToggle,
                      child: Text(
                        isBangla ? 'আরও পড়ো ▾' : 'Show more ▾',
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
