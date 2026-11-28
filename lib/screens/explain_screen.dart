import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

import '../models/scan_record.dart';
import '../models/teacher_answer.dart';
import '../services/ai_teacher_service.dart';
import '../services/entitlement_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/madam_art.dart';
import '../widgets/premium_gate.dart';

/// "AI Madam explains": shows the scanned page, the extracted text, and the
/// madam's step-by-step answer with simpler / example / doubt follow-ups.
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
  final TextEditingController _doubtController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_Exchange> _exchanges = <_Exchange>[];

  bool _loading = false;
  bool _firstRun = true;
  String? _error;
  String _extractedText = '';
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    unawaited(_ask(ExplainMode.explain));
  }

  @override
  void dispose() {
    _doubtController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  TeacherServices get _services => TeacherScope.of(context);

  Future<void> _ask(ExplainMode mode, {String? question}) async {
    final services = _services;
    if (!_firstRun) {
      final bool allowed = await services.entitlement.consume(
        mode == ExplainMode.doubt ? MeteredFeature.doubt : MeteredFeature.scan,
      );
      if (!mounted) return;
      if (!allowed) {
        await showUpgradeSheet(context);
        return;
      }
    }
    _firstRun = false;

    setState(() {
      _loading = true;
      _error = null;
      if (question != null && question.trim().isNotEmpty) {
        _exchanges.add(_Exchange(question: question.trim(), answer: null));
      }
    });
    _scrollToEnd();

    try {
      final TeacherAnswer answer;
      final bytes = widget.imageBytes;
      final text = widget.pageText;
      if (bytes != null) {
        answer = await services.ai.explainPage(
          imageBytes: bytes,
          subject: widget.subject,
          language: services.languageCode,
          mode: mode,
          question: question,
        );
      } else {
        answer = await services.ai.explainPageText(
          text: text ?? '',
          subject: widget.subject,
          language: services.languageCode,
          mode: mode,
          question: question,
        );
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (answer.extractedText.trim().isNotEmpty) {
          _extractedText = answer.extractedText;
        }
        final int pending =
            _exchanges.indexWhere((_Exchange e) => e.answer == null);
        if (pending >= 0) {
          _exchanges[pending] = _Exchange(
            question: _exchanges[pending].question,
            answer: answer.text,
          );
        } else {
          _exchanges.add(_Exchange(question: null, answer: answer.text));
        }
      });
      _scrollToEnd();
    } on AiTeacherException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = services.strings.aiUnavailable;
        if (error.message == 'premium_required') {
          _error = services.strings.quotaExceeded;
        }
      });
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _sendDoubt([String? spoken]) async {
    final question = (spoken ?? _doubtController.text).trim();
    if (question.isEmpty) return;
    _doubtController.clear();
    await _ask(ExplainMode.doubt, question: question);
  }

  Future<void> _listen() async {
    final services = _services;
    final String? heard =
        await services.voice.listenOnce(bangla: services.isBangla);
    if (!mounted || heard == null || heard.trim().isEmpty) return;
    await _sendDoubt(heard);
  }

  Future<void> _save() async {
    final services = _services;
    final String answer = _exchanges
        .map((_Exchange e) => e.answer ?? '')
        .where((String a) => a.isNotEmpty)
        .join('\n\n');
    if (answer.isEmpty) return;
    await services.scans.add(
      ScanRecord(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: widget.title ??
            (widget.pageNumber != null
                ? '${services.strings.pageOf} ${widget.pageNumber}'
                : services.strings.explanation),
        subject: widget.subject,
        source: widget.pageText != null ? 'pdf' : 'scan',
        extractedText: _extractedText,
        explanation: answer,
        createdAtIso: DateTime.now().toIso8601String(),
        pageNumber: widget.pageNumber,
      ),
    );
    if (!mounted) return;
    setState(() => _saved = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(services.strings.saved)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final strings = services.strings;
    final theme = Theme.of(context);
    final String allAnswer = _exchanges
        .map((_Exchange e) => e.answer ?? '')
        .where((String a) => a.isNotEmpty)
        .join('\n\n');

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.explanation),
        actions: <Widget>[
          SpeakIconButton(controller: services.voice, text: allAnswer),
          IconButton(
            tooltip: strings.saveNotes,
            onPressed: allAnswer.isEmpty ? null : () => unawaited(_save()),
            icon: Icon(
              _saved
                  ? Icons.bookmark_added_rounded
                  : Icons.bookmark_add_outlined,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: <Widget>[
                  if (widget.imageBytes != null)
                    _PagePreview(bytes: widget.imageBytes!),
                  if (widget.imageBytes == null && widget.pageText != null)
                    _PageTextPreview(
                      text: widget.pageText!,
                      pageNumber: widget.pageNumber,
                    ),
                  if (_extractedText.isNotEmpty && widget.imageBytes != null)
                    _ExtractedTextCard(text: _extractedText),
                  const SizedBox(height: 14),
                  for (final _Exchange exchange in _exchanges) ...<Widget>[
                    if (exchange.question != null)
                      _QuestionBubble(text: exchange.question!),
                    if (exchange.answer != null)
                      _AnswerBubble(text: exchange.answer!)
                    else
                      _ThinkingBubble(label: strings.madamThinking),
                    const SizedBox(height: 12),
                  ],
                  if (_error != null)
                    _ErrorCard(
                      message: _error!,
                      retryLabel: strings.retry,
                      premiumLabel: strings.goPremium,
                      onRetry: () => unawaited(_ask(ExplainMode.explain)),
                      onPremium: () => unawaited(openPremium(context)),
                    ),
                  const SizedBox(height: 8),
                  _FollowUps(
                    labels: <String>[
                      strings.explainSimpler,
                      strings.showExample,
                      strings.askDoubt,
                    ],
                    enabled: !_loading,
                    onTap: (int index) {
                      if (index == 0) {
                        unawaited(_ask(ExplainMode.simpler));
                      } else if (index == 1) {
                        unawaited(_ask(ExplainMode.example));
                      } else {
                        unawaited(_focusDoubt());
                      }
                    },
                  ),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(
                12,
                8,
                12,
                8 + MediaQuery.of(context).viewInsets.bottom,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(
                  top: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
                ),
              ),
              child: Row(
                children: <Widget>[
                  IconButton(
                    tooltip: strings.askDoubt,
                    onPressed: () => unawaited(_listen()),
                    icon:
                        const Icon(Icons.mic_rounded, color: AppColors.indigo),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _doubtController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => unawaited(_sendDoubt()),
                      decoration: InputDecoration(
                        hintText: strings.doubtHint,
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
                  ListenableBuilder(
                    listenable: services.entitlement,
                    builder: (BuildContext _, Widget? __) => IconButton.filled(
                      onPressed:
                          _loading ? null : () => unawaited(_sendDoubt()),
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _focusDoubt() async {
    // The input bar is always visible; a short hint is enough.
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_services.strings.doubtHint)),
    );
  }
}

class _Exchange {
  const _Exchange({required this.question, required this.answer});

  final String? question;
  final String? answer;
}

class _PagePreview extends StatelessWidget {
  const _PagePreview({required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 240),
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
    final services = TeacherScope.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (pageNumber != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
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
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              height: 1.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExtractedTextCard extends StatelessWidget {
  const _ExtractedTextCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      title: const Text(
        'Text extracted on device',
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
      ),
      children: <Widget>[
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.circular(16),
          ),
          child:
              Text(text, style: const TextStyle(fontSize: 12.5, height: 1.5)),
        ),
      ],
    );
  }
}

class _QuestionBubble extends StatelessWidget {
  const _QuestionBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(left: 48, bottom: 8),
        padding: const EdgeInsets.all(14),
        decoration: const BoxDecoration(
          color: AppColors.indigo,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(18),
            bottomRight: Radius.circular(4),
          ),
        ),
        child: Text(
          text,
          style: const TextStyle(color: Colors.white, height: 1.4),
        ),
      ),
    );
  }
}

class _AnswerBubble extends StatelessWidget {
  const _AnswerBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const MadamAvatar(size: 44),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(4),
                topRight: Radius.circular(20),
                bottomLeft: Radius.circular(20),
                bottomRight: Radius.circular(20),
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Text(
              text.trim(),
              style: const TextStyle(fontSize: 14.5, height: 1.55),
            ),
          ),
        ),
      ],
    );
  }
}

class _ThinkingBubble extends StatelessWidget {
  const _ThinkingBubble({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        const MadamAvatar(size: 44),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text(label, style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({
    required this.message,
    required this.retryLabel,
    required this.premiumLabel,
    required this.onRetry,
    required this.onPremium,
  });

  final String message;
  final String retryLabel;
  final String premiumLabel;
  final VoidCallback onRetry;
  final VoidCallback onPremium;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.coral.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(message, style: const TextStyle(color: AppColors.ink)),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              TextButton(onPressed: onRetry, child: Text(retryLabel)),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: onPremium,
                child: Text(premiumLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FollowUps extends StatelessWidget {
  const _FollowUps({
    required this.labels,
    required this.enabled,
    required this.onTap,
  });

  final List<String> labels;
  final bool enabled;
  final ValueChanged<int> onTap;

  static const List<IconData> _icons = <IconData>[
    Icons.auto_awesome_rounded,
    Icons.menu_book_rounded,
    Icons.help_outline_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (int i = 0; i < labels.length; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i == labels.length - 1 ? 0 : 8),
              child: OutlinedButton(
                onPressed: enabled ? () => onTap(i) : null,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Column(
                  children: <Widget>[
                    Icon(_icons[i % _icons.length], size: 18),
                    const SizedBox(height: 4),
                    Text(
                      labels[i],
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
