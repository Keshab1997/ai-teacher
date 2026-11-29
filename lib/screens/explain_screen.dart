import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';

import '../models/scan_record.dart';
import '../models/teacher_answer.dart';
import '../services/entitlement_service.dart';
import '../services/teacher_services.dart';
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

  TeacherServices get _services => TeacherScope.of(context);

  @override
  void initState() {
    super.initState();
    unawaited(_initializeChat());
  }

  @override
  void dispose() {
    _inputController.dispose();
    _chat?.dispose();
    _packageQuota?.dispose();
    super.dispose();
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
          if (_services.studentProfile.configured &&
              _services.studentProfile.profile == null) {
            await _services.studentProfile.refresh();
          }
          return await _services.ai.chatAboutPage(
            prompt: prompt,
            history: history,
            subject: widget.subject,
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
      systemPrompt: widget.subject,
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
    final AiChatController? chat = _chat;
    if (chat == null) return;
    final String answer = chat.messages
        .where((AiChatMessage message) =>
            message.role == AiMessageRole.assistant && !message.isError)
        .map((AiChatMessage message) => message.text)
        .join('\n\n');
    if (answer.isEmpty) return;
    await _services.scans.add(
      ScanRecord(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: widget.title ??
            (widget.pageNumber != null
                ? '${_services.strings.pageOf} ${widget.pageNumber}'
                : _services.strings.explanation),
        subject: widget.subject,
        source: widget.pageText != null ? 'pdf' : 'scan',
        extractedText: widget.pageText ?? '',
        explanation: answer,
        createdAtIso: DateTime.now().toIso8601String(),
        pageNumber: widget.pageNumber,
      ),
    );
    if (!mounted) return;
    setState(() => _saved = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_services.strings.saved)),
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
              return IconButton(
                tooltip: services.strings.saveNotes,
                onPressed: hasAnswer ? () => unawaited(_save()) : null,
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
                  ? const Center(child: CircularProgressIndicator())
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
