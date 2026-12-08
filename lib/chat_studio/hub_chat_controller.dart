import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/homework_task.dart';
import '../models/teacher_answer.dart';
import '../services/ai_teacher_service.dart';
import '../services/pdf_import_service.dart';
import '../services/scan_store.dart';
import '../services/study_progress.dart';
import '../services/subject_catalog.dart';
import 'hub_chat_engine.dart';
import 'hub_diagram_models.dart';
import '../services/hub_diagram_library.dart';
import 'hub_chat_models.dart';
import 'hub_quiz_models.dart';

/// Full `ai_key_hub` Chat Studio controller adapted for `ai-teacher`'s
/// secure JWT-gated `AiTeacherService` (0 client-embedded API keys).
class HubChatStudioController extends ChangeNotifier {
  HubChatStudioController({
    required this.ai,
    required this.languageResolver,
    required this.isBanglaResolver,
    this.studentContextResolver,
    this.quizSubjectChoicesResolver,
    this.initialSubject = '',
    int initialContextWindowTurns = 10,
    bool initialEcoMode = false,
    this.initialSourcePage,
  })  : _activeSubject = initialSubject.trim(),
        _contextWindowTurns = initialContextWindowTurns,
        _ecoMode = initialEcoMode,
        _sourcePage = initialSourcePage;

  /// The textbook page the chat opened on (PDF page / scan), if any.
  final HubSourcePage? initialSourcePage;

  /// Called after a turn has been answered — the page-study screen uses it to
  /// mark the page studied, remember the lesson and save it for "Continue
  /// learning"; anything else can ignore it.
  void Function(HubChatTurn userTurn, HubChatTurn assistantTurn)?
      onTurnSucceeded;

  static const String _sessionsKey = 'ai_teacher_hub_sessions_v1';
  static const String _memoriesKey = 'ai_teacher_hub_memories_v1';

  final AiTeacherService ai;
  final String Function() languageResolver;
  final bool Function() isBanglaResolver;
  final String? Function()? studentContextResolver;

  /// Subject names (canonical English) Madam offers as chips when a quiz is
  /// requested in a chat with no subject and no lesson yet — the student's own
  /// subjects, else the board's suggestions.
  final List<String> Function()? quizSubjectChoicesResolver;
  final String initialSubject;

  SharedPreferences? _prefs;
  bool _initialized = false;
  bool _disposed = false;

  List<HubChatSession> _sessions = <HubChatSession>[];
  String _activeSessionId = ScanStore.newId();
  List<HubChatTurn> _turns = <HubChatTurn>[];
  String _activeSubject;

  List<HubMemoryItem> _memories = <HubMemoryItem>[];
  bool _memoryEnabled = true;
  bool _smartMemoryFilter = true;

  bool _streamEnabled = true;
  bool _ecoMode;
  bool _autoTrimHistory = true;
  AiModelTier _modelTier = AiModelTier.balanced;
  int _contextWindowTurns;

  List<HubDocPageItem> _docPages = <HubDocPageItem>[];
  HubDocContextMode _docMode = HubDocContextMode.smartFocus;
  int _docTokenBudget = 2000;
  bool _pickingDocs = false;

  HubAttachedImage? _attachment;
  HubSourcePage? _sourcePage;

  bool _sending = false;
  bool _summarizing = false;
  bool _extractingMemories = false;
  String? _notice;
  Timer? _noticeTimer;
  StreamSubscription<AiStreamEvent>? _activeStreamSub;
  bool _stoppedManually = false;

  bool get initialized => _initialized;
  List<HubChatSession> get sessions =>
      List<HubChatSession>.unmodifiable(_sessions);
  String get activeSessionId => _activeSessionId;
  List<HubChatTurn> get turns => List<HubChatTurn>.unmodifiable(_turns);
  String get activeSubject => _activeSubject;

  List<HubMemoryItem> get memories =>
      List<HubMemoryItem>.unmodifiable(_memories);
  int get activeMemoriesCount => _memories.where((m) => m.enabled).length;
  bool get memoryEnabled => _memoryEnabled;
  bool get smartMemoryFilter => _smartMemoryFilter;

  bool get streamEnabled => _streamEnabled;
  bool get ecoMode => _ecoMode;
  bool get autoTrimHistory => _autoTrimHistory;
  AiModelTier get modelTier => _modelTier;
  int get contextWindowTurns => _contextWindowTurns;

  List<HubDocPageItem> get docPages =>
      List<HubDocPageItem>.unmodifiable(_docPages);
  HubDocContextMode get docMode => _docMode;
  int get docTokenBudget => _docTokenBudget;
  bool get pickingDocs => _pickingDocs;

  HubAttachedImage? get attachment => _attachment;

  HubSourcePage? get sourcePage => _sourcePage;
  bool get hasSourcePage => _sourcePage != null;

  /// The student put the page aside (✕ on the page strip): the chat goes on
  /// as an ordinary Deepa chat from here, with the turns already made kept.
  void detachSourcePage() {
    if (_sourcePage == null) return;
    _sourcePage = null;
    _safeNotify();
  }

  void attachSourcePage(HubSourcePage? page) {
    _sourcePage = page;
    _safeNotify();
  }

  bool get sending => _sending;
  bool get summarizing => _summarizing;
  bool get extractingMemories => _extractingMemories;
  String? get notice => _notice;

  HubChatSession? get activeSession {
    for (final s in _sessions) {
      if (s.id == _activeSessionId) return s;
    }
    return null;
  }

  int get validMessagePairs =>
      _turns.where((t) => t.role == HubTurnRole.user).length;

  /// Sessions persisted on this device — what the home screen's "today plan"
  /// reads to see what was studied and when, without a live controller.
  static List<HubChatSession> loadSessions(SharedPreferences prefs) {
    // Always a growable list: the controller appends to what it loads.
    final sessions = <HubChatSession>[];
    final raw = prefs.getString(_sessionsKey);
    if (raw == null || raw.isEmpty) return sessions;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        sessions.addAll(
          decoded
              .whereType<Map<String, dynamic>>()
              .map(HubChatSession.fromJson),
        );
      }
    } catch (_) {
      // Corrupted storage reads as "no sessions yet", never a crash.
    }
    return sessions;
  }

  Future<void> init() async {
    if (_initialized) return;
    try {
      _prefs = await SharedPreferences.getInstance();
      _sessions = loadSessions(_prefs!);
      _sortSessions();
      final rawMemories = _prefs?.getString(_memoriesKey);
      if (rawMemories != null && rawMemories.isNotEmpty) {
        final decoded = jsonDecode(rawMemories);
        if (decoded is List) {
          _memories = decoded
              .whereType<Map<String, dynamic>>()
              .map(HubMemoryItem.fromJson)
              .toList();
        }
      }
      if (_sessions.isNotEmpty) {
        _activeSessionId = _sessions.first.id;
        _turns = List<HubChatTurn>.from(_sessions.first.messages);
        if (_activeSubject.isEmpty && _sessions.first.subject.isNotEmpty) {
          _activeSubject = _sessions.first.subject;
        }
      }
      // A page the student just opened gets a chat of its own — never the
      // tail of whichever older conversation happened to be newest.
      if (_sourcePage != null) {
        _activeSessionId = ScanStore.newId();
        _turns = <HubChatTurn>[];
      }
    } catch (_) {
      // Fall back cleanly to in-memory state if SharedPreferences is corrupted.
    }
    _initialized = true;
    _safeNotify();
  }

  /// Page chats are named after their page in history, not after the first
  /// thing the student typed ("Explain this page." would be no name at all).
  String? get _sessionTitleOverride {
    final t = _sourcePage?.trimmedTitle ?? '';
    return t.isEmpty ? null : t;
  }

  Future<void> _persistSessions() async {
    final p = _prefs;
    if (p == null) return;
    final trimmed = _sessions.take(60).map((s) => s.toJson()).toList();
    await p.setString(_sessionsKey, jsonEncode(trimmed));
  }

  static const int _maxAutoMemories = 60;

  /// Hand-written pins are kept (up to 120); the app's own activity log only
  /// keeps its newest [_maxAutoMemories] entries so it never crowds them out.
  /// The result is newest first, whatever order the list grew in.
  List<HubMemoryItem> _trimmedMemories() {
    final manual = _memories.where((m) => !m.auto).take(120).toList();
    final auto = _memories.where((m) => m.auto).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return <HubMemoryItem>[...manual, ...auto.take(_maxAutoMemories)]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<void> _persistMemories() async {
    final p = _prefs;
    if (p == null) return;
    _memories = _trimmedMemories();
    final trimmed = _memories.map((m) => m.toJson()).toList();
    await p.setString(_memoriesKey, jsonEncode(trimmed));
  }

  void _sortSessions() {
    _sessions.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
  }

  void showNotice(String message) {
    _noticeTimer?.cancel();
    _notice = message;
    _safeNotify();
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (_disposed) return;
      _notice = null;
      _safeNotify();
    });
  }

  HubLiveSaverPreview liveSaverPreview(String draftQuery) {
    final cleanTurns = _turns
        .where((t) =>
            t.role == HubTurnRole.user || t.role == HubTurnRole.assistant)
        .toList();
    final windowed =
        _contextWindowTurns > 0 && cleanTurns.length > _contextWindowTurns * 2
            ? cleanTurns.sublist(cleanTurns.length - _contextWindowTurns * 2)
            : cleanTurns;
    final hist = buildHubOptimizedHistoryMessages(
      windowedTurns: windowed,
      currentTurnOutgoingText: draftQuery,
      hasActiveDocPacket: _docPages.isNotEmpty,
      autoTrimEnabled: _autoTrimHistory || _ecoMode,
      ecoMode: _ecoMode,
    );
    final mem = selectRelevantHubMemories(
      memories: manualMemories,
      query: draftQuery,
      enabled: _memoryEnabled,
      smartFilterEnabled: _smartMemoryFilter || _ecoMode,
    );
    return HubLiveSaverPreview(
      historySavedTokens: hist.savedTokens,
      compactedTurns: hist.compactedCount,
      memorySavedTokens: mem.savedTokens,
      selectedMemories: mem.selected.length,
      totalActiveMemories: mem.totalActive,
    );
  }

  HubDocContextPacket? liveDocPacket(String draftQuery) {
    if (_docPages.isEmpty) return null;
    return buildHubDocContextPacket(
      pages: _docPages,
      query: draftQuery,
      mode: _docMode,
      tokenBudget: _docTokenBudget,
    );
  }

  // ---- Setters ----

  void setSubject(String value) {
    _activeSubject = value.trim();
    _safeNotify();
  }

  void toggleEcoMode() {
    _ecoMode = !_ecoMode;
    if (_ecoMode) {
      _autoTrimHistory = true;
      _smartMemoryFilter = true;
    }
    _safeNotify();
  }

  void setEcoMode(bool value) {
    _ecoMode = value;
    if (value) {
      _autoTrimHistory = true;
      _smartMemoryFilter = true;
    }
    _safeNotify();
  }

  void setStreamEnabled(bool value) {
    _streamEnabled = value;
    _safeNotify();
  }

  void setAutoTrimHistory(bool value) {
    _autoTrimHistory = value;
    _safeNotify();
  }

  void setSmartMemoryFilter(bool value) {
    _smartMemoryFilter = value;
    _safeNotify();
  }

  void setMemoryEnabled(bool value) {
    _memoryEnabled = value;
    _safeNotify();
  }

  void setModelTier(AiModelTier tier) {
    _modelTier = tier;
    _safeNotify();
  }

  void setContextWindowTurns(int turns) {
    _contextWindowTurns = turns.clamp(0, 40);
    _safeNotify();
  }

  void setDocMode(HubDocContextMode mode) {
    _docMode = mode;
    _safeNotify();
  }

  void setDocTokenBudget(int budget) {
    _docTokenBudget = budget.clamp(500, 8000);
    _safeNotify();
  }

  // ---- Session Management ----

  void newChat() {
    if (_sending) stopGenerating();
    _activeSessionId = ScanStore.newId();
    _turns = <HubChatTurn>[];
    _attachment = null;
    _safeNotify();
    maybeGreetWithRevision();
  }

  /// Madam's welcome-back for a new chat: when the last lesson on this
  /// device is two or more days old she opens with a recall prompt for it —
  /// written locally, no model call, no credit. Nothing to recall, nothing
  /// said: a brand-new student sees the plain empty state.
  void maybeGreetWithRevision() {
    if (_turns.isNotEmpty) return;
    final bn = isBanglaResolver();
    final now = DateTime.now();
    final snap = computeStudyProgress(sessions: _sessions, now: now, bn: bn);
    final question = snap.lastTopic;
    if (question == null || question.trim().isEmpty) return;
    final days = snap.daysSinceLastTopic(now);
    if (days < 2) return;
    _turns = <HubChatTurn>[
      ..._turns,
      HubChatTurn(
        id: ScanStore.newId(),
        role: HubTurnRole.assistant,
        content: hubRevisionGreetingText(
          bn: bn,
          question: question,
          subject: snap.lastTopicSubject,
          daysAgo: days,
        ),
        createdAt: now,
        replies: hubRevisionReplies(bn: bn, topic: question),
      ),
    ];
    _safeNotify();
    unawaited(
      _commitSession(_activeSessionId, _turns, bn ? 'রিভিশন' : 'Revision'),
    );
  }

  void selectSession(String id) {
    if (_sending) stopGenerating();
    final idx = _sessions.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    _activeSessionId = _sessions[idx].id;
    _turns = List<HubChatTurn>.from(_sessions[idx].messages);
    if (_sessions[idx].subject.isNotEmpty) {
      _activeSubject = _sessions[idx].subject;
    }
    _safeNotify();
  }

  Future<void> togglePinSession(String id) async {
    _sessions = _sessions
        .map((s) => s.id == id ? s.copyWith(pinned: !s.pinned) : s)
        .toList();
    _sortSessions();
    _safeNotify();
    await _persistSessions();
  }

  Future<void> renameSession(String id, String nextTitle) async {
    final clean = nextTitle.trim();
    if (clean.isEmpty) return;
    _sessions = _sessions
        .map((s) => s.id == id
            ? s.copyWith(title: clean, updatedAt: DateTime.now())
            : s)
        .toList();
    _sortSessions();
    _safeNotify();
    await _persistSessions();
  }

  Future<void> deleteSession(String id) async {
    _sessions = _sessions.where((s) => s.id != id).toList();
    if (_activeSessionId == id) {
      if (_sessions.isNotEmpty) {
        _activeSessionId = _sessions.first.id;
        _turns = List<HubChatTurn>.from(_sessions.first.messages);
      } else {
        _activeSessionId = ScanStore.newId();
        _turns = <HubChatTurn>[];
      }
    }
    _safeNotify();
    await _persistSessions();
  }

  List<HubChatSession> filteredSessions(String searchQuery) {
    final q = searchQuery.trim().toLowerCase();
    if (q.isEmpty) return sessions;
    return _sessions.where((s) {
      if (s.title.toLowerCase().contains(q)) return true;
      return s.messages.any((m) => m.content.toLowerCase().contains(q));
    }).toList();
  }

  Future<void> _commitSession(
    String sessionId,
    List<HubChatTurn> nextTurns,
    String fallbackPrompt, {
    String? explicitTitle,
  }) async {
    final now = DateTime.now();
    final idx = _sessions.indexWhere((s) => s.id == sessionId);
    if (idx >= 0) {
      final cur = _sessions[idx];
      final updated = cur.copyWith(
        title: explicitTitle ??
            ((cur.title == 'New Chat' || cur.title == 'নতুন চ্যাট') &&
                    fallbackPrompt.isNotEmpty
                ? deriveHubChatTitle(
                    fallbackPrompt,
                    isBangla: isBanglaResolver(),
                  )
                : cur.title),
        subject: _activeSubject,
        messages: nextTurns,
        updatedAt: now,
      );
      _sessions[idx] = updated;
    } else {
      _sessions = <HubChatSession>[
        HubChatSession(
          id: sessionId,
          title: explicitTitle ??
              deriveHubChatTitle(fallbackPrompt, isBangla: isBanglaResolver()),
          subject: _activeSubject,
          messages: nextTurns,
          createdAt: now,
          updatedAt: now,
        ),
        ..._sessions,
      ];
    }
    _sortSessions();
    await _persistSessions();
  }

  // ---- Long-Term Memories ----

  Future<void> addMemory(
    String content, {
    HubMemoryCategory category = HubMemoryCategory.general,
  }) async {
    final clean = content.trim();
    if (clean.isEmpty) return;
    final now = DateTime.now();
    final item = HubMemoryItem(
      id: ScanStore.newId(),
      content: clean,
      category: category,
      enabled: true,
      createdAt: now,
      updatedAt: now,
    );
    _memories = <HubMemoryItem>[item, ..._memories];
    _safeNotify();
    await _persistMemories();
    showNotice(
      isBanglaResolver()
          ? 'লং-টার্ম মেমরিতে সেভ হয়েছে'
          : 'Saved to Long-Term Memory',
    );
  }

  Future<void> toggleMemory(String id) async {
    _memories = _memories
        .map((m) => m.id == id
            ? m.copyWith(enabled: !m.enabled, updatedAt: DateTime.now())
            : m)
        .toList();
    _safeNotify();
    await _persistMemories();
  }

  Future<void> deleteMemory(String id) async {
    _memories = _memories.where((m) => m.id != id).toList();
    _safeNotify();
    await _persistMemories();
  }

  Future<void> pinTurnToMemory(HubChatTurn turn) async {
    final compact = compactHubAssistantReplyText(turn.content, maxChars: 220);
    if (compact.isEmpty) return;
    await addMemory(
      compact,
      category: turn.role == HubTurnRole.user
          ? HubMemoryCategory.profile
          : HubMemoryCategory.general,
    );
  }

  /// Hand-written pins only — the automatic activity log travels in its own
  /// always-on block, so it is excluded from the BM25 selection.
  List<HubMemoryItem> get manualMemories => <HubMemoryItem>[
        for (final m in _memories)
          if (!m.auto) m
      ];

  /// Writes or refreshes one entry of the automatic activity log (what was
  /// explained, which quiz was played) — no notice, nothing for the student
  /// to do. [id] is deterministic (`auto-chat-<turn id>` /
  /// `auto-quiz-<turn id>`), so replaying a quiz updates its line instead of
  /// piling up duplicates.
  void _rememberAuto({
    required String id,
    required String subject,
    required String content,
  }) {
    final clean = content.trim();
    if (clean.isEmpty) return;
    final now = DateTime.now();
    final idx = _memories.indexWhere((m) => m.id == id);
    if (idx >= 0) {
      _memories = List<HubMemoryItem>.from(_memories)
        ..[idx] = _memories[idx].copyWith(content: clean, updatedAt: now);
    } else {
      _memories = <HubMemoryItem>[
        HubMemoryItem(
          id: id,
          content: clean,
          category: HubMemoryCategory.activity,
          enabled: true,
          createdAt: now,
          updatedAt: now,
          auto: true,
          subject: subject.trim(),
        ),
        ..._memories,
      ];
    }
    unawaited(_persistMemories());
    _safeNotify();
  }

  /// After a reply lands: log the exchange (question + compact answer) once
  /// per assistant turn. One-line acknowledgements are not lessons and are
  /// skipped. Honours the Long-Term Memory switch like everything else.
  void _autoRememberLastExchange() {
    if (!_memoryEnabled || _turns.length < 2) return;
    final answer = _turns.last;
    final question = _turns[_turns.length - 2];
    if (answer.role != HubTurnRole.assistant || answer.quiz != null) return;
    if (question.role != HubTurnRole.user) return;
    final compact = compactHubAssistantReplyText(answer.content, maxChars: 240);
    if (compact.length < 40) return;
    _rememberAuto(
      id: 'auto-chat-${answer.id}',
      subject: _activeSubject,
      content: hubAutoChatMemoryContent(
        subject: _activeSubject,
        question: question.content,
        answer: compact,
      ),
    );
  }

  Future<void> autoExtractMemoriesFromChat() async {
    final validTurns = _turns
        .where((t) =>
            t.role == HubTurnRole.user || t.role == HubTurnRole.assistant)
        .toList();
    if (validTurns.isEmpty || _extractingMemories) return;

    _extractingMemories = true;
    _safeNotify();
    try {
      final snippet = validTurns.reversed
          .take(10)
          .toList()
          .reversed
          .map((t) =>
              '${t.role == HubTurnRole.user ? "Student" : "Teacher"}: ${compactHubAssistantReplyText(t.content, maxChars: 300)}')
          .join('\n');

      final reply = await ai.completeStudioMessages(
        messages: <AiMessage>[
          const AiMessage.system(
            'You extract concise durable study facts or preferences about the student as strict JSON.',
          ),
          AiMessage.user(
            'Extract 1 to 4 durable study facts, weak areas, class/board details, or preferences from this chat.\n'
            'Return STRICT JSON ONLY: {"memories":[{"content":"...","category":"profile|rule|project|preference|general"}]}\n\n$snippet',
          ),
        ],
        ecoMode: true,
        modelTier: AiModelTier.fast,
      );

      final cleaned = reply.text
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
      final decoded = jsonDecode(cleaned);
      final rawList = decoded is Map<String, dynamic>
          ? (decoded['memories'] as List<dynamic>? ?? const <dynamic>[])
          : (decoded is List ? decoded : const <dynamic>[]);

      var added = 0;
      for (final item in rawList) {
        if (item is Map<String, dynamic>) {
          final text = (item['content'] as String? ?? '').trim();
          if (text.length < 4) continue;
          final exists = _memories.any(
            (m) => m.content.trim().toLowerCase() == text.toLowerCase(),
          );
          if (exists) continue;
          final now = DateTime.now();
          _memories = <HubMemoryItem>[
            HubMemoryItem(
              id: ScanStore.newId(),
              content: text,
              category: HubMemoryCategory.fromWire(item['category'] as String?),
              enabled: true,
              createdAt: now,
              updatedAt: now,
            ),
            ..._memories,
          ];
          added++;
        }
      }
      if (added > 0) {
        await _persistMemories();
        showNotice(
          isBanglaResolver()
              ? '$addedটি নতুন মেমরি যোগ হয়েছে'
              : 'Extracted $added new ${added == 1 ? "memory" : "memories"}',
        );
      } else {
        showNotice(
          isBanglaResolver()
              ? 'নতুন কোনো স্থায়ী মেমরি পাওয়া যায়নি'
              : 'No new durable memories found',
        );
      }
    } catch (e) {
      showNotice('Memory extract failed: $e');
    } finally {
      _extractingMemories = false;
      _safeNotify();
    }
  }

  // ---- Document Vault (0 Vision Tokens Local BM25 RAG) ----

  void addPastedDocument({
    required String title,
    required String rawText,
  }) {
    final pages = splitHubPastedTextIntoPages(rawText);
    if (pages.isEmpty) {
      showNotice(
        isBanglaResolver()
            ? 'ডকুমেন্ট ভল্টে যোগ করতে কিছু লেখা পেস্ট করো'
            : 'Paste some text to add to Document Vault',
      );
      return;
    }
    final items = buildHubDocPagesFromRaw(
      sourceName: title.trim().isEmpty ? 'Study Notes' : title.trim(),
      rawPages: pages,
      startingPageNumber: _docPages.length + 1,
    );
    _docPages = <HubDocPageItem>[..._docPages, ...items];
    _safeNotify();
    showNotice(
      isBanglaResolver()
          ? '${items.length}টি পাতা লোকালি ইনডেক্স হয়েছে (০ টোকেন)'
          : 'Indexed ${items.length} ${items.length == 1 ? "page" : "pages"} locally (0 tokens)',
    );
  }

  Future<void> importPdfToVault(PdfImportService pdfService) async {
    if (_pickingDocs) return;
    _pickingDocs = true;
    _safeNotify();
    try {
      final picked = await pdfService.pickAndExtract();
      if (picked == null) return;
      final rawPages = <String>[];
      for (final p in picked.pages) {
        if (p.hasText) {
          rawPages.add(p.text);
        }
      }
      if (rawPages.isEmpty) {
        showNotice(
          isBanglaResolver()
              ? 'এই PDF-এ এমবেডেড লেখা নেই (স্ক্যান করা বই হলে Scan বা PDF Reader ব্যবহার করো)'
              : 'No embedded text found in this PDF (use PDF Reader image mode for scanned PDFs)',
        );
        return;
      }
      final items = buildHubDocPagesFromRaw(
        sourceName: picked.fileName,
        rawPages: rawPages,
        startingPageNumber: _docPages.length + 1,
      );
      _docPages = <HubDocPageItem>[..._docPages, ...items];
      showNotice(
        isBanglaResolver()
            ? '${items.length}টি পাতা লোকালি ইনডেক্স হয়েছে (০ টোকেন)'
            : 'Indexed ${items.length} pages locally (0 tokens)',
      );
    } catch (e) {
      showNotice('PDF load error: $e');
    } finally {
      _pickingDocs = false;
      _safeNotify();
    }
  }

  void toggleDocPage(String pageId) {
    _docPages = _docPages
        .map((p) => p.id == pageId ? p.copyWith(selected: !p.selected) : p)
        .toList();
    _safeNotify();
  }

  void selectDocRange(String rangeExpression) {
    final indices =
        parseHubPageRangeExpression(rangeExpression, _docPages.length);
    if (indices.isEmpty) return;
    _docPages = <HubDocPageItem>[
      for (var i = 0; i < _docPages.length; i++)
        _docPages[i].copyWith(selected: indices.contains(i + 1)),
    ];
    _safeNotify();
  }

  void selectAllDocPages(bool selected) {
    _docPages = _docPages.map((p) => p.copyWith(selected: selected)).toList();
    _safeNotify();
  }

  void removeDocPage(String pageId) {
    _docPages = _docPages.where((p) => p.id != pageId).toList();
    _safeNotify();
  }

  void clearDocVault() {
    _docPages = <HubDocPageItem>[];
    _safeNotify();
  }

  // ---- Image Attachment ----

  void attachImage(HubAttachedImage image) {
    _attachment = image;
    _safeNotify();
  }

  void clearAttachment() {
    _attachment = null;
    _safeNotify();
  }

  // ---- Summarize & Reset History ----

  Future<void> summarizeAndResetHistory() async {
    final validTurns = _turns
        .where((t) =>
            t.role == HubTurnRole.user || t.role == HubTurnRole.assistant)
        .toList();
    if (validTurns.length < 4 || _sending || _summarizing) return;

    _summarizing = true;
    _safeNotify();
    try {
      final beforeTokens = validTurns.fold<int>(
        0,
        (sum, t) => sum + AiTokenSaver.estimateTokens(t.apiText ?? t.content),
      );
      final prompt = buildHubSummarizeTranscript(
        validTurns,
        language: languageResolver(),
      );
      final reply = await ai.completeStudioMessages(
        messages: <AiMessage>[
          const AiMessage.system(
            'Summarize study conversations into compact, high-signal bullet points with zero filler.',
          ),
          AiMessage.user(prompt),
        ],
        ecoMode: true,
        modelTier: AiModelTier.fast,
      );

      final summary = reply.text.trim();
      if (summary.isEmpty) return;

      final afterTokens = AiTokenSaver.estimateTokens(summary);
      final freed = math.max(0, beforeTokens - afterTokens);
      final bn = isBanglaResolver();
      final prevTitle = activeSession?.title ??
          deriveHubChatTitle(validTurns.first.content, isBangla: bn);

      final newId = ScanStore.newId();
      final seedTurn = HubChatTurn(
        id: ScanStore.newId(),
        role: HubTurnRole.assistant,
        content: bn
            ? '📌 **সংক্ষিপ্ত পাঠের সারসংক্ষেপ** _(${validTurns.length}টি আগের মেসেজ থেকে · ~$freed টোকেন সাশ্রয়)_\n\n$summary\n\n_নিচে পরের প্রশ্ন করো — পুরো প্রসঙ্গ অক্ষুণ্ণ আছে!_'
            : '📌 **Compressed Study Summary** _(from ${validTurns.length} turns · ~$freed tokens freed)_\n\n$summary\n\n_Ask your next follow-up below — full context preserved!_',
        createdAt: DateTime.now(),
        meta: HubTurnMeta(
          provider: reply.provider,
          model: reply.model,
          latencyMs: reply.latencyMs,
          promptTokens: reply.usage.promptTokens,
          completionTokens: reply.usage.completionTokens,
          savedTokens: freed,
          savingsLabel: 'Compressed -$freed tok',
        ),
      );

      _activeSessionId = newId;
      _turns = <HubChatTurn>[seedTurn];
      await _commitSession(
        newId,
        _turns,
        prevTitle,
        explicitTitle: '$prevTitle (Compact)',
      );
      showNotice(
        bn
            ? 'চ্যাট সংক্ষিপ্ত হয়েছে! ~$freed টোকেন সাশ্রয়'
            : 'History compressed! Freed ~$freed prompt tokens',
      );
    } catch (e) {
      showNotice('Summarize failed: $e');
    } finally {
      _summarizing = false;
      _safeNotify();
    }
  }

  // ---- Stop / Regenerate / Send ----

  void stopGenerating() {
    if (_activeStreamSub != null) {
      _stoppedManually = true;
      unawaited(_activeStreamSub!.cancel());
      _activeStreamSub = null;
      _finalizeAbortedStream();
    }
  }

  void _finalizeAbortedStream() {
    if (!_sending) return;
    _sending = false;
    if (_turns.isNotEmpty && _turns.last.role == HubTurnRole.assistant) {
      final last = _turns.last;
      final content = last.content.trim().isEmpty
          ? (isBanglaResolver()
              ? '_(উত্তর থামানো হয়েছে)_'
              : '_(Generation stopped)_')
          : last.content;
      _turns = <HubChatTurn>[
        ..._turns.take(_turns.length - 1),
        last.copyWith(
          content: content,
          meta: (last.meta ?? const HubTurnMeta()).copyWith(
            streaming: false,
            aborted: true,
          ),
        ),
      ];
      unawaited(_commitSession(_activeSessionId, _turns, content));
    }
    _safeNotify();
  }

  // -------------------------------------------------------------------------
  // Interactive quiz game — one JSON-only model call builds the whole quiz;
  // answers are graded locally by [answerQuizOption] (0 credits, 0 latency).
  // -------------------------------------------------------------------------

  /// Starts a quiz from [userRequestText] (the student's own words, e.g.
  /// "সাঁতার নিয়ে গেম খেলি") or from the composer chip when null. Doc Vault
  /// pages, when indexed, become the lesson the questions are drawn from.
  /// [missedQuestions] (from [retryMissedQuiz]) tells Madam what went wrong
  /// last time so the new questions re-test those concepts.
  Future<void> startQuiz({
    String? userRequestText,
    List<HubChatTurn>? baseTurns,
    Future<bool> Function()? beforeSendGate,
    List<HomeworkQuestion>? missedQuestions,
    String? topicOverride,
  }) async {
    if (_sending) return;
    final bn = isBanglaResolver();
    final missed = missedQuestions ?? const <HomeworkQuestion>[];
    final request = userRequestText?.trim() ?? '';
    final displayPrompt = request.isNotEmpty
        ? request
        : (bn ? '🎮 কুইজ খেলব!' : "🎮 Let's play a quiz!");
    final base = baseTurns ?? _turns;

    // Where the questions come from, in order: the topic the student typed,
    // the explanation Madam just gave in this chat, the open document, the
    // session subject. If none exists (bare "গেম খেলি" in a fresh, subject-less
    // chat) Madam asks which subject instead of inventing a random quiz — no
    // model call and no credit until the student picks one.
    final typedTopic = (topicOverride?.trim().isNotEmpty == true)
        ? topicOverride!.trim()
        : hubQuizTopicLabel(deriveHubQuizTopic(request));
    final taught = hubQuizTaughtContext(base);
    final page = _sourcePage;
    final sourcePacket = (_docPages.isEmpty && page != null && page.hasText)
        ? buildHubSourcePageQuizPacket(
            page: page, topic: request, ecoMode: _ecoMode)
        : null;
    final hasDoc = _docPages.isNotEmpty || sourcePacket != null;
    // A subject picked earlier in this chat (chip or typed) still counts.
    final priorSubject = <String>[
      _activeSubject.trim(),
      _lastQuizSubject(base),
    ].firstWhere((v) => v.isNotEmpty, orElse: () => '');
    if (hubQuizNeedsSubjectChoice(
      topic: typedTopic,
      subject: priorSubject,
      hasDoc: hasDoc,
      hasTaughtContext: !taught.isEmpty,
    )) {
      _askQuizSubject();
      return;
    }
    if (beforeSendGate != null) {
      final allowed = await beforeSendGate();
      if (!allowed) return;
    }

    final knownSubjects =
        quizSubjectChoicesResolver?.call() ?? const <String>[];
    final topicSubject = hubQuizSubjectFromTopic(typedTopic, knownSubjects);
    // "ভৌতবিজ্ঞান নিয়ে গেম খেলি" in a subject-less chat names the subject:
    // adopt it so the session (and every later quiz) stays on it.
    if (_activeSubject.trim().isEmpty && topicSubject.isNotEmpty) {
      setSubject(topicSubject);
    }
    final subject = <String>[
      _activeSubject.trim(),
      topicSubject,
      _lastQuizSubject(base),
    ].firstWhere((v) => v.isNotEmpty, orElse: () => '');
    final topic = typedTopic.isNotEmpty
        ? typedTopic
        : (!taught.isEmpty
            ? taught.label
            : (subject.isNotEmpty ? subject : (bn ? 'ডকুমেন্ট' : 'Document')));
    // `chat` = built on Madam's explanation above, `doc` = the open document.
    final source = typedTopic.isNotEmpty
        ? 'topic'
        : (!taught.isEmpty ? 'chat' : (hasDoc ? 'doc' : 'topic'));
    final docPacket = _docPages.isNotEmpty
        ? buildHubDocContextPacket(
            pages: _docPages,
            query: topic,
            mode: HubDocContextMode.fullDigest,
            tokenBudget: math.max(_docTokenBudget, 2600),
          )
        : (page == null || !page.hasText
            ? null
            : buildHubSourcePageQuizPacket(
                page: page, topic: topic, ecoMode: _ecoMode));
    final hasLesson = docPacket?.contextBlock.isNotEmpty == true;

    final sessionIdForSend = _activeSessionId;
    final nextTurns = <HubChatTurn>[
      ...base,
      HubChatTurn(
        id: ScanStore.newId(),
        role: HubTurnRole.user,
        content: displayPrompt,
        badge: hasLesson ? docPacket!.summaryBadge : null,
        createdAt: DateTime.now(),
      ),
    ];
    _turns = nextTurns;
    _sending = true;
    _stoppedManually = false;
    _safeNotify();
    unawaited(_commitSession(sessionIdForSend, nextTurns, displayPrompt,
        explicitTitle: _sessionTitleOverride));

    final studentCtx = studentContextResolver?.call()?.trim() ?? '';
    // An open document wins (page-cited, bigger budget); otherwise the quiz
    // is set on Madam's own explanation so it tests exactly what was taught.
    final lessonBlock = hasLesson
        ? 'LESSON DATA:\n${docPacket!.contextBlock}'
        : (taught.isEmpty
            ? ''
            : 'LESSON DATA (your own explanation from this chat — ask ONLY '
                'about what it taught):\n${taught.block}');
    // Same regional rule as every other answer: West Bengal Bangla and an
    // Indian context, so quiz questions never ask about "জল" or Dhaka.
    final String quizLanguage = languageResolver();
    final apiMessages = <AiMessage>[
      AiMessage.system(
        '${buildHubQuizSystemPrompt(
          language: quizLanguage,
          subject: subject,
          studentContext: studentCtx,
          topic: topic,
          questionCount: HubQuizState.defaultQuestionCount,
          fromChatLesson: !hasLesson && !taught.isEmpty,
          missedFocus: <String>[
            for (final q in missed)
              if (q.correctIndex != null && q.correctIndex! < q.options.length)
                'Q: ${q.prompt} (correct answer: ${q.options[q.correctIndex!]})',
          ],
        )}\n${TeacherPrompts.regional(quizLanguage)}',
      ),
      AiMessage.user(
        lessonBlock.isNotEmpty
            ? '$lessonBlock\n\nTOPIC: $topic'
            : 'TOPIC: $topic\nNo lesson text supplied — build the quiz from '
                'accurate, class-appropriate knowledge of this topic.',
      ),
    ];

    try {
      final res = await ai.completeStudioMessages(
        messages: apiMessages,
        action: 'doubt',
        ecoMode: _ecoMode,
        modelTier: _modelTier,
      );
      final meta = HubTurnMeta(
        provider: res.provider,
        model: res.model,
        latencyMs: res.latencyMs,
        promptTokens: res.usage.promptTokens,
        completionTokens: res.usage.completionTokens,
        attempts: res.attempts,
        cached: res.cached,
        hedged: res.hedged,
      );
      final quizTurn = _buildQuizTurn(
        res.text,
        topic: topic,
        bn: bn,
        meta: meta,
        subject: subject,
        source: source,
      );
      _turns = <HubChatTurn>[...nextTurns, quizTurn];
      await _commitSession(sessionIdForSend, _turns, displayPrompt,
          explicitTitle: _sessionTitleOverride);
      _notifyTurnSucceeded();
    } catch (e) {
      _turns = <HubChatTurn>[
        ...nextTurns,
        HubChatTurn(
          id: ScanStore.newId(),
          role: HubTurnRole.error,
          content: _friendlyError(e),
          createdAt: DateTime.now(),
        ),
      ];
    } finally {
      _sending = false;
      _safeNotify();
    }
  }

  /// Subject of the most recent quiz in [turns], '' when none — keeps a bare
  /// "আবার খেলি" on the same subject in a chat that never had one.
  static String _lastQuizSubject(List<HubChatTurn> turns) {
    for (var i = turns.length - 1; i >= 0; i--) {
      final q = turns[i].quiz;
      if (q != null && q.subject.isNotEmpty) return q.subject;
    }
    return '';
  }

  /// Madam asks "কোন বিষয়ে খেলবে?" with the student's subjects as chips —
  /// purely local: no model call, no credit. Each chip sends a normal quiz
  /// request for that subject, which then goes through the usual gate.
  void _askQuizSubject() {
    final bn = isBanglaResolver();
    final choices = (quizSubjectChoicesResolver?.call() ?? const <String>[])
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(8)
        .toList();
    final replies = <HubQuickReply>[
      for (final s in choices)
        HubQuickReply(
          label: SubjectCatalog.label(s, bn),
          prompt: hubQuizSubjectPromptText(SubjectCatalog.label(s, bn), bn: bn),
        ),
    ];
    _turns = <HubChatTurn>[
      ..._turns,
      HubChatTurn(
        id: ScanStore.newId(),
        role: HubTurnRole.assistant,
        content: hubQuizSubjectQuestionText(bn: bn),
        createdAt: DateTime.now(),
        replies: replies,
      ),
    ];
    _safeNotify();
    unawaited(
      _commitSession(_activeSessionId, _turns, bn ? 'কুইজ খেলব' : 'Play quiz'),
    );
  }

  /// Parses the JSON-only quiz reply into the assistant turn that carries the
  /// card. When Madam answered in prose instead of JSON the prose is shown as
  /// a normal reply rather than an error — the 🎮 chip is the one-tap retry.
  HubChatTurn _buildQuizTurn(
    String text, {
    required String topic,
    required bool bn,
    required HubTurnMeta meta,
    String subject = '',
    String source = '',
  }) {
    try {
      final quiz = HubQuizState.parseAiResponse(
        text,
        topic: topic,
        subject: subject,
        source: source,
      );
      return HubChatTurn(
        id: ScanStore.newId(),
        role: HubTurnRole.assistant,
        content: hubQuizIntroText(quiz.questions.length, bn: bn),
        apiText: quiz.apiSummary(bn: bn),
        createdAt: DateTime.now(),
        meta: meta,
        quiz: quiz,
      );
    } on FormatException {
      return HubChatTurn(
        id: ScanStore.newId(),
        role: HubTurnRole.assistant,
        content: text.trim(),
        createdAt: DateTime.now(),
        meta: meta,
      );
    }
  }

  /// Local grading: records the tap, reveals right/wrong, refreshes the
  /// `apiText` summary the model will see later. Never calls the model.
  void answerQuizOption(String turnId, int optionIndex) {
    _updateQuiz(turnId, (quiz) => quiz.answer(optionIndex));
  }

  void nextQuizQuestion(String turnId) {
    _updateQuiz(turnId, (quiz) => quiz.next());
  }

  /// "Play again": same questions, answers cleared, options reshuffled.
  void restartQuiz(String turnId) {
    _updateQuiz(turnId, (quiz) => quiz.restart());
  }

  /// "Quiz me again on what I missed": a fresh quiz on the same topic whose
  /// brief names the misses, so the new questions re-test those concepts.
  Future<void> retryMissedQuiz(
    String turnId, {
    Future<bool> Function()? beforeSendGate,
  }) async {
    final idx = _turns.indexWhere((t) => t.id == turnId);
    if (idx < 0) return;
    final quiz = _turns[idx].quiz;
    if (quiz == null || quiz.missed.isEmpty) return;
    await startQuiz(
      userRequestText: hubQuizRetryMissesText(bn: isBanglaResolver()),
      beforeSendGate: beforeSendGate,
      missedQuestions: quiz.missed,
      topicOverride: quiz.topic,
    );
  }

  /// Hands the missed questions to Madam as a normal chat turn so she can
  /// explain them (grounded by the chosen/correct options in the message).
  Future<void> explainQuizMisses(
    String turnId, {
    Future<bool> Function()? beforeSendGate,
  }) async {
    final idx = _turns.indexWhere((t) => t.id == turnId);
    if (idx < 0) return;
    final quiz = _turns[idx].quiz;
    if (quiz == null || quiz.isEmpty) return;
    await sendMessage(
      buildHubQuizMissedFollowUp(quiz, bn: isBanglaResolver()),
      beforeSendGate: beforeSendGate,
      skipIntentRouting: true,
    );
  }

  void _updateQuiz(
    String turnId,
    HubQuizState Function(HubQuizState quiz) updater,
  ) {
    final idx = _turns.indexWhere((t) => t.id == turnId);
    if (idx < 0) return;
    final quiz = _turns[idx].quiz;
    if (quiz == null) return;
    final next = updater(quiz);
    if (identical(next, quiz)) return;
    final updated = _turns[idx].copyWith(
      quiz: next,
      apiText: next.apiSummary(bn: isBanglaResolver()),
    );
    _turns = List<HubChatTurn>.from(_turns)..[idx] = updated;
    // The scorecard is the moment a quiz becomes "played": log it (score and
    // misses included) so Madam knows later what was practised and when.
    if (_memoryEnabled && next.resultsShown && !quiz.resultsShown) {
      final subject =
          next.subject.isNotEmpty ? next.subject : _activeSubject.trim();
      _rememberAuto(
        id: 'auto-quiz-${updated.id}',
        subject: subject,
        content: hubAutoQuizMemoryContent(next, subject: subject),
      );
    }
    _safeNotify();
    unawaited(_commitSession(_activeSessionId, _turns, ''));
  }

  Future<void> regenerateFromAssistantTurn(
    String assistantTurnId, {
    Future<bool> Function()? beforeSendGate,
  }) async {
    if (_sending) return;
    final idx = _turns.indexWhere((t) => t.id == assistantTurnId);
    if (idx <= 0) return;
    final base = _turns.sublist(0, idx);
    final lastUser = base.lastWhere(
      (t) => t.role == HubTurnRole.user,
      orElse: () => base.last,
    );
    await sendMessage(
      lastUser.content,
      regenerateBaseTurns: base,
      beforeSendGate: beforeSendGate,
    );
  }

  Future<void> sendMessage(
    String rawInput, {
    List<HubChatTurn>? regenerateBaseTurns,
    HubDocContextMode? docModeOverride,
    Future<bool> Function()? beforeSendGate,
    bool skipIntentRouting = false,
    bool sourceFullPage = false,
  }) async {
    if (_sending) return;
    final currentAttach = regenerateBaseTurns != null ? null : _attachment;
    final bn = isBanglaResolver();
    final cleanPrompt = (rawInput.trim().isNotEmpty
            ? rawInput.trim()
            : (currentAttach != null
                ? (bn
                    ? 'এই ছবিটি মনোযোগ দিয়ে পড়ে সহজ ভাষায় মূল বিষয়গুলো বুঝিয়ে দাও।'
                    : 'Read this image carefully and explain the key points simply.')
                : (_docPages.isNotEmpty
                    ? (bn
                        ? 'এই ডকুমেন্টের মূল পয়েন্টগুলো সহজ বাংলায় সারসংক্ষেপ করো।'
                        : 'Summarise the key points of this document clearly.')
                    : '')))
        .trim();
    if (cleanPrompt.isEmpty) return;

    // "game খেলি" / "play a quiz" becomes an interactive MCQ card instead of a
    // numbered list the student has to type an answer to. A photo attached to
    // the message is a scan request, never a game.
    if (!skipIntentRouting &&
        currentAttach == null &&
        isHubQuizIntent(cleanPrompt)) {
      await startQuiz(
        userRequestText: cleanPrompt,
        baseTurns: regenerateBaseTurns,
        beforeSendGate: beforeSendGate,
      );
      return;
    }

    final effectiveDocMode = docModeOverride ?? _docMode;
    // The textbook page the chat opened on is the context whenever nothing
    // newer is in play — a photo just attached, or pages picked in the vault.
    final source = _sourcePage;
    final bool useSourcePage =
        currentAttach == null && _docPages.isEmpty && source != null;
    final activeDocPacket =
        currentAttach == null && !useSourcePage && _docPages.isNotEmpty
            ? buildHubDocContextPacket(
                pages: _docPages,
                query: cleanPrompt,
                mode: effectiveDocMode,
                tokenBudget: _docTokenBudget,
              )
            : null;

    if (activeDocPacket != null &&
        activeDocPacket.contextBlock.isEmpty &&
        regenerateBaseTurns == null) {
      showNotice(
        bn
            ? 'ডকুমেন্ট ভল্টে অন্তত ১টি লেখাসহ পাতা বেছে নাও'
            : 'Select at least 1 page with text in Document Vault',
      );
      return;
    }

    if (beforeSendGate != null) {
      final allowed = await beforeSendGate();
      if (!allowed) return;
    }

    // A page photo (a scan, or a PDF page without a text layer) travels with
    // every turn as an attached photo would; a page with text goes as text,
    // narrowed to what the question is about when the page is a long one.
    final Uint8List? visionBytes = currentAttach?.bytes ??
        (useSourcePage && !source.hasText ? source.imageBytes : null);
    final hasVision = visionBytes != null;
    final String? sourceBlock = useSourcePage && source.hasText
        ? buildHubSourcePageContextBlock(
            page: source,
            query: cleanPrompt,
            ecoMode: _ecoMode,
            fullPage: sourceFullPage,
          )
        : null;
    final bool hasDocContext =
        activeDocPacket != null && activeDocPacket.contextBlock.isNotEmpty;
    final bool hasPageContext =
        hasDocContext || (sourceBlock?.isNotEmpty == true);
    final String? routeBadge = hasVision
        ? 'Direct Vision'
        : (activeDocPacket != null && hasDocContext
            ? activeDocPacket.summaryBadge
            : (hasPageContext ? (bn ? 'বইয়ের পাতা' : 'From the page') : null));

    final currentTurnOutgoingText = activeDocPacket != null && hasDocContext
        ? '$cleanPrompt\n\n--- LOCAL DOCUMENT EXCERPTS (${activeDocPacket.summaryBadge}) ---\n'
            'Answer accurately using the document excerpts below. Cite page numbers like (p.3) where helpful.\n\n'
            '${activeDocPacket.contextBlock}'
        : (hasPageContext
            ? '$cleanPrompt\n\n--- TEXTBOOK PAGE (${source!.displayTitle(bn)}) ---\n'
                'The student is reading this textbook page now. Answer from it, in the same simple language as the page, '
                'and point to the relevant line, paragraph or numbered item when that helps.\n\n'
                '$sourceBlock'
            : cleanPrompt);

    if (regenerateBaseTurns == null) {
      _attachment = null;
    }

    final sessionIdForSend = _activeSessionId;
    final List<HubChatTurn> nextTurns;
    if (regenerateBaseTurns != null) {
      nextTurns = List<HubChatTurn>.from(regenerateBaseTurns);
    } else {
      nextTurns = <HubChatTurn>[
        ..._turns,
        HubChatTurn(
          id: ScanStore.newId(),
          role: HubTurnRole.user,
          content: cleanPrompt,
          badge: routeBadge,
          imagePreviewBytes: currentAttach?.bytes,
          createdAt: DateTime.now(),
        ),
      ];
    }

    _turns = nextTurns;
    _sending = true;
    _stoppedManually = false;
    _safeNotify();
    unawaited(_commitSession(sessionIdForSend, nextTurns, cleanPrompt,
        explicitTitle: _sessionTitleOverride));

    final cleanHistory = nextTurns
        .where((t) =>
            t.role == HubTurnRole.user || t.role == HubTurnRole.assistant)
        .toList();
    final windowed = _contextWindowTurns > 0 &&
            cleanHistory.length > _contextWindowTurns * 2
        ? cleanHistory.sublist(cleanHistory.length - _contextWindowTurns * 2)
        : cleanHistory;

    final memSel = selectRelevantHubMemories(
      memories: manualMemories,
      query: cleanPrompt,
      enabled: _memoryEnabled,
      smartFilterEnabled: _smartMemoryFilter || _ecoMode,
    );

    final langCode = languageResolver();
    final studentCtx = studentContextResolver?.call()?.trim() ?? '';
    final subjLine = _activeSubject.isEmpty ? '' : '\nSubject: $_activeSubject';
    final baseSystem = <String>[
      TeacherPrompts.system(langCode),
      // How to ask for a picture; the app draws it. Sits in the cached
      // prefix of the system prompt, so it costs little on later turns.
      hubDiagramProtocolBlock(),
      if (studentCtx.isNotEmpty) studentCtx,
      if (subjLine.isNotEmpty) subjLine.trim(),
    ].join('\n');

    // What was discussed / played and when — always along, newest first,
    // so Madam can pick up yesterday's lesson without the student pinning it.
    final effectiveSystem = buildHubEffectiveSystemPrompt(
      baseSystemPrompt: baseSystem,
      selectedMemories: memSel.selected,
      memoryEnabled: _memoryEnabled,
      recentActivityBlock: buildHubRecentActivityBlock(_memories),
    );

    final histRes = buildHubOptimizedHistoryMessages(
      windowedTurns: windowed,
      currentTurnOutgoingText: currentTurnOutgoingText,
      hasActiveDocPacket: hasPageContext,
      visionImageBytes: hasVision ? visionBytes : null,
      autoTrimEnabled: _autoTrimHistory || _ecoMode,
      ecoMode: _ecoMode,
    );

    final apiMessages = <AiMessage>[
      if (effectiveSystem.isNotEmpty) AiMessage.system(effectiveSystem),
      ...histRes.messages,
    ];
    final localSavedTok = histRes.savedTokens + memSel.savedTokens;

    String? buildSavingsLabel({
      required bool cached,
      required int cacheSavedTokens,
    }) {
      if (cached) {
        return cacheSavedTokens > 0
            ? '⚡ Cached · -$cacheSavedTokens tok'
            : '⚡ Cached (0 tok)';
      }
      if (activeDocPacket != null && activeDocPacket.contextBlock.isNotEmpty) {
        return 'Saved ~${activeDocPacket.savingsPercent}% (${activeDocPacket.mode.labelEn})';
      }
      if (localSavedTok >= 25) {
        final tags = <String>[
          if (_ecoMode) 'Eco',
          if (histRes.savedTokens >= 20) 'Auto-Trim',
          if (memSel.skippedCount > 0)
            'Smart Mem ${memSel.selected.length}/${memSel.totalActive}',
        ];
        return 'Saved -$localSavedTok tok (${tags.join(" + ")})';
      }
      if (_ecoMode) return '⚡ Eco Concise';
      return null;
    }

    final assistantId = ScanStore.newId();
    final now = DateTime.now();

    if (_streamEnabled) {
      final placeholder = HubChatTurn(
        id: assistantId,
        role: HubTurnRole.assistant,
        content: '',
        createdAt: now,
        meta: const HubTurnMeta(streaming: true),
      );
      _turns = <HubChatTurn>[...nextTurns, placeholder];
      _safeNotify();

      final completer = Completer<void>();
      var streamedText = '';
      var liveMeta = const HubTurnMeta(streaming: true);
      final startedAt = DateTime.now();
      int? ttftMs;

      _activeStreamSub = ai
          .streamStudioMessages(
        messages: apiMessages,
        hasVisionImage: hasVision,
        action: hasVision ? 'scan' : 'doubt',
        studySessionId: sessionIdForSend,
        ecoMode: _ecoMode,
        autoTrimHistory: _autoTrimHistory,
        modelTier: _modelTier,
      )
          .listen(
        (event) {
          if (_stoppedManually) return;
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
            _replaceTurn(assistantId, (t) => t.copyWith(meta: liveMeta));
          } else if (event.isDelta) {
            ttftMs ??= DateTime.now().difference(startedAt).inMilliseconds;
            streamedText = event.accumulatedText;
            // The picture block is kept out of sight while it streams in.
            _replaceTurn(
              assistantId,
              (t) => t.copyWith(content: HubDiagram.extract(streamedText).text),
            );
          } else if (event.isDone) {
            final res = event.response;
            final finalText = (res?.text.isNotEmpty == true
                    ? res!.text
                    : (event.accumulatedText.isNotEmpty
                        ? event.accumulatedText
                        : streamedText))
                .trim();
            final isCached = (res?.cached ?? false) || event.cached;
            final isHedged =
                (res?.hedged ?? false) || event.hedged || liveMeta.hedged;
            final cacheSaved = res?.savedTokens ?? 0;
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
              preflightMs:
                  res?.preflightMs ?? event.preflightMs ?? liveMeta.preflightMs,
              promptTokens: res?.usage.promptTokens,
              completionTokens: res?.usage.completionTokens,
              attempts: res?.attempts ?? event.attempts,
              streaming: false,
              cached: isCached,
              hedged: isHedged,
              savedTokens: localSavedTok + cacheSaved,
              savingsLabel: buildSavingsLabel(
                cached: isCached,
                cacheSavedTokens: cacheSaved,
              ),
            );
            final picture = _pictureFor(finalText, cleanPrompt);
            _replaceTurn(
              assistantId,
              (t) => t.copyWith(
                content: picture.text,
                meta: finalMeta,
                apiText: picture.apiText,
                diagram: picture.diagram,
              ),
            );
          }
        },
        onError: (Object error) {
          if (_stoppedManually) {
            if (!completer.isCompleted) completer.complete();
            return;
          }
          final msg = _friendlyError(error);
          _turns = <HubChatTurn>[
            ...nextTurns,
            HubChatTurn(
              id: ScanStore.newId(),
              role: HubTurnRole.error,
              content: msg,
              createdAt: DateTime.now(),
            ),
          ];
          if (!completer.isCompleted) completer.complete();
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );

      await completer.future;
      _activeStreamSub = null;
      if (!_stoppedManually) {
        _sending = false;
        await _commitSession(sessionIdForSend, _turns, cleanPrompt,
            explicitTitle: _sessionTitleOverride);
        _autoRememberLastExchange();
        _safeNotify();
        _notifyTurnSucceeded();
      }
      return;
    }

    try {
      final res = await ai.completeStudioMessages(
        messages: apiMessages,
        action: hasVision ? 'scan' : 'doubt',
        ecoMode: _ecoMode,
        modelTier: _modelTier,
      );
      final picture = _pictureFor(res.text, cleanPrompt);
      final finalTurn = HubChatTurn(
        id: assistantId,
        role: HubTurnRole.assistant,
        content: picture.text,
        apiText: picture.apiText,
        createdAt: DateTime.now(),
        diagram: picture.diagram,
        meta: HubTurnMeta(
          provider: res.provider,
          model: res.model,
          latencyMs: res.latencyMs,
          promptTokens: res.usage.promptTokens,
          completionTokens: res.usage.completionTokens,
          attempts: res.attempts,
          cached: res.cached,
          hedged: res.hedged,
          savedTokens: localSavedTok + res.savedTokens,
          savingsLabel: buildSavingsLabel(
            cached: res.cached,
            cacheSavedTokens: res.savedTokens,
          ),
        ),
      );
      _turns = <HubChatTurn>[...nextTurns, finalTurn];
      await _commitSession(sessionIdForSend, _turns, cleanPrompt,
          explicitTitle: _sessionTitleOverride);
      _autoRememberLastExchange();
      _notifyTurnSucceeded();
    } catch (e) {
      _turns = <HubChatTurn>[
        ...nextTurns,
        HubChatTurn(
          id: ScanStore.newId(),
          role: HubTurnRole.error,
          content: _friendlyError(e),
          createdAt: DateTime.now(),
        ),
      ];
    } finally {
      _sending = false;
      _safeNotify();
    }
  }

  /// Tells the screen a question was answered — only on a real answer, never
  /// on an error or a stopped stream, so a page is never marked studied by a
  /// failure.
  void _notifyTurnSucceeded() {
    final hook = onTurnSucceeded;
    if (hook == null || _turns.isEmpty) return;
    final answer = _turns.last;
    if (answer.role != HubTurnRole.assistant) return;
    HubChatTurn? asked;
    for (final t in _turns.reversed) {
      if (t.role == HubTurnRole.user) {
        asked = t;
        break;
      }
    }
    if (asked == null) return;
    hook(asked, answer);
  }

  /// The reply without its picture block, the picture itself (Madam's own
  /// drawing, else a ready-made one that matches the student's question), and
  /// what the model is told back about it on later turns.
  ({String text, HubDiagram? diagram, String? apiText}) _pictureFor(
    String raw,
    String studentQuestion,
  ) {
    final extracted = HubDiagram.extract(raw);
    var diagram = extracted.diagram;
    HubDiagram libraryPicture(HubDiagramLibraryEntry entry) => HubDiagram(
          kind: HubDiagramKind.library,
          title: isBanglaResolver() ? entry.titleBn : entry.titleEn,
          libraryId: entry.id,
        );
    // The student asked for a picture of a topic that has a ready-made
    // drawing and Madam laid out boxes instead: the drawing is the picture
    // asked for. Her own flow for an ordinary question stays hers.
    final named = HubDiagramLibrary.match(studentQuestion);
    if (diagram != null &&
        named != null &&
        diagram.isShape &&
        _asksForPicture(studentQuestion)) {
      diagram = libraryPicture(named);
    }
    if (diagram == null) {
      // Madam added no picture: one that fits the question — else one that
      // fits what she wrote — goes under the answer anyway.
      final entry = named ?? HubDiagramLibrary.matchAnswer(extracted.text);
      if (entry != null) {
        diagram = libraryPicture(entry);
      }
    }
    if (diagram == null) {
      return (text: extracted.text, diagram: null, apiText: null);
    }
    return (
      text: extracted.text,
      diagram: diagram,
      apiText: '${extracted.text}\n\n[A picture was shown to the student: '
          '${diagram.apiSummary()}. Do not describe it again unless asked.]',
    );
  }

  static final RegExp _pictureWordsRe = RegExp(
      r'ছবি|চিত্র|আঁক|\bdiagrams?\b|\bdraw(?:ing|n)?\b|\bpictures?\b',
      caseSensitive: false);

  /// "show me a diagram" / "ছবি দাও" — the student wants a picture as such.
  static bool _asksForPicture(String question) =>
      _pictureWordsRe.hasMatch(question);

  String _friendlyError(Object error) {
    final bn = isBanglaResolver();
    if (error is AiTeacherException) {
      if (error.message == 'premium_required') {
        return bn
            ? 'আজকের ফ্রি সীমা শেষ। প্রিমিয়াম নিলে আনলিমিটেড চ্যাট করতে পারবে।'
            : 'Free daily limit reached. Upgrade to Pro for unlimited study chat.';
      }
    }
    return bn
        ? 'এখন উত্তর আনা যায়নি। ইন্টারনেট সংযোগ দেখে আবার চেষ্টা করো।'
        : 'Could not reach Deepa right now. Check your connection and retry.';
  }

  void _replaceTurn(
    String turnId,
    HubChatTurn Function(HubChatTurn prev) updater,
  ) {
    final idx = _turns.indexWhere((t) => t.id == turnId);
    if (idx < 0) return;
    final next = List<HubChatTurn>.from(_turns);
    next[idx] = updater(next[idx]);
    _turns = next;
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _noticeTimer?.cancel();
    unawaited(_activeStreamSub?.cancel() ?? Future<void>.value());
    super.dispose();
  }
}
