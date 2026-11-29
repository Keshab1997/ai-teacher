import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';

import '../models/scan_record.dart';
import '../models/page_understanding.dart';
import '../models/teacher_answer.dart';
import '../services/entitlement_service.dart';
import '../services/teacher_services.dart';
import '../services/scan_store.dart';
import '../theme/app_theme.dart';
import '../widgets/premium_gate.dart';

/// Chat about a scanned textbook page, with the original scan kept in context.
class ExplainScreen extends StatefulWidget {
  const ExplainScreen({
    super.key,
    required this.subject,
    this.imageBytes,
    this.pageText,
    this.pageNumber,
    this.title,
  }) : assert(imageBytes != null || pageText != null,
            'ExplainScreen needs either an image or page text');

  final String subject;
  final Uint8List? imageBytes;
  final String? pageText;
  final int? pageNumber;
  final String? title;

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
  late String _activeSubject = widget.subject;
  PageUnderstanding? _understanding;
  bool _identifying = false;
  bool _needsSubject = false;
  String? _inspectionError;

  TeacherServices get _services => TeacherScope.of(context);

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
          studentContext: services.studentProfile.profile?.aiContext);
      if (!mounted) return;
      if (owner != services.supabase?.userId) {
        throw StateError('Account changed');
      }
      _conversationOwner = owner;
      setState(() {
        _understanding = result;
        _activeSubject = result.subject;
        _needsSubject = result.needsChoice;
      });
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
      'Bengali'
    };
    final chosen = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: Text(bn ? 'বিষয় বেছে নাও' : 'Choose the subject'),
              content: SingleChildScrollView(
                  child:
                      Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
                TextField(
                    controller: input,
                    maxLength: 80,
                    decoration:
                        InputDecoration(labelText: bn ? 'বিষয়' : 'Subject')),
                Wrap(
                    spacing: 6,
                    children: choices
                        .map((s) => ActionChip(
                            label: Text(s), onPressed: () => input.text = s))
                        .toList()),
              ])),
              actions: <Widget>[
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: Text(bn ? 'বাতিল' : 'Cancel')),
                FilledButton(
                    onPressed: () {
                      if (input.text.trim().isNotEmpty) {
                        Navigator.pop(dialogContext, input.text.trim());
                      }
                    },
                    child: Text(bn ? 'চালিয়ে যাও' : 'Continue')),
              ],
            ));
    Future<void>.delayed(const Duration(milliseconds: 400), input.dispose);
    if (!mounted || chosen == null) return;
    setState(() {
      _activeSubject = chosen;
      _needsSubject = false;
      _inspectionError = null;
      _recordSubject = chosen;
      _saved = false;
    });
    if (_chat == null) await _initializeChat();
  }

  Future<void> _initializeChat() async {
    // EntitlementService is the app's source of truth for scans, doubts, and
    // premium access. Keep the kit's internal counter effectively non-binding
    // and hidden so students are never charged by two independent quota systems.
    final AiQuotaController quota =
        await AiQuotaController.create(dailyFreeLimit: 1000000);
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
          return await _services.ai.chatAboutPage(
            prompt: prompt,
            history: history,
            subject: _activeSubject,
            language: _services.languageCode,
            studentContext: _services.studentProfile.profile?.aiContext,
            pageText: widget.pageText,
            imageBytes: widget.imageBytes,
          );
        } on AiTeacherException catch (error) {
          final strings = _services.strings;
          throw StateError(error.message == 'premium_required'
              ? strings.quotaExceeded
              : strings.aiUnavailable);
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
    final String openingPrompt =
        _services.isBangla ? 'এই পাতাটা বুঝিয়ে দাও।' : 'Explain this page.';
    await controller.sendMessage(openingPrompt);
  }

  Future<void> _send(String rawText) async {
    final String text = rawText.trim();
    final AiChatController? chat = _chat;
    if (text.isEmpty || chat == null || chat.isGenerating) return;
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
    setState(() => _saved = false);
    await chat.sendMessage(text);
  }

  Future<void> _sendFromInput([String? spoken]) async {
    final String question = (spoken ?? _inputController.text).trim();
    if (question.isEmpty) return;
    _inputController.clear();
    await _send(question);
  }

  Future<void> _listen() async {
    final TeacherServices services = _services;
    final String? heard =
        await services.voice.listenOnce(bangla: services.isBangla);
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
        .where((m) =>
            !m.isError &&
            (m.role == AiMessageRole.user || m.role == AiMessageRole.assistant))
        .toList();
    final answer = messages
        .where((m) => m.role == AiMessageRole.assistant)
        .map((m) => m.text)
        .join('\n\n');
    if (answer.isEmpty) return;
    setState(() => _saving = true);
    if (_recordTitle == null) {
      final title = TextEditingController(
          text: widget.title ?? services.strings.explanation);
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
                                  : 'Book / lesson title')),
                      TextField(
                          controller: subject,
                          maxLength: 80,
                          decoration: InputDecoration(
                              labelText:
                                  services.isBangla ? 'বিষয়' : 'Subject')),
                      Wrap(
                          spacing: 6,
                          children:
                              (services.studentProfile.profile?.subjects ??
                                      <String>[])
                                  .map((s) => ActionChip(
                                      label: Text(s),
                                      onPressed: () => subject.text = s))
                                  .toList()),
                      const SizedBox(height: 10),
                      Text(
                          services.isBangla
                              ? 'ব্যাখ্যা ও প্রশ্নোত্তর সেভ হবে। মূল PDF বা ছবির ফাইল সেভ হবে না।'
                              : 'Saves the explanation and conversation, not the original PDF or photo file.',
                          style: const TextStyle(fontSize: 12)),
                    ])),
                actions: <Widget>[
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: Text(services.isBangla ? 'বাতিল' : 'Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: Text(services.isBangla ? 'সেভ করো' : 'Save')),
                ],
              ));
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
      await services.scans.add(ScanRecord(
        id: _recordId,
        title: _recordTitle!,
        subject: _recordSubject!,
        source: widget.pageNumber != null || widget.pageText != null
            ? 'pdf'
            : 'scan',
        extractedText: widget.pageText ?? '',
        explanation: answer,
        createdAtIso: DateTime.now().toUtc().toIso8601String(),
        pageNumber: widget.pageNumber,
        messages: messages
            .map((m) => <String, String>{
                  'role': m.role == AiMessageRole.user ? 'user' : 'assistant',
                  'text': m.text,
                })
            .toList(),
      ));
      if (!mounted) return;
      setState(() => _saved =
          chat.messages.length == messages.length && !chat.isGenerating);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(services.scans.isCloud
              ? (services.isBangla
                  ? 'তোমার account-এ পাঠ ও প্রশ্নোত্তর সেভ হয়েছে।'
                  : 'Lesson and conversation saved to your account.')
              : (services.isBangla
                  ? 'শুধু এই ডিভাইসে সেভ হয়েছে; cloud সংযোগ নেই।'
                  : 'Saved on this device only; cloud is not configured.'))));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(services.isBangla
                ? 'সেভ হয়নি। সংযোগ ও account দেখে আবার Save চাপো।'
                : 'Not saved. Check your connection and account, then tap Save again.')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    return Scaffold(
      appBar: AppBar(
        title: Text(services.strings.explanation),
        actions: <Widget>[
          ListenableBuilder(
            listenable: chat ?? Listenable.merge(<Listenable>[]),
            builder: (BuildContext context, Widget? child) {
              final bool hasAnswer = chat?.messages.any(
                    (AiChatMessage message) =>
                        message.role == AiMessageRole.assistant &&
                        !message.isError,
                  ) ??
                  false;
              return TextButton.icon(
                label: Text(_saving
                    ? (services.isBangla ? 'সেভ হচ্ছে…' : 'Saving…')
                    : _saved
                        ? (services.isBangla ? 'সেভ হয়েছে' : 'Saved')
                        : (services.isBangla ? 'পাঠ সেভ করো' : 'Save lesson')),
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
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Material(
                color: Theme.of(context)
                    .colorScheme
                    .primaryContainer
                    .withValues(alpha: 0.5),
                child: ListTile(
                  dense: true,
                  leading: Icon(_needsSubject
                      ? Icons.help_outline
                      : Icons.auto_awesome_rounded),
                  title: Text(
                      _identifying
                          ? (services.isBangla
                              ? 'পাতা পড়ে বিষয় চিনছি…'
                              : 'Reading the page to identify the subject…')
                          : _needsSubject
                              ? (services.isBangla
                                  ? 'বিষয় নিশ্চিত করো'
                                  : 'Please confirm the subject')
                              : '${services.isBangla ? 'বিষয়' : 'Subject'}: $_activeSubject',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 12)),
                  subtitle: _inspectionError != null
                      ? Text(_inspectionError!,
                          style: const TextStyle(fontSize: 11))
                      : _understanding?.topic.isNotEmpty == true
                          ? Text(_understanding!.topic,
                              style: const TextStyle(fontSize: 11))
                          : null,
                  trailing: TextButton(
                      onPressed: _identifying || (_chat?.isGenerating ?? false)
                          ? null
                          : () => unawaited(_chooseSubject()),
                      child: Text(services.isBangla ? 'বদলাও' : 'Change')),
                )),
            if (widget.imageBytes != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: _PagePreview(bytes: widget.imageBytes!),
              ),
            if (widget.imageBytes == null && widget.pageText != null)
              _PageTextPreview(
                text: widget.pageText!,
                pageNumber: widget.pageNumber,
              ),
            Expanded(
              child: chat == null
                  ? Center(
                      child: _needsSubject
                          ? FilledButton.icon(
                              onPressed: () => unawaited(_chooseSubject()),
                              icon: const Icon(Icons.school_rounded),
                              label: Text(services.isBangla
                                  ? 'বিষয় বেছে নাও'
                                  : 'Choose the subject'))
                          : const CircularProgressIndicator())
                  : ListenableBuilder(
                      listenable: chat,
                      builder: (BuildContext context, Widget? child) {
                        final List<AiChatMessage> chatMessages = chat.messages;
                        return Column(
                          children: <Widget>[
                            Expanded(
                              child: chatMessages.isEmpty && !chat.isGenerating
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: <Widget>[
                                            const Icon(
                                              Icons.auto_awesome_rounded,
                                              color: AppColors.indigo,
                                              size: 38,
                                            ),
                                            const SizedBox(height: 10),
                                            Text(
                                              chatStrings.emptyStateTitle,
                                              textAlign: TextAlign.center,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium,
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              chatStrings.emptyStateSubtitle,
                                              textAlign: TextAlign.center,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  : ListView.builder(
                                      padding: const EdgeInsets.fromLTRB(
                                          16, 12, 16, 12),
                                      itemCount: chatMessages.length +
                                          (chat.isGenerating ? 1 : 0),
                                      itemBuilder:
                                          (BuildContext context, int index) {
                                        if (index >= chatMessages.length) {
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
                                        return AiChatBubble(
                                          message: chatMessages[index],
                                          strings: chatStrings,
                                          onSpeak: (String text) => unawaited(
                                              services.voice.speak(text)),
                                          onRetry: chatMessages[index].isError
                                              ? () => unawaited(_retry())
                                              : null,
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
    );
  }

  Widget _composer(
    AiChatController chat,
    AiChatStrings strings,
    TeacherServices services,
  ) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        8 + MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
        ),
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: services.strings.askDoubt,
            onPressed: chat.isGenerating ? null : () => unawaited(_listen()),
            icon: const Icon(Icons.mic_rounded, color: AppColors.indigo),
          ),
          Expanded(
            child: TextField(
              controller: _inputController,
              textInputAction: TextInputAction.send,
              onSubmitted: (String value) => unawaited(_sendFromInput(value)),
              decoration: InputDecoration(
                hintText: strings.inputHint,
                filled: true,
                fillColor: AppColors.cream,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: strings.sendTooltip,
            onPressed:
                chat.isGenerating ? null : () => unawaited(_sendFromInput()),
            icon: const Icon(Icons.send_rounded),
          ),
        ],
      ),
    );
  }
}

class _PagePreview extends StatelessWidget {
  const _PagePreview({required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 188),
        child: Image.memory(bytes, fit: BoxFit.contain),
      ),
    );
  }
}

class _PageTextPreview extends StatelessWidget {
  const _PageTextPreview({required this.text, this.pageNumber});

  final String text;
  final int? pageNumber;

  @override
  Widget build(BuildContext context) {
    final TeacherServices services = TeacherScope.of(context);
    return Container(
      constraints: const BoxConstraints(maxHeight: 160),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (pageNumber != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${services.strings.pageOf} $pageNumber',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.indigo,
                    fontSize: 12.5,
                  ),
                ),
              ),
            Text(
              text.trim().isEmpty ? services.strings.noTextOnPage : text.trim(),
              style: TextStyle(
                height: 1.45,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
