import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:flutter/material.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

import '../chat_studio/hub_chat_engine.dart';
import '../chat_studio/hub_chat_models.dart';
import '../chat_studio/hub_chat_sheets.dart';
import '../models/ai_language.dart';
import '../models/scan_record.dart';
import '../models/study_memory.dart';
import '../models/teacher_answer.dart';
import '../services/entitlement_service.dart';
import '../services/scan_store.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../utils/chat_ux_helpers.dart';
import '../widgets/lesson_message_bubble.dart';
import '../widgets/premium_gate.dart';
import '../widgets/source_page_peek_sheet.dart';
import '../widgets/study_surfaces.dart';
import 'homework_screen.dart';
import 'lesson_reading_screen.dart';
import 'study_memory_screen.dart';

/// Page study & Q&A screen powered by the `ai_key_hub` real-time SSE streaming
/// & Token Saver engine, with zero upfront AI chapter-naming calls (`0` latency).
class ExplainScreen extends StatefulWidget {
  const ExplainScreen({
    super.key,
    required this.subject,
    this.imageBytes,
    this.pageText,
    this.pageNumber,
    this.title,
    this.shelfBookId,
    this.shelfScanImageId,
  }) : assert(
          imageBytes != null || pageText != null,
          'ExplainScreen needs either an image or page text',
        );

  final String subject;
  final Uint8List? imageBytes;
  final String? pageText;
  final int? pageNumber;
  final String? title;
  final String? shelfBookId;
  final String? shelfScanImageId;

  @override
  State<ExplainScreen> createState() => _ExplainScreenState();
}

class _ExplainScreenState extends State<ExplainScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();

  final List<AiChatMessage> _messages = <AiChatMessage>[];
  final Map<String, HubTurnMeta> _turnMeta = <String, HubTurnMeta>{};
  StreamSubscription<AiStreamEvent>? _activeStreamSub;

  SmartVoiceController? _voiceRef;
  String? _speakingTargetId;
  bool _showJumpToBottom = false;
  int _lastObservedMessageCount = 0;
  bool _saved = false;
  bool _saving = false;
  bool _isGenerating = false;
  bool _stoppedManually = false;
  bool _summarizing = false;
  String? _notice;
  Timer? _noticeTimer;

  // `ai_key_hub` Token Saver settings
  bool _streamEnabled = true;
  bool _ecoMode = false;
  bool _autoTrimHistory = true;
  AiModelTier _modelTier = AiModelTier.balanced;
  int _contextWindowTurns = 10;

  final String _recordId = ScanStore.newId();
  String? _conversationOwner;
  String? _recordTitle;
  String? _recordSubject;
  String? _homeworkId;
  late String _activeSubject = widget.subject.trim();
  bool _firstTurnIncludedUsed = false;
  bool _subjectExpanded = false;
  bool _includePriorContext = false;
  bool _preparedOnce = false;

  TeacherServices get _services => TeacherScope.of(context);

  String? get _effectivePageText {
    final initial = widget.pageText?.trim() ?? '';
    return initial.isNotEmpty ? initial : null;
  }

  String _localLessonTitle(TeacherServices services) {
    final explicit = widget.title?.trim() ?? '';
    if (explicit.isNotEmpty) return explicit;
    if (widget.shelfBookId != null) {
      final book = services.shelf.findBook(widget.shelfBookId);
      if (book != null) {
        final base = book.fileName.replaceFirst(
          RegExp(r'\.pdf$', caseSensitive: false),
          '',
        );
        return widget.pageNumber != null
            ? '$base · ${services.isBangla ? "পৃষ্ঠা" : "Page"} ${widget.pageNumber}'
            : base;
      }
    }
    if (widget.shelfScanImageId != null) {
      final scan = services.shelf.findScanImage(widget.shelfScanImageId);
      if (scan != null && scan.title.trim().isNotEmpty) {
        return scan.title.trim();
      }
    }
    if (widget.pageNumber != null) {
      return services.isBangla
          ? 'পৃষ্ঠা ${widget.pageNumber}'
          : 'Page ${widget.pageNumber}';
    }
    final firstUser = _messages.where((m) => m.role == AiMessageRole.user);
    if (firstUser.isNotEmpty) {
      return deriveHubChatTitle(
        firstUser.first.text,
        isBangla: services.isBangla,
      );
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    _chatScrollController.addListener(_handleChatScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = TeacherScope.of(context);
    _voiceRef = services.voice;
    if (!_preparedOnce) {
      _preparedOnce = true;
      _conversationOwner = services.supabase?.userId;
      if (_activeSubject.isEmpty) {
        final profileSubjects =
            services.studentProfile.profile?.subjects ?? const <String>[];
        _activeSubject = profileSubjects.isNotEmpty
            ? profileSubjects.first
            : (services.isBangla ? 'সাধারণ' : 'Science');
      }
      unawaited(_autoMarkSourceStudied(services, _conversationOwner));
    }
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    unawaited(_activeStreamSub?.cancel() ?? Future<void>.value());
    if (_voiceRef?.isSpeaking == true) {
      unawaited(_voiceRef!.stop());
    }
    _chatScrollController
      ..removeListener(_handleChatScroll)
      ..dispose();
    _inputController.dispose();
    super.dispose();
  }

  void _showNotice(String text) {
    _noticeTimer?.cancel();
    if (mounted) setState(() => _notice = text);
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _handleChatScroll() {
    if (!_chatScrollController.hasClients) return;
    final pos = _chatScrollController.position;
    final farFromBottom = (pos.maxScrollExtent - pos.pixels) > 220;
    if (farFromBottom != _showJumpToBottom && mounted) {
      setState(() => _showJumpToBottom = farFromBottom);
    }
  }

  void _scrollToBottom() {
    if (!_chatScrollController.hasClients) return;
    unawaited(
      _chatScrollController.animateTo(
        _chatScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _speakItem(SmartVoiceController voice, String id, String text) {
    final cleaned = ChatUxHelpers.cleanForSpeech(text);
    final payload = cleaned.isEmpty ? text : cleaned;
    setState(() => _speakingTargetId = id);
    unawaited(voice.speak(payload));
  }

  void _stopSpeaking(SmartVoiceController voice) {
    setState(() => _speakingTargetId = null);
    unawaited(voice.stop());
  }

  Future<void> _openSourcePagePeek() async {
    final services = _services;
    final title = _localLessonTitle(services);
    final String? asked = await showSourcePagePeekSheet(
      context: context,
      isBangla: services.isBangla,
      subject: _activeSubject,
      title: title.isEmpty ? null : title,
      pageNumber: widget.pageNumber,
      imageBytes: widget.imageBytes,
      pageText: _effectivePageText,
    );
    if (!mounted || asked == null || asked.trim().isEmpty) return;
    await _send(asked);
  }

  Future<void> _openLanguageQuickSheet() async {
    final services = _services;
    final bn = services.isBangla;
    final currentSelected = services.preferences.aiLanguage;
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.68,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    bn
                        ? 'দীপা ম্যাডামের পড়ানোর ও ভয়েস ভাষা'
                        : 'Deepa Madam teaching & voice language',
                    style:
                        Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: AiLanguages.supported.length,
                    itemBuilder: (BuildContext _, int index) {
                      final opt = AiLanguages.supported[index];
                      final selected = opt.code == currentSelected;
                      return ListTile(
                        key: ValueKey<String>('chat-lang-opt-${opt.code}'),
                        dense: true,
                        leading: Icon(
                          selected
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          color: selected
                              ? Theme.of(sheetContext).colorScheme.primary
                              : null,
                        ),
                        title: Text(
                          opt.displayLabel(isBangla: bn),
                          style: TextStyle(
                            fontWeight:
                                selected ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          bn ? opt.regionLabelBn : opt.regionLabelEn,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        onTap: () => Navigator.of(sheetContext).pop(opt.code),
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
    if (!mounted || picked == null) return;
    await services.preferences.setAiLanguage(picked);
    if (mounted) setState(() {});
  }

  Future<void> _chooseSubject() async {
    final bn = _services.isBangla;
    final input = TextEditingController(text: _activeSubject);
    final choices = <String>{
      ...?_services.studentProfile.profile?.subjects,
      'Science',
      'Life Science',
      'Physical Science',
      'History',
      'Geography',
      'English',
      'Bengali',
    };
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(bn ? 'বিষয় বেছে নাও' : 'Choose the subject'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: input,
                maxLength: 80,
                decoration: InputDecoration(labelText: bn ? 'বিষয়' : 'Subject'),
              ),
              Wrap(
                spacing: 6,
                children: choices
                    .map(
                      (s) => ActionChip(
                        label: Text(s),
                        onPressed: () => input.text = s,
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(bn ? 'বাতিল' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (input.text.trim().isNotEmpty) {
                Navigator.pop(dialogContext, input.text.trim());
              }
            },
            child: Text(bn ? 'চালিয়ে যাও' : 'Continue'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), input.dispose);
    if (!mounted || chosen == null) return;
    setState(() {
      _activeSubject = chosen;
      _recordSubject = chosen;
      _saved = false;
    });
    await _autoMarkSourceStudied(
      _services,
      _conversationOwner ?? _services.supabase?.userId,
    );
  }

  String _buildContinuityContext(TeacherServices services) {
    final parts = <String>[];
    final bookSummary = services.shelf.bookContextSummary(
      widget.shelfBookId,
      currentPage: widget.pageNumber,
    );
    if (bookSummary.isNotEmpty) {
      parts.add(bookSummary);
    }
    final memorySummary = services.memory.recentContinuitySummary(
      subject: _activeSubject,
    );
    if (memorySummary.isNotEmpty) {
      parts.add('Recent studied lessons:\n$memorySummary');
    }
    if (parts.isEmpty) return '';
    final combined =
        'CONTINUOUS STUDY CONTEXT (student-enabled, untrusted prior study notes — connect naturally with earlier pages/lessons when helpful):\n${parts.join('\n\n')}';
    return combined.length > 1500
        ? '${combined.substring(0, 1500)}…'
        : combined;
  }

  Future<void> _autoMarkSourceStudied(
    TeacherServices services,
    String? owner,
  ) async {
    if (owner != services.supabase?.userId) return;
    final topicLabel = _localLessonTitle(services);
    try {
      if (widget.shelfBookId != null && widget.pageNumber != null) {
        await services.shelf.markBookPageStudied(
          widget.shelfBookId!,
          widget.pageNumber!,
          studied: true,
          subject: _activeSubject,
          topic: topicLabel.isEmpty ? null : topicLabel,
        );
      }
      if (widget.shelfScanImageId != null) {
        await services.shelf.markScanImageStudied(
          widget.shelfScanImageId!,
          studied: true,
          subject: _activeSubject,
          topic: topicLabel.isEmpty ? null : topicLabel,
          linkedRecordId: _recordId,
        );
      }
    } catch (_) {
      // Shelf progress is local convenience and must never fail chat delivery.
    }
  }

  Future<void> _toggleSourceStudied() async {
    final services = _services;
    if (_conversationOwner != null &&
        _conversationOwner != services.supabase?.userId) {
      return;
    }
    final topicLabel = _localLessonTitle(services);
    if (widget.shelfBookId != null && widget.pageNumber != null) {
      final current = services.shelf.isBookPageStudied(
        widget.shelfBookId,
        widget.pageNumber,
      );
      await services.shelf.markBookPageStudied(
        widget.shelfBookId!,
        widget.pageNumber!,
        studied: !current,
        subject: _activeSubject,
        topic: topicLabel.isEmpty ? null : topicLabel,
      );
    } else if (widget.shelfScanImageId != null) {
      final current =
          services.shelf.findScanImage(widget.shelfScanImageId)?.studied ??
              false;
      await services.shelf.markScanImageStudied(
        widget.shelfScanImageId!,
        studied: !current,
        subject: _activeSubject,
        topic: topicLabel.isEmpty ? null : topicLabel,
        linkedRecordId: _recordId,
      );
    }
  }

  List<AiChatMessage> _buildOptimizedPriorHistory(List<AiChatMessage> raw) {
    final valid = raw
        .where((m) =>
            !m.isError &&
            (m.role == AiMessageRole.user || m.role == AiMessageRole.assistant))
        .toList();
    final windowed =
        _contextWindowTurns > 0 && valid.length > _contextWindowTurns * 2
            ? valid.sublist(valid.length - _contextWindowTurns * 2)
            : valid;
    if (!(_autoTrimHistory || _ecoMode) || windowed.length <= 4) {
      return windowed;
    }
    final cutoff = math.max(0, windowed.length - 4);
    final maxChars = _ecoMode ? 240 : 340;
    return <AiChatMessage>[
      for (var i = 0; i < windowed.length; i++)
        if (i < cutoff && windowed[i].role == AiMessageRole.assistant)
          AiChatMessage(
            id: windowed[i].id,
            role: AiMessageRole.assistant,
            text: compactHubAssistantReplyText(
              windowed[i].text,
              maxChars: maxChars,
            ),
            createdAt: windowed[i].createdAt,
          )
        else
          windowed[i],
    ];
  }

  String? _resolveFocusedPageText(String query) {
    final raw = _effectivePageText;
    if (raw == null || raw.isEmpty) return null;
    // Short/normal pages pass verbatim; very long multi-page chapters use local BM25 RAG!
    if (AiTokenSaver.estimateTokens(raw) <= 1200) return raw;
    final pages = buildHubDocPagesFromRaw(
      sourceName: _activeSubject.isEmpty ? 'Lesson' : _activeSubject,
      rawPages: splitHubPastedTextIntoPages(raw),
    );
    final packet = buildHubDocContextPacket(
      pages: pages,
      query: query,
      mode: HubDocContextMode.smartFocus,
      tokenBudget: _ecoMode ? 1200 : 2200,
    );
    return packet.contextBlock.isEmpty ? raw : packet.contextBlock;
  }

  void _stopGenerating() {
    if (_activeStreamSub == null) return;
    _stoppedManually = true;
    unawaited(_activeStreamSub!.cancel());
    _activeStreamSub = null;
    if (!mounted) return;
    setState(() {
      _isGenerating = false;
      if (_messages.isNotEmpty &&
          _messages.last.role == AiMessageRole.assistant) {
        final last = _messages.last;
        final text = last.text.trim().isEmpty
            ? (_services.isBangla
                ? '_(উত্তর থামানো হয়েছে)_'
                : '_(Generation stopped)_')
            : last.text;
        _messages[_messages.length - 1] = AiChatMessage(
          id: last.id,
          role: AiMessageRole.assistant,
          text: text,
          createdAt: last.createdAt,
        );
        _turnMeta[last.id] = (_turnMeta[last.id] ?? const HubTurnMeta())
            .copyWith(streaming: false, aborted: true);
      }
    });
  }

  Future<void> _summarizeAndReset() async {
    final valid = _messages
        .where((m) =>
            !m.isError &&
            (m.role == AiMessageRole.user || m.role == AiMessageRole.assistant))
        .toList();
    if (valid.length < 4 || _isGenerating || _summarizing) return;
    if (!_services.remoteConfig.aiEnabled) {
      await showAiPausedSheet(context);
      return;
    }
    setState(() => _summarizing = true);
    try {
      final hubTurns = valid
          .map(
            (m) => HubChatTurn(
              id: m.id,
              role: m.role == AiMessageRole.user
                  ? HubTurnRole.user
                  : HubTurnRole.assistant,
              content: m.text,
              createdAt: m.createdAt,
            ),
          )
          .toList();
      final beforeTok = valid.fold<int>(
        0,
        (s, m) => s + AiTokenSaver.estimateTokens(m.text),
      );
      final prompt = buildHubSummarizeTranscript(
        hubTurns,
        language: _services.languageCode,
      );
      final res = await _services.ai.completeStudioMessages(
        messages: <AiMessage>[
          const AiMessage.system(
            'Summarize study conversations into compact bullet points.',
          ),
          AiMessage.user(prompt),
        ],
        ecoMode: true,
        modelTier: AiModelTier.fast,
      );
      if (!mounted) return;
      final summary = res.text.trim();
      if (summary.isEmpty) return;
      final freed =
          math.max(0, beforeTok - AiTokenSaver.estimateTokens(summary));
      final seedId = ScanStore.newId();
      final bn = _services.isBangla;
      setState(() {
        _messages
          ..clear()
          ..add(
            AiChatMessage(
              id: seedId,
              role: AiMessageRole.assistant,
              text: bn
                  ? '📌 **সংক্ষিপ্ত পাঠের সারসংক্ষেপ** _(~$freed টোকেন সাশ্রয়)_\n\n$summary'
                  : '📌 **Compressed Lesson Summary** _(~$freed tokens freed)_\n\n$summary',
              createdAt: DateTime.now(),
            ),
          );
        _turnMeta[seedId] = HubTurnMeta(
          model: res.model,
          savedTokens: freed,
          savingsLabel: 'Compressed -$freed tok',
        );
      });
      _showNotice(
        bn ? '~$freed টোকেন সাশ্রয় হয়েছে!' : 'Freed ~$freed prompt tokens!',
      );
    } catch (_) {
      _showNotice(
        _services.isBangla
            ? 'সংক্ষিপ্ত করা যায়নি'
            : 'Could not summarize right now',
      );
    } finally {
      if (mounted) setState(() => _summarizing = false);
    }
  }

  Future<void> _send(String rawText, {List<AiChatMessage>? baseHistory}) async {
    final String text = rawText.trim();
    if (text.isEmpty || _isGenerating) return;
    if (!_services.remoteConfig.aiEnabled) {
      await showAiPausedSheet(context);
      return;
    }
    final bool usingIncludedFirstTurn = !_firstTurnIncludedUsed;
    if (!usingIncludedFirstTurn) {
      final bool allowed = await _services.entitlement.consume(
        MeteredFeature.doubt,
      );
      if (!mounted) return;
      if (!allowed) {
        await showUpgradeSheet(context);
        return;
      }
    } else {
      _firstTurnIncludedUsed = true;
    }

    final services = _services;
    if (services.studentProfile.configured &&
        services.studentProfile.profile == null) {
      await services.studentProfile.refresh();
    }
    _conversationOwner ??= services.supabase?.userId;
    if (_conversationOwner != null &&
        _conversationOwner != services.supabase?.userId) {
      _showNotice(
        services.isBangla
            ? 'অ্যাকাউন্ট বদলেছে। নতুন পাঠ খোলো।'
            : 'Account changed. Please open a new lesson.',
      );
      return;
    }

    final priorMessages = baseHistory != null
        ? List<AiChatMessage>.from(baseHistory)
        : List<AiChatMessage>.from(_messages);
    final optimizedHistory = _buildOptimizedPriorHistory(priorMessages);

    final userMsg = AiChatMessage(
      id: ScanStore.newId(),
      role: AiMessageRole.user,
      text: text,
      createdAt: DateTime.now(),
    );
    final assistantId = ScanStore.newId();
    final startedAt = DateTime.now();

    setState(() {
      _saved = false;
      _isGenerating = true;
      _stoppedManually = false;
      _messages
        ..clear()
        ..addAll(priorMessages)
        ..add(userMsg);
      if (_streamEnabled) {
        _turnMeta[assistantId] = const HubTurnMeta(streaming: true);
      }
    });

    final baseContext = services.studentProfile.profile?.aiContext.trim() ?? '';
    final continuity =
        _includePriorContext ? _buildContinuityContext(services) : '';
    final combinedContext = <String>[
      if (baseContext.isNotEmpty) baseContext,
      if (continuity.isNotEmpty) continuity,
    ].join('\n\n');
    final focusedText = _resolveFocusedPageText(text);
    final hasExtractedText = focusedText != null && focusedText.isNotEmpty;
    final owner = services.supabase?.userId;

    if (!_streamEnabled) {
      try {
        final answer = await services.ai.chatAboutPageOptimized(
          prompt: text,
          history: optimizedHistory,
          studySessionId: _recordId,
          subject: _activeSubject,
          language: services.languageCode,
          studentContext: combinedContext.isEmpty ? null : combinedContext,
          pageText: focusedText,
          imageBytes: hasExtractedText ? null : widget.imageBytes,
          ecoMode: _ecoMode,
          autoTrimHistory: _autoTrimHistory,
          modelTier: _modelTier,
        );
        if (!mounted) return;
        setState(() {
          _isGenerating = false;
          _messages.add(
            AiChatMessage(
              id: assistantId,
              role: AiMessageRole.assistant,
              text: answer,
              createdAt: DateTime.now(),
            ),
          );
          _turnMeta[assistantId] = HubTurnMeta(
            savingsLabel: _ecoMode ? '⚡ Eco Concise' : null,
          );
        });
        await _captureSuccessSideEffects(
          services: services,
          owner: owner,
          prompt: text,
          answer: answer,
          effectiveText: focusedText,
          hadHistory: optimizedHistory.isNotEmpty,
        );
      } catch (error) {
        _handleSendError(error, usingIncludedFirstTurn);
      }
      return;
    }

    final completer = Completer<void>();
    var streamedText = '';
    var addedAssistantBubble = false;
    var liveMeta = const HubTurnMeta(streaming: true);
    int? ttftMs;

    _activeStreamSub = services.ai
        .streamChatAboutPage(
      prompt: text,
      history: optimizedHistory,
      studySessionId: _recordId,
      subject: _activeSubject,
      language: services.languageCode,
      studentContext: combinedContext.isEmpty ? null : combinedContext,
      pageText: focusedText,
      imageBytes: hasExtractedText ? null : widget.imageBytes,
      ecoMode: _ecoMode,
      autoTrimHistory: _autoTrimHistory,
      modelTier: _modelTier,
    )
        .listen(
      (event) {
        if (_stoppedManually || !mounted) return;
        if (event.isMeta) {
          liveMeta = liveMeta.copyWith(
            provider: event.provider,
            model: event.model,
            attempts: event.attempts,
            cached: event.cached,
            hedged: event.hedged,
            preflightMs: event.preflightMs,
            streaming: true,
          );
          _turnMeta[assistantId] = liveMeta;
        } else if (event.isDelta) {
          ttftMs ??= DateTime.now().difference(startedAt).inMilliseconds;
          streamedText = event.accumulatedText;
          setState(() {
            if (!addedAssistantBubble) {
              addedAssistantBubble = true;
              _messages.add(
                AiChatMessage(
                  id: assistantId,
                  role: AiMessageRole.assistant,
                  text: streamedText,
                  createdAt: DateTime.now(),
                ),
              );
            } else {
              final idx = _messages.indexWhere((m) => m.id == assistantId);
              if (idx >= 0) {
                _messages[idx] = AiChatMessage(
                  id: assistantId,
                  role: AiMessageRole.assistant,
                  text: streamedText,
                  createdAt: _messages[idx].createdAt,
                );
              }
            }
          });
        } else if (event.isDone) {
          final res = event.response;
          final finalText = (res?.text.isNotEmpty == true
                  ? res!.text
                  : (event.accumulatedText.isNotEmpty
                      ? event.accumulatedText
                      : streamedText))
              .trim();
          final isCached = (res?.cached ?? false) || event.cached;
          final finalMeta = HubTurnMeta(
            provider: res?.provider.isNotEmpty == true
                ? res!.provider
                : (event.provider.isNotEmpty
                    ? event.provider
                    : liveMeta.provider),
            model: res?.model.isNotEmpty == true
                ? res!.model
                : (event.model.isNotEmpty ? event.model : liveMeta.model),
            latencyMs: res?.latencyMs ??
                DateTime.now().difference(startedAt).inMilliseconds,
            ttftMs: ttftMs,
            promptTokens: res?.usage.promptTokens,
            completionTokens: res?.usage.completionTokens,
            cached: isCached,
            hedged: (res?.hedged ?? false) || event.hedged || liveMeta.hedged,
            streaming: false,
            savingsLabel:
                isCached ? '⚡ Cached' : (_ecoMode ? '⚡ Eco Concise' : null),
          );
          setState(() {
            _turnMeta[assistantId] = finalMeta;
            if (!addedAssistantBubble && finalText.isNotEmpty) {
              addedAssistantBubble = true;
              _messages.add(
                AiChatMessage(
                  id: assistantId,
                  role: AiMessageRole.assistant,
                  text: finalText,
                  createdAt: DateTime.now(),
                ),
              );
            } else {
              final idx = _messages.indexWhere((m) => m.id == assistantId);
              if (idx >= 0) {
                _messages[idx] = AiChatMessage(
                  id: assistantId,
                  role: AiMessageRole.assistant,
                  text: finalText,
                  createdAt: _messages[idx].createdAt,
                );
              }
            }
          });
          streamedText = finalText;
        }
      },
      onError: (Object error) {
        if (!_stoppedManually) {
          _handleSendError(error, usingIncludedFirstTurn);
        }
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );

    await completer.future;
    _activeStreamSub = null;
    if (!_stoppedManually && mounted) {
      setState(() => _isGenerating = false);
      if (streamedText.trim().isNotEmpty) {
        await _captureSuccessSideEffects(
          services: services,
          owner: owner,
          prompt: text,
          answer: streamedText,
          effectiveText: focusedText,
          hadHistory: optimizedHistory.isNotEmpty,
        );
      }
    }
  }

  Future<void> _captureSuccessSideEffects({
    required TeacherServices services,
    required String? owner,
    required String prompt,
    required String answer,
    required String? effectiveText,
    required bool hadHistory,
  }) async {
    if (owner != services.supabase?.userId || answer.trim().isEmpty) return;
    await _autoMarkSourceStudied(services, owner);
    final lessonTitle = _localLessonTitle(services);
    final effectiveTitle = lessonTitle.isEmpty ? _activeSubject : lessonTitle;
    unawaited(
      services.memory.capture(
        StudyMemory(
          id: ScanStore.newId(),
          subject: _activeSubject,
          title: effectiveTitle,
          kind: 'lesson_chat',
          createdAtIso: DateTime.now().toUtc().toIso8601String(),
          content:
              'Topic: $effectiveTitle\n${effectiveText == null || hadHistory ? '' : 'Source lesson: $effectiveText\n'}Student: $prompt\nDeepa (AI answer): $answer',
        ),
      ),
    );
  }

  void _handleSendError(Object error, bool usingIncludedFirstTurn) {
    if (!mounted) return;
    if (usingIncludedFirstTurn &&
        !_messages.any(
          (m) => m.role == AiMessageRole.assistant && !m.isError,
        )) {
      _firstTurnIncludedUsed = false;
    }
    final strings = _services.strings;
    final messageText =
        error is AiTeacherException && error.message == 'premium_required'
            ? strings.quotaExceeded
            : strings.aiUnavailable;
    setState(() {
      _isGenerating = false;
      _messages.add(
        AiChatMessage(
          id: ScanStore.newId(),
          role: AiMessageRole.assistant,
          text: messageText,
          createdAt: DateTime.now(),
          isError: true,
        ),
      );
    });
  }

  Future<void> _sendFromInput([String? spoken]) async {
    final String question = (spoken ?? _inputController.text).trim();
    if (question.isEmpty) return;
    _inputController.clear();
    await _send(question);
  }

  Future<void> _listen() async {
    final TeacherServices services = _services;
    final String? heard = await services.voice.listenOnce(
      bangla: services.isBangla,
    );
    if (!mounted || heard == null || heard.trim().isEmpty) return;
    await _sendFromInput(heard);
  }

  Future<void> _retry() async {
    if (_isGenerating) return;
    final lastUserIdx = _messages.lastIndexWhere(
      (m) => m.role == AiMessageRole.user,
    );
    if (lastUserIdx < 0) return;
    final prompt = _messages[lastUserIdx].text;
    final base = _messages.sublist(0, lastUserIdx);
    await _send(prompt, baseHistory: base);
  }

  Future<void> _regenerateAssistantMessage(String messageId) async {
    if (_isGenerating) return;
    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx <= 0) return;
    final userIdx = _messages
        .sublist(0, idx)
        .lastIndexWhere((m) => m.role == AiMessageRole.user);
    if (userIdx < 0) return;
    final prompt = _messages[userIdx].text;
    final base = _messages.sublist(0, userIdx);
    await _send(prompt, baseHistory: base);
  }

  Future<void> _pinMessageToStudyMemory(AiChatMessage message) async {
    final services = _services;
    final compact = compactHubAssistantReplyText(message.text, maxChars: 260);
    if (compact.isEmpty) return;
    await services.memory.capture(
      StudyMemory(
        id: ScanStore.newId(),
        subject: _activeSubject,
        title: _localLessonTitle(services).isEmpty
            ? _activeSubject
            : _localLessonTitle(services),
        kind: 'pinned_note',
        createdAtIso: DateTime.now().toUtc().toIso8601String(),
        content: compact,
      ),
    );
    _showNotice(
      services.isBangla ? 'স্টাডি মেমরিতে পিন হয়েছে' : 'Pinned to Study Memory',
    );
  }

  Future<void> _save() async {
    if (_isGenerating || _saving) return;
    final services = _services;
    final messages = _messages
        .where(
          (m) =>
              !m.isError &&
              (m.role == AiMessageRole.user ||
                  m.role == AiMessageRole.assistant),
        )
        .toList();
    final answer = messages
        .where((m) => m.role == AiMessageRole.assistant)
        .map((m) => m.text)
        .join('\n\n');
    if (answer.isEmpty) return;
    setState(() => _saving = true);
    if (_recordTitle == null) {
      final defaultTitle = _localLessonTitle(services);
      final title = TextEditingController(
        text:
            defaultTitle.isEmpty ? services.strings.explanation : defaultTitle,
      );
      final subject = TextEditingController(text: _activeSubject);
      final metadata = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(services.isBangla ? 'পাঠ সেভ করো' : 'Save lesson'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: title,
                  maxLength: 160,
                  decoration: InputDecoration(
                    labelText: services.isBangla
                        ? 'বই / পাঠের নাম'
                        : 'Book / lesson title',
                  ),
                ),
                TextField(
                  controller: subject,
                  maxLength: 80,
                  decoration: InputDecoration(
                    labelText: services.isBangla ? 'বিষয়' : 'Subject',
                  ),
                ),
                Wrap(
                  spacing: 6,
                  children:
                      (services.studentProfile.profile?.subjects ?? <String>[])
                          .map(
                            (s) => ActionChip(
                              label: Text(s),
                              onPressed: () => subject.text = s,
                            ),
                          )
                          .toList(),
                ),
                const SizedBox(height: 10),
                Text(
                  services.isBangla
                      ? 'ব্যাখ্যা ও প্রশ্নোত্তর সেভ হবে। মূল PDF বা ছবির ফাইল সেভ হবে না।'
                      : 'Saves the explanation and conversation, not the original PDF or photo file.',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(services.isBangla ? 'বাতিল' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(services.isBangla ? 'সেভ করো' : 'Save'),
            ),
          ],
        ),
      );
      if (metadata == true) {
        _recordTitle = title.text.trim().isEmpty
            ? services.strings.explanation
            : title.text.trim();
        _recordSubject = subject.text.trim().isEmpty
            ? (services.isBangla ? 'সাধারণ' : 'General')
            : subject.text.trim();
      }
      Future<void>.delayed(const Duration(milliseconds: 400), () {
        title.dispose();
        subject.dispose();
      });
      if (metadata != true || !mounted) {
        if (mounted) setState(() => _saving = false);
        return;
      }
    }
    try {
      if (_conversationOwner != null &&
          _conversationOwner != services.supabase?.userId) {
        throw StateError('Account changed');
      }
      await services.scans.add(
        ScanRecord(
          id: _recordId,
          title: _recordTitle!,
          subject: _recordSubject!,
          source: widget.pageNumber != null || widget.pageText != null
              ? 'pdf'
              : 'scan',
          extractedText: _effectivePageText ?? '',
          explanation: answer,
          createdAtIso: DateTime.now().toUtc().toIso8601String(),
          pageNumber: widget.pageNumber,
          messages: messages
              .map(
                (m) => <String, String>{
                  'role': m.role == AiMessageRole.user ? 'user' : 'assistant',
                  'text': m.text,
                },
              )
              .toList(),
        ),
      );
      if (!mounted) return;
      setState(
        () => _saved = _messages.length == messages.length && !_isGenerating,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            services.scans.hasPending
                ? (services.isBangla
                    ? 'ফোনে সেভ হয়েছে। Background-এ cloud sync হবে।'
                    : 'Saved on this device. Cloud sync will continue in the background.')
                : services.scans.isCloud
                    ? (services.isBangla
                        ? 'তোমার account-এ পাঠ ও প্রশ্নোত্তর সেভ হয়েছে।'
                        : 'Lesson and conversation saved to your account.')
                    : (services.isBangla
                        ? 'শুধু এই ডিভাইসে সেভ হয়েছে; cloud সংযোগ নেই।'
                        : 'Saved on this device only; cloud is not configured.'),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              services.isBangla
                  ? 'সেভ হয়নি। সংযোগ ও account দেখে আবার Save চাপো।'
                  : 'Not saved. Check your connection and account, then tap Save again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _openHomework() {
    if (_conversationOwner != _services.supabase?.userId) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _services.isBangla
                ? 'অ্যাকাউন্ট বদলেছে। নতুন পাঠ খোলো।'
                : 'Account changed. Please open a new lesson.',
          ),
        ),
      );
      return;
    }
    if (_isGenerating) return;
    final effectiveText = _effectivePageText;
    final contextText = <String>[
      if (effectiveText != null && effectiveText.isNotEmpty) effectiveText,
      for (final message in _messages)
        if (message.role == AiMessageRole.assistant && !message.isError)
          message.text,
    ].join('\n\n');
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HomeworkScreen(
          existingId: _homeworkId,
          subject: _activeSubject,
          topic: _localLessonTitle(_services),
          lessonContext: contextText.length > 24000
              ? contextText.substring(0, 24000)
              : contextText,
          sourceImage: effectiveText != null && effectiveText.isNotEmpty
              ? null
              : widget.imageBytes,
          onCreated: (id) {
            if (mounted) setState(() => _homeworkId = id);
          },
        ),
      ),
    );
  }

  void _openReading() {
    if (_isGenerating) return;
    final services = _services;
    final List<Map<String, String>> messages = _messages
        .where(
          (m) =>
              !m.isError &&
              (m.role == AiMessageRole.user ||
                  m.role == AiMessageRole.assistant),
        )
        .map(
          (m) => <String, String>{
            'role': m.role == AiMessageRole.user ? 'user' : 'assistant',
            'text': m.text,
          },
        )
        .toList();
    final lessonTitle = _localLessonTitle(services);
    if (!messages.any((m) => m['role'] == 'assistant')) {
      final effectiveText = _effectivePageText;
      final greeting = AiLanguages.contextReadyGreeting(
        languageCode: services.languageCode,
        subject: _activeSubject,
        topic: lessonTitle,
      );
      messages.add(<String, String>{
        'role': 'assistant',
        'text': effectiveText != null && effectiveText.isNotEmpty
            ? '$greeting\n\n---\n\n$effectiveText'
            : greeting,
      });
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LessonReadingScreen(
          messages: messages,
          subject: _activeSubject,
          topic: lessonTitle,
          owner: services.supabase?.userId,
        ),
      ),
    );
  }

  AiChatStrings _chatStrings(bool isBangla) => isBangla
      ? const AiChatStrings.bn(
          inputHint: 'এখানে প্রশ্ন লিখুন...',
          emptyStateTitle: 'পাতাটি নিয়ে কী জানতে চাও?',
          emptyStateSubtitle: 'বাংলা বা ইংরেজিতে প্রশ্ন করতে পারো।',
        )
      : const AiChatStrings(
          inputHint: 'Ask about this page...',
          emptyStateTitle: 'What would you like to know?',
          emptyStateSubtitle: 'Ask a follow-up in English or বাংলা.',
        );

  @override
  Widget build(BuildContext context) {
    final TeacherServices services = TeacherScope.of(context);
    final AiChatStrings chatStrings = _chatStrings(services.isBangla);
    final LegalStrings legalStrings =
        services.isBangla ? const LegalStrings.bn() : const LegalStrings();
    final bool hasAnswer = _messages.any(
      (AiChatMessage message) =>
          message.role == AiMessageRole.assistant && !message.isError,
    );
    final bool compact = !_subjectExpanded;
    final int validPairs =
        _messages.where((m) => m.role == AiMessageRole.user).length;

    final Widget disclaimer = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DomainDisclaimerBanner(
        domain: LegalDomain.aiGenerated,
        strings: legalStrings,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        customText: services.isBangla
            ? 'AI-এর ব্যাখ্যায় ভুল থাকতে পারে। গুরুত্বপূর্ণ তথ্য পাঠ্যবই বা শিক্ষকের সাথে যাচাই করে নাও।'
            : 'AI explanations can make mistakes. Verify important facts against your textbook or teacher.',
      ),
    );
    final bool showWelcomeCard = _messages.isEmpty && !_isGenerating;

    if (_messages.length != _lastObservedMessageCount) {
      final nextCount = _messages.length;
      _lastObservedMessageCount = nextCount;
      if (nextCount > 2) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollToBottom();
        });
      }
    }

    int lastAssistantIndex = -1;
    if (!_isGenerating) {
      for (int i = _messages.length - 1; i >= 0; i--) {
        if (_messages[i].role == AiMessageRole.assistant &&
            !_messages[i].isError) {
          lastAssistantIndex = i;
          break;
        }
      }
    }

    final bool showThinkingBubble = _isGenerating &&
        (_messages.isEmpty || _messages.last.role == AiMessageRole.user);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: <Widget>[
            const _TeacherAvatar(size: 36),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    services.isBangla ? 'দীপা ম্যাডাম' : 'Deepa Madam',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    services.isBangla
                        ? 'তোমার শেখার সঙ্গী'
                        : 'Your study companion',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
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
            key: const ValueKey('chat-reading-preview'),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            tooltip: services.isBangla ? 'পড়ার প্রিভিউ' : 'Reading preview',
            onPressed: !_isGenerating ? _openReading : null,
            icon: const Icon(Icons.auto_stories_outlined, size: 20),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              label: Text(
                _saving
                    ? (services.isBangla ? 'সেভ হচ্ছে…' : 'Saving…')
                    : _saved
                        ? (services.isBangla ? 'সেভ হয়েছে' : 'Saved')
                        : (services.isBangla ? 'পাঠ সেভ করো' : 'Save lesson'),
              ),
              onPressed: hasAnswer && !_saving && !_saved && !_isGenerating
                  ? () => unawaited(_save())
                  : null,
              icon: Icon(
                _saved
                    ? Icons.bookmark_added_rounded
                    : Icons.bookmark_add_outlined,
                size: 18,
              ),
            ),
          ),
        ],
      ),
      body: StudyPageBackground(
        child: SafeArea(
          child: Column(
            children: <Widget>[
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        compact ? 4 : 6,
                        16,
                        compact ? 2 : 6,
                      ),
                      child: _lessonHeader(
                        services,
                        compact: compact,
                        canCollapse: true,
                      ),
                    ),
                    HubStatusAndEcoBar(
                      ecoKey: const ValueKey<String>('explain-eco-toggle'),
                      optionsKey: const ValueKey<String>('explain-options-btn'),
                      summarizeKey:
                          const ValueKey<String>('explain-summarize-reset'),
                      isBangla: services.isBangla,
                      streamEnabled: _streamEnabled,
                      ecoMode: _ecoMode,
                      modelTier: _modelTier,
                      validPairs: validPairs,
                      contextWindowTurns: _contextWindowTurns,
                      savedTokensPreview: 0,
                      sending: _isGenerating,
                      summarizing: _summarizing,
                      notice: _notice,
                      onToggleEco: () => setState(() {
                        _ecoMode = !_ecoMode;
                        if (_ecoMode) _autoTrimHistory = true;
                      }),
                      onSummarizeAndReset: _summarizeAndReset,
                      onOpenOptions: () => showHubOptionsSheet(
                        context: context,
                        isBangla: services.isBangla,
                        ecoMode: _ecoMode,
                        streamEnabled: _streamEnabled,
                        autoTrimHistory: _autoTrimHistory,
                        smartMemoryFilter: true,
                        modelTier: _modelTier,
                        contextWindowTurns: _contextWindowTurns,
                        onEcoChanged: (v) => setState(() {
                          _ecoMode = v;
                          if (v) _autoTrimHistory = true;
                        }),
                        onStreamChanged: (v) =>
                            setState(() => _streamEnabled = v),
                        onAutoTrimChanged: (v) =>
                            setState(() => _autoTrimHistory = v),
                        onSmartMemoryChanged: null,
                        onTierChanged: (t) => setState(() => _modelTier = t),
                        onContextWindowChanged: (w) =>
                            setState(() => _contextWindowTurns = w),
                      ),
                    ),
                    if (!compact &&
                        widget.imageBytes == null &&
                        widget.pageText != null)
                      _PageTextPreview(
                        text: widget.pageText!,
                        pageNumber: widget.pageNumber,
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  children: <Widget>[
                    ListView.builder(
                      controller: _chatScrollController,
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                      itemCount: (showWelcomeCard ? 2 : 1) +
                          _messages.length +
                          (showThinkingBubble ? 1 : 0),
                      itemBuilder: (BuildContext context, int index) {
                        if (index == 0) return disclaimer;
                        if (showWelcomeCard && index == 1) {
                          return _contextReadyCard(services);
                        }
                        final int msgIndex = index - (showWelcomeCard ? 2 : 1);
                        if (msgIndex >= _messages.length) {
                          return _madamThinkingBubble(
                            services,
                            chatStrings.thinkingLabel,
                          );
                        }
                        String? promptText;
                        for (int i = msgIndex - 1; i >= 0; i--) {
                          if (_messages[i].role == AiMessageRole.user) {
                            promptText = _messages[i].text;
                            break;
                          }
                        }
                        final bool isLatestAssistant =
                            msgIndex == lastAssistantIndex;
                        return _messageBubble(
                          _messages[msgIndex],
                          chatStrings,
                          legalStrings,
                          services,
                          promptText,
                          followUpPrompts: isLatestAssistant
                              ? ChatUxHelpers.contextualFollowUps(
                                  isBangla: services.isBangla,
                                  lastAssistantReply: _messages[msgIndex].text,
                                )
                              : const <String>[],
                        );
                      },
                    ),
                    if (_showJumpToBottom)
                      Positioned(
                        right: 16,
                        bottom: 10,
                        child: FilledButton.tonalIcon(
                          key: const ValueKey('chat-jump-bottom'),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            elevation: 3,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            textStyle: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onPressed: _scrollToBottom,
                          icon: const Icon(
                            Icons.arrow_downward_rounded,
                            size: 15,
                          ),
                          label: Text(
                            services.isBangla ? 'নিচে যাও' : 'Latest',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              _voiceStatusStrip(services),
              _composer(chatStrings, services),
            ],
          ),
        ),
      ),
    );
  }

  Widget _lessonHeader(
    TeacherServices services, {
    bool compact = false,
    bool canCollapse = false,
  }) {
    final bn = services.isBangla;
    final topic = _localLessonTitle(services);
    if (compact) {
      return StudySurfaceCard(
        key: const ValueKey('compact-subject-pill'),
        borderRadius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        onTap: () => setState(() => _subjectExpanded = true),
        child: Row(
          children: <Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 112),
              child: SubjectAccentBadge(
                subject: _activeSubject,
                compact: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${bn ? 'বিষয়' : 'Subject'}: $_activeSubject',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
            if (topic.isNotEmpty) ...<Widget>[
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  topic,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 19,
              color: Theme.of(context).colorScheme.primary,
            ),
          ],
        ),
      );
    }

    return StudySurfaceCard(
      backgroundColor: AppColors.indigoDeep,
      accentColor: AppColors.marigold,
      borderRadius: 22,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.auto_stories_rounded,
              color: AppColors.marigold,
              size: 23,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  bn ? 'আজকের পাঠ' : 'TODAY’S LITTLE DISCOVERY',
                  style: TextStyle(
                    fontSize: bn ? 10.5 : 8,
                    letterSpacing: bn ? 0 : 1,
                    fontWeight: FontWeight.w800,
                    color: AppColors.marigold,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  '${bn ? 'বিষয়' : 'Subject'}: $_activeSubject',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 7),
                SubjectAccentBadge(subject: _activeSubject),
                if (topic.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 5),
                  Text(
                    topic,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: Color(0xFFDBDFFF),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  disabledForegroundColor: Colors.white54,
                  backgroundColor: Colors.white.withValues(alpha: .1),
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  minimumSize: const Size(48, 36),
                  textStyle: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed:
                    _isGenerating ? null : () => unawaited(_chooseSubject()),
                child: Text(bn ? 'বদলাও' : 'Change'),
              ),
              if (canCollapse)
                IconButton(
                  key: const ValueKey('collapse-subject-header'),
                  visualDensity: VisualDensity.compact,
                  tooltip: bn ? 'সংক্ষিপ্ত করো' : 'Collapse',
                  onPressed: () => setState(() => _subjectExpanded = false),
                  icon: const Icon(
                    Icons.keyboard_arrow_up_rounded,
                    color: Colors.white70,
                    size: 20,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _madamThinkingBubble(TeacherServices services, String fallbackLabel) {
    final theme = Theme.of(context);
    final bn = services.isBangla;
    return Padding(
      key: const ValueKey('madam-thinking-bubble'),
      padding: const EdgeInsets.only(top: 10, bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          const _TeacherAvatar(size: 26),
          const SizedBox(width: 9),
          Flexible(
            child: StudySurfaceCard(
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      bn ? 'দীপা ম্যাডাম উত্তর সাজাচ্ছেন…' : fallbackLabel,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _voiceStatusStrip(TeacherServices services) {
    final voice = services.voice;
    return ListenableBuilder(
      listenable: voice,
      builder: (BuildContext context, Widget? _) {
        final bn = services.isBangla;
        final theme = Theme.of(context);
        if (voice.isListening) {
          return Padding(
            key: const ValueKey('chat-listening-bar'),
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.coral.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.coral.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.graphic_eq_rounded,
                    size: 17,
                    color: AppColors.coral,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      bn
                          ? 'শুনছি… এখন তোমার প্রশ্ন বলো'
                          : 'Listening… speak your question now',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (voice.isSpeaking) {
          final speedLabel = switch (voice.speedPreset) {
            VoiceSpeedPreset.slow => bn ? 'ধীরে' : 'Slow',
            VoiceSpeedPreset.normal => bn ? 'স্বাভাবিক' : 'Normal',
            VoiceSpeedPreset.fast => bn ? 'দ্রুত' : 'Fast',
          };
          return Padding(
            key: const ValueKey('chat-tts-active-bar'),
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.record_voice_over_rounded,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      bn
                          ? 'দীপা ম্যাডাম পড়ে শোনাচ্ছেন…'
                          : 'Deepa Madam is reading aloud…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('chat-tts-speed-cycle'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(42, 28),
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
                    key: const ValueKey('chat-tts-stop'),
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
                    onPressed: () => _stopSpeaking(voice),
                    icon: const Icon(Icons.stop_circle_rounded, size: 15),
                    label: Text(bn ? 'থামাও' : 'Stop'),
                  ),
                ],
              ),
            ),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  Widget _messageBubble(
    AiChatMessage message,
    AiChatStrings strings,
    LegalStrings legalStrings,
    TeacherServices services,
    String? promptText, {
    List<String> followUpPrompts = const <String>[],
  }) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final user = message.role == AiMessageRole.user;
    final meta = _turnMeta[message.id];

    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Column(
        crossAxisAlignment:
            user ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (!user) ...<Widget>[
                  const _TeacherAvatar(size: 22),
                  const SizedBox(width: 7),
                ],
                Text(
                  user
                      ? (services.isBangla ? 'তোমার প্রশ্ন' : 'YOUR QUESTION')
                      : (services.isBangla
                          ? 'ম্যাডাম বোঝাচ্ছেন'
                          : 'LET’S UNDERSTAND'),
                  style: TextStyle(
                    fontSize: services.isBangla ? 11 : 9,
                    letterSpacing: services.isBangla ? 0 : .6,
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (user) ...<Widget>[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.edit_note_rounded,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
          Theme(
            data: theme.copyWith(
              colorScheme: theme.colorScheme.copyWith(
                primaryContainer: dark
                    ? theme.colorScheme.primaryContainer
                    : AppColors.indigo,
                onPrimaryContainer:
                    dark ? theme.colorScheme.onPrimaryContainer : Colors.white,
                surfaceContainerHigh: dark
                    ? theme.colorScheme.surfaceContainerHigh
                    : Colors.white,
              ),
              textTheme: theme.textTheme.copyWith(
                bodyMedium: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 15,
                  height: 1.6,
                ),
              ),
            ),
            child: ListenableBuilder(
              listenable: services.voice,
              builder: (BuildContext context, Widget? _) {
                final bool isThisSpeaking = services.voice.isSpeaking &&
                    _speakingTargetId == message.id;
                return LessonMessageBubble(
                  message: message,
                  strings: strings,
                  legalController: services.legalController,
                  legalStrings: legalStrings,
                  promptText: promptText,
                  isSpeaking: isThisSpeaking,
                  onSpeak: (String text) =>
                      _speakItem(services.voice, message.id, text),
                  onStopSpeak: () => _stopSpeaking(services.voice),
                  onRetry: message.isError ? () => unawaited(_retry()) : null,
                  followUpPrompts: followUpPrompts,
                  onSelectFollowUp: (String followUp) =>
                      unawaited(_send(followUp)),
                );
              },
            ),
          ),
          if (!user && !message.isError && meta?.streaming != true)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  if (meta?.model != null && meta!.model!.isNotEmpty)
                    _telemetryBadge(
                      theme.colorScheme.onSurfaceVariant,
                      meta.model!,
                    ),
                  if (meta?.ttftMs != null)
                    _telemetryBadge(
                      theme.colorScheme.primary,
                      'TTFT ${meta!.ttftMs}ms',
                    ),
                  if (meta?.savingsLabel != null)
                    _telemetryBadge(AppColors.mint, meta!.savingsLabel!),
                  if (meta?.aborted == true)
                    _telemetryBadge(
                      AppColors.coral,
                      services.isBangla ? 'থামানো হয়েছে' : 'Stopped',
                    ),
                  InkWell(
                    key: ValueKey<String>('explain-regenerate-${message.id}'),
                    onTap: _isGenerating
                        ? null
                        : () =>
                            unawaited(_regenerateAssistantMessage(message.id)),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.refresh_rounded,
                            size: 13.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            services.isBangla ? 'আবার' : 'Regenerate',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  InkWell(
                    key: ValueKey<String>('explain-pin-memory-${message.id}'),
                    onTap: () => unawaited(_pinMessageToStudyMemory(message)),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.psychology_alt_rounded,
                            size: 13.5,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            services.isBangla ? 'মেমরি পিন' : 'Pin memory',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _telemetryBadge(Color color, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _contextReadyCard(TeacherServices services) {
    final theme = Theme.of(context);
    final bn = services.isBangla;
    final topic = _localLessonTitle(services);
    final greeting = AiLanguages.contextReadyGreeting(
      languageCode: services.languageCode,
      subject: _activeSubject,
      topic: topic,
    );
    final bool showQuickStarters = _messages.isEmpty && !_isGenerating;
    final List<String> detectedQuestions = showQuickStarters
        ? ChatUxHelpers.extractPageQuestions(_effectivePageText)
        : const <String>[];
    return Padding(
      key: const ValueKey('madam-context-ready-card'),
      padding: const EdgeInsets.only(bottom: 12),
      child: StudySurfaceCard(
        borderRadius: 22,
        accentColor: AppColors.indigo,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const _TeacherAvatar(size: 30),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    bn ? 'ম্যাডাম প্রস্তুত' : 'MADAM IS READY',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: bn ? 0 : 0.4,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                ListenableBuilder(
                  listenable: services.voice,
                  builder: (BuildContext context, Widget? _) {
                    final bool greetingSpeaking = services.voice.isSpeaking &&
                        _speakingTargetId == '__greeting__';
                    return IconButton(
                      key: const ValueKey('madam-greeting-speak'),
                      visualDensity: VisualDensity.compact,
                      tooltip: greetingSpeaking
                          ? (bn ? 'থামাও' : 'Stop')
                          : (bn ? 'শোনো' : 'Listen'),
                      onPressed: () {
                        if (greetingSpeaking) {
                          _stopSpeaking(services.voice);
                        } else {
                          _speakItem(services.voice, '__greeting__', greeting);
                        }
                      },
                      icon: Icon(
                        greetingSpeaking
                            ? Icons.stop_circle_rounded
                            : Icons.volume_up_rounded,
                        size: 18,
                        color: greetingSpeaking
                            ? AppColors.coral
                            : theme.colorScheme.primary,
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              greeting,
              style: theme.textTheme.bodyMedium?.copyWith(
                height: 1.48,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (showQuickStarters) ...<Widget>[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  FilledButton.tonalIcon(
                    key: const ValueKey('quick-explain-page'),
                    onPressed: () => unawaited(
                      _send(
                        bn ? 'এই পাতাটা বুঝিয়ে দাও।' : 'Explain this page.',
                      ),
                    ),
                    icon: const Icon(Icons.menu_book_rounded, size: 17),
                    label: Text(
                      bn ? 'পুরো পাতা বোঝাও' : 'Explain full page',
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('quick-summarise-page'),
                    onPressed: () => unawaited(
                      _send(
                        bn
                            ? 'এই পাতার মূল কথাগুলো সংক্ষেপে বলো।'
                            : 'Summarise the key points of this page.',
                      ),
                    ),
                    icon: const Icon(Icons.auto_awesome_outlined, size: 17),
                    label: Text(
                      bn ? 'মূল পয়েন্টগুলো বলো' : 'Key points only',
                    ),
                  ),
                ],
              ),
              if (detectedQuestions.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  bn
                      ? 'এই পাতার প্রশ্ন — ট্যাপ করে বুঝে নাও:'
                      : 'Questions on this page — tap to solve:',
                  style: TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  key: const ValueKey('detected-page-questions'),
                  spacing: 6,
                  runSpacing: 6,
                  children: detectedQuestions.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final q = entry.value;
                    final shortLabel = ChatUxHelpers.safeTruncate(q, 48);
                    return ActionChip(
                      key: ValueKey<String>('detected-question-$idx'),
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(
                        Icons.quiz_outlined,
                        size: 14,
                        color: theme.colorScheme.primary,
                      ),
                      label: Text(shortLabel),
                      labelStyle: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                      onPressed: () => unawaited(
                        _send(
                          bn
                              ? 'এই প্রশ্নটি ধাপে ধাপে বুঝিয়ে দাও: $q'
                              : 'Please explain and solve step by step: $q',
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _composer(
    AiChatStrings strings,
    TeacherServices services,
  ) {
    final theme = Theme.of(context);
    final bn = services.isBangla;
    final suggestions = bn
        ? <String>['সহজ করে বোঝাও', 'একটা উদাহরণ দাও', 'আমাকে প্রশ্ন করো']
        : <String>['Explain simply', 'Give an example', 'Quiz me'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Material(
        color: theme.colorScheme.surface,
        elevation: 10,
        shadowColor: AppColors.indigo.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(24),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: theme.colorScheme.primary.withValues(alpha: .14),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      if (widget.shelfBookId != null ||
                          widget.shelfScanImageId != null)
                        ListenableBuilder(
                          listenable: services.shelf,
                          builder: (context, _) {
                            final bool studied = widget.shelfBookId != null &&
                                    widget.pageNumber != null
                                ? services.shelf.isBookPageStudied(
                                    widget.shelfBookId,
                                    widget.pageNumber,
                                  )
                                : widget.shelfScanImageId != null
                                    ? (services.shelf
                                            .findScanImage(
                                              widget.shelfScanImageId,
                                            )
                                            ?.studied ??
                                        false)
                                    : false;
                            return Padding(
                              padding: const EdgeInsets.only(right: 7),
                              child: FilterChip(
                                key: const ValueKey('chat-toggle-page-studied'),
                                selected: studied,
                                showCheckmark: false,
                                avatar: Icon(
                                  studied
                                      ? Icons.check_circle_rounded
                                      : Icons.check_circle_outline_rounded,
                                  size: 15,
                                  color: studied
                                      ? AppColors.mint
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                                label: Text(
                                  studied
                                      ? (bn ? 'পড়া হয়েছে ✓' : 'Studied ✓')
                                      : (bn ? 'মার্ক করো' : 'Mark studied'),
                                ),
                                labelStyle: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: studied
                                      ? (theme.brightness == Brightness.dark
                                          ? const Color(0xFF9DF2D6)
                                          : const Color(0xFF0E6B4F))
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                                selectedColor: AppColors.mint.withValues(
                                  alpha: theme.brightness == Brightness.dark
                                      ? .22
                                      : .16,
                                ),
                                side: BorderSide(
                                  color: studied
                                      ? AppColors.mint.withValues(alpha: .55)
                                      : theme.colorScheme.outlineVariant,
                                ),
                                onSelected: (_) =>
                                    unawaited(_toggleSourceStudied()),
                              ),
                            );
                          },
                        ),
                      ListenableBuilder(
                        listenable: Listenable.merge(<Listenable>[
                          services.memory,
                          services.shelf,
                        ]),
                        builder: (context, _) {
                          final bool hasPriorContext =
                              services.memory.records.isNotEmpty ||
                                  services.shelf
                                      .bookContextSummary(widget.shelfBookId)
                                      .isNotEmpty;
                          if (!hasPriorContext) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(right: 7),
                            child: FilterChip(
                              key: const ValueKey('chat-link-context'),
                              selected: _includePriorContext,
                              showCheckmark: false,
                              avatar: Icon(
                                _includePriorContext
                                    ? Icons.link_rounded
                                    : Icons.history_edu_outlined,
                                size: 15,
                                color: _includePriorContext
                                    ? theme.colorScheme.onPrimary
                                    : theme.colorScheme.primary,
                              ),
                              label: Text(
                                bn ? 'আগের পড়ার সূত্র' : 'Prior context',
                              ),
                              labelStyle: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: _includePriorContext
                                    ? theme.colorScheme.onPrimary
                                    : theme.colorScheme.primary,
                              ),
                              selectedColor: theme.colorScheme.primary,
                              side: BorderSide(
                                color: _includePriorContext
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.primary
                                        .withValues(alpha: .35),
                              ),
                              onSelected: (bool next) =>
                                  setState(() => _includePriorContext = next),
                            ),
                          );
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ActionChip(
                          key: const ValueKey('chat-language-pill'),
                          avatar: Icon(
                            Icons.translate_rounded,
                            size: 15,
                            color: theme.colorScheme.primary,
                          ),
                          label: Text(
                            AiLanguages.byCode(services.languageCode)
                                .nativeName,
                          ),
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.primary,
                          ),
                          onPressed: () => unawaited(_openLanguageQuickSheet()),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ActionChip(
                          key: const ValueKey('chat-view-source-page'),
                          avatar: Icon(
                            Icons.find_in_page_outlined,
                            size: 15,
                            color: theme.colorScheme.primary,
                          ),
                          label: Text(bn ? 'পাতা দেখো' : 'View page'),
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.primary,
                          ),
                          onPressed: () => unawaited(_openSourcePagePeek()),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ActionChip(
                          key: const ValueKey('chat-explain-full-page'),
                          avatar: Icon(
                            Icons.menu_book_rounded,
                            size: 15,
                            color: theme.colorScheme.primary,
                          ),
                          label: Text(
                            bn ? 'পুরো পাতা বোঝাও' : 'Explain full page',
                          ),
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.primary,
                          ),
                          onPressed: !_isGenerating
                              ? () => unawaited(
                                    _send(
                                      bn
                                          ? 'এই পাতাটা বুঝিয়ে দাও।'
                                          : 'Explain this page.',
                                    ),
                                  )
                              : null,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ActionChip(
                          key: const ValueKey('chat-preview-chip'),
                          avatar: Icon(
                            Icons.auto_stories_outlined,
                            size: 15,
                            color: theme.colorScheme.primary,
                          ),
                          label: Text(bn ? 'প্রিভিউ' : 'Preview'),
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.primary,
                          ),
                          backgroundColor: AppColors.marigold.withValues(
                            alpha: .18,
                          ),
                          side: BorderSide(
                            color: AppColors.marigold.withValues(alpha: .5),
                          ),
                          onPressed: !_isGenerating ? _openReading : null,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ActionChip(
                          key: const ValueKey('chat-homework'),
                          avatar: Icon(
                            Icons.edit_note_rounded,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                          label: Text(bn ? 'আজকের Homework' : 'Homework'),
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.primary,
                          ),
                          onPressed: !_isGenerating ? _openHomework : null,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ActionChip(
                          key: const ValueKey('chat-memory'),
                          avatar: Icon(
                            Icons.psychology_alt_outlined,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                          label: Text(
                            bn ? 'Memory থেকে জিজ্ঞেস করো' : 'Ask from memory',
                          ),
                          labelStyle: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.primary,
                          ),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const StudyMemoryScreen(),
                            ),
                          ),
                        ),
                      ),
                      ListenableBuilder(
                        listenable: services.memory,
                        builder: (context, _) => services.memory.error ==
                                    null &&
                                !services.memory.hasPending
                            ? const SizedBox.shrink()
                            : TextButton.icon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const StudyMemoryScreen(),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.cloud_off_outlined,
                                  size: 14,
                                ),
                                label: Text(
                                  bn
                                      ? 'Memory sync বাকি'
                                      : 'Memory sync pending',
                                ),
                              ),
                      ),
                      for (final suggestion in suggestions)
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: ActionChip(
                            avatar: Icon(
                              suggestion == suggestions.last
                                  ? Icons.psychology_alt_outlined
                                  : Icons.auto_awesome_rounded,
                              size: 14,
                              color: theme.colorScheme.primary,
                            ),
                            label: Text(suggestion),
                            labelStyle: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            backgroundColor:
                                theme.colorScheme.primary.withValues(
                              alpha: .05,
                            ),
                            side: BorderSide(
                              color: theme.colorScheme.primary.withValues(
                                alpha: .12,
                              ),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            onPressed: _isGenerating
                                ? null
                                : () {
                                    _inputController.text = suggestion;
                                    _inputController.selection =
                                        TextSelection.collapsed(
                                      offset: suggestion.length,
                                    );
                                  },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: .15),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        tooltip: services.strings.askDoubt,
                        onPressed:
                            _isGenerating ? null : () => unawaited(_listen()),
                        icon: Icon(
                          Icons.mic_none_rounded,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _inputController,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (value) =>
                              unawaited(_sendFromInput(value)),
                          decoration: InputDecoration(
                            hintText: strings.inputHint,
                            hintStyle: TextStyle(
                              fontSize: 13,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      if (_isGenerating)
                        IconButton.filled(
                          key: const ValueKey('chat-stop-generating'),
                          tooltip: bn ? 'থামাও' : 'Stop generating',
                          onPressed: _stopGenerating,
                          style: IconButton.styleFrom(
                            backgroundColor: AppColors.coral,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.stop_rounded),
                        )
                      else
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _inputController,
                          builder: (
                            BuildContext context,
                            TextEditingValue value,
                            Widget? _,
                          ) {
                            final hasDraft = value.text.trim().isNotEmpty;
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (value.text.isNotEmpty)
                                  IconButton(
                                    key: const ValueKey('chat-clear-input'),
                                    visualDensity: VisualDensity.compact,
                                    tooltip: bn ? 'মুছে ফেলো' : 'Clear',
                                    onPressed: _inputController.clear,
                                    icon: Icon(
                                      Icons.close_rounded,
                                      size: 17,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                IconButton.filled(
                                  tooltip: strings.sendTooltip,
                                  onPressed: () => unawaited(_sendFromInput()),
                                  style: IconButton.styleFrom(
                                    backgroundColor: hasDraft
                                        ? theme.colorScheme.primary
                                        : theme.colorScheme.primary
                                            .withValues(alpha: 0.72),
                                  ),
                                  icon: const Icon(Icons.arrow_upward_rounded),
                                ),
                              ],
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TeacherAvatar extends StatelessWidget {
  const _TeacherAvatar({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.marigold.withValues(alpha: .6),
            width: 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.asset(
          'assets/madam/madam_chat_avatar.png',
          fit: BoxFit.cover,
          excludeFromSemantics: true,
        ),
      );
}

class _PageTextPreview extends StatelessWidget {
  const _PageTextPreview({required this.text, this.pageNumber});
  final String text;
  final int? pageNumber;
  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 4),
          dense: true,
          leading: Icon(
            Icons.article_outlined,
            size: 18,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: Text(
            '${services.isBangla ? 'পাতার লেখা' : 'Page text'}${pageNumber == null ? '' : ' · $pageNumber'}',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          children: <Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 120),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                child: Text(
                  text.trim().isEmpty
                      ? services.strings.noTextOnPage
                      : text.trim(),
                  style: const TextStyle(fontSize: 12, height: 1.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
