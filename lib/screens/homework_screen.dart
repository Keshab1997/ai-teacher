import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_state_views_kit/smart_state_views_kit.dart';

import '../models/homework_task.dart';
import '../services/entitlement_service.dart';
import '../services/scan_store.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/clay_icon.dart';
import '../widgets/lesson_rich_text.dart';
import '../widgets/premium_gate.dart';
import '../widgets/study_surfaces.dart';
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
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(bn ? 'আমার Homework খাতা' : 'My homework notebook'),
      ),
      body: StudyPageBackground(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final reviewedList = store.records
                .where((r) => r.status == 'reviewed')
                .toList(growable: false);
            final visibleTasks = store.records
                .where((r) => r.status == _status)
                .toList(growable: false);

            return RefreshIndicator(
              onRefresh: store.refresh,
              child: ListView(
                cacheExtent: 600,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: <Widget>[
                  StudyHeroBanner(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    badge:
                        bn ? 'আমার অনুশীলনের খাতা' : 'MY LITTLE PRACTICE BOOK',
                    badgeIcon: Icons.edit_note_rounded,
                    title: bn
                        ? 'অল্প অনুশীলন, বড় আত্মবিশ্বাস'
                        : 'Little practice, big confidence',
                    subtitle: bn
                        ? 'MCQ practice ও পড়ার পরামর্শ।'
                        : 'MCQ practice & study suggestions.',
                    trailing: const ClayIcon('books', size: 46),
                  ),
                  if (reviewedList.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    _RevisionSpotlightCard(
                      key: const ValueKey<String>('open-revision-deck'),
                      bn: bn,
                      isDark: isDark,
                      reviewedCount: reviewedList.length,
                      onTap: () => unawaited(
                        Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => const RevisionDeckScreen(),
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final status in const <String>[
                        'pending',
                        'submitted',
                        'reviewed',
                      ])
                        FilterChip(
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                          label: Text(
                            '${homeworkStatus(status, bn)} · ${store.records.where((r) => r.status == status).length}',
                          ),
                          selected: _status == status,
                          onSelected: (_) => setState(() => _status = status),
                        ),
                    ],
                  ),
                  if (store.busy) ...<Widget>[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(),
                  ],
                  if (store.error != null) ...<Widget>[
                    const SizedBox(height: 10),
                    StudySurfaceCard(
                      accentColor: colors.error,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              bn
                                  ? 'Sync হয়নি · আবার চেষ্টা করো'
                                  : 'Could not sync · Retry',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: store.refresh,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: Text(bn ? 'চেষ্টা' : 'Retry'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (visibleTasks.isEmpty)
                    StudySurfaceCard(
                      padding: const EdgeInsets.all(8),
                      child: SmartEmptyStateView(
                        icon: Icons.edit_note_rounded,
                        title:
                            bn ? 'এখানে এখনও কোনো কাজ নেই' : 'Nothing here yet',
                        subtitle: bn
                            ? 'পড়া শেষে chat থেকে Homework নাও।'
                            : 'Take homework from a lesson’s chat.',
                        strings: StateViewStrings.of(isBangla: bn),
                      ),
                    ),
                  for (final task in visibleTasks) ...<Widget>[
                    _HomeworkRowCard(
                      task: task,
                      bn: bn,
                      isDark: isDark,
                      onTap: () => unawaited(
                        Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => HomeworkScreen(existingId: task.id),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 4),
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
                      fontSize: 11.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RevisionSpotlightCard extends StatelessWidget {
  const _RevisionSpotlightCard({
    super.key,
    required this.bn,
    required this.isDark,
    required this.reviewedCount,
    required this.onTap,
  });

  final bool bn;
  final bool isDark;
  final int reviewedCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return StudySurfaceCard(
      accentColor: AppColors.marigoldDeep,
      backgroundColor:
          isDark ? const Color(0xFF282644) : const Color(0xFFFFF7E2),
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
      child: Row(
        children: <Widget>[
          const StudyIconBadge(
            icon: Icons.style_rounded,
            color: AppColors.marigoldDeep,
            size: 40,
            iconSize: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  bn
                      ? 'ফ্ল্যাশকার্ড রিভিশন ডেক ($reviewedCount)'
                      : 'Flashcard revision deck ($reviewedCount)',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  bn
                      ? 'ভুলগুলো ও পরামর্শ AI খরচ ছাড়াই ঝালিয়ে নাও'
                      : 'Practise mistakes & study tips offline · No AI cost',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            Icons.arrow_forward_ios_rounded,
            size: 16,
            color: isDark ? AppColors.marigold : AppColors.indigo,
          ),
        ],
      ),
    );
  }
}

class _HomeworkRowCard extends StatelessWidget {
  const _HomeworkRowCard({
    required this.task,
    required this.bn,
    required this.isDark,
    required this.onTap,
  });

  final HomeworkTask task;
  final bool bn;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = StudySubjectStyle.of(task.subject, isDark: isDark);
    final isReviewed = task.status == 'reviewed';
    final statusColor = switch (task.status) {
      'reviewed' => AppColors.mint,
      'submitted' => AppColors.sky,
      _ => AppColors.marigoldDeep,
    };

    return StudySurfaceCard(
      accentColor: style.accent,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          StudyIconBadge(
            icon: task.isMcq ? Icons.quiz_rounded : Icons.edit_note_rounded,
            color: style.accent,
            size: 42,
            iconSize: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  task.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (task.subject.isNotEmpty)
                      SubjectAccentBadge(subject: task.subject, compact: true),
                    _StatusChip(
                      text:
                          '${task.questions.length} ${bn ? 'প্রশ্ন' : 'questions'}',
                      color: colors.onSurfaceVariant,
                      tinted: false,
                    ),
                    _StatusChip(
                      text: isReviewed && task.isMcq
                          ? '${homeworkStatus(task.status, bn)} · ${task.score}/${task.questions.length}'
                          : homeworkStatus(task.status, bn),
                      color: statusColor,
                      tinted: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            Icons.chevron_right_rounded,
            color: colors.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.text,
    required this.color,
    required this.tinted,
  });

  final String text;
  final Color color;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tinted
            ? color.withValues(alpha: isDark ? 0.22 : 0.14)
            : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tinted ? color.withValues(alpha: 0.35) : colors.outlineVariant,
        ),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: tinted
              ? (isDark ? Color.lerp(color, Colors.white, 0.35)! : color)
              : colors.onSurfaceVariant,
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
  final Map<int, int> _selected = <int, int>{};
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
          unawaited(
            _scroll.animateTo(
              0,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final legalController = services.legalController;
    final legalStrings = bn ? const LegalStrings.bn() : const LegalStrings();

    return Scaffold(
      appBar: AppBar(
        title: Text(bn ? 'MCQ ও পড়ার পরামর্শ' : 'Practice & study guide'),
      ),
      body: StudyPageBackground(
        child: ListenableBuilder(
          listenable: services.homework,
          builder: (context, _) {
            if (_owner != services.supabase?.userId) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: StudySurfaceCard(
                    child: Text(
                      bn
                          ? 'অ্যাকাউন্ট বদলেছে। আবার খোলো।'
                          : 'Account changed. Please reopen.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              );
            }
            final matches = services.homework.records.where((r) => r.id == _id);
            final task = matches.isEmpty ? null : matches.first;
            if (widget.existingId != null && task == null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: StudySurfaceCard(
                    child: Text(
                      bn
                          ? 'কাজটি আর পাওয়া যাচ্ছে না।'
                          : 'This homework is no longer available.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              );
            }
            if (task != null && !_loaded) {
              _selected.addAll(task.answers);
              _loaded = true;
            }
            final completed = task?.status == 'reviewed';
            final subjectStyle = StudySubjectStyle.of(
              task?.subject ?? widget.subject,
              isDark: isDark,
            );

            return SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  StudyHeroBanner(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    badge: bn ? 'আমার অনুশীলনের খাতা' : 'PRACTICE STUDIO',
                    badgeIcon: Icons.quiz_rounded,
                    title: task == null
                        ? (bn
                            ? 'বেছে নাও, বুঝে নাও!'
                            : 'Choose. Discover. Grow.')
                        : task.title,
                    subtitle: task == null
                        ? (bn
                            ? '৫টি MCQ + বড় প্রশ্নের পড়ার পরামর্শ।'
                            : '5 MCQs + long-answer study guide.')
                        : '${task.subject} · ${homeworkStatus(task.status, bn)}',
                    trailing: const ClayIcon('books', size: 46),
                  ),
                  const SizedBox(height: 16),
                  if (_busy) const LinearProgressIndicator(),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 8),
                    StudySurfaceCard(
                      accentColor: colors.error,
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: colors.error,
                          height: 1.5,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (task == null) ...<Widget>[
                    StudySurfaceCard(
                      accentColor: subjectStyle.accent,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              StudyIconBadge(
                                icon: Icons.auto_awesome_rounded,
                                color: subjectStyle.accent,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  bn
                                      ? 'নিজের মতো করে অনুশীলন শুরু করো'
                                      : 'Generate your practice pack',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _note(
                            bn
                                ? 'একবার তৈরি করো। তারপর যতবার খুশি practice, ফল আর ব্যাখ্যা দেখো—check-এ AI লাগবে না।'
                                : 'Create once. Practise, check results and read explanations again — without another AI call.',
                          ),
                          const SizedBox(height: 16),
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
                        ],
                      ),
                    ),
                  ] else if (!task.isMcq) ...<Widget>[
                    StudySurfaceCard(
                      accentColor: AppColors.marigoldDeep,
                      child: _note(
                        bn
                            ? 'আগের লিখিত Homework · শুধু পড়ার কপি। নতুন Homework এখন MCQ ও study suggestion—ছবি দিয়ে AI check নয়।'
                            : 'Earlier written homework · read-only. New homework uses MCQs and study suggestions, not AI photo checking.',
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final q in task.questions)
                      _card(
                        accentColor: subjectStyle.accent,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              StudyIconBadge(
                                icon: Icons.edit_note_rounded,
                                color: subjectStyle.accent,
                                size: 34,
                                iconSize: 17,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${bn ? 'প্রশ্ন' : 'Question'} ${q.id}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          LessonRichText(q.prompt),
                        ],
                      ),
                    if (task.submission.isNotEmpty)
                      _card(
                        accentColor: AppColors.sky,
                        children: <Widget>[
                          Text(
                            bn
                                ? 'তোমার জমা দেওয়া উত্তর'
                                : 'Your submitted answers',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 8),
                          LessonRichText(task.submission),
                        ],
                      ),
                    if (task.review != null) ...<Widget>[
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
                      _card(
                        accentColor: AppColors.mint,
                        children: <Widget>[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: LessonRichText(task.review!.summary),
                              ),
                              if (legalController != null)
                                AiReportFlagButton(
                                  controller: legalController,
                                  responseText: <String>[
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
                        ],
                      ),
                    ],
                  ] else ...<Widget>[
                    StudySurfaceCard(
                      padding: const EdgeInsets.all(10),
                      borderRadius: 18,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          ChoiceChip(
                            key: const ValueKey('homework-mcq-tab'),
                            avatar: Icon(
                              Icons.quiz_rounded,
                              size: 16,
                              color: !_suggestions
                                  ? colors.onPrimary
                                  : colors.primary,
                            ),
                            selectedColor: colors.primary,
                            checkmarkColor: colors.onPrimary,
                            labelStyle: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: !_suggestions
                                  ? colors.onPrimary
                                  : colors.onSurface,
                            ),
                            selected: !_suggestions,
                            label: Text(bn ? 'MCQ অনুশীলন' : 'MCQ practice'),
                            onSelected: (_) =>
                                setState(() => _suggestions = false),
                          ),
                          ChoiceChip(
                            key: const ValueKey('homework-study-tab'),
                            avatar: Icon(
                              Icons.lightbulb_outline_rounded,
                              size: 16,
                              color: _suggestions
                                  ? colors.onPrimary
                                  : AppColors.marigoldDeep,
                            ),
                            selectedColor: colors.primary,
                            checkmarkColor: colors.onPrimary,
                            labelStyle: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: _suggestions
                                  ? colors.onPrimary
                                  : colors.onSurface,
                            ),
                            selected: _suggestions,
                            label: Text(
                              bn ? 'বড় প্রশ্নের পরামর্শ' : 'Study suggestions',
                            ),
                            onSelected: (_) =>
                                setState(() => _suggestions = true),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_suggestions) ...<Widget>[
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
                    ] else ...<Widget>[
                      if (completed) ...<Widget>[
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
                        _card(
                          accentColor: AppColors.marigoldDeep,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                const StudyIconBadge(
                                  icon: Icons.emoji_events_rounded,
                                  color: AppColors.marigoldDeep,
                                  size: 48,
                                  iconSize: 26,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        '${task.score} / ${task.questions.length}',
                                        style: const TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      Text(
                                        bn
                                            ? 'অনুশীলনের স্কোর'
                                            : 'Practice score',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            _note(
                              bn
                                  ? 'অনুশীলনের ফল · AI-এর তৈরি answer key থেকে app মিলিয়েছে। এটি স্কুলের নম্বর নয়।'
                                  : 'Practice score · Checked by the app against the AI-generated key, not an official school grade.',
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              key: const ValueKey('homework-retry'),
                              onPressed: _busy
                                  ? null
                                  : () =>
                                      unawaited(_finish(task, restart: true)),
                              icon: const Icon(Icons.replay_rounded),
                              label: Text(
                                bn
                                    ? 'আবার practice · AI খরচ নেই'
                                    : 'Practise again · No AI cost',
                              ),
                            ),
                            const SizedBox(height: 10),
                            FilledButton.tonalIcon(
                              key: const ValueKey<String>(
                                'practice-task-flashcards',
                              ),
                              onPressed: _busy
                                  ? null
                                  : () => unawaited(
                                        Navigator.of(context).push<void>(
                                          MaterialPageRoute<void>(
                                            builder: (_) => RevisionDeckScreen(
                                              singleTask: task,
                                            ),
                                          ),
                                        ),
                                      ),
                              icon: const Icon(Icons.style_rounded),
                              label: Text(
                                bn
                                    ? 'ফ্ল্যাশকার্ড রিভিশন · AI খরচ নেই'
                                    : 'Practice flashcards · No AI cost',
                              ),
                            ),
                          ],
                        ),
                      ] else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: StudySurfaceCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                _note(
                                  bn
                                      ? '${_selected.length} / ${task.questions.length}টি উত্তর বাছা হয়েছে · ফল দেখার আগে সঠিক উত্তর লুকানো থাকবে।'
                                      : '${_selected.length} / ${task.questions.length} answered · Correct answers stay hidden until you check.',
                                ),
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    minHeight: 6,
                                    value: task.questions.isEmpty
                                        ? 0
                                        : _selected.length /
                                            task.questions.length,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      for (final q in task.questions)
                        _question(
                          q,
                          task,
                          bn,
                          completed,
                          subjectStyle.accent,
                          legalController,
                          legalStrings,
                        ),
                      if (!completed)
                        FilledButton.icon(
                          key: const ValueKey('submit-homework'),
                          onPressed:
                              _busy || _selected.length != task.questions.length
                                  ? null
                                  : () => unawaited(_finish(task)),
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
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _question(
    HomeworkQuestion q,
    HomeworkTask task,
    bool bn,
    bool completed,
    Color subjectAccent,
    LegalConsentController? legalController,
    LegalStrings legalStrings,
  ) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chosen = completed ? task.answers[q.id] : _selected[q.id];
    final correct = completed && chosen == q.correctIndex;
    final correctLetter =
        completed ? String.fromCharCode(65 + q.correctIndex!) : '';
    final cardAccent = completed
        ? (correct ? AppColors.mint : AppColors.marigoldDeep)
        : subjectAccent;

    return _card(
      accentColor: cardAccent,
      children: <Widget>[
        Row(
          children: <Widget>[
            StudyIconBadge(
              icon: completed
                  ? (correct
                      ? Icons.check_rounded
                      : Icons.lightbulb_outline_rounded)
                  : Icons.quiz_rounded,
              color: cardAccent,
              size: 36,
              iconSize: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${bn ? 'প্রশ্ন' : 'QUESTION'} ${q.id.toString().padLeft(2, '0')}',
                style: TextStyle(
                  fontSize: bn ? 12 : 11.5,
                  letterSpacing: bn ? 0 : .7,
                  fontWeight: FontWeight.w900,
                  color: cardAccent,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: cardAccent.withValues(alpha: isDark ? 0.2 : 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '#${q.id.toString().padLeft(2, '0')}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: cardAccent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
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
                    ? AppColors.mint.withValues(alpha: isDark ? 0.2 : 0.14)
                    : chosen == option
                        ? colors.primary.withValues(
                            alpha: isDark ? 0.22 : 0.09,
                          )
                        : colors.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: BorderSide(
                    width: (completed && option == q.correctIndex) ||
                            chosen == option
                        ? 1.5
                        : 1.1,
                    color: completed && option == q.correctIndex
                        ? AppColors.mint
                        : chosen == option
                            ? colors.primary
                            : colors.outlineVariant,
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
                      children: <Widget>[
                        Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: completed && option == q.correctIndex
                                ? AppColors.mint
                                : chosen == option
                                    ? colors.primary
                                    : colors.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: completed && option == q.correctIndex
                                  ? AppColors.mint
                                  : chosen == option
                                      ? colors.primary
                                      : colors.outlineVariant,
                            ),
                          ),
                          child: Text(
                            String.fromCharCode(65 + option),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: (completed && option == q.correctIndex) ||
                                      chosen == option
                                  ? Colors.white
                                  : colors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: LessonRichText(
                            q.options[option],
                            selectable: false,
                          ),
                        ),
                        const SizedBox(width: 6),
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
              color: (correct ? AppColors.mint : AppColors.marigold)
                  .withValues(alpha: isDark ? 0.18 : 0.13),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: (correct ? AppColors.mint : AppColors.marigoldDeep)
                    .withValues(alpha: 0.3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        correct
                            ? (bn ? 'ঠিক হয়েছে!' : 'Well done!')
                            : (bn ? 'আবার বুঝে নিই' : 'Let’s understand'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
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
      ],
    );
  }

  Widget _suggestion(
    StudySuggestion s,
    int number,
    HomeworkTask task,
    bool bn,
    LegalConsentController? legalController,
    LegalStrings legalStrings,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return _card(
      accentColor: AppColors.plum,
      children: <Widget>[
        Row(
          children: <Widget>[
            const StudyIconBadge(
              icon: Icons.lightbulb_outline_rounded,
              color: AppColors.plum,
              size: 34,
              iconSize: 17,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${bn ? 'প্রস্তুতি' : 'PREPARE'} ${number.toString().padLeft(2, '0')}',
                style: TextStyle(
                  fontSize: bn ? 12 : 11,
                  letterSpacing: bn ? 0 : .8,
                  fontWeight: FontWeight.w900,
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
            color: AppColors.marigold.withValues(alpha: isDark ? 0.16 : 0.15),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppColors.marigoldDeep.withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                bn ? 'আরেকবার দেখে নাও' : 'Revise once more',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 6),
              LessonRichText(s.revise),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card({required List<Widget> children, Color? accentColor}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: StudySurfaceCard(
          accentColor: accentColor,
          padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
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
