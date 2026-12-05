import 'dart:async';

import 'package:bangla_kit/bangla_kit.dart';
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
import '../chat_studio/hub_context_bar.dart';
import '../services/entitlement_service.dart';
import '../services/study_progress.dart';
import '../services/subject_catalog.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../utils/chat_ux_helpers.dart';
import '../widgets/hub_diagram_card.dart';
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
    this.initialDraft = '',
    this.picker,
  });

  final String initialSubject;

  /// Text placed in the composer on open (the home "today plan" hands over a
  /// ready request); the student still presses send, so a credit is never
  /// spent without that tap.
  final String initialDraft;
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

  bool _showJumpToLatest = false;

  TeacherServices get _services => TeacherScope.of(context);

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    if (widget.initialDraft.trim().isNotEmpty) {
      _inputCtrl.text = widget.initialDraft.trim();
    }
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
        quizSubjectChoicesResolver: () => _quizSubjectChoices(services),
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

  /// Subjects Madam offers when a quiz is requested but nothing names one:
  /// the student's own subjects, else the board's suggestions, else the
  /// catalog's common subjects.
  /// Subjects offered on the empty state: the student's own when the profile
  /// has them, else the board's, else the core three every Bangla-medium
  /// student studies — never the first entries of the catalogue by alphabet.
  static List<String> _emptyStateSubjects(TeacherServices services) {
    final profile = services.studentProfile.profile;
    final own = (profile?.subjects ?? const <String>[])
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (own.isNotEmpty) return own;
    final suggested = SubjectCatalog.suggestions(
        profile?.board ?? '', profile?.classLevel ?? '');
    if (suggested.isNotEmpty) return suggested;
    const core = <String>['Bengali', 'English', 'Science'];
    return core.where(SubjectCatalog.known.contains).toList();
  }

  static List<String> _quizSubjectChoices(TeacherServices services) {
    final profile = services.studentProfile.profile;
    final own = (profile?.subjects ?? const <String>[])
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (own.isNotEmpty) return own.take(8).toList();
    final suggested = SubjectCatalog.suggestions(
        profile?.board ?? '', profile?.classLevel ?? '');
    if (suggested.isNotEmpty) return suggested.take(8).toList();
    return SubjectCatalog.known.take(6).toList();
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
                        bn ? 'দীপা ম্যাডাম' : 'Deepa Madam',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _headerSubtitle(ctrl, bn),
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
                        HubContextBar(
                          controller: ctrl,
                          isBangla: bn,
                          subjectKey:
                              const ValueKey<String>('studio-subject-chip'),
                          vaultKey:
                              const ValueKey<String>('studio-open-vault-chip'),
                          quizKey: const ValueKey<String>('studio-quiz-chip'),
                          optionsKey:
                              const ValueKey<String>('studio-options-btn'),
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
                            ecoKey: const ValueKey<String>('studio-eco-toggle'),
                            onCopyTranscript:
                                ctrl.turns.isEmpty ? null : _copyTranscript,
                          ),
                          onOpenVault: () => showHubDocumentVaultSheet(
                            context: context,
                            controller: ctrl,
                            pdfService: services.pdf,
                            isBangla: bn,
                          ),
                          onPickSubject: () => _pickSubject(ctrl, bn),
                          onStartQuiz: () => ctrl.startQuiz(
                            beforeSendGate: _checkEntitlementGate,
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            children: <Widget>[
                              Positioned.fill(
                                child: ctrl.turns.isEmpty
                                    ? _buildEmptyState(
                                        context, bn, legalStrings)
                                    : _buildTimeline(
                                        context, ctrl, bn, legalStrings),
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
    final services = _services;
    final ctrl = _ctrl;
    final starters = bn
        ? const <(String, String)>[
            (
              'বিজ্ঞান তুলনা ছক',
              'সালোকসংশ্লেষ এবং শ্বসনের মধ্যে পার্থক্য একটি সুন্দর Markdown ছকে দেখাও।',
            ),
            (
              'ইতিহাস কুইজ (MCQ)',
              'ভারতের ইতিহাস থেকে ৫টি গুরুত্বপূর্ণ MCQ প্রশ্ন ও উত্তর সংক্ষিপ্ত ব্যাখ্যাসহ দাও।',
            ),
            (
              'ভৌতবিজ্ঞান সূত্র',
              'ওহমের সূত্রটি সহজ উদাহরণ ও ধাপে ধাপে ব্যাখ্যা করো।',
            ),
            (
              'ইংরেজি গ্রামার',
              'Active থেকে Passive Voice করার সহজ নিয়মগুলো উদাহরণসহ বাংলায় বোঝাও।',
            ),
          ]
        : const <(String, String)>[
            (
              'Science Comparison Table',
              'Explain the difference between Photosynthesis and Respiration in a clean Markdown table.',
            ),
            (
              'History Practice MCQs',
              'Give me 5 important History MCQ questions with options and short explanations.',
            ),
            (
              'Physics Formula Step-by-Step',
              "Explain Ohm's Law step by step with a simple everyday example.",
            ),
            (
              'English Grammar Guide',
              'Explain Active to Passive Voice rules with clear, student-friendly examples.',
            ),
          ];

    // What this student was last doing, from the device's own log — the same
    // snapshot the home plan reads. Nothing yet → the generic starters only.
    StudyProgressSnapshot? snap;
    if (ctrl != null) {
      snap = computeStudyProgress(
        sessions: ctrl.sessions,
        scans: services.scans.records,
        homework: services.homework.records,
        memories: services.memory.records,
        profileSubjects:
            services.studentProfile.profile?.subjects ?? const <String>[],
        bn: bn,
      );
    }
    final lastTopic = (snap?.lastTopic ?? '').trim();
    final lastAgo = snap?.daysSinceLastTopic(DateTime.now()) ?? 0;
    final ownSubjects =
        (services.studentProfile.profile?.subjects ?? const <String>[])
            .where((s) => s.trim().isNotEmpty)
            .toList();
    final mySubjects = _emptyStateSubjects(services).take(3).toList();
    final headingStyle = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w700,
      color: scheme.onSurfaceVariant,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const DomainDisclaimerBanner(
            domain: LegalDomain.aiGenerated,
            strings: LegalStrings(),
            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          ),
          const SizedBox(height: 18),
          Center(
            child: Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: <Color>[AppColors.indigo, AppColors.plum],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: AppColors.indigo.withValues(alpha: 0.28),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(
                Icons.auto_awesome_rounded,
                color: Colors.white,
                size: 26,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            bn
                ? 'যেকোনো অধ্যায় বা প্রশ্ন নিয়ে দীপা ম্যাডামের সাথে কথা বলো — উত্তর আসে সাথে সাথে।'
                : 'Talk to Deepa Madam about any chapter or question — answers arrive as she writes.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            bn
                ? 'নিচের + থেকে বইয়ের PDF বা নোট যোগ করলে প্রশ্ন করবে সেই পাতা দেখে উত্তর দেবেন।'
                : 'Add a book PDF or notes with + below and she answers from those pages.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (lastTopic.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            _ResumeCard(
              key: const ValueKey<String>('studio-resume-card'),
              topic: lastTopic,
              subjectLabel: SubjectCatalog.label(snap!.lastTopicSubject, bn),
              agoLabel: lastAgo <= 0
                  ? (bn ? 'আজ' : 'today')
                  : bn
                      ? '${BanglaDigits.toBangla(lastAgo)} দিন আগে'
                      : '$lastAgo day(s) ago',
              bn: bn,
              onTap: () => _send(
                bn
                    ? '“$lastTopic” নিয়ে আরও পড়াই — পরের অংশ সহজ করে বুঝিয়ে দাও।'
                    : 'Continue from “$lastTopic” — explain the next part simply.',
              ),
            ),
          ],
          if (mySubjects.isNotEmpty) ...<Widget>[
            const SizedBox(height: 14),
            Text(
                ownSubjects.isNotEmpty
                    ? (bn
                        ? 'তোমার বিষয় থেকে শুরু করো'
                        : 'Start from one of your subjects')
                    : (bn
                        ? 'একটা বিষয় বেছে নিয়ে শুরু করো'
                        : 'Pick a subject to begin'),
                style: headingStyle),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final subject in mySubjects)
                  ActionChip(
                    key: ValueKey<String>('studio-subject-starter-$subject'),
                    avatar: Icon(
                      Icons.auto_stories_rounded,
                      size: 15,
                      color: scheme.primary,
                    ),
                    label: Text(
                      bn
                          ? '${SubjectCatalog.label(subject, bn)} পড়ো'
                          : 'Start ${SubjectCatalog.label(subject, bn)}',
                    ),
                    onPressed: () => _send(
                      bn
                          ? '${SubjectCatalog.label(subject, bn)} থেকে আমার ক্লাসের জন্য একটা গুরুত্বপূর্ণ টপিক বেছে নিয়ে সহজ করে ধাপে ধাপে বুঝিয়ে দাও।'
                          : 'Pick one important ${SubjectCatalog.label(subject, bn)} topic for my class and explain it step by step.',
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Text(bn ? 'আরও কিছু ধারণা' : 'More ideas', style: headingStyle),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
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
                      _TypingDots(color: scheme.primary),
                      const SizedBox(width: 10),
                      Text(
                        bn ? 'দীপা ম্যাডাম লিখছেন…' : 'Deepa Madam is typing…',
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

    // Long bubbles are shown in full (the reader ⤢ button still opens the
    // same text on a whole screen) — no "আরও পড়ো" clipping.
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
                child: body,
              ),
              if (isUser)
                Padding(
                  padding: const EdgeInsets.only(top: 3, right: 4),
                  child: Text(
                    _timeLabel(turn.createdAt, bn),
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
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
              if (!isUser && !isError && !streaming && turn.diagram != null)
                SizedBox(
                  width: double.infinity,
                  child: HubDiagramCard(
                    diagram: turn.diagram!,
                    isBangla: bn,
                    onZoom: () => showHubDiagramSheet(
                      context,
                      diagram: turn.diagram!,
                      isBangla: bn,
                    ),
                    onShare: () => showHubDiagramShareSheet(
                      context,
                      diagram: turn.diagram!,
                      isBangla: bn,
                    ),
                  ),
                ),
              if (!isUser && !isError && !streaming)
                _TurnActions(
                  turn: turn,
                  bn: bn,
                  isSpeaking: isSpeaking,
                  onSpeak: () => _speakTurn(turn.id, turn.content),
                  onStopSpeak: _stopSpeak,
                  onExpand: () => showHubAnswerReaderSheet(
                    context: context,
                    title:
                        bn ? 'দীপা ম্যাডামের উত্তর' : 'Deepa Madam\'s answer',
                    content: turn.content,
                    isBangla: bn,
                    onReadAloud: () => _speakTurn(turn.id, turn.content),
                  ),
                  onCopy: () async {
                    await Clipboard.setData(
                      ClipboardData(text: turn.content),
                    );
                    ctrl.showNotice(bn ? 'উত্তর কপি হয়েছে' : 'Reply copied');
                  },
                  onRegenerate: () => ctrl.regenerateFromAssistantTurn(
                    turn.id,
                    beforeSendGate: _checkEntitlementGate,
                  ),
                  onPin: () => ctrl.pinTurnToMemory(turn),
                  onDetails: meta == null
                      ? null
                      : () => _showTurnDetails(context, meta, bn),
                ),
              if (!isUser &&
                  !isError &&
                  !streaming &&
                  isLastTurn &&
                  !ctrl.sending)
                _buildQuickReplies(
                  context,
                  ctrl,
                  bn,
                  turnHasQuiz: quiz != null,
                  replies: turn.replies,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Explain simpler / example / exam tip / quiz" one-tap follow-ups under
  /// the latest reply; each sends a normal turn (the quiz chip routes to the
  /// quiz card through the same intent check as typed text). A turn may carry
  /// its own chips instead — e.g. the subjects under "কোন বিষয়ে খেলবে?".
  Widget _buildQuickReplies(
    BuildContext context,
    HubChatStudioController ctrl,
    bool bn, {
    required bool turnHasQuiz,
    List<HubQuickReply> replies = const <HubQuickReply>[],
  }) {
    final scheme = Theme.of(context).colorScheme;
    if (replies.isEmpty) {
      replies = hubQuickReplies(bn: bn, turnHasQuiz: turnHasQuiz);
    }
    return Padding(
      key: const ValueKey<String>('studio-quick-replies'),
      padding: const EdgeInsets.only(top: 2, left: 2),
      child: SizedBox(
        height: 34,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: replies.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (context, i) => ActionChip(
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
        ),
      ),
    );
  }

  static String _timeLabel(DateTime at, bool bn) {
    String two(int v) => v < 10 ? '0$v' : '$v';
    final t = '${two(at.hour)}:${two(at.minute)}';
    return bn ? BanglaDigits.toBangla(t) : t;
  }

  /// Model, time-to-first-token and token counts — useful when something
  /// feels slow or expensive, noise for everyone else, so they sit one tap
  /// away instead of under every answer.
  void _showTurnDetails(BuildContext context, HubTurnMeta meta, bool bn) {
    final rows = <(String, String)>[
      if (meta.model != null && meta.model!.isNotEmpty)
        (bn ? 'মডেল' : 'Model', meta.model!),
      if (meta.ttftMs != null)
        (bn ? 'প্রথম অক্ষরে সময়' : 'Time to first token', '${meta.ttftMs} ms'),
      if (meta.promptTokens != null || meta.completionTokens != null)
        (
          bn ? 'টোকেন (প্রশ্ন → উত্তর)' : 'Tokens (prompt → answer)',
          '${meta.promptTokens ?? 0} → ${meta.completionTokens ?? 0}',
        ),
      if (meta.savingsLabel != null)
        (bn ? 'সাশ্রয়' : 'Savings', meta.savingsLabel!),
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(bn ? 'উত্তরের তথ্য' : 'Answer details'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      flex: 2,
                      child: Text(
                        r.$1,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: Text(
                        r.$2,
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(bn ? 'ঠিক আছে' : 'OK'),
          ),
        ],
      ),
    );
  }

  /// "Which subject?" — the student's own subjects when the profile has
  /// them, else the board's, else the common ones; picking sets the context
  /// for the next answers without a turn being spent.
  Future<void> _pickSubject(HubChatStudioController ctrl, bool bn) async {
    final choices = _quizSubjectChoices(_services);
    if (choices.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Text(
                bn
                    ? 'কোন বিষয় নিয়ে কথা বলব?'
                    : 'Which subject are we talking about?',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            for (final subject in choices)
              ListTile(
                key: ValueKey<String>('studio-subject-pick-$subject'),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(Icons.auto_stories_rounded, size: 20),
                title: Text(SubjectCatalog.label(subject, bn)),
                onTap: () {
                  ctrl.setSubject(subject);
                  Navigator.of(ctx).pop();
                },
              ),
          ],
        ),
      ),
    );
  }

  /// The "+" beside the composer: everything that is not typing — a photo,
  /// a book or notes, the study presets for an indexed book, and the
  /// language Madam answers in.
  Future<void> _openPlusSheet(
    HubChatStudioController ctrl,
    TeacherServices services,
    bool bn,
  ) async {
    final presets = ctrl.docPages.isEmpty
        ? const <HubDocStudyPreset>[]
        : defaultHubStudyPresets;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          children: <Widget>[
            ListTile(
              key: const ValueKey<String>('studio-attach-image-chip'),
              leading: const Icon(Icons.add_photo_alternate_outlined),
              title: Text(bn ? 'ছবি যুক্ত করো' : 'Attach a photo'),
              subtitle: Text(
                bn
                    ? 'পাতার ছবি — প্রশ্ন করলে দেখে উত্তর দেবেন'
                    : 'A page photo she reads when you ask',
                style: const TextStyle(fontSize: 12),
              ),
              onTap: ctrl.sending
                  ? null
                  : () {
                      Navigator.of(ctx).pop();
                      _pickImage();
                    },
            ),
            ListTile(
              key: const ValueKey<String>('studio-open-vault-item'),
              leading: const Icon(Icons.menu_book_rounded),
              title:
                  Text(bn ? 'বই / নোট (ডক ভল্ট)' : 'Book / notes (doc vault)'),
              subtitle: Text(
                ctrl.docPages.isEmpty
                    ? (bn
                        ? 'PDF বা নোট যোগ করো — প্রশ্নের উত্তর সেই পাতা থেকে আসে'
                        : 'Add a PDF or notes — answers come from those pages')
                    : (bn
                        ? '${ctrl.docPages.length} পাতা আছে — কোনগুলো পড়বে বাছো'
                        : '${ctrl.docPages.length} pages — choose which to use'),
                style: const TextStyle(fontSize: 12),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                showHubDocumentVaultSheet(
                  context: context,
                  controller: ctrl,
                  pdfService: services.pdf,
                  isBangla: bn,
                );
              },
            ),
            for (final preset in presets)
              ListTile(
                leading: const Icon(Icons.bolt_rounded),
                title: Text(preset.label(bn)),
                onTap: ctrl.sending
                    ? null
                    : () {
                        Navigator.of(ctx).pop();
                        _send(preset.prompt(bn), preset.mode);
                      },
              ),
            ListTile(
              key: const ValueKey<String>('studio-language-toggle'),
              leading: const Icon(Icons.translate_rounded),
              title: Text(
                bn
                    ? 'English-এ লিখো, English-এ উত্তর দাও'
                    : 'বাংলায় লিখো, বাংলায় উত্তর দাও',
              ),
              onTap: () async {
                Navigator.of(ctx).pop();
                final next = bn ? 'en' : 'bn';
                await services.preferences.setAiLanguage(next);
              },
            ),
          ],
        ),
      ),
    );
  }

  String _headerSubtitle(HubChatStudioController ctrl, bool bn) {
    final subject = ctrl.activeSubject.trim();
    final subjectLabel =
        subject.isEmpty ? null : SubjectCatalog.label(subject, bn);
    final status = ctrl.sending
        ? (bn ? 'লিখছেন…' : 'typing…')
        : (bn ? 'অনলাইন' : 'online');
    if (subjectLabel == null) {
      return bn
          ? 'তোমার পড়ার সঙ্গী · $status'
          : 'Your study companion · $status';
    }
    return '$subjectLabel · $status';
  }

  /// The conversation, newest at the bottom, with a quiet marker wherever
  /// the day changes — history reads like a diary then, not one grey stream.
  Widget _buildTimeline(
    BuildContext context,
    HubChatStudioController ctrl,
    bool bn,
    LegalStrings legalStrings,
  ) {
    final turns = ctrl.turns;
    // (turn index, or -1 for the disclaimer; label = a day marker above it)
    final rows = <(int, String?)>[(-1, null)];
    DateTime? lastDay;
    for (var i = 0; i < turns.length; i++) {
      final day = studyDayOnly(turns[i].createdAt);
      final marker = lastDay == null || !sameStudyDay(day, lastDay)
          ? _dayLabel(day, bn)
          : null;
      rows.add((i, marker));
      lastDay = day;
    }
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final (ti, label) = rows[index];
        if (ti < 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DomainDisclaimerBanner(
              domain: LegalDomain.aiGenerated,
              strings: legalStrings,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
          );
        }
        final bubble = _buildTurnBubble(context, ctrl, turns[ti], bn);
        if (label == null) return bubble;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _DayMarker(label: label),
            bubble,
          ],
        );
      },
    );
  }

  static String _dayLabel(DateTime day, bool bn) {
    final today = studyDayOnly(DateTime.now());
    if (sameStudyDay(day, today)) return bn ? 'আজ' : 'Today';
    if (sameStudyDay(day, today.subtract(const Duration(days: 1)))) {
      return bn ? 'গতকাল' : 'Yesterday';
    }
    const bnMonths = <String>[
      'জানুয়ারি',
      'ফেব্রুয়ারি',
      'মার্চ',
      'এপ্রিল',
      'মে',
      'জুন',
      'জুলাই',
      'আগস্ট',
      'সেপ্টেম্বর',
      'অক্টোবর',
      'নভেম্বর',
      'ডিসেম্বর',
    ];
    const enMonths = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final m = (bn ? bnMonths : enMonths)[day.month - 1];
    final d = bn ? BanglaDigits.toBangla(day.day) : '${day.day}';
    return '$m $d';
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
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          IconButton(
            key: const ValueKey<String>('studio-plus-btn'),
            tooltip:
                bn ? 'ছবি, বই বা নোট যোগ করো' : 'Add a photo, book or notes',
            onPressed: () => _openPlusSheet(ctrl, services, bn),
            icon: Icon(Icons.add_circle_outline_rounded, color: scheme.primary),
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
                        : 'Ask about your indexed book or notes…')
                    : (bn
                        ? 'যেকোনো প্রশ্ন লেখো (বাংলা বা English)…'
                        : 'Ask anything (Bangla or English)…'),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey<String>('studio-mic-btn'),
            tooltip: services.strings.askDoubt,
            onPressed: ctrl.sending ? null : _listenVoice,
            icon: Icon(Icons.mic_none_rounded, color: scheme.primary),
          ),
          const SizedBox(width: 2),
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
    );
  }
}

/// What a student can do with one of Madam's answers: listen to it, and a
/// menu for the rest. One visible action instead of a toolbar — the answer
/// is the point, not the buttons around it.
class _TurnActions extends StatelessWidget {
  const _TurnActions({
    required this.turn,
    required this.bn,
    required this.isSpeaking,
    required this.onSpeak,
    required this.onStopSpeak,
    required this.onExpand,
    required this.onCopy,
    required this.onRegenerate,
    required this.onPin,
    required this.onDetails,
  });

  final HubChatTurn turn;
  final bool bn;
  final bool isSpeaking;
  final VoidCallback onSpeak;
  final VoidCallback onStopSpeak;
  final VoidCallback onExpand;
  final VoidCallback onCopy;
  final VoidCallback onRegenerate;
  final VoidCallback onPin;
  final VoidCallback? onDetails;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final meta = turn.meta;
    String two(int v) => v < 10 ? '0$v' : '$v';
    final stamp = '${two(turn.createdAt.hour)}:${two(turn.createdAt.minute)}';
    return Padding(
      padding: const EdgeInsets.only(top: 2, left: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            key: ValueKey<String>('studio-speak-${turn.id}'),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            padding: EdgeInsets.zero,
            tooltip: isSpeaking
                ? (bn ? 'থামাও' : 'Stop voice')
                : (bn ? 'পড়ে শোনাও' : 'Read aloud'),
            icon: Icon(
              isSpeaking ? Icons.stop_circle_rounded : Icons.volume_up_rounded,
              size: 18,
              color: isSpeaking ? AppColors.coral : scheme.primary,
            ),
            onPressed: isSpeaking ? onStopSpeak : onSpeak,
          ),
          PopupMenuButton<String>(
            key: ValueKey<String>('studio-turn-menu-${turn.id}'),
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            padding: EdgeInsets.zero,
            tooltip: bn ? 'আরও' : 'More',
            icon: Icon(
              Icons.more_horiz_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            onSelected: (value) {
              switch (value) {
                case 'expand':
                  onExpand();
                case 'copy':
                  onCopy();
                case 'regen':
                  onRegenerate();
                case 'pin':
                  onPin();
                case 'details':
                  onDetails?.call();
              }
            },
            itemBuilder: (_) => <PopupMenuEntry<String>>[
              if (turn.content.length > 300)
                PopupMenuItem<String>(
                  key: ValueKey<String>('studio-expand-${turn.id}'),
                  value: 'expand',
                  child: Text(bn ? 'পুরো উত্তর পড়ো' : 'Read full answer'),
                ),
              PopupMenuItem<String>(
                value: 'copy',
                child: Text(bn ? 'কপি করো' : 'Copy'),
              ),
              PopupMenuItem<String>(
                value: 'regen',
                child: Text(bn ? 'আবার তৈরি করো' : 'Regenerate'),
              ),
              PopupMenuItem<String>(
                key: ValueKey<String>('studio-pin-mem-${turn.id}'),
                value: 'pin',
                child: Text(bn ? 'মেমরিতে রাখো' : 'Pin to Memory'),
              ),
              if (onDetails != null)
                PopupMenuItem<String>(
                  value: 'details',
                  child: Text(bn ? 'টেকনিক্যাল তথ্য' : 'Technical details'),
                ),
            ],
          ),
          const SizedBox(width: 4),
          if (meta?.aborted == true)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                bn ? 'থামানো হয়েছে' : 'Stopped',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.coral,
                ),
              ),
            ),
          Text(
            bn ? BanglaDigits.toBangla(stamp) : stamp,
            style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// "You were here last on …" — the one card a returning student needs before
/// any example.
class _ResumeCard extends StatelessWidget {
  const _ResumeCard({
    super.key,
    required this.topic,
    required this.subjectLabel,
    required this.agoLabel,
    required this.bn,
    required this.onTap,
  });

  final String topic;
  final String subjectLabel;
  final String agoLabel;
  final bool bn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: AppColors.mint.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.mint.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.history_rounded,
                  size: 19,
                  color: AppColors.indigo,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      bn
                          ? 'শেষবার পড়েছিলে · $agoLabel'
                          : 'Last studied · $agoLabel',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '“$topic”',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (subjectLabel.isNotEmpty)
                      Text(
                        subjectLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                bn ? 'চালিয়ে যাও' : 'Continue',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.indigo,
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  size: 18, color: AppColors.indigo),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayMarker extends StatelessWidget {
  const _DayMarker({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: scheme.onSurfaceVariant.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// Three dots breathing in turn while Madam finds her first words.
class _TypingDots extends StatefulWidget {
  const _TypingDots({required this.color});

  final Color color;

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  double _pulse(double t, int i) {
    final phase = (t - i * 0.2) % 1.0;
    return phase < 0.5 ? phase * 2 : (1 - phase) * 2;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.5),
              child: Opacity(
                opacity: 0.25 + 0.75 * _pulse(_anim.value, i),
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: widget.color,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
