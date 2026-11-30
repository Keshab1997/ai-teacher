import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

import '../models/ai_language.dart';
import '../models/scan_record.dart';
import '../models/study_memory.dart';
import 'study_memory_screen.dart';
import '../models/page_understanding.dart';
import '../models/teacher_answer.dart';
import '../services/entitlement_service.dart';
import '../services/teacher_services.dart';
import '../services/scan_store.dart';
import '../theme/app_theme.dart';
import '../utils/chat_ux_helpers.dart';
import '../widgets/premium_gate.dart';
import '../widgets/lesson_message_bubble.dart';
import '../widgets/source_page_peek_sheet.dart';
import '../widgets/study_surfaces.dart';
import 'lesson_reading_screen.dart';
import 'homework_screen.dart';

/// Chat about a scanned textbook page, with the original scan kept in context.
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
  AiChatController? _chat;
  AiQuotaController? _packageQuota;
  SmartVoiceController? _voiceRef;
  String? _speakingTargetId;
  bool _showJumpToBottom = false;
  int _lastObservedMessageCount = 0;
  bool _saved = false;
  bool _saving = false;
  final String _recordId = ScanStore.newId();
  String? _conversationOwner;
  String? _recordTitle;
  String? _recordSubject;
  String? _homeworkId;
  late String _activeSubject = widget.subject;
  PageUnderstanding? _understanding;
  String? _extractedPageText;
  bool _firstTurnIncludedUsed = false;
  bool _identifying = false;
  bool _needsSubject = false;
  bool _subjectExpanded = false;
  bool _includePriorContext = false;
  String? _inspectionError;

  TeacherServices get _services => TeacherScope.of(context);

  String? get _effectivePageText {
    final extracted = _extractedPageText?.trim() ?? '';
    if (extracted.isNotEmpty) return extracted;
    final initial = widget.pageText?.trim() ?? '';
    if (initial.isNotEmpty) return initial;
    return null;
  }

  @override
  void initState() {
    super.initState();
    _chatScrollController.addListener(_handleChatScroll);
    unawaited(_preparePage());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _voiceRef = TeacherScope.of(context).voice;
  }

  @override
  void dispose() {
    if (_voiceRef?.isSpeaking == true) {
      unawaited(_voiceRef!.stop());
    }
    _chatScrollController
      ..removeListener(_handleChatScroll)
      ..dispose();
    _inputController.dispose();
    _chat?.dispose();
    _packageQuota?.dispose();
    super.dispose();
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
    final String? asked = await showSourcePagePeekSheet(
      context: context,
      isBangla: services.isBangla,
      subject: _activeSubject,
      title: widget.title ?? _understanding?.topic,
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

  Future<void> _preparePage() async {
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    setState(() {
      _identifying = true;
      _inspectionError = null;
    });
    try {
      final services = _services;
      if (!services.remoteConfig.aiEnabled) throw StateError('AI paused');
      if (services.studentProfile.configured &&
          services.studentProfile.profile == null) {
        await services.studentProfile.refresh();
      }
      final owner = services.supabase?.userId;
      final result = await services.ai.inspectPage(
        imageBytes: widget.imageBytes,
        pageText: widget.pageText,
        language: services.languageCode,
        studySessionId: _recordId,
        studentContext: services.studentProfile.profile?.aiContext,
      );
      if (!mounted) return;
      if (owner != services.supabase?.userId) {
        throw StateError('Account changed');
      }
      _conversationOwner = owner;
      setState(() {
        _understanding = result;
        if (result.extractedText.trim().isNotEmpty) {
          _extractedPageText = result.extractedText.trim();
        }
        _activeSubject = result.subject;
        _needsSubject = result.needsChoice;
      });
      if (!_needsSubject) {
        await _autoMarkSourceStudied(services, owner);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _needsSubject = true;
          _inspectionError = _services.isBangla
              ? 'পাতাটি নিশ্চিতভাবে চেনা যায়নি। পরিষ্কার ছবি দাও বা বিষয় বেছে নাও।'
              : 'Could not identify the page reliably. Use a clearer image or choose the subject.';
        });
      }
    } finally {
      if (mounted) setState(() => _identifying = false);
    }
    if (mounted && !_needsSubject) await _initializeChat();
  }

  Future<void> _chooseSubject() async {
    final bn = _services.isBangla;
    final input = TextEditingController(text: _activeSubject);
    final choices = <String>{
      ...?_services.studentProfile.profile?.subjects,
      'Mathematics',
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
      _needsSubject = false;
      _inspectionError = null;
      _recordSubject = chosen;
      _saved = false;
    });
    await _autoMarkSourceStudied(
      _services,
      _conversationOwner ?? _services.supabase?.userId,
    );
    if (_chat == null) await _initializeChat();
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
    try {
      if (widget.shelfBookId != null && widget.pageNumber != null) {
        await services.shelf.markBookPageStudied(
          widget.shelfBookId!,
          widget.pageNumber!,
          studied: true,
          subject: _activeSubject,
          topic: _understanding?.topic,
        );
      }
      if (widget.shelfScanImageId != null) {
        await services.shelf.markScanImageStudied(
          widget.shelfScanImageId!,
          studied: true,
          subject: _activeSubject,
          topic: _understanding?.topic,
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
        topic: _understanding?.topic,
      );
    } else if (widget.shelfScanImageId != null) {
      final current =
          services.shelf.findScanImage(widget.shelfScanImageId)?.studied ??
              false;
      await services.shelf.markScanImageStudied(
        widget.shelfScanImageId!,
        studied: !current,
        subject: _activeSubject,
        topic: _understanding?.topic,
        linkedRecordId: _recordId,
      );
    }
  }

  Future<void> _initializeChat() async {
    // EntitlementService is the app's source of truth for scans, doubts, and
    // premium access. Keep the kit's internal counter effectively non-binding
    // and hidden so students are never charged by two independent quota systems.
    final AiQuotaController quota = await AiQuotaController.create(
      dailyFreeLimit: 1000000,
    );
    final AiChatController controller = AiChatController(
      backend: CallbackAiBackend((
        String prompt,
        List<AiChatMessage> history,
        String _,
      ) async {
        try {
          if (!_services.remoteConfig.aiEnabled) throw StateError('AI paused');
          if (_services.studentProfile.configured &&
              _services.studentProfile.profile == null) {
            await _services.studentProfile.refresh();
          }
          _conversationOwner ??= _services.supabase?.userId;
          if (_conversationOwner != null &&
              _conversationOwner != _services.supabase?.userId) {
            throw StateError('Account changed. Please open a new lesson.');
          }
          final services = _services;
          final owner = services.supabase?.userId;
          final baseContext =
              services.studentProfile.profile?.aiContext.trim() ?? '';
          final continuity =
              _includePriorContext ? _buildContinuityContext(services) : '';
          final combinedContext = <String>[
            if (baseContext.isNotEmpty) baseContext,
            if (continuity.isNotEmpty) continuity,
          ].join('\n\n');
          final effectiveText = _effectivePageText;
          final bool hasExtractedText =
              effectiveText != null && effectiveText.isNotEmpty;
          final answer = await services.ai.chatAboutPage(
            prompt: prompt,
            history: history,
            studySessionId: _recordId,
            subject: _activeSubject,
            language: _services.languageCode,
            studentContext: combinedContext.isEmpty ? null : combinedContext,
            pageText: effectiveText,
            imageBytes: hasExtractedText ? null : widget.imageBytes,
          );
          if (owner == services.supabase?.userId) {
            if (answer.trim().isNotEmpty) {
              await _autoMarkSourceStudied(services, owner);
            }
            unawaited(
              services.memory.capture(
                StudyMemory(
                  id: ScanStore.newId(),
                  subject: _activeSubject,
                  title:
                      widget.title ?? _understanding?.topic ?? _activeSubject,
                  kind: 'lesson_chat',
                  createdAtIso: DateTime.now().toUtc().toIso8601String(),
                  content:
                      'Topic: ${_understanding?.topic ?? _activeSubject}\n${effectiveText == null || history.isNotEmpty ? '' : 'Source lesson: $effectiveText\n'}Student: $prompt\nDeepa (AI answer): $answer',
                ),
              ),
            );
          }
          return answer;
        } on AiTeacherException catch (error) {
          final strings = _services.strings;
          throw StateError(
            error.message == 'premium_required'
                ? strings.quotaExceeded
                : strings.aiUnavailable,
          );
        }
      }),
      quota: quota,
      systemPrompt: _activeSubject,
      modelId: 'ai-teacher-hub',
    );
    if (!mounted) {
      controller.dispose();
      quota.dispose();
      return;
    }
    setState(() {
      _packageQuota = quota;
      _chat = controller;
    });
  }

  Future<void> _send(String rawText) async {
    final String text = rawText.trim();
    final AiChatController? chat = _chat;
    if (text.isEmpty || chat == null || chat.isGenerating) return;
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
    setState(() => _saved = false);
    await chat.sendMessage(text);
    if (usingIncludedFirstTurn &&
        !chat.messages.any(
          (m) => m.role == AiMessageRole.assistant && !m.isError,
        )) {
      _firstTurnIncludedUsed = false;
    }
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
    final AiChatController? chat = _chat;
    if (chat == null || chat.isGenerating) return;
    if (!_services.remoteConfig.aiEnabled) {
      await showAiPausedSheet(context);
      return;
    }
    final bool allowed = await _services.entitlement.consume(
      MeteredFeature.doubt,
    );
    if (!mounted) return;
    if (!allowed) {
      await showUpgradeSheet(context);
      return;
    }
    await chat.retryLast();
  }

  Future<void> _save() async {
    final chat = _chat;
    if (chat == null || chat.isGenerating || _saving) return;
    final services = _services;
    final messages = chat.messages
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
      final title = TextEditingController(
        text: widget.title ?? services.strings.explanation,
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
      // Keep the controllers alive until the dialog's exit transition ends.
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
        () => _saved =
            chat.messages.length == messages.length && !chat.isGenerating,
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
    final chat = _chat;
    if (chat == null || chat.isGenerating) return;
    final effectiveText = _effectivePageText;
    final contextText = [
      if (effectiveText != null && effectiveText.isNotEmpty) effectiveText,
      for (final message in chat.messages)
        if (message.role == AiMessageRole.assistant && !message.isError)
          message.text,
    ].join('\n\n');
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => HomeworkScreen(
          existingId: _homeworkId,
          subject: _activeSubject,
          topic: _understanding?.topic ?? '',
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
    final chat = _chat;
    if (chat == null || chat.isGenerating) return;
    final List<Map<String, String>> messages = chat.messages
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
    if (!messages.any((m) => m['role'] == 'assistant')) {
      final services = _services;
      final effectiveText = _effectivePageText;
      final greeting = AiLanguages.contextReadyGreeting(
        languageCode: services.languageCode,
        subject: _activeSubject,
        topic: _understanding?.topic ?? '',
      );
      messages.add(<String, String>{
        'role': 'assistant',
        'text': effectiveText != null && effectiveText.isNotEmpty
            ? '$greeting\n\n---\n\n$effectiveText'
            : greeting,
      });
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LessonReadingScreen(
          messages: messages,
          subject: _activeSubject,
          topic: _understanding?.topic ?? '',
          owner: _services.supabase?.userId,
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
    final AiChatController? chat = _chat;
    final AiChatStrings chatStrings = _chatStrings(services.isBangla);
    final LegalStrings legalStrings =
        services.isBangla ? const LegalStrings.bn() : const LegalStrings();
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            const _TeacherAvatar(size: 36),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
          ListenableBuilder(
            listenable: chat ?? Listenable.merge(<Listenable>[]),
            builder: (context, _) => IconButton(
              key: const ValueKey('chat-reading-preview'),
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              tooltip: services.isBangla ? 'পড়ার প্রিভিউ' : 'Reading preview',
              onPressed:
                  chat != null && !chat.isGenerating ? _openReading : null,
              icon: const Icon(Icons.auto_stories_outlined, size: 20),
            ),
          ),
          ListenableBuilder(
            listenable: chat ?? Listenable.merge(<Listenable>[]),
            builder: (BuildContext context, Widget? child) {
              final bool hasAnswer = chat?.messages.any(
                    (AiChatMessage message) =>
                        message.role == AiMessageRole.assistant &&
                        !message.isError,
                  ) ??
                  false;
              return Padding(
                padding: const EdgeInsets.only(right: 4),
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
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
                            : (services.isBangla
                                ? 'পাঠ সেভ করো'
                                : 'Save lesson'),
                  ),
                  onPressed: hasAnswer &&
                          !_saving &&
                          !_saved &&
                          !(chat?.isGenerating ?? false)
                      ? () => unawaited(_save())
                      : null,
                  icon: Icon(
                    _saved
                        ? Icons.bookmark_added_rounded
                        : Icons.bookmark_add_outlined,
                    size: 18,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: StudyPageBackground(
        child: SafeArea(
          child: Column(
            children: <Widget>[
              ListenableBuilder(
                listenable: chat ?? Listenable.merge(<Listenable>[]),
                builder: (BuildContext context, Widget? _) {
                  final bool hasConversation = chat != null;
                  final bool compact = hasConversation &&
                      !_identifying &&
                      !_needsSubject &&
                      _inspectionError == null &&
                      !_subjectExpanded;
                  return AnimatedSize(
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
                            compact ? 4 : 6,
                          ),
                          child: _lessonHeader(
                            services,
                            compact: compact,
                            canCollapse: hasConversation &&
                                !_identifying &&
                                !_needsSubject &&
                                _inspectionError == null,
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
                  );
                },
              ),
              Expanded(
                child: chat == null
                    ? Center(
                        child: _needsSubject
                            ? FilledButton.icon(
                                onPressed: () => unawaited(_chooseSubject()),
                                icon: const Icon(Icons.school_rounded),
                                label: Text(
                                  services.isBangla
                                      ? 'বিষয় বেছে নাও'
                                      : 'Choose the subject',
                                ),
                              )
                            : const CircularProgressIndicator(),
                      )
                    : ListenableBuilder(
                        listenable: chat,
                        builder: (BuildContext context, Widget? child) {
                          final List<AiChatMessage> chatMessages =
                              chat.messages;
                          final Widget disclaimer = Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: DomainDisclaimerBanner(
                              domain: LegalDomain.aiGenerated,
                              strings: legalStrings,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              customText: services.isBangla
                                  ? 'AI-এর ব্যাখ্যায় ভুল থাকতে পারে। গুরুত্বপূর্ণ তথ্য পাঠ্যবই বা শিক্ষকের সাথে যাচাই করে নাও।'
                                  : 'AI explanations can make mistakes. Verify important facts against your textbook or teacher.',
                            ),
                          );
                          final bool showWelcomeCard =
                              chatMessages.isEmpty && !chat.isGenerating;
                          if (chatMessages.length !=
                              _lastObservedMessageCount) {
                            final nextCount = chatMessages.length;
                            _lastObservedMessageCount = nextCount;
                            // Keep Turn 1 anchored at the top of Deepa Madam's
                            // first reply; smoothly reveal Turn 2+ follow-ups.
                            if (nextCount > 2) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) _scrollToBottom();
                              });
                            }
                          }
                          int lastAssistantIndex = -1;
                          if (!chat.isGenerating) {
                            for (int i = chatMessages.length - 1; i >= 0; i--) {
                              if (chatMessages[i].role ==
                                      AiMessageRole.assistant &&
                                  !chatMessages[i].isError) {
                                lastAssistantIndex = i;
                                break;
                              }
                            }
                          }
                          return Column(
                            children: <Widget>[
                              Expanded(
                                child: Stack(
                                  children: <Widget>[
                                    ListView.builder(
                                      controller: _chatScrollController,
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        12,
                                        16,
                                        16,
                                      ),
                                      itemCount: (showWelcomeCard ? 2 : 1) +
                                          chatMessages.length +
                                          (chat.isGenerating ? 1 : 0),
                                      itemBuilder:
                                          (BuildContext context, int index) {
                                        if (index == 0) {
                                          return disclaimer;
                                        }
                                        if (showWelcomeCard && index == 1) {
                                          return _contextReadyCard(
                                            services,
                                            chat,
                                          );
                                        }
                                        final int msgIndex =
                                            index - (showWelcomeCard ? 2 : 1);
                                        if (msgIndex >= chatMessages.length) {
                                          return _madamThinkingBubble(
                                            services,
                                            chatStrings.thinkingLabel,
                                          );
                                        }
                                        String? promptText;
                                        for (int i = msgIndex - 1;
                                            i >= 0;
                                            i--) {
                                          if (chatMessages[i].role ==
                                              AiMessageRole.user) {
                                            promptText = chatMessages[i].text;
                                            break;
                                          }
                                        }
                                        final bool isLatestAssistant =
                                            msgIndex == lastAssistantIndex;
                                        return _messageBubble(
                                          chatMessages[msgIndex],
                                          chatStrings,
                                          legalStrings,
                                          services,
                                          promptText,
                                          followUpPrompts: isLatestAssistant
                                              ? ChatUxHelpers
                                                  .contextualFollowUps(
                                                  isBangla: services.isBangla,
                                                  lastAssistantReply:
                                                      chatMessages[msgIndex]
                                                          .text,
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
                                          key: const ValueKey(
                                            'chat-jump-bottom',
                                          ),
                                          style: FilledButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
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
                                            services.isBangla
                                                ? 'নিচে যাও'
                                                : 'Latest',
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              _voiceStatusStrip(services),
                              _composer(chat, chatStrings, services),
                            ],
                          );
                        },
                      ),
              ),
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
    if (compact) {
      final topic = _understanding?.topic.trim() ?? '';
      final activeLang = AiLanguages.byCode(services.languageCode);
      final showBadge = MediaQuery.sizeOf(context).width >= 400;
      return StudySurfaceCard(
        key: const ValueKey('compact-subject-pill'),
        borderRadius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        onTap: () => setState(() => _subjectExpanded = true),
        child: Row(
          children: <Widget>[
            if (showBadge) ...<Widget>[
              Flexible(
                flex: 0,
                child: SubjectAccentBadge(
                  subject: _activeSubject,
                  compact: true,
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                topic.isNotEmpty
                    ? '${bn ? 'বিষয়' : 'Subject'}: $_activeSubject · $topic'
                    : '${bn ? 'বিষয়' : 'Subject'}: $_activeSubject',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              flex: 0,
              child: InkWell(
                key: const ValueKey('chat-language-pill'),
                borderRadius: BorderRadius.circular(999),
                onTap: () => unawaited(_openLanguageQuickSheet()),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 86),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.28),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.translate_rounded,
                          size: 12,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            activeLang.nativeName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 3),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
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
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              _needsSubject
                  ? Icons.help_outline_rounded
                  : Icons.auto_stories_rounded,
              color: AppColors.marigold,
              size: 23,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  bn ? 'আজকের পাঠ' : 'TODAY’S LITTLE DISCOVERY',
                  style: const TextStyle(
                    fontSize: 8,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800,
                    color: AppColors.marigold,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  _identifying
                      ? (bn ? 'পাতা পড়ে বিষয় চিনছি…' : 'Identifying your page…')
                      : _needsSubject
                          ? (bn
                              ? 'বিষয় নিশ্চিত করো'
                              : 'Please confirm the subject')
                          : '${bn ? 'বিষয়' : 'Subject'}: $_activeSubject',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: Colors.white,
                  ),
                ),
                if (!_identifying && !_needsSubject) ...[
                  const SizedBox(height: 7),
                  SubjectAccentBadge(subject: _activeSubject),
                ],
                if (_inspectionError != null ||
                    _understanding?.topic.isNotEmpty == true) ...[
                  const SizedBox(height: 5),
                  Text(
                    _inspectionError ?? _understanding!.topic,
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
                onPressed: _identifying || (_chat?.isGenerating ?? false)
                    ? null
                    : () => unawaited(_chooseSubject()),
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
            VoiceSpeedPreset.slow => '0.75×',
            VoiceSpeedPreset.normal => '1×',
            VoiceSpeedPreset.fast => '1.25×',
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
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Column(
        crossAxisAlignment:
            user ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!user) ...[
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
                    fontSize: 9,
                    letterSpacing: .6,
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (user) ...[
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
        ],
      ),
    );
  }

  Widget _contextReadyCard(
    TeacherServices services,
    AiChatController chat,
  ) {
    final theme = Theme.of(context);
    final bn = services.isBangla;
    final topic = _understanding?.topic.trim() ?? '';
    final greeting = AiLanguages.contextReadyGreeting(
      languageCode: services.languageCode,
      subject: _activeSubject,
      topic: topic,
    );
    final bool showQuickStarters = chat.messages.isEmpty && !chat.isGenerating;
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
                      letterSpacing: 0.4,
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
                          _speakItem(
                            services.voice,
                            '__greeting__',
                            greeting,
                          );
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
                    final shortLabel =
                        q.length > 48 ? '${q.substring(0, 48)}…' : q;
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
    AiChatController chat,
    AiChatStrings strings,
    TeacherServices services,
  ) {
    final theme = Theme.of(context);
    final bn = services.isBangla;
    final suggestions = bn
        ? ['সহজ করে বোঝাও', 'একটা উদাহরণ দাও', 'আমাকে প্রশ্ন করো']
        : ['Explain simply', 'Give an example', 'Quiz me'];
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
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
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
                          onPressed: !chat.isGenerating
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
                          onPressed: !chat.isGenerating ? _openReading : null,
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
                          onPressed: !chat.isGenerating ? _openHomework : null,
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
                            onPressed: chat.isGenerating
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
                    children: [
                      IconButton(
                        tooltip: services.strings.askDoubt,
                        onPressed: chat.isGenerating
                            ? null
                            : () => unawaited(_listen()),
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
                              if (value.text.isNotEmpty && !chat.isGenerating)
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
                                onPressed: chat.isGenerating
                                    ? null
                                    : () => unawaited(_sendFromInput()),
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
          children: [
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
