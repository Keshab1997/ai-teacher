import 'dart:async';

import 'package:flutter/material.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_quiz_flashcard_kit/smart_quiz_flashcard_kit.dart';

import '../models/homework_task.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/study_surfaces.dart';

class _RevisionCardEntry {
  const _RevisionCardEntry({
    required this.item,
    required this.subject,
    required this.taskTitle,
    required this.isMistake,
    required this.isSuggestion,
  });

  final FlashcardItem item;
  final String subject;
  final String taskTitle;
  final bool isMistake;
  final bool isSuggestion;
}

/// Offline, owner-scoped SM-2 flashcard and mistake revision deck derived
/// strictly from locally reviewed homework tasks.
class RevisionDeckScreen extends StatefulWidget {
  const RevisionDeckScreen({
    super.key,
    this.singleTask,
    this.initialMistakesOnly = false,
  });

  final HomeworkTask? singleTask;
  final bool initialMistakesOnly;

  @override
  State<RevisionDeckScreen> createState() => _RevisionDeckScreenState();
}

class _RevisionDeckScreenState extends State<RevisionDeckScreen> {
  FlashcardDeckController? _deck;
  late bool _mistakesOnly = widget.initialMistakesOnly;
  String? _selectedSubject;
  bool _practiceAll = false;
  int _practiceIndex = 0;
  int _ratedInSession = 0;
  bool _busy = false;
  String? _lastScope;

  @override
  void initState() {
    super.initState();
    unawaited(_initDeck());
  }

  Future<void> _initDeck() async {
    final deck = await FlashcardDeckController.create();
    if (!mounted) return;
    setState(() => _deck = deck);
  }

  List<_RevisionCardEntry> _buildEntries(
    List<HomeworkTask> records,
    String scope,
  ) {
    final Iterable<HomeworkTask> sourceTasks;
    if (widget.singleTask != null) {
      // Verify the task still exists in the active account's reviewed records
      // so switching accounts immediately clears stale content.
      sourceTasks = records.where(
        (r) => r.id == widget.singleTask!.id && r.status == 'reviewed',
      );
    } else {
      sourceTasks = records.where((r) => r.status == 'reviewed');
    }

    final entries = <_RevisionCardEntry>[];
    for (final task in sourceTasks) {
      for (final q in task.questions) {
        if (!q.isMcq) continue;
        final correctIdx = q.correctIndex!;
        final isMistake = task.answers[q.id] != correctIdx;
        entries.add(
          _RevisionCardEntry(
            item: FlashcardItem(
              id: '$scope:${task.id}:mcq:${q.id}',
              front: q.prompt,
              back: q.options[correctIdx],
              example: q.explanation.isEmpty ? null : q.explanation,
            ),
            subject: task.subject,
            taskTitle: task.title,
            isMistake: isMistake,
            isSuggestion: false,
          ),
        );
      }
      for (var i = 0; i < task.suggestions.length; i++) {
        final s = task.suggestions[i];
        entries.add(
          _RevisionCardEntry(
            item: FlashcardItem(
              id: '$scope:${task.id}:sug:$i',
              front: s.question,
              back: s.keyPoints.join(' • '),
              example: s.revise,
            ),
            subject: task.subject,
            taskTitle: task.title,
            isMistake: false,
            isSuggestion: true,
          ),
        );
      }
    }
    return entries;
  }

  Future<void> _rateCard({
    required FlashcardItem card,
    required int quality,
    required List<_RevisionCardEntry> filteredEntries,
    required TeacherServices services,
  }) async {
    final deck = _deck;
    if (deck == null || _busy) return;
    setState(() => _busy = true);
    try {
      await deck.recordReview(cardId: card.id, quality: quality);
      if (!mounted) return;
      var completedPass = false;
      setState(() {
        _ratedInSession += 1;
        if (_practiceAll) {
          _practiceIndex += 1;
          if (_practiceIndex >= filteredEntries.length) {
            _practiceAll = false;
            _practiceIndex = 0;
            completedPass = true;
          }
        } else {
          final remainingDue = deck.dueCards(
            filteredEntries.map((e) => e.item).toList(growable: false),
          );
          if (remainingDue.isEmpty) {
            completedPass = true;
          }
        }
      });
      if (completedPass) {
        unawaited(services.streakController?.recordActivity(xp: 5));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final listenable = Listenable.merge(<Listenable>[
      services.homework,
      services.preferences,
      if (services.supabase != null) services.supabase!,
    ]);

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final bn = services.isBangla;
        final colors = Theme.of(context).colorScheme;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final legalStrings =
            bn ? const LegalStrings.bn() : const LegalStrings();
        final quizStrings = bn ? const QuizStrings.bn() : const QuizStrings();
        final scope = services.supabase?.userId ?? 'device';

        if (_lastScope != null && _lastScope != scope) {
          _selectedSubject = null;
          _practiceAll = false;
          _practiceIndex = 0;
          _ratedInSession = 0;
        }
        _lastScope = scope;

        final allEntries = _buildEntries(services.homework.records, scope);
        final subjects = <String>{
          for (final entry in allEntries)
            if (entry.subject.trim().isNotEmpty) entry.subject.trim(),
        }.toList(growable: false);
        final activeSubject =
            _selectedSubject != null && subjects.contains(_selectedSubject)
                ? _selectedSubject
                : null;

        final subjectEntries = activeSubject == null
            ? allEntries
            : allEntries
                .where((e) => e.subject.trim() == activeSubject)
                .toList(growable: false);
        final mistakeEntries =
            subjectEntries.where((e) => e.isMistake).toList(growable: false);
        final filteredEntries = _mistakesOnly ? mistakeEntries : subjectEntries;

        final deck = _deck;
        final List<_RevisionCardEntry> dueEntries;
        final int allDueCount;
        final int mistakeDueCount;
        if (deck == null) {
          dueEntries = const <_RevisionCardEntry>[];
          allDueCount = subjectEntries.length;
          mistakeDueCount = mistakeEntries.length;
        } else {
          final byId = <String, _RevisionCardEntry>{
            for (final entry in filteredEntries) entry.item.id: entry,
          };
          final dueItems = deck.dueCards(
            filteredEntries.map((e) => e.item).toList(growable: false),
          );
          dueEntries = <_RevisionCardEntry>[
            for (final item in dueItems)
              if (byId.containsKey(item.id)) byId[item.id]!,
          ];
          allDueCount = deck
              .dueCards(
                subjectEntries.map((e) => e.item).toList(growable: false),
              )
              .length;
          mistakeDueCount = deck
              .dueCards(
                mistakeEntries.map((e) => e.item).toList(growable: false),
              )
              .length;
        }

        _RevisionCardEntry? activeEntry;
        int positionIndex = 0;
        int queueLength = 0;
        if (deck != null && filteredEntries.isNotEmpty) {
          if (_practiceAll) {
            if (_practiceIndex < filteredEntries.length) {
              activeEntry = filteredEntries[_practiceIndex];
              positionIndex = _practiceIndex + 1;
              queueLength = filteredEntries.length;
            }
          } else if (dueEntries.isNotEmpty) {
            activeEntry = dueEntries.first;
            positionIndex = 1;
            queueLength = dueEntries.length;
          }
        }

        final activeDueCount = _mistakesOnly ? mistakeDueCount : allDueCount;
        final double progress;
        if (filteredEntries.isEmpty) {
          progress = 0;
        } else if (_practiceAll) {
          progress = (_practiceIndex / filteredEntries.length).clamp(0.0, 1.0);
        } else {
          final done = (filteredEntries.length - activeDueCount)
              .clamp(0, filteredEntries.length);
          progress = done / filteredEntries.length;
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(bn ? 'রিভিশন ফ্ল্যাশকার্ড' : 'Revision flashcards'),
          ),
          body: StudyPageBackground(
            child: ListView(
              cacheExtent: 600,
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
              children: <Widget>[
                DomainDisclaimerBanner(
                  domain: LegalDomain.aiGenerated,
                  strings: legalStrings,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  customText: bn
                      ? 'ফ্ল্যাশকার্ডের উত্তর ও ব্যাখ্যা AI-তৈরি homework key থেকে নেওয়া; এতে ভুল থাকতে পারে। পাঠ্যবই বা শিক্ষকের সাথে যাচাই করো।'
                      : 'Flashcard answers come from AI-generated homework keys and tips and can make mistakes. Verify with your textbook or teacher.',
                ),
                const SizedBox(height: 8),
                StudyHeroBanner(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  title: widget.singleTask != null && allEntries.isNotEmpty
                      ? widget.singleTask!.title
                      : (bn
                          ? 'অফলাইন স্পেসড রিভিশন'
                          : 'Offline spaced revision'),
                  bottom: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: <Widget>[
                          _HeroStatChip(
                            icon: Icons.layers_rounded,
                            label: bn
                                ? 'বাকি $activeDueCount/${filteredEntries.length}'
                                : 'Due $activeDueCount/${filteredEntries.length}',
                          ),
                          _HeroStatChip(
                            icon: Icons.error_outline_rounded,
                            label: bn
                                ? 'ভুল $mistakeDueCount'
                                : 'Mistakes $mistakeDueCount',
                          ),
                          if (_ratedInSession > 0)
                            _HeroStatChip(
                              icon: Icons.check_circle_outline_rounded,
                              label: bn
                                  ? 'সেশন $_ratedInSession'
                                  : 'Done $_ratedInSession',
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                minHeight: 6,
                                value: progress,
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.2),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppColors.marigold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${(progress * 100).round()}%',
                            style: const TextStyle(
                              color: AppColors.marigold,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                StudySurfaceCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  borderRadius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: <Widget>[
                          ChoiceChip(
                            key: const ValueKey<String>('revision-filter-all'),
                            visualDensity: VisualDensity.compact,
                            selected: !_mistakesOnly,
                            label: Text(
                              bn
                                  ? 'সব কার্ড ($allDueCount)'
                                  : 'Due cards ($allDueCount)',
                            ),
                            onSelected: (_) => setState(() {
                              _mistakesOnly = false;
                              _practiceAll = false;
                              _practiceIndex = 0;
                            }),
                          ),
                          ChoiceChip(
                            key: const ValueKey<String>(
                              'revision-filter-mistakes',
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: _mistakesOnly,
                            label: Text(
                              bn
                                  ? 'শুধু ভুলগুলো ($mistakeDueCount)'
                                  : 'Mistakes only ($mistakeDueCount)',
                            ),
                            onSelected: (_) => setState(() {
                              _mistakesOnly = true;
                              _practiceAll = false;
                              _practiceIndex = 0;
                            }),
                          ),
                        ],
                      ),
                      if (subjects.length > 1) ...<Widget>[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: <Widget>[
                            FilterChip(
                              key: const ValueKey<String>(
                                'revision-subject-all',
                              ),
                              visualDensity: VisualDensity.compact,
                              selected: activeSubject == null,
                              label: Text(bn ? 'সব বিষয়' : 'All subjects'),
                              onSelected: (_) => setState(() {
                                _selectedSubject = null;
                                _practiceAll = false;
                                _practiceIndex = 0;
                              }),
                            ),
                            for (final subject in subjects)
                              FilterChip(
                                key: ValueKey<String>(
                                  'revision-subject-$subject',
                                ),
                                visualDensity: VisualDensity.compact,
                                selected: activeSubject == subject,
                                label: Text(subject),
                                onSelected: (_) => setState(() {
                                  _selectedSubject =
                                      activeSubject == subject ? null : subject;
                                  _practiceAll = false;
                                  _practiceIndex = 0;
                                }),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (deck == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: LinearProgressIndicator(),
                  )
                else if (allEntries.isEmpty)
                  _EmptyRevisionCard(
                    icon: Icons.style_outlined,
                    iconColor: colors.primary,
                    title: bn ? 'এখনও কোনো কার্ড নেই' : 'No revision cards yet',
                    subtitle: bn
                        ? 'দেখা হয়েছে এমন Homework থাকলে এখান থেকে অফলাইনে রিভিশন করতে পারবে।'
                        : 'Complete and check a homework set to practise flashcards offline here.',
                  )
                else if (filteredEntries.isEmpty)
                  _EmptyRevisionCard(
                    icon: Icons.check_circle_outline_rounded,
                    iconColor: AppColors.mint,
                    title:
                        bn ? 'কোনো ভুল কার্ড নেই!' : 'No mistakes to revise!',
                    subtitle: bn
                        ? 'সব MCQ ঠিক হয়েছে। চাইলে সব কার্ড দিয়ে রিভিশন চালিয়ে যাও।'
                        : 'Every reviewed MCQ was correct. Switch to all cards to keep practising.',
                    action: FilledButton.tonalIcon(
                      key: const ValueKey<String>('revision-show-all-cards'),
                      onPressed: () => setState(() {
                        _mistakesOnly = false;
                        _practiceAll = false;
                        _practiceIndex = 0;
                      }),
                      icon: const Icon(Icons.layers_rounded),
                      label: Text(bn ? 'সব কার্ড দেখো' : 'Show all cards'),
                    ),
                  )
                else if (activeEntry != null) ...<Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      _TagPill(
                        text: _practiceAll
                            ? (bn
                                ? 'আবার অনুশীলন · $positionIndex / $queueLength'
                                : 'Practice all · $positionIndex / $queueLength')
                            : (bn
                                ? 'বাকি কার্ড · $queueLength'
                                : 'Due left · $queueLength'),
                        color: colors.primary,
                      ),
                      if (activeEntry.subject.isNotEmpty)
                        SubjectAccentBadge(
                          subject: activeEntry.subject,
                          compact: true,
                        ),
                      if (activeEntry.isMistake)
                        _TagPill(
                          text: bn ? 'ভুল হয়েছিল' : 'Mistake',
                          color: AppColors.coral,
                        )
                      else if (activeEntry.isSuggestion)
                        _TagPill(
                          text: bn ? 'পড়ার পরামর্শ' : 'Study guide',
                          color: AppColors.plum,
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    activeEntry.taskTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _StackedDeckStage(
                    isDark: isDark,
                    accentColor: StudySubjectStyle.of(
                      activeEntry.subject,
                      isDark: isDark,
                    ).accent,
                    child: Theme(
                      data: Theme.of(context).copyWith(
                        filledButtonTheme: FilledButtonThemeData(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                      child: FlashcardFlipCard(
                        key: const ValueKey<String>('revision-flip-card'),
                        item: activeEntry.item,
                        strings: quizStrings,
                        onQualityRated: _busy
                            ? null
                            : (quality) => unawaited(
                                  _rateCard(
                                    card: activeEntry!.item,
                                    quality: quality,
                                    filteredEntries: filteredEntries,
                                    services: services,
                                  ),
                                ),
                      ),
                    ),
                  ),
                ] else
                  _EmptyRevisionCard(
                    key: const ValueKey<String>('revision-caught-up'),
                    icon: Icons.verified_rounded,
                    iconColor: AppColors.mint,
                    title: bn ? 'সব রিভিশন শেষ!' : 'All caught up!',
                    subtitle: bn
                        ? 'এই ফিল্টারের সব বাকি কার্ড হয়ে গেছে। সময় হলে আবার সামনে আসবে—চাইলে এখনই সব কার্ড আরেকবার অনুশীলন করো।'
                        : 'You finished every due card here. Cards return when scheduled, or you can practise all cards again right now.',
                    action: FilledButton.tonalIcon(
                      key: const ValueKey<String>('revision-practice-all'),
                      onPressed: () => setState(() {
                        _practiceAll = true;
                        _practiceIndex = 0;
                      }),
                      icon: const Icon(Icons.replay_rounded),
                      label: Text(
                        bn
                            ? 'সব কার্ড আবার অনুশীলন করো'
                            : 'Practice all cards again',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Stacked studio stage giving the active flashcard tactile deck depth.
class _StackedDeckStage extends StatelessWidget {
  const _StackedDeckStage({
    required this.isDark,
    required this.accentColor,
    required this.child,
  });

  final bool isDark;
  final Color accentColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final border = isDark ? AppColors.darkBorder : AppColors.borderWarm;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned(
            left: 18,
            right: 18,
            top: 16,
            bottom: -12,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkElevated.withValues(alpha: 0.72)
                    : AppColors.paperTint,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: border),
              ),
            ),
          ),
          Positioned(
            left: 9,
            right: 9,
            top: 8,
            bottom: -6,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkSurface
                    : AppColors.paper.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: accentColor.withValues(alpha: isDark ? 0.36 : 0.25),
                ),
              ),
            ),
          ),
          StudySurfaceCard(
            accentColor: accentColor,
            padding: const EdgeInsets.all(6),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _HeroStatChip extends StatelessWidget {
  const _HeroStatChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 13, color: AppColors.marigold),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _EmptyRevisionCard extends StatelessWidget {
  const _EmptyRevisionCard({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return StudySurfaceCard(
      accentColor: iconColor,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: StudyIconBadge(
              icon: icon,
              color: iconColor,
              size: 56,
              iconSize: 28,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (action != null) ...<Widget>[
            const SizedBox(height: 16),
            action!,
          ],
        ],
      ),
    );
  }
}
