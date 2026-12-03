import 'dart:async';

import 'package:bangla_kit/bangla_kit.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat_studio/hub_chat_controller.dart';
import '../services/study_progress.dart';
import '../services/subject_catalog.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import 'study_surfaces.dart';

/// "আজ কী পড়ব?" — the home card that turns what the student already did
/// into a ten-minute plan for today: up to three tappable steps (each opens
/// Chat Studio with a ready request), a seven-day row so the habit is visible,
/// and the week's quiz accuracy. Everything is computed on the device from
/// the Chat Studio sessions, scans, homework and study memory; nothing is a
/// judgement of ability.
class TodayPlanCard extends StatefulWidget {
  const TodayPlanCard({
    super.key,
    required this.services,
    required this.onPick,
    this.now,
  });

  final TeacherServices services;
  final ValueChanged<StudyPlanStep> onPick;

  /// Clock seam for tests.
  final DateTime Function()? now;

  @override
  State<TodayPlanCard> createState() => _TodayPlanCardState();
}

class _TodayPlanCardState extends State<TodayPlanCard> {
  StudyProgressSnapshot? _snapshot;
  Timer? _reloadTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    widget.services.streakController?.addListener(_scheduleReload);
    widget.services.studentProfile.addListener(_scheduleReload);
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    widget.services.streakController?.removeListener(_scheduleReload);
    widget.services.studentProfile.removeListener(_scheduleReload);
    super.dispose();
  }

  /// The streak kit notifies when an AI answer lands — the session it belongs
  /// to is committed a moment later, so reload shortly after, not instantly.
  void _scheduleReload() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(const Duration(milliseconds: 600), () {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final services = widget.services;
    final snapshot = computeStudyProgress(
      sessions: HubChatStudioController.loadSessions(prefs),
      scans: services.scans.records,
      homework: services.homework.records,
      memories: services.memory.records,
      profileSubjects:
          services.studentProfile.profile?.subjects ?? const <String>[],
      streakDaysOverride: services.streakController?.currentStreak,
      todayDoneOverride: services.streakController?.isCompletedToday,
      now: widget.now?.call(),
      bn: services.isBangla,
    );
    if (!mounted) return;
    setState(() => _snapshot = snapshot);
  }

  @override
  Widget build(BuildContext context) {
    final bn = widget.services.isBangla;
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final snap = _snapshot;
    final steps = snap?.suggestions ?? const <StudyPlanStep>[];
    final minutes = snap?.plannedMinutes ?? 10;
    final todayDone = snap?.goalDoneToday ?? false;
    // Nothing to plan from yet - no lesson, quiz, scan or streak - so a
    // brand-new student sees the home screen as it was, and the plan appears
    // the moment there is a memory to build it from.
    if (snap == null || (!snap.hasAnyActivity && snap.streakDays == 0)) {
      return const SizedBox.shrink();
    }

    String n(int v) => bn ? BanglaDigits.toBangla(v) : '$v';

    return StudySurfaceCard(
      key: const ValueKey<String>('home-today-plan'),
      accentColor: AppColors.mint,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const StudyIconBadge(
                icon: Icons.today_rounded,
                color: AppColors.mint,
                size: 38,
                iconSize: 19,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      bn ? 'আজ কী পড়ব?' : 'What shall we study today?',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    Text.rich(
                      // The tick is an icon, not a glyph: OEM fonts differ on
                      // symbols, the icon font does not.
                      TextSpan(
                        text: bn
                            ? '~${n(minutes)} মিনিটের প্ল্যান · ${todayDone ? 'আজকের লক্ষ্য' : 'আজ: ১টা প্রশ্ন বা quiz বাকি'}'
                            : '~${n(minutes)}-minute plan · ${todayDone ? 'today’s goal' : 'today: one question or quiz left'}',
                        children: <InlineSpan>[
                          if (todayDone)
                            const WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Padding(
                                padding: EdgeInsets.only(left: 3),
                                child: Icon(
                                  Icons.check_rounded,
                                  size: 13,
                                  color: AppColors.mint,
                                ),
                              ),
                            ),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (snap.streakDays > 0)
                Container(
                  key: const ValueKey<String>('home-plan-streak'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.marigoldDeep.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(
                        Icons.local_fire_department_rounded,
                        size: 15,
                        color: AppColors.marigoldDeep,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        bn
                            ? '${n(snap.streakDays)} দিন'
                            : '${n(snap.streakDays)}d',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.marigoldDeep,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++) ...<Widget>[
            if (i > 0) const Divider(height: 1),
            _PlanStepTile(
              key: ValueKey<String>('home-plan-step-$i'),
              step: steps[i],
              bn: bn,
              isDark: isDark,
              onTap: () => widget.onPick(steps[i]),
            ),
          ],
          const SizedBox(height: 10),
          _WeekRow(
            key: const ValueKey<String>('home-plan-week'),
            days: snap.days,
            bn: bn,
            scheme: scheme,
          ),
          const SizedBox(height: 8),
          Text(
            _weekSummary(snap, bn, n),
            key: const ValueKey<String>('home-plan-summary'),
            style: TextStyle(
              fontSize: 12,
              color: scheme.onSurfaceVariant,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  static String _weekSummary(
    StudyProgressSnapshot? snap,
    bool bn,
    String Function(int) n,
  ) {
    if (snap == null) return '';
    if (!snap.hasAnyActivity) {
      return bn
          ? 'এই সপ্তাহে কিছু করোনি — আজ একটা ছোট প্রশ্ন দিয়ে শুরু করো।'
          : 'Nothing yet this week — start with one small question today.';
    }
    final accuracy = snap.accuracyThisWeek;
    final parts = <String>[
      bn
          ? '${n(snap.subjectsThisWeek.length)} বিষয়'
          : '${n(snap.subjectsThisWeek.length)} subject(s)',
      if (snap.questionsThisWeek > 0)
        bn
            ? '${n(snap.questionsThisWeek)} প্রশ্ন'
            : '${n(snap.questionsThisWeek)} questions',
      if (accuracy != null)
        bn
            ? '${n((accuracy * 100).round())}% সঠিক'
            : '${n((accuracy * 100).round())}% correct',
    ];
    final subjects = _subjectList(snap.subjectsThisWeek, bn);
    final prefix = subjects.isEmpty
        ? (bn ? 'এই সপ্তাহে: ' : 'This week: ')
        : (bn ? 'এই সপ্তাহে $subjects — ' : 'This week $subjects — ');
    return '$prefix${parts.join(' · ')}';
  }

  static String _subjectList(List<String> subjects, bool bn) {
    return subjects.take(3).map((s) => SubjectCatalog.label(s, bn)).join(', ');
  }
}

class _PlanStepTile extends StatelessWidget {
  const _PlanStepTile({
    super.key,
    required this.step,
    required this.bn,
    required this.isDark,
    required this.onTap,
  });

  final StudyPlanStep step;
  final bool bn;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (step.kind) {
      StudyPlanStepKind.start => (Icons.play_arrow_rounded, AppColors.mint),
      StudyPlanStepKind.reviseMisses => (Icons.replay_rounded, AppColors.coral),
      StudyPlanStepKind.reviseRecent => (
          Icons.history_edu_rounded,
          AppColors.indigo
        ),
      StudyPlanStepKind.newSubject => (Icons.explore_rounded, AppColors.plum),
      StudyPlanStepKind.practice => (
          Icons.sports_esports_rounded,
          AppColors.marigoldDeep
        ),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: color.withValues(alpha: isDark ? 0.22 : 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 17, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    step.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    step.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.3,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  bn
                      ? '${BanglaDigits.toBangla(step.minutes)} মিনিট'
                      : '${step.minutes} min',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Seven bars, oldest on the left; today is highlighted whether or not it has
/// activity yet, so the student sees the gap they can still fill.
class _WeekRow extends StatelessWidget {
  const _WeekRow({
    super.key,
    required this.days,
    required this.bn,
    required this.scheme,
  });

  final List<StudyDayActivity> days;
  final bool bn;
  final ColorScheme scheme;

  static const List<String> _bnWeekday = <String>[
    'সোম',
    'মঙ্গল',
    'বুধ',
    'বৃহ',
    'শুক্র',
    'শনি',
    'রবি',
  ];
  static const List<String> _enWeekday = <String>[
    'M',
    'T',
    'W',
    'T',
    'F',
    'S',
    'S',
  ];

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();
    final max = days.map((d) => d.total).fold<int>(1, (m, t) => t > m ? t : m);
    final today = days.last.day;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        for (final d in days)
          Expanded(
            child: Semantics(
              label: '${d.day.year}-${d.day.month}-${d.day.day}: ${d.total}',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    height: d.total == 0 ? 6 : 8 + 22 * (d.total / max),
                    decoration: BoxDecoration(
                      color: d.total == 0
                          ? scheme.onSurfaceVariant.withValues(alpha: 0.14)
                          : (d.day == today
                              ? AppColors.mint
                              : AppColors.indigo.withValues(alpha: 0.55)),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    bn
                        ? _bnWeekday[d.day.weekday - 1]
                        : _enWeekday[d.day.weekday - 1],
                    style: TextStyle(
                      fontSize: 10,
                      color: d.day == today
                          ? scheme.onSurface
                          : scheme.onSurfaceVariant,
                      fontWeight:
                          d.day == today ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
