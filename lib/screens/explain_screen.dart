import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';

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
import '../widgets/premium_gate.dart';
import '../widgets/lesson_message_bubble.dart';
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
  AiChatController? _chat;
  AiQuotaController? _packageQuota;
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
    unawaited(_preparePage());
  }

  @override
  void dispose() {
    _inputController.dispose();
    _chat?.dispose();
    _packageQuota?.dispose();
    super.dispose();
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
                          return Column(
                            children: <Widget>[
                              Expanded(
                                child: ListView.builder(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    12,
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
                                      return Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Text(
                                          chatStrings.thinkingLabel,
                                          style: TextStyle(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                        ),
                                      );
                                    }
                                    String? promptText;
                                    for (int i = msgIndex - 1; i >= 0; i--) {
                                      if (chatMessages[i].role ==
                                          AiMessageRole.user) {
                                        promptText = chatMessages[i].text;
                                        break;
                                      }
                                    }
                                    return _messageBubble(
                                      chatMessages[msgIndex],
                                      chatStrings,
                                      legalStrings,
                                      services,
                                      promptText,
                                    );
                                  },
                                ),
                              ),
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
      return StudySurfaceCard(
        key: const ValueKey('compact-subject-pill'),
        borderRadius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        onTap: () => setState(() => _subjectExpanded = true),
        child: Row(
          children: <Widget>[
            Flexible(
              flex: 0,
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

  Widget _messageBubble(
    AiChatMessage message,
    AiChatStrings strings,
    LegalStrings legalStrings,
    TeacherServices services,
    String? promptText,
  ) {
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
            child: LessonMessageBubble(
              message: message,
              strings: strings,
              legalController: services.legalController,
              legalStrings: legalStrings,
              promptText: promptText,
              onSpeak: (text) => unawaited(services.voice.speak(text)),
              onRetry: message.isError ? () => unawaited(_retry()) : null,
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
                IconButton(
                  key: const ValueKey('madam-greeting-speak'),
                  visualDensity: VisualDensity.compact,
                  tooltip: bn ? 'শোনো' : 'Listen',
                  onPressed: () => unawaited(services.voice.speak(greeting)),
                  icon: Icon(
                    Icons.volume_up_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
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
                      IconButton.filled(
                        tooltip: strings.sendTooltip,
                        onPressed: chat.isGenerating
                            ? null
                            : () => unawaited(_sendFromInput()),
                        icon: const Icon(Icons.arrow_upward_rounded),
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
