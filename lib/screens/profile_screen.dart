import 'dart:async';

import 'package:flutter/material.dart';

import '../services/student_profile_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import 'auth_screen.dart';
import 'history_screen.dart';
import '../widgets/clay_icon.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  DateTime _month = StudentProfileService.indiaNow();

  Future<void> _edit() async {
    final services = TeacherScope.of(context);
    final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _ProfileEditor(
            service: services.studentProfile, bn: services.isBangla));
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(services.isBangla
              ? 'তোমার তথ্য Supabase-এ সেভ হয়েছে।'
              : 'Your profile is saved to the cloud.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final bn = services.isBangla;
    final store = services.studentProfile;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(bn ? 'আমার প্রোফাইল' : 'My profile'),
        actions: <Widget>[
          IconButton(
              tooltip: bn ? 'তথ্য বদলাও' : 'Edit details',
              onPressed: !store.configured || store.busy ? null : _edit,
              icon: const Icon(Icons.edit_outlined)),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[store, services.scans]),
          builder: (context, _) {
            final profile = store.profile;
            final now = StudentProfileService.indiaNow();
            final prefix =
                '${_month.year}-${_month.month.toString().padLeft(2, '0')}-';
            final count =
                store.attendance.where((day) => day.startsWith(prefix)).length;
            final today =
                store.attendance.contains(StudentProfileService.dayKey(now));
            final hasName = profile?.name.isNotEmpty ?? false;
            return RefreshIndicator(
                onRefresh: () async {
                  await Future.wait(<Future<void>>[
                    store.refresh(),
                    services.scans.refresh()
                  ]);
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
                  children: <Widget>[
                    Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          gradient: const LinearGradient(
                              colors: <Color>[
                                AppColors.indigoDeep,
                                AppColors.indigo,
                                Color(0xFF6253B5)
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight)),
                      child: Stack(children: <Widget>[
                        Positioned(
                            right: -34,
                            top: -36,
                            child: _orb(
                                152, Colors.white.withValues(alpha: 0.05))),
                        Positioned(
                            right: 18,
                            top: 26,
                            child: _orb(64,
                                AppColors.marigold.withValues(alpha: 0.14))),
                        Padding(
                            padding: const EdgeInsets.all(22),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Container(
                                            width: 64,
                                            height: 64,
                                            decoration: BoxDecoration(
                                                color: const Color(0xFFFFE9AC),
                                                borderRadius:
                                                    BorderRadius.circular(22),
                                                border: Border.all(
                                                    color: Colors.white
                                                        .withValues(alpha: 0.4),
                                                    width: 3)),
                                            alignment: Alignment.center,
                                            child: hasName
                                                ? Text(
                                                    profile!
                                                        .name.characters.first
                                                        .toUpperCase(),
                                                    style: const TextStyle(
                                                        color: AppColors
                                                            .indigoDeep,
                                                        fontSize: 28,
                                                        fontWeight:
                                                            FontWeight.w800))
                                                : const Icon(
                                                    Icons.school_rounded,
                                                    size: 32,
                                                    color:
                                                        AppColors.indigoDeep)),
                                        const Spacer(),
                                        Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 6),
                                            decoration: BoxDecoration(
                                                color: Colors.white
                                                    .withValues(alpha: 0.12),
                                                borderRadius:
                                                    BorderRadius.circular(20)),
                                            child: Text(
                                                bn
                                                    ? 'আমার পড়ার জগৎ'
                                                    : 'MY LEARNING SPACE',
                                                style: const TextStyle(
                                                    color: Color(0xFFFFE6A0),
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w800,
                                                    letterSpacing: 0.8))),
                                      ]),
                                  const SizedBox(height: 18),
                                  Text(
                                      hasName
                                          ? profile!.name
                                          : (bn
                                              ? 'তোমার শেখার গল্প'
                                              : 'Your learning story'),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 26,
                                          height: 1.2,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.7)),
                                  const SizedBox(height: 8),
                                  Text(
                                      hasName
                                          ? (bn
                                              ? 'ছোট ছোট পদক্ষেপে, প্রতিদিন একটু এগিয়ে।'
                                              : 'Small steps. A little more confident, every day.')
                                          : (bn
                                              ? 'তোমার পরিচয় দাও। দীপা সরকার তোমার মতো করে পড়াবেন।'
                                              : 'Make it yours. Let Deepa Sarkar teach your way.'),
                                      style: const TextStyle(
                                          color: Color(0xFFE1DFFF),
                                          fontSize: 12,
                                          height: 1.5)),
                                  const SizedBox(height: 20),
                                  Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: <Widget>[
                                        _heroChip(
                                            Icons.school_outlined,
                                            profile?.classLevel.isNotEmpty ==
                                                    true
                                                ? '${bn ? 'ক্লাস' : 'Class'} ${profile!.classLevel}'
                                                : (bn
                                                    ? 'ক্লাস যোগ করো'
                                                    : 'Add your class')),
                                        _heroChip(
                                            Icons.verified_outlined,
                                            profile?.board.isNotEmpty == true
                                                ? profile!.board
                                                : (bn
                                                    ? 'বোর্ড যোগ করো'
                                                    : 'Add your board')),
                                      ]),
                                ])),
                      ]),
                    ),
                    const SizedBox(height: 18),
                    Row(children: <Widget>[
                      Expanded(
                          child: _metric(
                              Icons.menu_book_rounded,
                              '${profile?.subjects.length ?? 0}',
                              bn ? 'আমার বিষয়' : 'Subjects',
                              const Color(0xFFE8E7FF),
                              AppColors.indigo)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: _metric(
                              Icons.event_available_rounded,
                              '$count',
                              bn ? 'এই মাসে উপস্থিত' : 'Visits this month',
                              const Color(0xFFFFEDBA),
                              AppColors.indigoDeep)),
                    ]),
                    const SizedBox(height: 24),
                    _heading(context, bn ? 'আমার পড়াশোনা' : 'My study details',
                        Icons.auto_stories_rounded),
                    const SizedBox(height: 12),
                    Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                                color: colors.outlineVariant
                                    .withValues(alpha: 0.6))),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Text(bn ? 'আমার বিষয়গুলো' : 'What I’m learning',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14)),
                              const SizedBox(height: 12),
                              if (profile?.subjects.isNotEmpty == true)
                                Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: profile!.subjects
                                        .map((subject) => Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 12, vertical: 9),
                                            decoration: BoxDecoration(
                                                color: colors.primaryContainer
                                                    .withValues(alpha: 0.6),
                                                borderRadius:
                                                    BorderRadius.circular(12)),
                                            child: Text(subject,
                                                style: TextStyle(
                                                    color: colors
                                                        .onPrimaryContainer,
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 12))))
                                        .toList())
                              else
                                Text(
                                    bn ? 'কোন বিষয়গুলো পড়ো? যোগ করলে ব্যাখ্যা আরও মানানসই হবে।' : 'Add your subjects for explanations that fit your classroom.',
                                    style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12, height: 1.5)),
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                  onPressed: !store.configured || store.busy
                                      ? null
                                      : _edit,
                                  icon:
                                      const Icon(Icons.tune_rounded, size: 18),
                                  label: Text(bn
                                      ? 'নিজের তথ্য দাও / বদলাও'
                                      : 'Add / edit my details')),
                            ])),
                    if (store.busy) ...<Widget>[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator()
                    ],
                    const SizedBox(height: 24),
                    _heading(context, bn ? 'সেভ করা পড়াশোনা' : 'Saved learning',
                        Icons.bookmarks_rounded),
                    const SizedBox(height: 12),
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Text(
                                      bn
                                          ? 'AI chat-এ নিজে Save করলে শুধু সেই পাঠগুলোই এখানে থাকবে।'
                                          : 'Only lessons you explicitly save from AI chat appear here.',
                                      style: TextStyle(
                                          color: colors.onSurfaceVariant,
                                          fontSize: 12,
                                          height: 1.5)),
                                  const SizedBox(height: 10),
                                  if (services.scans.busy)
                                    const LinearProgressIndicator(),
                                  if (services.scans.records.isEmpty)
                                    Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 16),
                                        child: Text(
                                            bn
                                                ? 'এখনও কোনো পাঠ সেভ করোনি।'
                                                : 'No saved lessons yet.',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700))),
                                  ...services.scans.records
                                      .take(2)
                                      .map((record) => ListTile(
                                            contentPadding: EdgeInsets.zero,
                                            leading: const ClayIcon('books',
                                                size: 36),
                                            title: Text(record.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 13)),
                                            subtitle: Text(
                                                lessonMetadata(record, bn),
                                                style: const TextStyle(
                                                    fontSize: 11)),
                                            trailing:
                                                const Icon(Icons.chevron_right),
                                            onTap: () => unawaited(Navigator.of(
                                                    context)
                                                .push<void>(
                                                    MaterialPageRoute<void>(
                                                        builder: (_) =>
                                                            SavedLessonScreen(
                                                                record:
                                                                    record)))),
                                          )),
                                  OutlinedButton.icon(
                                      onPressed: () => unawaited(
                                          Navigator.of(context).push<void>(
                                              MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      const HistoryScreen()))),
                                      icon: const Icon(Icons.search_rounded,
                                          size: 18),
                                      label: Text(bn
                                          ? 'সব পাঠ দেখো / খোঁজো'
                                          : 'Browse & search lessons')),
                                ]))),
                    const SizedBox(height: 24),
                    _heading(
                        context,
                        bn ? 'হাজিরা খাতা' : 'Attendance register',
                        Icons.calendar_month_rounded),
                    const SizedBox(height: 12),
                    Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                                color: colors.outlineVariant
                                    .withValues(alpha: 0.6))),
                        child: Column(children: <Widget>[
                          Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                  color: today
                                      ? colors.tertiaryContainer
                                      : colors.primaryContainer
                                          .withValues(alpha: 0.4),
                                  borderRadius: BorderRadius.circular(15)),
                              child: Row(children: <Widget>[
                                Icon(
                                    today
                                        ? Icons.check_circle_rounded
                                        : Icons.schedule_rounded,
                                    color: today
                                        ? colors.onTertiaryContainer
                                        : colors.primary,
                                    size: 21),
                                const SizedBox(width: 10),
                                Expanded(
                                    child: Text(
                                        today
                                            ? (bn
                                                ? 'আজকের উপস্থিতি নেওয়া হয়েছে'
                                                : 'You showed up today!')
                                            : (bn
                                                ? 'আজকের উপস্থিতি রেকর্ড নেই'
                                                : 'No visit recorded for today yet'),
                                        style: TextStyle(
                                            color: today
                                                ? colors.onTertiaryContainer
                                                : colors.onSurface,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 12))),
                              ])),
                          const SizedBox(height: 8),
                          Row(children: <Widget>[
                            IconButton(
                                tooltip: bn ? 'আগের মাস' : 'Previous month',
                                onPressed: () => setState(() {
                                      _month = DateTime(
                                          _month.year, _month.month - 1);
                                    }),
                                icon: const Icon(Icons.chevron_left)),
                            Expanded(
                                child: Text(_monthLabel(bn),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16))),
                            IconButton(
                                tooltip: bn ? 'পরের মাস' : 'Next month',
                                onPressed: _month.year == now.year &&
                                        _month.month == now.month
                                    ? null
                                    : () => setState(() {
                                          _month = DateTime(
                                              _month.year, _month.month + 1);
                                        }),
                                icon: const Icon(Icons.chevron_right)),
                          ]),
                          const SizedBox(height: 8),
                          Row(
                              children: (bn
                                      ? <String>[
                                          'সো',
                                          'ম',
                                          'বু',
                                          'বৃ',
                                          'শু',
                                          'শ',
                                          'র'
                                        ]
                                      : <String>[
                                          'M',
                                          'T',
                                          'W',
                                          'T',
                                          'F',
                                          'S',
                                          'S'
                                        ])
                                  .map((day) => Expanded(
                                      child: Center(
                                          child: Text(day,
                                              style: TextStyle(
                                                  color:
                                                      colors.onSurfaceVariant,
                                                  fontSize: 11,
                                                  fontWeight:
                                                      FontWeight.w700)))))
                                  .toList()),
                          const SizedBox(height: 12),
                          _calendar(store, colors),
                          const SizedBox(height: 14),
                          Wrap(spacing: 16, runSpacing: 8, children: <Widget>[
                            _legend(colors.primary, bn ? 'উপস্থিত' : 'Present'),
                            _legend(colors.outlineVariant,
                                bn ? 'রেকর্ড নেই' : 'No record'),
                          ]),
                        ])),
                    const SizedBox(height: 12),
                    Text(
                        bn
                            ? 'অ্যাপ খুললে দিনে একবার উপস্থিতি · ভারতীয় সময় (IST)। এটি পড়া শেষ করার হিসাব নয়।'
                            : 'One app visit per day · India time (IST). Not a record of completed study.',
                        style: TextStyle(
                            color: colors.onSurfaceVariant,
                            height: 1.5,
                            fontSize: 11)),
                    const SizedBox(height: 20),
                    _info(
                        context,
                        Icons.shield_outlined,
                        bn
                            ? 'শেখার জন্যই তোমার তথ্য'
                            : 'Your details, used with care',
                        bn
                            ? 'দীপা সরকার ব্যাখ্যা মানিয়ে নিতে এই তথ্য ব্যবহার করবেন। হাজিরা AI-কে পাঠানো হয় না।'
                            : 'Deepa uses your learning details to personalise answers. Your attendance is never sent to the AI.'),
                    if (!store.configured) ...<Widget>[
                      const SizedBox(height: 12),
                      _info(
                          context,
                          Icons.cloud_off_outlined,
                          bn
                              ? 'Cloud সংযোগ নেই'
                              : 'Cloud unavailable in this build',
                          bn
                              ? 'তথ্য সেভ করতে Supabase-configured build দরকার।'
                              : 'Saving details requires a Supabase-configured build.'),
                    ],
                    if (store.isGuest && store.configured) ...<Widget>[
                      const SizedBox(height: 12),
                      _info(
                          context,
                          Icons.devices_rounded,
                          bn
                              ? 'তোমার তথ্য সঙ্গে রাখো'
                              : 'Take your progress with you',
                          bn
                              ? 'অন্য ফোনেও তথ্য পেতে account যুক্ত করো।'
                              : 'Link an account to recover your details on another device.'),
                      TextButton(
                          onPressed: () => unawaited(Navigator.of(context)
                              .push<void>(MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const AuthScreen(onFinished: null)))),
                          child: Text(
                              bn ? 'অ্যাকাউন্ট যুক্ত করো' : 'Link account')),
                    ],
                    if (store.error != null)
                      ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                              bn
                                  ? 'Cloud sync হয়নি। আবার চেষ্টা করো।'
                                  : 'Cloud sync failed. Please retry.',
                              style: const TextStyle(fontSize: 12)),
                          trailing: IconButton(
                              tooltip: bn ? 'আবার চেষ্টা' : 'Retry',
                              onPressed: store.busy
                                  ? null
                                  : () => unawaited(store.refresh()),
                              icon: const Icon(Icons.refresh))),
                  ],
                ));
          }),
    );
  }

  String _monthLabel(bool bn) {
    const en = <String>[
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
      'December'
    ];
    const bangla = <String>[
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
      'ডিসেম্বর'
    ];
    return '${(bn ? bangla : en)[_month.month - 1]} ${_month.year}';
  }

  Widget _orb(double size, Color color) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color));

  Widget _heroChip(IconData icon, String label) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Icon(icon, size: 15, color: AppColors.marigold),
        const SizedBox(width: 6),
        Flexible(
            child: Text(label,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600))),
      ]));

  Widget _metric(IconData icon, String value, String label, Color background,
          Color ink) =>
      Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
              color: background, borderRadius: BorderRadius.circular(20)),
          child: Row(children: <Widget>[
            Icon(icon, color: ink, size: 24),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                  Text(value,
                      style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 23)),
                  Text(label,
                      style: TextStyle(color: ink, fontSize: 10, height: 1.4)),
                ])),
          ]));

  Widget _heading(BuildContext context, String title, IconData icon) =>
      Row(children: <Widget>[
        Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
            child: Text(title,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800))),
      ]);

  Widget _legend(Color color, String label) =>
      Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 10)),
      ]);

  Widget _info(
      BuildContext context, IconData icon, String title, String detail) {
    final colors = Theme.of(context).colorScheme;
    return Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18)),
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(icon, size: 20, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                    Text(title,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(detail,
                        style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 11,
                            height: 1.5)),
                  ])),
            ]));
  }

  Widget _calendar(StudentProfileService store, ColorScheme colors) {
    final first = DateTime(_month.year, _month.month, 1);
    final offset = first.weekday - 1;
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final now = StudentProfileService.indiaNow();
    return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7, mainAxisSpacing: 5, crossAxisSpacing: 5),
        itemCount: offset + days,
        itemBuilder: (context, index) {
          if (index < offset) return const SizedBox.shrink();
          final day = index - offset + 1;
          final date = DateTime(_month.year, _month.month, day);
          final present =
              store.attendance.contains(StudentProfileService.dayKey(date));
          final today = day == now.day &&
              _month.month == now.month &&
              _month.year == now.year;
          return Semantics(
              label:
                  '$day ${present ? 'present' : 'no record'}${today ? ', today' : ''}',
              child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color:
                          present ? colors.primary : colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(11),
                      border: today
                          ? Border.all(color: AppColors.marigold, width: 2)
                          : null),
                  child: Text('$day',
                      style: TextStyle(
                          color: present
                              ? colors.onPrimary
                              : colors.onSurfaceVariant,
                          fontSize: 12,
                          fontWeight: present || today
                              ? FontWeight.w800
                              : FontWeight.w500))));
        });
  }
}

class _ProfileEditor extends StatefulWidget {
  const _ProfileEditor({required this.service, required this.bn});
  final StudentProfileService service;
  final bool bn;
  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.service.profile?.name);
  late final _class =
      TextEditingController(text: widget.service.profile?.classLevel);
  late final _board =
      TextEditingController(text: widget.service.profile?.board);
  late final _subjects =
      TextEditingController(text: widget.service.profile?.subjects.join(', '));
  bool _saving = false;
  bool _failed = false;
  @override
  void dispose() {
    _name.dispose();
    _class.dispose();
    _board.dispose();
    _subjects.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final ok = await widget.service.save(StudentProfile(
        name: _name.text.trim(),
        classLevel: _class.text.trim(),
        board: _board.text.trim(),
        subjects: _subjects.text
            .split(RegExp('[,，،\\n]'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList()));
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
    return Padding(
        padding: EdgeInsets.fromLTRB(
            22, 0, 22, MediaQuery.viewInsetsOf(context).bottom + 22),
        child: SingleChildScrollView(
            child: Form(
                key: _form,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                          bn ? 'তোমার পড়াশোনার পরিচয়' : 'Your learning profile',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 16),
                      _field(_name, bn ? 'তোমার নাম' : 'Your name', 80),
                      _field(
                          _class, bn ? 'কোন ক্লাসে পড়ো?' : 'Class / grade', 40),
                      _field(
                          _board,
                          bn
                              ? 'বোর্ড (যেমন WBBSE, CBSE)'
                              : 'Board (e.g. WBBSE, CBSE, ICSE)',
                          80),
                      _field(
                          _subjects,
                          bn
                              ? 'বিষয়গুলো (কমা দিয়ে আলাদা করো)'
                              : 'Subjects (separate with commas)',
                          500),
                      if (_failed)
                        Text(bn
                            ? 'সেভ হয়নি। সংযোগ ও বিষয়গুলো দেখে আবার চেষ্টা করো।'
                            : 'Not saved. Check your connection and subjects, then retry.'),
                      const SizedBox(height: 12),
                      FilledButton(
                          onPressed: _saving ? null : _save,
                          child: Text(_saving
                              ? (bn ? 'সেভ হচ্ছে…' : 'Saving…')
                              : (bn ? 'সেভ করো' : 'Save profile'))),
                    ]))));
  }

  Widget _field(
          TextEditingController controller, String label, int max) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextFormField(
              controller: controller,
              enabled: !_saving,
              maxLength: max,
              decoration: InputDecoration(labelText: label, counterText: ''),
              validator: (value) => value == null || value.trim().isEmpty
                  ? (widget.bn ? 'এই তথ্যটি দাও' : 'Required')
                  : null));
}
