import 'dart:async';

import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';

import '../models/scan_record.dart';
import '../services/teacher_services.dart';
import '../services/teacher_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/madam_art.dart';
import '../widgets/premium_gate.dart';
import 'pdf_reader_screen.dart';
import 'scan_screen.dart';
import 'welcome_video_screen.dart';

/// Home: the 3D madam hero, scan / PDF entries, subject chips, the welcome
/// video card and the premium upsell.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.onOpenTab});

  /// Lets the home cards jump to a sibling tab in [AppShell].
  final ValueChanged<int>? onOpenTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _subjectIndex = 0;

  Future<void> _openScan(BuildContext context, String subject) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => ScanScreen(subject: subject),
      ),
    );
  }

  Future<void> _openPdf(BuildContext context, String subject) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => PdfReaderScreen(subject: subject),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final strings = services.strings;
    final bool bn = services.isBangla;
    final theme = Theme.of(context);
    final String subject = strings.subjects[_subjectIndex];

    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            services.entitlement,
            services.scans,
            services.preferences,
          ]),
          builder: (BuildContext context, Widget? _) {
            final records = services.scans.records;
            final int streak = _streakDays(records);
            return ListView(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 110),
              children: <Widget>[
                PulseNoticeBanner(
                  controller: services.pulseController,
                  strings:
                      bn ? const PulseStrings.bn() : const PulseStrings.en(),
                ),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          // Admin-written headline wins; the built-in greeting
                          // is the fallback so an empty config changes nothing.
                          Text(
                            services.remoteConfig.homeTitle.isNotEmpty
                                ? services.remoteConfig.homeTitle
                                : strings.greeting,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                          Text(
                            services.remoteConfig.homeTagline.isNotEmpty
                                ? services.remoteConfig.homeTagline
                                : (bn
                                    ? 'আজ কী পড়ব?'
                                    : 'What shall we study today?'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: AppColors.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _StreakChip(count: streak, label: strings.streakLabel),
                  ],
                ),
                const SizedBox(height: 12),
                if (services.remoteConfig.notice.isNotEmpty) ...<Widget>[
                  _ConfigBanner(
                    icon: Icons.campaign_rounded,
                    colour: AppColors.marigold,
                    text: services.remoteConfig.notice,
                  ),
                  const SizedBox(height: 10),
                ],
                if (!services.remoteConfig.aiEnabled) ...<Widget>[
                  _ConfigBanner(
                    icon: Icons.pause_circle_outline_rounded,
                    colour: AppColors.coral,
                    text: services.remoteConfig.aiNotice.isNotEmpty
                        ? services.remoteConfig.aiNotice
                        : (bn
                            ? 'AI এখন বন্ধ আছে — একটু পরে আবার চেষ্টা করুন।'
                            : 'AI is paused right now — please try again shortly.'),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 6),
                _HeroCard(
                  tagline:
                      bn ? 'পড়াটা সহজ করে দিই, চলো!' : 'Let me make it easy!',
                  onTap: () => unawaited(_openScan(context, subject)),
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _ActionCard(
                        color: AppColors.indigo,
                        onColor: Colors.white,
                        icon: Icons.photo_camera_rounded,
                        label: strings.scanPage,
                        onTap: () => unawaited(_openScan(context, subject)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _ActionCard(
                        color: AppColors.marigold,
                        onColor: AppColors.ink,
                        icon: Icons.picture_as_pdf_rounded,
                        label: strings.openPdf,
                        onTap: () => unawaited(_openPdf(context, subject)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _SubjectRow(
                  subjects: strings.subjects,
                  selectedIndex: _subjectIndex,
                  onSelected: (int index) =>
                      setState(() => _subjectIndex = index),
                ),
                const SizedBox(height: 18),
                _WelcomeVideoCard(
                  label: strings.welcomeVideo,
                  onTap: () => unawaited(
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (BuildContext _) => const WelcomeVideoScreen(),
                      ),
                    ),
                  ),
                ),
                // The upsell only exists when an admin is actually selling.
                // Sheets launches free-first, so this banner is hidden unless
                // both premium_enabled and paywall_enabled are on.
                if (!services.entitlement.hasAiAccess &&
                    services.remoteConfig.paywallEnabled) ...<Widget>[
                  const SizedBox(height: 18),
                  _PremiumBanner(
                    strings: strings,
                    scansLeft: services.entitlement.scansLeftToday,
                    onTap: () => unawaited(openPremium(context)),
                  ),
                ],
                if (records.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 22),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          strings.history,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => widget.onOpenTab?.call(1),
                        child: Text(bn ? 'সব দেখুন' : 'See all'),
                      ),
                    ],
                  ),
                  ...records
                      .take(2)
                      .map((ScanRecord r) => _RecentTile(record: r)),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  /// Consecutive study days ending today, derived from the saved records.
  static int _streakDays(List<ScanRecord> records) {
    if (records.isEmpty) return 0;
    final Set<String> days = records
        .map((ScanRecord r) =>
            '${r.createdAt.year}-${r.createdAt.month}-${r.createdAt.day}')
        .toSet();
    int streak = 0;
    DateTime cursor = DateTime.now();
    while (days.contains('${cursor.year}-${cursor.month}-${cursor.day}')) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }
}

/// A one-line, admin-written banner (holiday notice, AI-paused message).
/// Deliberately plain: an admin changing copy should never restyle the screen.
class _ConfigBanner extends StatelessWidget {
  const _ConfigBanner({
    required this.icon,
    required this.colour,
    required this.text,
  });

  final IconData icon;
  final Color colour;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colour.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: AppColors.ink),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppColors.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StreakChip extends StatelessWidget {
  const _StreakChip({required this.count, required this.label});

  final int count;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.marigold.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.local_fire_department_rounded,
              size: 18, color: Color(0xFFE8892B)),
          const SizedBox(width: 4),
          Text(
            '$count $label',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.tagline, required this.onTap});

  final String tagline;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 250,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(
            colors: <Color>[Color(0xFFFFF3DC), Color(0xFFEFF1FF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: <Widget>[
            const Positioned(
              right: -10,
              bottom: -6,
              top: 8,
              child: MadamImage(pose: MadamPose.hero, fit: BoxFit.contain),
            ),
            Positioned(
              left: 18,
              top: 22,
              right: 150,
              child: Text(
                tagline,
                style: const TextStyle(
                  fontSize: 26,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: AppColors.indigo,
                ),
              ),
            ),
            Positioned(
              left: 18,
              bottom: 20,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.indigo,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.school_rounded, color: Colors.white, size: 18),
                    SizedBox(width: 6),
                    Text(
                      'AI Madam',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.color,
    required this.onColor,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Color color;
  final Color onColor;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
          child: Column(
            children: <Widget>[
              Icon(icon, color: onColor, size: 34),
              const SizedBox(height: 10),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: onColor,
                  fontWeight: FontWeight.w800,
                  fontSize: 14.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubjectRow extends StatelessWidget {
  const _SubjectRow({
    required this.subjects,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<String> subjects;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const List<IconData> _icons = <IconData>[
    Icons.calculate_rounded,
    Icons.science_rounded,
    Icons.translate_rounded,
    Icons.public_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (int i = 0; i < subjects.length; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i == subjects.length - 1 ? 0 : 8),
              child: GestureDetector(
                onTap: () => onSelected(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: selectedIndex == i
                        ? AppColors.indigo.withValues(alpha: 0.12)
                        : Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: selectedIndex == i
                          ? AppColors.indigo
                          : Colors.black.withValues(alpha: 0.06),
                    ),
                  ),
                  child: Column(
                    children: <Widget>[
                      Icon(
                        _icons[i % _icons.length],
                        size: 22,
                        color: selectedIndex == i
                            ? AppColors.indigo
                            : AppColors.inkSoft,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subjects[i],
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: selectedIndex == i
                              ? AppColors.indigo
                              : AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _WelcomeVideoCard extends StatelessWidget {
  const _WelcomeVideoCard({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(24),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.play_circle_fill_rounded,
                      color: AppColors.indigo),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  const AspectRatio(
                    aspectRatio: 16 / 9,
                    child: MadamImage(
                      pose: MadamPose.wave,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                    ),
                  ),
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.92),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.play_arrow_rounded,
                        size: 32, color: AppColors.indigo),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PremiumBanner extends StatelessWidget {
  const _PremiumBanner({
    required this.strings,
    required this.scansLeft,
    required this.onTap,
  });

  final TeacherStrings strings;
  final int scansLeft;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            colors: <Color>[AppColors.indigoDeep, AppColors.plum],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Row(
          children: <Widget>[
            const MadamImage(pose: MadamPose.keys, height: 66),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    strings.goPremium,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$scansLeft ${strings.freeLeft}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ],
        ),
      ),
    );
  }
}

class _RecentTile extends StatelessWidget {
  const _RecentTile({required this.record});

  final ScanRecord record;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppColors.mint.withValues(alpha: 0.18),
          child: Icon(
            record.source == 'pdf'
                ? Icons.picture_as_pdf_rounded
                : Icons.photo_camera_rounded,
            color: AppColors.mint,
          ),
        ),
        title: Text(
          record.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        subtitle: Text(
          record.subject.isEmpty ? record.source : record.subject,
          style: const TextStyle(fontSize: 12),
        ),
      ),
    );
  }
}
