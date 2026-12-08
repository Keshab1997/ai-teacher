import 'package:flutter/material.dart';
import 'package:smart_charts_stats_kit/smart_charts_stats_kit.dart';
import 'package:smart_streaks_gamify_kit/smart_streaks_gamify_kit.dart';

import '../models/ai_language.dart';
import '../models/scan_record.dart';
import '../services/student_profile_service.dart';
import '../services/subject_catalog.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/study_surfaces.dart';
import 'auth_screen.dart';
import 'homework_screen.dart';
import 'syllabus_screen.dart';
import 'study_memory_screen.dart';

/// Student profile: who Madam is teaching, the streak, the student's own
/// material, Madam's language and the attendance register — one card per
/// idea, in the same Warm Study Studio surfaces as the rest of the app.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const List<Color> _donutPalette = <Color>[
    AppColors.indigo,
    AppColors.mint,
    AppColors.marigoldDeep,
    AppColors.coral,
    AppColors.plum,
    AppColors.sky,
  ];

  /// Subjects shown as hero pills before a "+N" pill takes the rest.
  static const int _heroSubjectLimit = 4;

  late DateTime _month = _monthStart(StudentProfileService.indiaNow());
  bool _loaded = false;

  static DateTime _monthStart(DateTime d) => DateTime.utc(d.year, d.month, 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) TeacherScope.of(context).studentProfile.refresh();
      });
    }
  }

  Future<void> _openEditor(BuildContext context) async {
    final services = TeacherScope.of(context);
    final bool? saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StudentProfileEditor(
        service: services.studentProfile,
        bn: services.isBangla,
      ),
    );
    if (saved == true && context.mounted) {
      final bn = TeacherScope.of(context).isBangla;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            bn ? 'তোমার তথ্য সেভ হয়েছে।' : 'Your profile is saved.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final profileService = services.studentProfile;
    final listenables = <Listenable>[
      services.preferences,
      profileService,
      services.scans,
      services.homework,
      services.memory,
      if (services.streakController != null) services.streakController!,
      if (services.supabase != null) services.supabase!,
    ];
    return AnimatedBuilder(
      animation: Listenable.merge(listenables),
      builder: (context, _) {
        final bn = services.isBangla;
        final profile = profileService.profile;
        final signedIn = services.supabase?.userId != null;
        final records = services.scans.records;
        final attendance = profileService.attendance;
        final todayKey =
            StudentProfileService.dayKey(StudentProfileService.indiaNow());
        final presentToday = attendance.contains(todayKey);
        final monthPrefix =
            '${_month.year.toString().padLeft(4, '0')}-${_month.month.toString().padLeft(2, '0')}-';
        final monthCount =
            attendance.where((d) => d.startsWith(monthPrefix)).length;
        final streakController = services.streakController;
        final subjectSlices = _buildSubjectSlices(
          scans: records,
          homeworkSubjects:
              services.homework.records.map((task) => task.subject),
          bn: bn,
        );
        final canEdit =
            signedIn && profileService.configured && !profileService.busy;

        return Scaffold(
          appBar: AppBar(
            title: Text(bn ? 'আমার প্রোফাইল' : 'My profile'),
            actions: <Widget>[
              if (signedIn)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextButton.icon(
                    onPressed: canEdit ? () => _openEditor(context) : null,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(
                      profile == null
                          ? (bn ? 'তৈরি করো' : 'Set up')
                          : (bn ? 'বদলাও' : 'Edit'),
                    ),
                  ),
                ),
            ],
          ),
          body: StudyPageBackground(
            child: RefreshIndicator(
              onRefresh: profileService.refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
                children: <Widget>[
                  _profileHero(
                    context,
                    profile: profile,
                    bn: bn,
                    signedIn: signedIn,
                    presentToday: presentToday,
                    canEdit: canEdit,
                  ),
                  if (profileService.error != null && signedIn) ...<Widget>[
                    const SizedBox(height: 12),
                    _syncErrorBanner(context, profileService, bn),
                  ],
                  if (!signedIn) ...<Widget>[
                    const SizedBox(height: 12),
                    _signInCard(context, bn: bn),
                  ],
                  if (streakController != null) ...<Widget>[
                    const SizedBox(height: 14),
                    _streakBannerSection(context, streakController, bn),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: StudyStatPill(
                          label: bn ? 'সেভ করা পড়া' : 'Saved lessons',
                          value: _digits('${records.length}', bn),
                          icon: Icons.menu_book_rounded,
                          color: AppColors.indigo,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StudyStatPill(
                          label: bn ? 'এই মাসের উপস্থিতি' : 'Days this month',
                          value: _digits('$monthCount', bn),
                          icon: Icons.event_available_rounded,
                          color: AppColors.mint,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  StudySectionHeader(
                    title: bn ? 'পড়ার শর্টকাট' : 'Study shortcuts',
                    icon: Icons.bolt_rounded,
                    accentColor: AppColors.marigoldDeep,
                  ),
                  const SizedBox(height: 10),
                  _shortcutsCard(context, services: services, bn: bn),
                  const SizedBox(height: 20),
                  StudySectionHeader(
                    title: bn
                        ? 'দীপা ম্যাডামের বোঝানোর ভাষা'
                        : 'AI teaching & voice language',
                    subtitle: bn
                        ? 'অ্যাপের UI যে ভাষায় থাকুক, ম্যাডাম এই ভাষাতেই পড়া বোঝাবেন ও কথা বলবেন'
                        : 'Deepa Madam explains & speaks in this language, independent of app UI',
                    icon: Icons.translate_rounded,
                    accentColor: AppColors.indigo,
                  ),
                  const SizedBox(height: 10),
                  _aiLanguageCard(context, services: services, bn: bn),
                  if (subjectSlices.isNotEmpty ||
                      (profile?.subjects.isNotEmpty ?? false)) ...<Widget>[
                    const SizedBox(height: 20),
                    StudySectionHeader(
                      title: bn ? 'বিষয়ভিত্তিক পড়াশোনা' : 'Study by subject',
                      subtitle: bn
                          ? 'তোমার সেভ করা পড়া ও হোমওয়ার্কের ভাগ'
                          : 'Breakdown across your lessons & homework',
                      icon: Icons.pie_chart_rounded,
                      accentColor: AppColors.plum,
                    ),
                    const SizedBox(height: 10),
                    _subjectBreakdownCard(
                      context,
                      slices: subjectSlices,
                      subjects: profile?.subjects ?? const <String>[],
                      classLevel: profile?.classLevel ?? '',
                      board: profile?.board ?? '',
                      bn: bn,
                    ),
                  ],
                  const SizedBox(height: 20),
                  StudySectionHeader(
                    title: bn ? 'হাজিরা খাতা' : 'Attendance register',
                    subtitle: bn
                        ? 'যেদিনই অ্যাপে পড়বে, সেদিন নিজে থেকেই উপস্থিতি উঠবে'
                        : 'Each day you study in the app is marked automatically',
                    icon: Icons.calendar_month_rounded,
                    accentColor: AppColors.mint,
                  ),
                  const SizedBox(height: 10),
                  _attendanceCard(
                    context,
                    attendance: attendance,
                    todayKey: todayKey,
                    presentToday: presentToday,
                    monthCount: monthCount,
                    bn: bn,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Name, class, board, subjects and today's attendance — everything the
  /// student told Madam, in one place. Tapping it opens the editor.
  Widget _profileHero(
    BuildContext context, {
    required StudentProfile? profile,
    required bool bn,
    required bool signedIn,
    required bool presentToday,
    required bool canEdit,
  }) {
    final hasName = profile != null && profile.name.trim().isNotEmpty;
    final hasProfile = profile != null;
    final initial =
        hasName ? profile.name.trim().characters.first.toUpperCase() : '';

    final pills = <Widget>[];
    if (hasProfile) {
      if (profile.classLevel.isNotEmpty) {
        pills.add(
          _heroPill(
            Icons.school_outlined,
            bn
                ? 'ক্লাস ${_digits(profile.classLevel, true)}'
                : 'Class ${profile.classLevel}',
          ),
        );
      }
      if (profile.board.isNotEmpty) {
        pills.add(_heroPill(Icons.verified_outlined, profile.board));
      }
    }
    if (signedIn) {
      pills.add(
        _heroPill(
          presentToday
              ? Icons.check_circle_rounded
              : Icons.event_available_rounded,
          presentToday
              ? (bn ? 'আজ উপস্থিত ✓' : 'Present today ✓')
              : (bn ? 'আজ হাজিরা বাকি' : 'Attendance pending today'),
          highlighted: presentToday,
        ),
      );
    }
    if (hasProfile && profile.subjects.isNotEmpty) {
      for (final subject in profile.subjects.take(_heroSubjectLimit)) {
        // The subject pill is the way into that subject's textbook contents.
        pills.add(
          GestureDetector(
            key: ValueKey<String>(
              'profile-subject-toc-${SubjectCatalog.canonical(subject)}',
            ),
            behavior: HitTestBehavior.opaque,
            onTap: () => SyllabusScreen.open(
              context,
              subject: subject,
              classLevel: profile.classLevel,
              board: profile.board,
            ),
            child: _heroPill(
              StudySubjectStyle.of(subject).icon,
              SubjectCatalog.label(subject, bn),
            ),
          ),
        );
      }
      if (profile.subjects.length > _heroSubjectLimit) {
        pills.add(
          _heroPill(
            Icons.more_horiz_rounded,
            '+${_digits('${profile.subjects.length - _heroSubjectLimit}', bn)}',
          ),
        );
      }
    }

    return GestureDetector(
      key: const ValueKey<String>('profile-hero'),
      behavior: HitTestBehavior.opaque,
      onTap: canEdit ? () => _openEditor(context) : null,
      child: StudyHeroBanner(
        badge: bn ? 'আমার পড়ার জগৎ' : 'MY LEARNING SPACE',
        badgeIcon: Icons.auto_awesome_rounded,
        title: hasName
            ? profile.name
            : (bn ? 'তোমার শেখার গল্প' : 'Your learning story'),
        subtitle: hasName
            ? (bn
                ? 'প্রতিদিন একটু একটু করে এগিয়ে চলো'
                : 'Building your study habit, one calm session at a time')
            : (bn
                ? 'নাম, ক্লাস ও বিষয় জানালে পড়া আরও সহজ হবে'
                : 'Add your class and subjects for explanations tuned to your level'),
        trailing: Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[AppColors.marigold, AppColors.marigoldDeep],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.35),
              width: 1.5,
            ),
          ),
          alignment: Alignment.center,
          child: hasName
              ? Text(
                  initial,
                  style: const TextStyle(
                    color: Color(0xFF1F1606),
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                )
              : const Icon(
                  Icons.school_rounded,
                  color: Color(0xFF1F1606),
                  size: 28,
                ),
        ),
        bottom: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (pills.isNotEmpty)
              Wrap(spacing: 8, runSpacing: 8, children: pills),
            if (signedIn && !hasProfile) ...<Widget>[
              if (pills.isNotEmpty) const SizedBox(height: 14),
              FilledButton.icon(
                key: const ValueKey<String>('profile-set-up'),
                onPressed: canEdit ? () => _openEditor(context) : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.marigold,
                  foregroundColor: const Color(0xFF1F1606),
                ),
                icon: const Icon(Icons.edit_note_rounded),
                label: Text(
                  bn ? 'আমার প্রোফাইল তৈরি করো' : 'Set up my profile',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _heroPill(IconData icon, String label, {bool highlighted = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: highlighted
            ? AppColors.mint.withValues(alpha: 0.25)
            : Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: highlighted
              ? AppColors.mint.withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            icon,
            size: 14,
            color: highlighted ? const Color(0xFF8EF0D6) : Colors.white,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Guests keep nothing between installs: one line, one button, said once.
  Widget _signInCard(BuildContext context, {required bool bn}) {
    final cs = Theme.of(context).colorScheme;
    return StudySurfaceCard(
      key: const ValueKey<String>('profile-sign-in'),
      accentColor: AppColors.plum,
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        children: <Widget>[
          const StudyIconBadge(
            icon: Icons.cloud_off_rounded,
            color: AppColors.plum,
            size: 38,
            iconSize: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              bn
                  ? 'অতিথি মোডে আছো — প্রোফাইল ও হাজিরা সেভ রাখতে সাইন ইন করো।'
                  : "You're in guest mode. Sign in to keep your profile and attendance.",
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
          ),
          TextButton(
            key: const ValueKey<String>('profile-sign-in-btn'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AuthScreen()),
            ),
            child: Text(bn ? 'সাইন ইন' : 'Sign in'),
          ),
        ],
      ),
    );
  }

  Widget _streakBannerSection(
    BuildContext context,
    StreakController controller,
    bool bn,
  ) {
    final double scale = MediaQuery.textScalerOf(context).scale(1.0);
    final double minNeeded = 320.0 * (scale > 1.0 ? scale : 1.0);
    return StudySurfaceCard(
      key: const ValueKey<String>('profile-streak'),
      padding: const EdgeInsets.all(10),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final Widget banner = StreakBannerCard(
            controller: controller,
            strings: bn ? const StreakStrings.bn() : const StreakStrings.en(),
          );
          if (constraints.maxWidth >= minNeeded) return banner;
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: SizedBox(width: minNeeded, child: banner),
          );
        },
      ),
    );
  }

  static String _shortChartLabel(String label, int maxChars) {
    final trimmed = label.trim();
    final chars = trimmed.characters;
    if (chars.length <= maxChars) return trimmed;
    return '${chars.take(maxChars - 1).toString().trimRight()}…';
  }

  List<ChartSliceDatum> _buildSubjectSlices({
    required List<ScanRecord> scans,
    required Iterable<String> homeworkSubjects,
    required bool bn,
  }) {
    final counts = <String, int>{};
    void addSubject(String raw) {
      final canonical = SubjectCatalog.canonical(raw);
      final key = canonical.isEmpty ? '__other__' : canonical;
      counts[key] = (counts[key] ?? 0) + 1;
    }

    for (final scan in scans) {
      addSubject(scan.subject);
    }
    for (final subject in homeworkSubjects) {
      addSubject(subject);
    }
    if (counts.isEmpty) return const <ChartSliceDatum>[];

    final sorted = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) return byCount;
        return a.key.compareTo(b.key);
      });

    String displayName(String key) => key == '__other__'
        ? (bn ? 'অন্যান্য' : 'Other')
        : SubjectCatalog.label(key, bn);

    return List<ChartSliceDatum>.generate(sorted.length, (int index) {
      final entry = sorted[index];
      return ChartSliceDatum(
        label: _shortChartLabel(displayName(entry.key), 12),
        value: entry.value.toDouble(),
        color: _donutPalette[index % _donutPalette.length],
      );
    });
  }

  Widget _subjectBreakdownCard(
    BuildContext context, {
    required List<ChartSliceDatum> slices,
    required List<String> subjects,
    required String classLevel,
    required String board,
    required bool bn,
  }) {
    final double scale = MediaQuery.textScalerOf(context).scale(1.0);
    final int maxUnits = slices.fold<int>(
      0,
      (int prev, ChartSliceDatum s) =>
          s.label.length > prev ? s.label.length : prev,
    );
    final double estimatedLabelWidth = (maxUnits + 6) * 13.0 + 32;
    final double baseNeeded =
        estimatedLabelWidth > 280 ? estimatedLabelWidth : 280.0;
    final double minNeeded = baseNeeded * (scale > 1.0 ? scale : 1.0);

    return StudySurfaceCard(
      key: const ValueKey<String>('profile-subject-breakdown'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (slices.isNotEmpty)
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final Widget chart = SmartDonutChart(
                  slices: slices,
                  size: 148,
                  strokeWidth: 20,
                  currencySymbol: '',
                  bangla: bn,
                  strings: bn ? const ChartStrings.bn() : const ChartStrings(),
                );
                if (constraints.maxWidth >= minNeeded) return chart;
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: SizedBox(width: minNeeded, child: chart),
                );
              },
            ),
          if (subjects.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                for (final subject in subjects)
                  ActionChip(
                    key: ValueKey<String>(
                      'profile-subject-index-${SubjectCatalog.canonical(subject)}',
                    ),
                    avatar: Icon(StudySubjectStyle.of(subject).icon, size: 16),
                    label: Text(SubjectCatalog.label(subject, bn)),
                    onPressed: () => SyllabusScreen.open(
                      context,
                      subject: subject,
                      classLevel: classLevel,
                      board: board,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _syncErrorBanner(
    BuildContext context,
    StudentProfileService service,
    bool bn,
  ) {
    return StudySurfaceCard(
      accentColor: AppColors.coral,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: <Widget>[
          const StudyIconBadge(
            icon: Icons.cloud_off_rounded,
            color: AppColors.coral,
            size: 38,
            iconSize: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              bn
                  ? 'এখন সার্ভারের সাথে প্রোফাইল মেলানো যায়নি। নিচে টেনে আবার চেষ্টা করো।'
                  : 'Could not sync your profile right now. Pull down to try again.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          TextButton(
            onPressed: service.refresh,
            child: Text(bn ? 'আবার চেষ্টা' : 'Retry'),
          ),
        ],
      ),
    );
  }

  /// The two places that hold the student's own work and are not a tab of
  /// their own: Madam's notes and the homework sets.
  Widget _shortcutsCard(
    BuildContext context, {
    required TeacherServices services,
    required bool bn,
  }) {
    final cs = Theme.of(context).colorScheme;
    final notes = services.memory.records.length;
    final homework = services.homework.records.length;

    Widget row({
      required String key,
      required IconData icon,
      required Color color,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) {
      return ListTile(
        key: ValueKey<String>(key),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: StudyIconBadge(icon: icon, color: color),
        title: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        subtitle: Text(
          subtitle,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      );
    }

    return StudySurfaceCard(
      key: const ValueKey<String>('profile-shortcuts'),
      padding: EdgeInsets.zero,
      child: Column(
        children: <Widget>[
          row(
            key: 'profile-memory',
            icon: Icons.psychology_outlined,
            color: AppColors.plum,
            title: bn ? 'দীপা ম্যাডাম যা মনে রেখেছেন' : 'What Madam remembers',
            subtitle: notes == 0
                ? (bn
                    ? 'এখনো কোনো পড়ার নোট মনে রাখা হয়নি'
                    : 'No study notes yet')
                : (bn
                    ? '${_digits('$notes', true)}টি পড়ার নোট'
                    : '$notes study notes'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                  builder: (_) => const StudyMemoryScreen()),
            ),
          ),
          const Divider(height: 1, indent: 66, endIndent: 14),
          row(
            key: 'profile-homework',
            icon: Icons.assignment_turned_in_rounded,
            color: AppColors.marigoldDeep,
            title: bn ? 'আমার হোমওয়ার্ক' : 'My homework',
            subtitle: homework == 0
                ? (bn
                    ? 'হোমওয়ার্ক তৈরি হলে এখানে দেখা যাবে'
                    : 'Practice sets you generate appear here')
                : (bn
                    ? '${_digits('$homework', true)}টি অনুশীলন সেট'
                    : '$homework practice sets'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const HomeworkScreen()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _attendanceCard(
    BuildContext context, {
    required Set<String> attendance,
    required String todayKey,
    required bool presentToday,
    required int monthCount,
    required bool bn,
  }) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final currentMonth = _monthStart(StudentProfileService.indiaNow());
    final canGoNext = _month.isBefore(currentMonth);
    final daysInMonth = DateTime.utc(_month.year, _month.month + 1, 0).day;
    final firstWeekday = _month.weekday % 7; // Sunday = 0
    final weekdays = bn
        ? const <String>['র', 'সো', 'ম', 'বু', 'বৃ', 'শু', 'শ']
        : const <String>['S', 'M', 'T', 'W', 'T', 'F', 'S'];

    return StudySurfaceCard(
      key: const ValueKey<String>('profile-attendance'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton.filledTonal(
                key: const ValueKey<String>('attendance-prev-month'),
                onPressed: () => setState(() {
                  _month = DateTime.utc(_month.year, _month.month - 1, 1);
                }),
                icon: const Icon(Icons.chevron_left_rounded),
                tooltip: bn ? 'আগের মাস' : 'Previous month',
                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                padding: EdgeInsets.zero,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  children: <Widget>[
                    Text(
                      _monthLabel(_month, bn),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      bn
                          ? '${_digits('$monthCount', true)} দিন উপস্থিত'
                          : '$monthCount days present',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: AppColors.mint,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                key: const ValueKey<String>('attendance-next-month'),
                onPressed: canGoNext
                    ? () => setState(() {
                          _month =
                              DateTime.utc(_month.year, _month.month + 1, 1);
                        })
                    : null,
                icon: const Icon(Icons.chevron_right_rounded),
                tooltip: bn ? 'পরের মাস' : 'Next month',
                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: weekdays
                .map(
                  (String d) => Expanded(
                    child: Center(
                      child: Text(
                        d,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: firstWeekday + daysInMonth,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
            ),
            itemBuilder: (context, index) {
              if (index < firstWeekday) return const SizedBox.shrink();
              final day = index - firstWeekday + 1;
              final key =
                  '${_month.year.toString().padLeft(4, '0')}-${_month.month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
              final present = attendance.contains(key);
              final isToday = key == todayKey;
              final bg = present
                  ? AppColors.mint
                  : isToday
                      ? AppColors.indigo.withValues(alpha: dark ? 0.28 : 0.12)
                      : Colors.transparent;
              final fg = present
                  ? Colors.white
                  : isToday
                      ? (dark ? const Color(0xFFC5CEFF) : AppColors.indigo)
                      : cs.onSurface;
              return Semantics(
                label:
                    '$day ${present ? 'present' : 'no record'}${isToday ? ', today' : ''}',
                child: Container(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(11),
                    border: isToday && !present
                        ? Border.all(
                            color: AppColors.marigold,
                            width: 1.6,
                          )
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _digits('$day', bn),
                      style: TextStyle(
                        color: fg,
                        fontWeight: present || isToday
                            ? FontWeight.w800
                            : FontWeight.w500,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _openAiLanguageSheet(
    BuildContext context,
    TeacherServices services,
  ) async {
    final String? chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _AiLanguagePickerSheet(
        selectedCode: services.preferences.aiLanguage,
        uiIsBangla: services.isBangla,
      ),
    );
    if (chosen != null) {
      await services.preferences.setAiLanguage(chosen);
    }
  }

  Widget _aiLanguageCard(
    BuildContext context, {
    required TeacherServices services,
    required bool bn,
  }) {
    final cs = Theme.of(context).colorScheme;
    final storedCode = services.preferences.aiLanguage;
    final active = services.aiLanguage;
    final quickCodes = <String>{
      ...AiLanguages.quickChipCodes,
      storedCode,
    }.toList();

    return StudySurfaceCard(
      key: const ValueKey<String>('profile-ai-language-card'),
      accentColor: AppColors.indigo,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const StudyIconBadge(
                icon: Icons.record_voice_over_rounded,
                color: AppColors.indigo,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      bn
                          ? 'এখন কথা ও ব্যাখ্যা হচ্ছে:'
                          : 'Currently teaching in:',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      storedCode == AiLanguages.autoCode
                          ? '${active.displayLabel(isBangla: bn)} (${bn ? 'স্বয়ংক্রিয়' : 'Auto'})'
                          : active.displayLabel(isBangla: bn),
                      key: const ValueKey<String>('profile-active-ai-language'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey<String>('open-ai-language-sheet'),
                tooltip: bn ? 'সব ভাষা দেখো' : 'Browse all languages',
                onPressed: () => _openAiLanguageSheet(context, services),
                icon: const Icon(Icons.public_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final code in quickCodes)
                Builder(
                  builder: (context) {
                    final opt = AiLanguages.byCode(code);
                    final isSelected = storedCode == opt.code;
                    return ChoiceChip(
                      key: ValueKey<String>('ai-lang-chip-${opt.code}'),
                      selected: isSelected,
                      label: Text(
                        opt.code == AiLanguages.autoCode
                            ? (bn ? 'অটো (UI)' : 'Auto (UI)')
                            : opt.nativeName,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onSelected: (_) =>
                          services.preferences.setAiLanguage(opt.code),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _monthLabel(DateTime d, bool bn) {
    const enMonths = <String>[
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    const bnMonths = <String>[
      'জানুয়ারি',
      'ফেব্রুয়ারি',
      'মার্চ',
      'এপ্রিল',
      'মে',
      'জুন',
      'জুলাই',
      'আগস্ট',
      'সেপ্টেম্বর',
      'অক্টোবর',
      'নভেম্বর',
      'ডিসেম্বর',
    ];
    final m = (bn ? bnMonths : enMonths)[d.month - 1];
    return '$m ${_digits('${d.year}', bn)}';
  }

  static String _digits(String s, bool bn) {
    if (!bn) return s;
    const bnDigits = <String>['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    return s.replaceAllMapped(
      RegExp(r'[0-9]'),
      (Match m) => bnDigits[int.parse(m.group(0)!)],
    );
  }
}

/// Guided student profile editor sheet styled in Warm Study Studio surfaces.
class StudentProfileEditor extends StatefulWidget {
  const StudentProfileEditor({
    super.key,
    required this.service,
    required this.bn,
  });

  final StudentProfileService service;
  final bool bn;

  @override
  State<StudentProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<StudentProfileEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.service.profile?.name);
  late final _class =
      TextEditingController(text: widget.service.profile?.classLevel);
  late final _board =
      TextEditingController(text: widget.service.profile?.board);
  final _custom = TextEditingController();
  late String? _grade = SubjectCatalog.gradeOf(_class.text)?.toString() ??
      (_class.text.isEmpty ? null : 'other');
  late String? _selectedBoard =
      SubjectCatalog.boards.contains(_board.text.trim().toUpperCase())
          ? _board.text.trim().toUpperCase()
          : (_board.text.isEmpty ? null : 'other');
  late final Set<String> _selected = <String>{
    ...(widget.service.profile?.subjects ?? <String>[])
        .map(SubjectCatalog.canonical),
  };
  bool _saving = false;
  bool _failed = false;
  String? _customError;

  @override
  void dispose() {
    _name.dispose();
    _class.dispose();
    _board.dispose();
    _custom.dispose();
    super.dispose();
  }

  bool _addCustom() {
    final values = _custom.text
        .split(RegExp(r'[,，،\n]'))
        .map(SubjectCatalog.canonical)
        .where((s) => s.isNotEmpty)
        .toList();
    final added = <String>[];
    for (final value in values) {
      if (!_selected.any((s) => s.toLowerCase() == value.toLowerCase()) &&
          !added.any((s) => s.toLowerCase() == value.toLowerCase())) {
        added.add(value);
      }
    }
    if (values.any((s) => s.length > 60) ||
        _selected.length + added.length > 20) {
      setState(
        () => _customError = widget.bn
            ? 'সর্বোচ্চ ২০টি বিষয়; প্রতিটির নাম ৬০ অক্ষরের মধ্যে দাও।'
            : 'Up to 20 subjects, each no longer than 60 characters.',
      );
      return false;
    }
    setState(() {
      _selected.addAll(added);
      _custom.clear();
      _customError = null;
    });
    return true;
  }

  Future<void> _save() async {
    if (!_addCustom() || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final ok = await widget.service.save(
      StudentProfile(
        name: _name.text.trim(),
        classLevel: _grade == 'other' ? _class.text.trim() : _grade!,
        board: _selectedBoard == 'other' ? _board.text.trim() : _selectedBoard!,
        subjects: _selected.toList(),
      ),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bn = widget.bn;
    final suggestions = SubjectCatalog.suggestions(
      _selectedBoard == 'other' ? _board.text : (_selectedBoard ?? ''),
      _grade == 'other' ? _class.text : (_grade ?? ''),
    );
    final options = <String>{...suggestions, ..._selected}.toList();
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: dark ? AppColors.darkCanvas : AppColors.cream,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                StudyHeroBanner(
                  badge: bn ? 'তোমার জন্যই' : 'MADE FOR YOU',
                  badgeIcon: Icons.auto_awesome_rounded,
                  title: bn
                      ? 'তোমার শেখা, তোমার মতো।'
                      : 'Your learning. Your way.',
                  subtitle: bn
                      ? 'দীপা সরকারকে তোমার পড়াশোনার পরিচয় দাও।'
                      : 'Help Deepa Sarkar get to know your classroom.',
                ),
                const SizedBox(height: 18),
                StudySectionHeader(
                  title: bn ? '০১ · তোমার পরিচয়' : '01 · Your classroom',
                  icon: Icons.badge_outlined,
                  accentColor: AppColors.indigo,
                ),
                const SizedBox(height: 10),
                StudySurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _field(_name, bn ? 'তোমার নাম' : 'Your name', 80),
                      DropdownButtonFormField<String>(
                        key: const ValueKey<String>('profile-class'),
                        initialValue: _grade,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: bn ? 'ক্লাস' : 'Class / grade',
                        ),
                        items: <DropdownMenuItem<String>>[
                          for (int i = 1; i <= 12; i++)
                            DropdownMenuItem<String>(
                              value: '$i',
                              child: Text('${bn ? 'ক্লাস' : 'Class'} $i'),
                            ),
                          DropdownMenuItem<String>(
                            value: 'other',
                            child: Text(
                              bn
                                  ? 'অন্য ক্লাস / নিজে লিখব'
                                  : 'Other / enter manually',
                            ),
                          ),
                        ],
                        onChanged: _saving
                            ? null
                            : (String? value) => setState(() => _grade = value),
                        validator: (String? value) => value == null
                            ? (bn ? 'ক্লাস বেছে নাও' : 'Choose your class')
                            : null,
                      ),
                      const SizedBox(height: 14),
                      if (_grade == 'other')
                        _field(
                          _class,
                          bn ? 'তোমার ক্লাস লিখো' : 'Enter your class',
                          40,
                          refresh: true,
                        ),
                      DropdownButtonFormField<String>(
                        key: const ValueKey<String>('profile-board'),
                        initialValue: _selectedBoard,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: bn ? 'বোর্ড' : 'Education board',
                        ),
                        items: <DropdownMenuItem<String>>[
                          ...SubjectCatalog.boards.map(
                            (String s) => DropdownMenuItem<String>(
                              value: s,
                              child: Text(s),
                            ),
                          ),
                          DropdownMenuItem<String>(
                            value: 'other',
                            child: Text(
                              bn
                                  ? 'অন্য বোর্ড / নিজে লিখব'
                                  : 'Other / enter manually',
                            ),
                          ),
                        ],
                        onChanged: _saving
                            ? null
                            : (String? value) =>
                                setState(() => _selectedBoard = value),
                        validator: (String? value) => value == null
                            ? (bn ? 'বোর্ড বেছে নাও' : 'Choose your board')
                            : null,
                      ),
                      const SizedBox(height: 14),
                      if (_selectedBoard == 'other')
                        _field(
                          _board,
                          bn ? 'তোমার বোর্ড লিখো' : 'Enter your board',
                          80,
                          refresh: true,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                StudySectionHeader(
                  title: bn ? '০২ · তোমার বিষয়গুলো' : '02 · Your subjects',
                  subtitle: bn
                      ? 'বিষয়গুলো টিক দাও (${_selected.length}/২০)'
                      : 'Choose your subjects (${_selected.length}/20)',
                  icon: Icons.menu_book_rounded,
                  accentColor: AppColors.mint,
                ),
                const SizedBox(height: 10),
                StudySurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        bn
                            ? 'তোমার ক্লাস ও বোর্ডের জন্য প্রস্তাব — যেগুলো পড়ো, শুধু সেগুলো টিক দাও।'
                            : 'Suggested for your class and board — tick only the subjects you study.',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                      if (suggestions.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            bn
                                ? 'এই ক্লাস/বোর্ডের তালিকা নেই। নিচে নিজের বিষয় যোগ করো।'
                                : 'No preset for this class/board yet. Add your subjects below.',
                            style: TextStyle(
                              color: colors.primary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      FormField<int>(
                        validator: (_) => _selected.isEmpty
                            ? (bn
                                ? 'অন্তত একটি বিষয় বেছে নাও বা যোগ করো'
                                : 'Choose or add at least one subject')
                            : null,
                        builder: (FormFieldState<int> state) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: options
                                  .map(
                                    (String subject) => FilterChip(
                                      avatar: _selected.contains(subject)
                                          ? null
                                          : const Icon(
                                              Icons.menu_book_rounded,
                                              size: 16,
                                            ),
                                      selectedColor: AppColors.indigo,
                                      checkmarkColor: Colors.white,
                                      backgroundColor:
                                          colors.surfaceContainerLow,
                                      side: BorderSide(
                                        color: _selected.contains(subject)
                                            ? AppColors.indigo
                                            : colors.outlineVariant,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      labelStyle: TextStyle(
                                        color: _selected.contains(subject)
                                            ? Colors.white
                                            : colors.onSurface,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      label: Text(
                                        SubjectCatalog.label(subject, bn),
                                      ),
                                      selected: _selected.contains(subject),
                                      onSelected: _saving
                                          ? null
                                          : (bool selected) => setState(() {
                                                if (!selected) {
                                                  _selected.remove(subject);
                                                } else if (_selected.length <
                                                    20) {
                                                  _selected.add(subject);
                                                } else {
                                                  _customError = bn
                                                      ? 'সর্বোচ্চ ২০টি বিষয় বেছে নিতে পারো।'
                                                      : 'Choose up to 20 subjects.';
                                                }
                                              }),
                                    ),
                                  )
                                  .toList(),
                            ),
                            if (state.hasError)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  state.errorText!,
                                  style: TextStyle(
                                    color: colors.error,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                StudySurfaceCard(
                  accentColor: AppColors.indigo,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const StudyIconBadge(
                            icon: Icons.add_circle_outline_rounded,
                            color: AppColors.indigo,
                            size: 36,
                            iconSize: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              bn
                                  ? 'তালিকায় নেই? নিজের বিষয় যোগ করো'
                                  : 'Not listed? Add your own subject',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey<String>('custom-subject'),
                        controller: _custom,
                        enabled: !_saving,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _addCustom(),
                        decoration: InputDecoration(
                          hintText: bn
                              ? 'যেমন: সংস্কৃত, Music'
                              : 'e.g. Sanskrit, Music',
                          errorText: _customError,
                          suffixIcon: IconButton(
                            tooltip: bn ? 'বিষয় যোগ করো' : 'Add subject',
                            onPressed: _saving ? null : _addCustom,
                            icon: const Icon(Icons.add_circle_outline_rounded),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_failed) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    bn
                        ? 'সেভ হয়নি। সংযোগ ও বিষয়গুলো দেখে আবার চেষ্টা করো।'
                        : 'Not saved. Check your connection and subjects, then retry.',
                    style: TextStyle(
                      color: colors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton.icon(
                  icon: const Icon(Icons.check_circle_outline_rounded),
                  onPressed: _saving ? null : _save,
                  label: Text(
                    _saving
                        ? (bn ? 'সেভ হচ্ছে…' : 'Saving…')
                        : (bn ? 'সেভ করো' : 'Save profile'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    int max, {
    bool refresh = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: controller,
          enabled: !_saving,
          maxLength: max,
          onChanged: refresh ? (_) => setState(() {}) : null,
          decoration: InputDecoration(labelText: label, counterText: ''),
          validator: (String? value) => value == null || value.trim().isEmpty
              ? (widget.bn ? 'এই তথ্যটি দাও' : 'Required')
              : null,
        ),
      );
}

class _AiLanguagePickerSheet extends StatefulWidget {
  const _AiLanguagePickerSheet({
    required this.selectedCode,
    required this.uiIsBangla,
  });

  final String selectedCode;
  final bool uiIsBangla;

  @override
  State<_AiLanguagePickerSheet> createState() => _AiLanguagePickerSheetState();
}

class _AiLanguagePickerSheetState extends State<_AiLanguagePickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final bn = widget.uiIsBangla;
    final cs = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final filtered = AiLanguages.supported.where((opt) {
      if (q.isEmpty) return true;
      return opt.nativeName.toLowerCase().contains(q) ||
          opt.englishName.toLowerCase().contains(q) ||
          opt.banglaName.toLowerCase().contains(q) ||
          opt.code.toLowerCase().contains(q);
    }).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      builder: (context, scrollController) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              bn
                  ? 'দীপা ম্যাডাম কোন ভাষায় বোঝাবেন?'
                  : 'Choose AI teaching & voice language',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              bn
                  ? 'অ্যাপের UI ইংরেজি বা বাংলা যাই হোক, ম্যাডাম তোমার বেছে নেওয়া ভাষায় পড়া বোঝাবেন, হোমওয়ার্ক দেবেন এবং ভয়েসে কথা বলবেন।'
                  : 'App menus stay in your UI language while Deepa Madam teaches, writes homework, and speaks in this language.',
              style: TextStyle(
                fontSize: 12.5,
                color: cs.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey<String>('ai-language-search'),
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: bn
                    ? 'ভাষা খুঁজুন (বাংলা, Hindi, Español...)'
                    : 'Search language (বাংলা, Hindi, Español...)',
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                controller: scrollController,
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final opt = filtered[index];
                  final selected = opt.code == widget.selectedCode;
                  return StudySurfaceCard(
                    key: ValueKey<String>('ai-lang-option-${opt.code}'),
                    accentColor: selected ? AppColors.mint : null,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    onTap: () => Navigator.of(context).pop(opt.code),
                    child: Row(
                      children: <Widget>[
                        StudyIconBadge(
                          icon: opt.code == AiLanguages.autoCode
                              ? Icons.auto_awesome_rounded
                              : Icons.translate_rounded,
                          color: selected ? AppColors.mint : AppColors.indigo,
                          size: 38,
                          iconSize: 18,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                opt.displayLabel(isBangla: bn),
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: cs.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                bn ? opt.regionLabelBn : opt.regionLabelEn,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (selected)
                          const Icon(
                            Icons.check_circle_rounded,
                            color: AppColors.mint,
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
