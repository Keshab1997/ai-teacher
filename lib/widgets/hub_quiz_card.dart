import 'package:bangla_kit/bangla_kit.dart';
import 'package:flutter/material.dart';

import '../chat_studio/hub_quiz_models.dart';
import '../models/homework_task.dart';
import '../theme/app_theme.dart';
import 'lesson_rich_text.dart';

/// Tappable MCQ card rendered under Deepa Madam's bubble when a turn carries
/// a [HubQuizState]. Options are buttons, grading is instant and local, and
/// the explanation only appears after the student has answered.
class HubQuizCard extends StatelessWidget {
  const HubQuizCard({
    super.key,
    required this.quiz,
    required this.isBangla,
    required this.onAnswer,
    required this.onNext,
    required this.onRestart,
    required this.onExplainMissed,
  });

  final HubQuizState quiz;
  final bool isBangla;
  final ValueChanged<int> onAnswer;
  final VoidCallback onNext;
  final VoidCallback onRestart;
  final VoidCallback onExplainMissed;

  @override
  Widget build(BuildContext context) {
    if (quiz.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkElevated : Colors.white;

    return Container(
      key: const ValueKey<String>('hub-quiz-card'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.marigold.withValues(alpha: 0.55)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.indigo.withValues(alpha: isDark ? 0.25 : 0.07),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Header(quiz: quiz, isBangla: isBangla),
          const SizedBox(height: 10),
          if (quiz.resultsShown)
            _Result(
              quiz: quiz,
              isBangla: isBangla,
              onRestart: onRestart,
              onExplainMissed: onExplainMissed,
            )
          else
            _Question(
              quiz: quiz,
              isBangla: isBangla,
              scheme: scheme,
              onAnswer: onAnswer,
              onNext: onNext,
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.quiz, required this.isBangla});

  final HubQuizState quiz;
  final bool isBangla;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    String n(int v) => isBangla ? BanglaDigits.toBangla(v) : '$v';
    final progress = quiz.resultsShown
        ? null
        : (isBangla
            ? 'প্রশ্ন ${n(quiz.index + 1)}/${n(quiz.questions.length)}'
            : 'Question ${quiz.index + 1}/${quiz.questions.length}');
    return Row(
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.marigold.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.sports_esports_rounded,
                  size: 14, color: AppColors.marigoldDeep),
              const SizedBox(width: 4),
              Text(
                isBangla ? 'কুইজ খেলা' : 'Quiz game',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppColors.marigoldDeep,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            quiz.topic,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
        ),
        if (progress != null)
          Flexible(
            child: Container(
              key: const ValueKey<String>('hub-quiz-progress'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                progress,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                ),
              ),
            ),
          ),
        const SizedBox(width: 6),
        Container(
          key: const ValueKey<String>('hub-quiz-score'),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.mint.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            isBangla
                ? '⭐ ${n(quiz.score)}'
                : '⭐ ${n(quiz.score)}/${n(quiz.questions.length)}',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: AppColors.mint,
            ),
          ),
        ),
      ],
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({
    required this.quiz,
    required this.isBangla,
    required this.scheme,
    required this.onAnswer,
    required this.onNext,
  });

  final HubQuizState quiz;
  final bool isBangla;
  final ColorScheme scheme;
  final ValueChanged<int> onAnswer;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final HomeworkQuestion q = quiz.current;
    final answered = quiz.isAnswered;
    final chosen = quiz.chosen;
    final isLast = quiz.index >= quiz.questions.length - 1;
    String n(int v) => isBangla ? BanglaDigits.toBangla(v) : '$v';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
          child: LessonRichText(
            q.prompt,
            selectable: false,
            style: const TextStyle(fontSize: 14.5, height: 1.45),
          ),
        ),
        for (var i = 0; i < q.options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: _OptionTile(
              key: ValueKey<String>('quiz-option-${q.id}-$i'),
              label: n(i + 1),
              text: q.options[i],
              state: !answered
                  ? _OptionState.idle
                  : (i == q.correctIndex
                      ? _OptionState.correct
                      : (i == chosen
                          ? _OptionState.wrong
                          : _OptionState.muted)),
              onTap: answered ? null : () => onAnswer(i),
            ),
          ),
        // No AnimatedSize here on purpose: the chat list jumps to the bottom
        // in a post-frame callback the moment an answer lands, and an animated
        // height would make that jump land short of the new "Next" button.
        answered
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Container(
                    key: const ValueKey<String>('hub-quiz-feedback'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (chosen == q.correctIndex
                              ? AppColors.mint
                              : AppColors.coral)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          chosen == q.correctIndex
                              ? (isBangla ? '✅ বাহ! সঠিক উত্তর।' : '✅ Correct!')
                              : (isBangla
                                  ? '❌ এবার হয়নি — সঠিক উত্তর ${n((q.correctIndex ?? 0) + 1)} নম্বর।'
                                  : '❌ Not quite — the right answer is ${n((q.correctIndex ?? 0) + 1)}.'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: chosen == q.correctIndex
                                ? AppColors.mint
                                : AppColors.coral,
                          ),
                        ),
                        if (q.explanation.trim().isNotEmpty) ...<Widget>[
                          const SizedBox(height: 6),
                          LessonRichText(
                            q.explanation,
                            selectable: false,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const ValueKey<String>('hub-quiz-next'),
                    onPressed: onNext,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.indigo,
                      minimumSize: const Size(48, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: Icon(
                      isLast
                          ? Icons.emoji_events_rounded
                          : Icons.arrow_forward_rounded,
                      size: 18,
                    ),
                    label: Text(
                      isLast
                          ? (isBangla ? 'ফলাফল দেখো' : 'See result')
                          : (isBangla ? 'পরের প্রশ্ন' : 'Next question'),
                    ),
                  ),
                ],
              )
            : const SizedBox(width: double.infinity),
      ],
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({
    required this.quiz,
    required this.isBangla,
    required this.onRestart,
    required this.onExplainMissed,
  });

  final HubQuizState quiz;
  final bool isBangla;
  final VoidCallback onRestart;
  final VoidCallback onExplainMissed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    String n(int v) => isBangla ? BanglaDigits.toBangla(v) : '$v';
    final total = quiz.questions.length;
    final score = quiz.score;
    final ratio = total == 0 ? 0.0 : score / total;
    final (String face, String line) = ratio == 1.0
        ? (isBangla
            ? ('🏆', 'অসাধারণ! সবগুলো সঠিক — তুমি এই অধ্যায়ে একদম পাকা!')
            : ('🏆', 'Perfect score! You have mastered this.'))
        : ratio >= 0.6
            ? (isBangla
                ? ('🎉', 'খুব ভালো করেছ! আরেকটু প্র্যাকটিস করলেই দারুণ হবে।')
                : (
                    '🎉',
                    'Well done! A little more practice and it is perfect.'
                  ))
            : (isBangla
                ? (
                    '💪',
                    'চেষ্টা চালিয়ে যাও — ভুলগুলো বুঝে নিলেই পরেরবার আরও ভালো করবে।'
                  )
                : (
                    '💪',
                    'Keep going — understand the misses and the next round will be better.'
                  ));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          key: const ValueKey<String>('hub-quiz-result'),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: <Color>[
                AppColors.indigo.withValues(alpha: 0.12),
                AppColors.plum.withValues(alpha: 0.12),
              ],
            ),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: <Widget>[
              Text(face, style: const TextStyle(fontSize: 34)),
              const SizedBox(height: 6),
              Text(
                isBangla
                    ? '${n(total)}-এর মধ্যে ${n(score)}'
                    : '$score out of $total',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: AppColors.indigo,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                line,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: scheme.onSurface),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('hub-quiz-restart'),
              onPressed: onRestart,
              icon: const Icon(Icons.replay_rounded, size: 17),
              label: Text(isBangla ? 'আবার খেলো' : 'Play again'),
            ),
            FilledButton.icon(
              key: const ValueKey<String>('hub-quiz-explain'),
              onPressed: onExplainMissed,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.indigo,
              ),
              icon: const Icon(Icons.auto_awesome_rounded, size: 17),
              label: Text(
                quiz.missed.isEmpty
                    ? (isBangla ? 'আরেকটা টিপস দাও' : 'Give me a harder tip')
                    : (isBangla
                        ? 'ভুলগুলো বুঝিয়ে দাও'
                        : 'Explain what I missed'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

enum _OptionState { idle, correct, wrong, muted }

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    super.key,
    required this.label,
    required this.text,
    required this.state,
    required this.onTap,
  });

  final String label;
  final String text;
  final _OptionState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Color accent;
    final Color? bg;
    final IconData? trailing;
    switch (state) {
      case _OptionState.idle:
        accent = scheme.primary;
        bg = null;
        trailing = null;
      case _OptionState.correct:
        accent = AppColors.mint;
        bg = AppColors.mint.withValues(alpha: 0.14);
        trailing = Icons.check_circle_rounded;
      case _OptionState.wrong:
        accent = AppColors.coral;
        bg = AppColors.coral.withValues(alpha: 0.14);
        trailing = Icons.cancel_rounded;
      case _OptionState.muted:
        accent = scheme.outline;
        bg = null;
        trailing = null;
    }
    final dim = state == _OptionState.muted;

    return Material(
      color: bg ?? scheme.surface,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: accent.withValues(
                  alpha: state == _OptionState.idle ? 0.35 : 0.8),
              width: state == _OptionState.idle ? 1 : 1.6,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: dim ? 0.08 : 0.18),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                    color: dim ? scheme.onSurfaceVariant : accent,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: LessonRichText(
                    text,
                    selectable: false,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.35,
                      color: dim ? scheme.onSurfaceVariant : scheme.onSurface,
                    ),
                  ),
                ),
              ),
              if (trailing != null) ...<Widget>[
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(trailing, size: 20, color: accent),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
