import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';

import '../models/homework_task.dart';
import '../services/entitlement_service.dart';
import '../services/scan_store.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/clay_icon.dart';
import '../widgets/lesson_rich_text.dart';
import '../widgets/premium_gate.dart';
import 'revision_deck_screen.dart';

String homeworkStatus(String status, bool bn) => switch (status) {
      'reviewed' => bn ? 'দেখা হয়েছে' : 'Reviewed',
      'submitted' => bn ? 'জমা দেওয়া' : 'Submitted',
      _ => bn ? 'বাকি' : 'Pending',
    };

class HomeworkListScreen extends StatefulWidget {
  const HomeworkListScreen({super.key});
  @override
  State<HomeworkListScreen> createState() => _HomeworkListScreenState();
}

class _HomeworkListScreenState extends State<HomeworkListScreen> {
  String _status = 'pending';
  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration.zero, () {
      if (mounted) unawaited(TeacherScope.of(context).homework.refresh());
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final store = services.homework;
    final bn = services.isBangla;
    return Scaffold(
      appBar: AppBar(
        title: Text(bn ? 'আমার Homework খাতা' : 'My homework notebook'),
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) => RefreshIndicator(
          onRefresh: store.refresh,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _HomeworkHero(
                bn: bn,
                title: bn
                    ? 'অল্প অল্প অনুশীলন,\nপড়াটা আরও সহজ!'
                    : 'Little practice.\nBig confidence.',
                subtitle: bn
                    ? 'MCQ practice আর বড় প্রশ্নের পড়ার পরামর্শ।'
                    : 'MCQ practice and long-answer study suggestions.',
              ),
              if (store.records.any((r) => r.status == 'reviewed')) ...[
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  key: const ValueKey<String>('open-revision-deck'),
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => const RevisionDeckScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.style_rounded),
                  label: Text(
                    bn
                        ? 'ফ্ল্যাশকার্ড রিভিশন ডেক খোলো'
                        : 'Open flashcard revision deck',
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final status in ['pending', 'submitted', 'reviewed'])
                    FilterChip(
                      labelStyle: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                      label: Text(
                        '${homeworkStatus(status, bn)} · ${store.records.where((r) => r.status == status).length}',
                      ),
                      selected: _status == status,
                      onSelected: (_) => setState(() => _status = status),
                    ),
                ],
              ),
              if (store.busy) const LinearProgressIndicator(),
              if (store.error != null)
                TextButton.icon(
                  onPressed: store.refresh,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(
                    bn ? 'Sync হয়নি · আবার চেষ্টা' : 'Could not sync · Retry',
                  ),
                ),
              const SizedBox(height: 14),
              if (store.records.where((r) => r.status == _status).isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    children: [
                      const ClayIcon('books', size: 64),
                      const SizedBox(height: 14),
                      Text(
                        bn
                            ? 'এখানে এখনও কোনো কাজ নেই।\nপড়া শেষে chat থেকে Homework নাও।'
                            : 'Nothing here yet.\nTake homework from a lesson’s chat.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(height: 1.6),
                      ),
                    ],
                  ),
                ),
              for (final task in store.records.where(
                (r) => r.status == _status,
              ))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      leading: const ClayIcon('books', size: 38),
                      title: Text(
                        task.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${task.subject} · ${task.questions.length} ${bn ? 'প্রশ্ন' : 'questions'}\n${homeworkStatus(task.status, bn)}',
                        style: const TextStyle(fontSize: 12, height: 1.5),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => HomeworkScreen(existingId: task.id),
                        ),
                      ),
                    ),
                  ),
                ),
              Text(
                store.hasPending
                    ? (bn
                        ? 'ফোনে সেভ হয়েছে · Cloud sync বাকি'
                        : 'Saved on device · Cloud sync pending')
                    : store.isCloud
                        ? (bn
                            ? 'তোমার account-এ সেভ থাকে।'
                            : 'Saved privately to your account.')
                        : (bn
                            ? 'এই ডিভাইসে সেভ থাকে।'
                            : 'Saved on this device only.'),
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HomeworkScreen extends StatefulWidget {
  const HomeworkScreen({
    super.key,
    this.existingId,
    this.subject = '',
    this.topic = '',
    this.lessonContext = '',
    this.sourceImage,
    this.onCreated,
  });
  final String? existingId;
  final String subject, topic, lessonContext;
  final Uint8List? sourceImage;
  final ValueChanged<String>? onCreated;
  @override
  State<HomeworkScreen> createState() => _HomeworkScreenState();
}

class _HomeworkScreenState extends State<HomeworkScreen> {
  late final String _id = widget.existingId ?? ScanStore.newId();
  final Map<int, int> _selected = {};
  final ScrollController _scroll = ScrollController();
  HomeworkTask? _generated;
  bool _busy = false, _bound = false, _loaded = false, _suggestions = false;
  String? _owner, _error;
  TeacherServices get _services => TeacherScope.of(context);
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_bound) {
      _owner = _services.supabase?.userId;
      _bound = true;
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _assertOwner() {
    if (_owner != _services.supabase?.userId) {
      throw StateError('Account changed');
    }
  }

  Future<bool> _generationGate() async {
    final services = _services;
    _assertOwner();
    if (!services.remoteConfig.aiEnabled) {
      await showAiPausedSheet(context);
      return false;
    }
    if (services.studentProfile.configured &&
        services.studentProfile.profile == null) {
      await services.studentProfile.refresh();
    }
    if (!mounted) return false;
    _assertOwner();
    if (!await services.entitlement.consume(MeteredFeature.doubt)) {
      if (mounted) await showUpgradeSheet(context);
      return false;
    }
    if (!mounted) return false;
    _assertOwner();
    return services.remoteConfig.aiEnabled;
  }

  Future<void> _take() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final services = _services;
      if (_generated == null) {
        if (!await _generationGate()) return;
        final profile = services.studentProfile.profile?.aiContext ??
            'Class and board not supplied. Use gentle introductory questions.';
        final pack = await services.ai.createMcqHomework(
          subject: widget.subject,
          lessonContext: widget.lessonContext,
          studentContext: profile,
          language: services.languageCode,
          imageBytes: widget.sourceImage,
        );
        if (!mounted) return;
        _assertOwner();
        _generated = HomeworkTask(
          id: _id,
          title:
              '${widget.topic.isEmpty ? widget.subject : widget.topic} · Practice',
          subject: widget.subject,
          questions: pack.questions,
          format: 'mcq',
          suggestions: pack.suggestions,
          lessonContext: widget.lessonContext,
          studentContext: profile,
          createdAtIso: DateTime.now().toUtc().toIso8601String(),
        );
      }
      _assertOwner();
      await services.homework.add(_generated!);
      if (mounted) {
        _assertOwner();
        widget.onCreated?.call(_id);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _services.isBangla
              ? 'Practice নেওয়া হয়নি। আবার চেষ্টা করো। তৈরি হয়ে থাকলে নতুন AI খরচ ছাড়াই সেভের চেষ্টা হবে।'
              : 'Could not take practice. Retry; if generated, we’ll retry saving without another AI call.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Local comparison only: no AI, photo upload, kill-switch or quota spend.
  Future<void> _finish(HomeworkTask task, {bool restart = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _assertOwner();
      final updated = restart
          ? task.restart()
          : task.grade(_selected, bangla: _services.isBangla);
      await _services.homework.add(updated);
      if (!mounted) return;
      _assertOwner();
      if (restart) _selected.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _services.isBangla
              ? 'ফল সেভ হয়নি। উত্তরগুলো আছে—সংযোগ দেখে আবার চেষ্টা করো।'
              : 'Could not save the result. Your choices are kept; check your connection and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = _services;
    final bn = services.isBangla;
    final colors = Theme.of(context).colorScheme;
    final legalController = services.legalController;
    final legalStrings = bn ? const LegalStrings.bn() : const LegalStrings();
    return Scaffold(
      appBar: AppBar(
        title: Text(bn ? 'MCQ ও পড়ার পরামর্শ' : 'Practice & study guide'),
      ),
      body: ListenableBuilder(
        listenable: services.homework,
        builder: (context, _) {
          if (_owner != services.supabase?.userId) {
            return Center(
              child: Text(
                bn
                    ? 'অ্যাকাউন্ট বদলেছে। আবার খোলো।'
                    : 'Account changed. Please reopen.',
              ),
            );
          }
          final matches = services.homework.records.where((r) => r.id == _id);
          final task = matches.isEmpty ? null : matches.first;
          if (widget.existingId != null && task == null) {
            return Center(
              child: Text(
                bn
                    ? 'কাজটি আর পাওয়া যাচ্ছে না।'
                    : 'This homework is no longer available.',
              ),
            );
          }
          if (task != null && !_loaded) {
            _selected.addAll(task.answers);
            _loaded = true;
          }
          final completed = task?.status == 'reviewed';
          return ListView(
            controller: _scroll,
            padding: const EdgeInsets.all(20),
            children: [
              _HomeworkHero(
                bn: bn,
                title: task == null
                    ? (bn
                        ? 'বেছে নাও,\nবুঝে নাও!'
                        : 'Choose. Discover.\nGrow confident.')
                    : task.title,
                subtitle: task == null
                    ? (bn
                        ? '৫টি MCQ + বড় প্রশ্নের পড়ার পরামর্শ।'
                        : '5 MCQs + your teacher’s long-answer study guide.')
                    : '${task.subject} · ${homeworkStatus(task.status, bn)}',
              ),
              const SizedBox(height: 16),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: colors.error,
                      height: 1.5,
                      fontSize: 12,
                    ),
                  ),
                ),
              if (task == null) ...[
                _note(
                  bn
                      ? 'একবার তৈরি করো। তারপর যতবার খুশি practice, ফল আর ব্যাখ্যা দেখো—check-এ AI লাগবে না।'
                      : 'Create once. Practise, check results and read explanations again — without another AI call.',
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  key: const ValueKey('take-homework'),
                  onPressed: _busy ? null : _take,
                  icon: const Icon(Icons.quiz_outlined),
                  label: Text(bn ? 'Practice নাও' : 'Take practice'),
                ),
                const SizedBox(height: 12),
                _note(
                  bn
                      ? 'শুধু তৈরি করতে ১টি doubt credit। MCQ ও পরামর্শ একসঙ্গে সেভ হবে, chat history নয়।'
                      : 'Only generation uses 1 doubt credit. MCQs and study suggestions are saved together, separately from chat history.',
                ),
              ] else if (!task.isMcq) ...[
                _note(
                  bn
                      ? 'আগের লিখিত Homework · শুধু পড়ার কপি। নতুন Homework এখন MCQ ও study suggestion—ছবি দিয়ে AI check নয়।'
                      : 'Earlier written homework · read-only. New homework uses MCQs and study suggestions, not AI photo checking.',
                ),
                const SizedBox(height: 14),
                for (final q in task.questions)
                  _card([
                    Text(
                      '${bn ? 'প্রশ্ন' : 'Question'} ${q.id}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    LessonRichText(q.prompt),
                  ]),
                if (task.submission.isNotEmpty)
                  _card([
                    Text(
                      bn ? 'তোমার জমা দেওয়া উত্তর' : 'Your submitted answers',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    LessonRichText(task.submission),
                  ]),
                if (task.review != null) ...[
                  DomainDisclaimerBanner(
                    domain: LegalDomain.aiGenerated,
                    strings: legalStrings,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    customText: bn
                        ? 'AI-এর homework পর্যালোচনায় ভুল থাকতে পারে। পাঠ্যবই বা শিক্ষকের সাথে যাচাই করো।'
                        : 'AI homework feedback can make mistakes. Verify against your textbook or teacher.',
                  ),
                  const SizedBox(height: 12),
                  _card([
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: LessonRichText(task.review!.summary)),
                        if (legalController != null)
                          AiReportFlagButton(
                            controller: legalController,
                            responseText: [
                              task.review!.summary,
                              for (final item in task.review!.items)
                                '${item['id']}. ${item['feedback']}',
                            ].join('\n'),
                            promptText: '${task.subject}: ${task.title}',
                            strings: legalStrings,
                          ),
                      ],
                    ),
                    for (final item in task.review!.items)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: LessonRichText(
                          '${item['id']}. ${item['feedback']}',
                        ),
                      ),
                  ]),
                ],
              ] else ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('homework-mcq-tab'),
                      selectedColor: colors.primary,
                      checkmarkColor: colors.onPrimary,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: !_suggestions
                            ? colors.onPrimary
                            : colors.onSurfaceVariant,
                      ),
                      selected: !_suggestions,
                      label: Text(bn ? 'MCQ অনুশীলন' : 'MCQ practice'),
                      onSelected: (_) => setState(() => _suggestions = false),
                    ),
                    ChoiceChip(
                      key: const ValueKey('homework-study-tab'),
                      selectedColor: colors.primary,
                      checkmarkColor: colors.onPrimary,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _suggestions
                            ? colors.onPrimary
                            : colors.onSurfaceVariant,
                      ),
                      selected: _suggestions,
                      label: Text(
                        bn ? 'বড় প্রশ্নের পরামর্শ' : 'Study suggestions',
                      ),
                      onSelected: (_) => setState(() => _suggestions = true),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_suggestions) ...[
                  _note(
                    bn
                        ? 'এই বড় প্রশ্নগুলো ভালো করে প্রস্তুত করো। এগুলো পড়ার পরামর্শ—পরীক্ষায় আসবেই এমন নিশ্চয়তা নয়। নিজের খাতায় লিখে অনুশীলন করো; AI check দরকার নেই।'
                        : 'Prepare these long answers carefully. These are study recommendations, not guaranteed exam questions. Practise in your notebook; no AI checking is needed.',
                  ),
                  const SizedBox(height: 12),
                  DomainDisclaimerBanner(
                    domain: LegalDomain.aiGenerated,
                    strings: legalStrings,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    customText: bn
                        ? 'এই পড়ার পরামর্শ AI তৈরি করেছে; এতে ভুল থাকতে পারে। পাঠ্যবই বা শিক্ষকের সাথে যাচাই করো।'
                        : 'These study suggestions are AI-generated and can make mistakes. Verify against your textbook or teacher.',
                  ),
                  const SizedBox(height: 14),
                  for (var i = 0; i < task.suggestions.length; i++)
                    _suggestion(
                      task.suggestions[i],
                      i + 1,
                      task,
                      bn,
                      legalController,
                      legalStrings,
                    ),
                ] else ...[
                  if (completed) ...[
                    DomainDisclaimerBanner(
                      domain: LegalDomain.aiGenerated,
                      strings: legalStrings,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      customText: bn
                          ? 'উত্তরের key ও ব্যাখ্যা AI তৈরি করেছে; এতে ভুল থাকতে পারে। পাঠ্যবই বা শিক্ষকের সাথে যাচাই করো।'
                          : 'Answer keys and explanations are AI-generated and can make mistakes. Verify against your textbook or teacher.',
                    ),
                    const SizedBox(height: 12),
                    _card([
                      Row(
                        children: [
                          const Icon(
                            Icons.emoji_events_rounded,
                            color: AppColors.marigold,
                            size: 38,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${task.score} / ${task.questions.length}',
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _note(
                        bn
                            ? 'অনুশীলনের ফল · AI-এর তৈরি answer key থেকে app মিলিয়েছে। এটি স্কুলের নম্বর নয়।'
                            : 'Practice score · Checked by the app against the AI-generated key, not an official school grade.',
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: const ValueKey('homework-retry'),
                        onPressed:
                            _busy ? null : () => _finish(task, restart: true),
                        icon: const Icon(Icons.replay_rounded),
                        label: Text(
                          bn
                              ? 'আবার practice · AI খরচ নেই'
                              : 'Practise again · No AI cost',
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        key: const ValueKey<String>('practice-task-flashcards'),
                        onPressed: _busy
                            ? null
                            : () => Navigator.of(context).push<void>(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        RevisionDeckScreen(singleTask: task),
                                  ),
                                ),
                        icon: const Icon(Icons.style_rounded),
                        label: Text(
                          bn
                              ? 'ফ্ল্যাশকার্ড রিভিশন · AI খরচ নেই'
                              : 'Practice flashcards · No AI cost',
                        ),
                      ),
                    ]),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _note(
                        bn
                            ? '${_selected.length} / ৫টি উত্তর বাছা হয়েছে · ফল দেখার আগে সঠিক উত্তর লুকানো থাকবে।'
                            : '${_selected.length} / 5 answered · Correct answers stay hidden until you check.',
                      ),
                    ),
                  for (final q in task.questions)
                    _question(
                      q,
                      task,
                      bn,
                      completed,
                      legalController,
                      legalStrings,
                    ),
                  if (!completed)
                    FilledButton.icon(
                      key: const ValueKey('submit-homework'),
                      onPressed:
                          _busy || _selected.length != task.questions.length
                              ? null
                              : () => _finish(task),
                      icon: const Icon(Icons.task_alt_rounded),
                      label: Text(
                        bn
                            ? 'ফল দেখো · AI খরচ নেই'
                            : 'Check results · No AI cost',
                      ),
                    ),
                  const SizedBox(height: 12),
                  _note(
                    bn
                        ? 'উত্তর মেলানো ও আবার practice-এ কোনো token বা doubt credit লাগে না।'
                        : 'Checking and retrying use no AI tokens or doubt credits.',
                  ),
                ],
              ],
              const SizedBox(height: 14),
              _note(
                services.homework.hasPending
                    ? (bn
                        ? 'ফোনে সেভ হয়েছে · Cloud sync বাকি'
                        : 'Saved on device · Cloud sync pending')
                    : services.homework.isCloud
                        ? (bn
                            ? 'তোমার account-এ আলাদা খাতায় সেভ থাকে।'
                            : 'Saved separately to your account.')
                        : (bn
                            ? 'শুধু এই ডিভাইসে সেভ থাকে।'
                            : 'Saved on this device only.'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _question(
    HomeworkQuestion q,
    HomeworkTask task,
    bool bn,
    bool completed,
    LegalConsentController? legalController,
    LegalStrings legalStrings,
  ) {
    final colors = Theme.of(context).colorScheme;
    final chosen = completed ? task.answers[q.id] : _selected[q.id];
    final correctLetter =
        completed ? String.fromCharCode(65 + q.correctIndex!) : '';
    return _card([
      Text(
        '${bn ? 'প্রশ্ন' : 'QUESTION'} ${q.id.toString().padLeft(2, '0')}',
        style: TextStyle(
          fontSize: 10,
          letterSpacing: .8,
          fontWeight: FontWeight.w800,
          color: colors.primary,
        ),
      ),
      const SizedBox(height: 10),
      LessonRichText(q.prompt, style: const TextStyle(fontSize: 16)),
      const SizedBox(height: 12),
      for (var option = 0; option < q.options.length; option++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Semantics(
            button: true,
            selected: chosen == option,
            child: Material(
              color: completed && option == q.correctIndex
                  ? AppColors.mint.withValues(alpha: .14)
                  : chosen == option
                      ? colors.primary.withValues(alpha: .09)
                      : colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color:
                      chosen == option ? colors.primary : colors.outlineVariant,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('mcq-${q.id}-option-$option'),
                onTap: _busy || completed
                    ? null
                    : () => setState(() => _selected[q.id] = option),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        String.fromCharCode(65 + option),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: LessonRichText(
                          q.options[option],
                          selectable: false,
                        ),
                      ),
                      if (completed && option == q.correctIndex)
                        const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.mint,
                          size: 20,
                        )
                      else
                        Icon(
                          chosen == option
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: chosen == option
                              ? colors.primary
                              : colors.outline,
                          size: 20,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      if (completed)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color:
                (chosen == q.correctIndex ? AppColors.mint : AppColors.marigold)
                    .withValues(alpha: .12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      chosen == q.correctIndex
                          ? (bn ? 'ঠিক হয়েছে!' : 'Well done!')
                          : (bn ? 'আবার বুঝে নিই' : 'Let’s understand'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  if (legalController != null)
                    AiReportFlagButton(
                      controller: legalController,
                      responseText:
                          '${bn ? 'সঠিক উত্তর' : 'Correct answer'}: $correctLetter\n${q.explanation}',
                      promptText: q.prompt,
                      strings: legalStrings,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${bn ? 'সঠিক উত্তর' : 'Correct answer'}: $correctLetter',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              LessonRichText(q.explanation),
            ],
          ),
        ),
    ]);
  }

  Widget _suggestion(
    StudySuggestion s,
    int number,
    HomeworkTask task,
    bool bn,
    LegalConsentController? legalController,
    LegalStrings legalStrings,
  ) {
    return _card([
      Row(
        children: [
          Expanded(
            child: Text(
              '${bn ? 'প্রস্তুতি' : 'PREPARE'} ${number.toString().padLeft(2, '0')}',
              style: TextStyle(
                fontSize: 10,
                letterSpacing: .8,
                fontWeight: FontWeight.w800,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
          if (legalController != null)
            AiReportFlagButton(
              controller: legalController,
              responseText:
                  '${s.question}\n${s.keyPoints.join('; ')}\n${s.revise}',
              promptText: '${task.subject}: ${task.title}',
              strings: legalStrings,
            ),
        ],
      ),
      const SizedBox(height: 10),
      LessonRichText(
        s.question,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 14),
      Text(
        bn ? 'উত্তরে এই point-গুলো রাখো' : 'Include these points',
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
      ),
      const SizedBox(height: 8),
      LessonRichText(s.keyPoints.map((point) => '- $point').join('\n')),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.marigold.withValues(alpha: .15),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              bn ? 'আরেকবার দেখে নাও' : 'Revise once more',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
            ),
            const SizedBox(height: 6),
            LessonRichText(s.revise),
          ],
        ),
      ),
    ]);
  }

  Widget _card(List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      );
  Widget _note(String text) => Text(
        text,
        style: TextStyle(
          fontSize: 12,
          height: 1.6,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
}

class _HomeworkHero extends StatelessWidget {
  const _HomeworkHero({
    required this.bn,
    required this.title,
    required this.subtitle,
  });
  final bool bn;
  final String title, subtitle;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.indigoDeep, AppColors.indigo],
          ),
          borderRadius: BorderRadius.circular(26),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bn ? 'আমার অনুশীলনের খাতা' : 'MY LITTLE PRACTICE BOOK',
                    style: const TextStyle(
                      color: AppColors.marigold,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .7,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFFDBDFFF),
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const ClayIcon('books', size: 62),
          ],
        ),
      );
}
