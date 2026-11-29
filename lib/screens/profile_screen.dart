import 'dart:async';

import 'package:flutter/material.dart';

import '../services/student_profile_service.dart';
import '../services/teacher_services.dart';
import 'auth_screen.dart';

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
      appBar: AppBar(title: Text(bn ? 'আমার প্রোফাইল' : 'My profile')),
      body: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final profile = store.profile;
            final now = StudentProfileService.indiaNow();
            final count = store.attendance
                .where((day) => day.startsWith(
                    '${_month.year}-${_month.month.toString().padLeft(2, '0')}-'))
                .length;
            return RefreshIndicator(
                onRefresh: store.refresh,
                child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: <Widget>[
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    CircleAvatar(
                                        radius: 31,
                                        backgroundColor:
                                            colors.primaryContainer,
                                        child: profile?.name.isNotEmpty == true
                                            ? Text(
                                                profile!.name.characters.first
                                                    .toUpperCase(),
                                                style: TextStyle(
                                                    color: colors
                                                        .onPrimaryContainer,
                                                    fontSize: 26,
                                                    fontWeight:
                                                        FontWeight.w800))
                                            : Icon(Icons.person_rounded,
                                                size: 34,
                                                color:
                                                    colors.onPrimaryContainer)),
                                    const SizedBox(height: 14),
                                    Text(
                                        profile?.name.isNotEmpty == true
                                            ? profile!.name
                                            : (bn
                                                ? 'তোমার সঙ্গে পরিচয় হোক!'
                                                : 'Let’s get to know you!'),
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall
                                            ?.copyWith(
                                                fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 8),
                                    Text(bn
                                        ? 'ক্লাস, বোর্ড আর বিষয়গুলো জানালে দীপা সরকার তোমার মতো করে বোঝাবেন।'
                                        : 'Your class, board and subjects help Deepa Sarkar explain at your level.'),
                                    const SizedBox(height: 12),
                                    if (profile != null &&
                                        profile
                                            .classLevel.isNotEmpty) ...<Widget>[
                                      Text(
                                          '${bn ? 'ক্লাস' : 'Class'} ${profile.classLevel} · ${profile.board}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 10),
                                      Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: profile.subjects
                                              .map((s) => Chip(label: Text(s)))
                                              .toList()),
                                    ],
                                    const SizedBox(height: 12),
                                    FilledButton.icon(
                                        onPressed:
                                            !store.configured || store.busy
                                                ? null
                                                : _edit,
                                        icon: const Icon(Icons.edit_outlined),
                                        label: Text(bn
                                            ? 'নিজের তথ্য দাও / বদলাও'
                                            : 'Add / edit my details')),
                                  ]))),
                      const SizedBox(height: 12),
                      if (store.busy) const LinearProgressIndicator(),
                      if (!store.configured)
                        Text(bn
                            ? 'এই build-এ cloud সংযোগ নেই। তথ্য সেভ করতে cloud configuration দরকার।'
                            : 'Cloud is not configured in this build. Profile saving is unavailable.'),
                      if (store.isGuest && store.configured)
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(bn
                                          ? 'Guest হিসেবে আছ। অন্য ফোনেও তথ্য ফিরে পেতে অ্যাকাউন্ট যুক্ত করো।'
                                          : 'You are a guest. Link an account to recover your details on another device.'),
                                      TextButton(
                                          onPressed: () => unawaited(
                                              Navigator.of(context).push<void>(
                                                  MaterialPageRoute<void>(
                                                      builder: (_) =>
                                                          const AuthScreen(
                                                              onFinished:
                                                                  null)))),
                                          child: Text(
                                              bn ? 'অ্যাকাউন্ট' : 'Account')),
                                    ]))),
                      if (store.error != null)
                        Card(
                            child: ListTile(
                                title: Text(bn
                                    ? 'Cloud sync হয়নি। আবার চেষ্টা করো।'
                                    : 'Could not sync with the cloud. Please retry.'),
                                trailing: IconButton(
                                    tooltip: bn ? 'আবার চেষ্টা' : 'Retry',
                                    onPressed: store.busy
                                        ? null
                                        : () => unawaited(store.refresh()),
                                    icon: const Icon(Icons.refresh)))),
                      const SizedBox(height: 22),
                      Text(bn ? 'হাজিরা খাতা' : 'Attendance register',
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Text(bn
                          ? 'অ্যাপ খুললে দিনে একবার উপস্থিতি। সময়: ভারত (IST)। এটি পড়া শেষ করার হিসাব নয়।'
                          : 'One present mark per day when you open the app. India time (IST). This measures app visits, not completed study.'),
                      const SizedBox(height: 14),
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(children: <Widget>[
                                Row(children: <Widget>[
                                  IconButton(
                                      tooltip:
                                          bn ? 'আগের মাস' : 'Previous month',
                                      onPressed: () => setState(() {
                                            _month = DateTime(
                                                _month.year, _month.month - 1);
                                          }),
                                      icon: const Icon(Icons.chevron_left)),
                                  Expanded(
                                      child: Text(
                                          '${_month.month.toString().padLeft(2, '0')} / ${_month.year}',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800))),
                                  IconButton(
                                      tooltip: bn ? 'পরের মাস' : 'Next month',
                                      onPressed: _month.year == now.year &&
                                              _month.month == now.month
                                          ? null
                                          : () => setState(() {
                                                _month = DateTime(_month.year,
                                                    _month.month + 1);
                                              }),
                                      icon: const Icon(Icons.chevron_right)),
                                ]),
                                Text(
                                    bn
                                        ? '$count দিন উপস্থিত'
                                        : '$count days present',
                                    style: TextStyle(color: colors.primary)),
                                const SizedBox(height: 12),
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
                                        .map((s) => Expanded(
                                            child: Center(child: Text(s))))
                                        .toList()),
                                const SizedBox(height: 8),
                                _calendar(store, colors),
                                const SizedBox(height: 10),
                                Text(
                                    bn
                                        ? 'রঙিন = উপস্থিত · ফাঁকা = উপস্থিতি রেকর্ড নেই'
                                        : 'Coloured = present · Empty = no recorded visit',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: colors.onSurfaceVariant)),
                              ]))),
                      const SizedBox(height: 12),
                      Text(
                          bn
                              ? 'তোমার তথ্য AI-কে ব্যাখ্যা মানিয়ে নিতে দেওয়া হবে। হাজিরা খাতা AI-কে পাঠানো হয় না।'
                              : 'Your learning details are shared with the AI to personalise explanations. Attendance is not sent to the AI.',
                          style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: colors.onSurfaceVariant)),
                    ]));
          }),
    );
  }

  Widget _calendar(StudentProfileService store, ColorScheme colors) {
    final first = DateTime(_month.year, _month.month, 1);
    final offset = first.weekday - 1;
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7, mainAxisSpacing: 6, crossAxisSpacing: 6),
        itemCount: offset + days,
        itemBuilder: (context, index) {
          if (index < offset) return const SizedBox.shrink();
          final day = index - offset + 1;
          final present = store.attendance.contains(
              StudentProfileService.dayKey(
                  DateTime(_month.year, _month.month, day)));
          return Semantics(
              label: '$day ${present ? 'present' : 'no record'}',
              child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: present
                          ? colors.primaryContainer
                          : colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(10)),
                  child: Text('$day',
                      style: TextStyle(
                          color: present
                              ? colors.onPrimaryContainer
                              : colors.onSurfaceVariant,
                          fontWeight:
                              present ? FontWeight.w800 : FontWeight.normal))));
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
