import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/homework_task.dart';
import '../services/entitlement_service.dart';
import '../services/scan_store.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/clay_icon.dart';
import '../widgets/lesson_rich_text.dart';
import '../widgets/premium_gate.dart';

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
          title: Text(bn ? 'আমার Homework খাতা' : 'My homework notebook')),
      body: ListenableBuilder(
          listenable: store,
          builder: (context, _) => RefreshIndicator(
                onRefresh: store.refresh,
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  _HomeworkHero(
                      bn: bn,
                      title: bn
                          ? 'অল্প অল্প অনুশীলন,\nপড়াটা আরও সহজ!'
                          : 'Little practice.\nBig confidence.',
                      subtitle: bn
                          ? 'যে পাঠ পড়েছ, সেই পাঠের কাজ।'
                          : 'A little homework from the lesson you studied.'),
                  const SizedBox(height: 18),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    for (final status in ['pending', 'submitted', 'reviewed'])
                      FilterChip(
                          label: Text(
                              '${homeworkStatus(status, bn)} · ${store.records.where((r) => r.status == status).length}'),
                          selected: _status == status,
                          onSelected: (_) => setState(() => _status = status))
                  ]),
                  if (store.busy) const LinearProgressIndicator(),
                  if (store.error != null)
                    TextButton.icon(
                        onPressed: store.refresh,
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(bn
                            ? 'Sync হয়নি · আবার চেষ্টা'
                            : 'Could not sync · Retry')),
                  const SizedBox(height: 14),
                  if (store.records.where((r) => r.status == _status).isEmpty)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Column(children: [
                          const ClayIcon('books', size: 64),
                          const SizedBox(height: 14),
                          Text(
                              bn
                                  ? 'এখানে এখনও কোনো কাজ নেই।\nপড়া শেষে chat থেকে Homework নাও।'
                                  : 'Nothing here yet.\nTake homework from a lesson’s chat.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(height: 1.6))
                        ])),
                  for (final task
                      in store.records.where((r) => r.status == _status))
                    Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Card(
                            child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          leading: const ClayIcon('books', size: 38),
                          title: Text(task.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text(
                              '${task.subject} · ${task.questions.length} ${bn ? 'প্রশ্ন' : 'questions'}\n${homeworkStatus(task.status, bn)}',
                              style:
                                  const TextStyle(fontSize: 12, height: 1.5)),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                  builder: (_) =>
                                      HomeworkScreen(existingId: task.id))),
                        ))),
                  Text(
                      store.isCloud
                          ? (bn
                              ? 'তোমার account-এ সেভ থাকে।'
                              : 'Saved privately to your account.')
                          : (bn
                              ? 'এই ডিভাইসে সেভ থাকে।'
                              : 'Saved on this device only.'),
                      style: TextStyle(
                          fontSize: 11,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                ]),
              )),
    );
  }
}

class HomeworkScreen extends StatefulWidget {
  const HomeworkScreen(
      {super.key,
      this.existingId,
      this.subject = '',
      this.topic = '',
      this.lessonContext = '',
      this.sourceImage,
      this.onCreated,
      this.picker});
  final String? existingId;
  final String subject, topic, lessonContext;
  final Uint8List? sourceImage;
  final ValueChanged<String>? onCreated;
  final ImagePicker? picker;
  @override
  State<HomeworkScreen> createState() => _HomeworkScreenState();
}

class _HomeworkScreenState extends State<HomeworkScreen> {
  final _input = TextEditingController();
  final _hints = <int>{};
  late final String _id = widget.existingId ?? ScanStore.newId();
  HomeworkTask? _generated;
  Uint8List? _photo;
  bool _busy = false;
  bool _bound = false;
  String? _owner;
  String? _error;
  bool _loadedInput = false;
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
    _input.dispose();
    super.dispose();
  }

  void _assertOwner() {
    if (_owner != _services.supabase?.userId) {
      throw StateError('Account changed');
    }
  }

  Future<bool> _gate({bool spend = true}) async {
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
    final allowed = spend
        ? await services.entitlement.consume(MeteredFeature.doubt)
        : services.entitlement.canUse(MeteredFeature.doubt);
    if (!mounted) return false;
    _assertOwner();
    if (!allowed) {
      await showUpgradeSheet(context);
      return false;
    }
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
        if (!await _gate()) return;
        final profile = services.studentProfile.profile?.aiContext ??
            'Class and board not supplied. Use gentle introductory questions.';
        final questions = await services.ai.createHomework(
            subject: widget.subject,
            lessonContext: widget.lessonContext,
            studentContext: profile,
            language: services.languageCode,
            imageBytes: widget.sourceImage);
        if (!mounted) return;
        _assertOwner();
        _generated = HomeworkTask(
            id: _id,
            title:
                '${widget.topic.isEmpty ? widget.subject : widget.topic} · Homework',
            subject: widget.subject,
            questions: questions,
            lessonContext: widget.lessonContext,
            studentContext: profile,
            createdAtIso: DateTime.now().toUtc().toIso8601String());
      }
      _assertOwner();
      await services.homework.add(_generated!);
      if (mounted) {
        _assertOwner();
        widget.onCreated?.call(_id);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = _services.isBangla
            ? 'Homework নেওয়া হয়নি। আবার চেষ্টা করো। তৈরি হয়ে থাকলে নতুন AI খরচ ছাড়াই সেভের চেষ্টা হবে।'
            : 'Could not take homework. Retry; if questions were generated, we’ll retry saving without another AI call.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pick([ImageSource source = ImageSource.gallery]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await (widget.picker ?? ImagePicker())
          .pickImage(source: source, maxWidth: 1800, imageQuality: 90);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      _assertOwner();
      if (bytes.length > 12 * 1024 * 1024) throw StateError('Photo too large');
      setState(() {
        _photo = bytes;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = _services.isBangla
            ? 'ছবি খোলা যায়নি। ১২ MB-এর মধ্যে পরিষ্কার ছবি দাও।'
            : 'Could not open photo. Choose a clear photo under 12 MB.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit(HomeworkTask task) async {
    if (_busy || (_input.text.trim().isEmpty && _photo == null)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final services = _services;
      if (!await _gate(spend: false)) return;
      final submitted = task.submit(_input.text.trim(), _photo != null);
      await services.homework.add(submitted);
      if (!mounted) return;
      _assertOwner();
      if (!await _gate()) return;
      final review = await services.ai.checkHomework(
          task: submitted, language: services.languageCode, imageBytes: _photo);
      if (!mounted) return;
      _assertOwner();
      await services.homework.add(submitted.withReview(review));
    } catch (_) {
      if (mounted) {
        setState(() => _error = _services.isBangla
            ? 'জমা / check সম্পূর্ণ হয়নি। নিচের status দেখে আবার চেষ্টা করো। ছবির লেখা অস্পষ্ট হলে পরিষ্কার ছবি দাও।'
            : 'Submission/check did not finish. Check the status below and retry. Use a clearer photo if needed.');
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
    return Scaffold(
      appBar: AppBar(title: Text(bn ? 'আজকের Homework' : 'Today’s homework')),
      body: ListenableBuilder(
          listenable: services.homework,
          builder: (context, _) {
            if (_owner != services.supabase?.userId) {
              return Center(
                  child: Text(bn
                      ? 'অ্যাকাউন্ট বদলেছে। আবার খোলো।'
                      : 'Account changed. Please reopen.'));
            }
            final matches = services.homework.records.where((r) => r.id == _id);
            final task = matches.isEmpty ? null : matches.first;
            if (widget.existingId != null && task == null) {
              return Center(
                  child: Text(bn
                      ? 'কাজটি আর পাওয়া যাচ্ছে না।'
                      : 'This homework is no longer available.'));
            }
            if (task != null && !_loadedInput) {
              _input.text = task.submission;
              _loadedInput = true;
            }
            return ListView(padding: const EdgeInsets.all(20), children: [
              _HomeworkHero(
                  bn: bn,
                  title: task == null
                      ? (bn ? 'এবার নিজে করে দেখি!' : 'Your turn to shine!')
                      : task.title,
                  subtitle: task == null
                      ? (bn
                          ? 'পড়া পাঠ থেকে ৩–৫টি ছোট প্রশ্ন। উত্তর আগে দেখাব না।'
                          : '3–5 little questions from your lesson. No answers upfront.')
                      : '${task.subject} · ${homeworkStatus(task.status, bn)}'),
              const SizedBox(height: 16),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(_error!,
                        style: TextStyle(
                            color: colors.error, fontSize: 12, height: 1.5))),
              if (task == null) ...[
                _note(bn
                    ? 'একটি সহজ প্রশ্ন, কিছু অনুশীলন আর একটি ভাবনার প্রশ্ন। আটকে গেলে Hint দেখবে।'
                    : 'An easy question, some practice and a little thinking. Reveal a hint if you get stuck.'),
                const SizedBox(height: 18),
                FilledButton.icon(
                    key: const ValueKey('take-homework'),
                    onPressed: _busy ? null : _take,
                    icon: const Icon(Icons.edit_note_rounded),
                    label: Text(bn ? 'Homework নাও' : 'Take homework')),
                const SizedBox(height: 10),
                _note(bn
                    ? 'তৈরি করতে ১টি doubt credit লাগবে। এই বাটন চাপলেই Homework আলাদা খাতায় সেভ হবে—chat history নয়।'
                    : 'Uses 1 doubt credit to generate. Taking homework saves it separately, not as chat history.'),
              ] else ...[
                for (final question in task.questions)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Card(
                          child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                        '${bn ? 'প্রশ্ন' : 'QUESTION'} ${question.id.toString().padLeft(2, '0')}',
                                        style: TextStyle(
                                            color: colors.primary,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: .8)),
                                    const SizedBox(height: 10),
                                    LessonRichText(question.prompt,
                                        style: const TextStyle(fontSize: 16)),
                                    Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton.icon(
                                            onPressed: () => setState(() =>
                                                _hints.contains(question.id)
                                                    ? _hints.remove(question.id)
                                                    : _hints.add(question.id)),
                                            icon: const Icon(
                                                Icons.lightbulb_outline_rounded,
                                                size: 17),
                                            label: Text(bn
                                                ? 'একটু Hint'
                                                : 'A little hint'))),
                                    if (_hints.contains(question.id))
                                      _note(question.hint),
                                  ])))),
                if (task.review != null) ...[
                  const SizedBox(height: 8),
                  Text(bn ? 'ম্যাডামের feedback' : 'A note from Madam',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  _note(bn
                      ? 'AI practice feedback—স্কুলের নিশ্চিত নম্বর নয়।'
                      : 'AI practice feedback — not an official school grade.'),
                  const SizedBox(height: 10),
                  LessonRichText(task.review!.summary),
                  for (final item in task.review!.items)
                    Container(
                        margin: const EdgeInsets.only(top: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                            color: (item['status'] == 'correct'
                                    ? AppColors.mint
                                    : AppColors.marigold)
                                .withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(18)),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  '${bn ? 'প্রশ্ন' : 'Question'} ${item['id']} · ${item['status'] == 'correct' ? (bn ? 'ঠিক হয়েছে' : 'Well done') : item['status'] == 'unclear' ? (bn ? 'পরিষ্কার উত্তর চাই' : 'Clearer answer needed') : (bn ? 'আরেকটু চেষ্টা' : 'Let’s improve')}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12)),
                              const SizedBox(height: 8),
                              LessonRichText(item['feedback'] as String),
                            ])),
                  const SizedBox(height: 20),
                ],
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(bn ? 'তোমার উত্তর' : 'Your answers',
                                  style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800)),
                              const SizedBox(height: 8),
                              TextField(
                                  key: const ValueKey('homework-answer'),
                                  controller: _input,
                                  enabled: !_busy,
                                  minLines: 4,
                                  maxLines: 10,
                                  maxLength: 12000,
                                  decoration: InputDecoration(
                                      hintText: bn
                                          ? '১, ২, ৩ নম্বর দিয়ে উত্তর লেখো…'
                                          : 'Number your answers: 1, 2, 3…',
                                      border: const OutlineInputBorder())),
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                  onPressed: _busy ? null : _pick,
                                  icon:
                                      const Icon(Icons.photo_library_outlined),
                                  label: Text(bn
                                      ? 'খাতার ছবি দাও'
                                      : 'Attach notebook photo')),
                              Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                      onPressed: _busy
                                          ? null
                                          : () => _pick(ImageSource.camera),
                                      icon: const Icon(
                                          Icons.photo_camera_outlined,
                                          size: 18),
                                      label: Text(bn
                                          ? 'এখনই ছবি তোলো'
                                          : 'Take answer photo'))),
                              if (_photo != null) ...[
                                const SizedBox(height: 10),
                                Image.memory(_photo!,
                                    height: 160, fit: BoxFit.contain),
                                TextButton(
                                    onPressed: _busy
                                        ? null
                                        : () => setState(() => _photo = null),
                                    child:
                                        Text(bn ? 'ছবি সরাও' : 'Remove photo')),
                              ],
                              if (task.photoSubmitted && _photo == null)
                                _note(bn
                                    ? 'আগের ছবির ফাইল সেভ রাখা হয়নি। আবার check করতে ছবিটি নতুন করে দাও বা উত্তর লেখো।'
                                    : 'The previous photo file was not stored. Reattach it or type your answers to check again.'),
                              const SizedBox(height: 10),
                              FilledButton.icon(
                                  key: const ValueKey('submit-homework'),
                                  onPressed: _busy
                                      ? null
                                      : () {
                                          if (_input.text.trim().isEmpty &&
                                              _photo == null) {
                                            setState(() => _error = bn
                                                ? 'আগে উত্তর লেখো বা ছবি দাও।'
                                                : 'Type your answers or attach a photo first.');
                                            return;
                                          }
                                          unawaited(_submit(task));
                                        },
                                  icon: const Icon(Icons.task_alt_rounded),
                                  label: Text(bn
                                      ? 'জমা দাও ও check করো'
                                      : 'Submit & check')),
                              const SizedBox(height: 10),
                              _note(bn
                                  ? 'প্রতিবার check-এ ১টি doubt credit। ছবি শুধু AI-কে পাঠানো হয়; ফাইল সেভ রাখা হয় না।'
                                  : 'Each check uses 1 doubt credit. Photos go to AI for review; the image file is not stored.'),
                            ]))),
              ],
              const SizedBox(height: 12),
              _note(services.homework.isCloud
                  ? (bn
                      ? 'Homework তোমার account-এ আলাদা করে সেভ থাকে।'
                      : 'Homework is saved separately to your account.')
                  : (bn
                      ? 'এই ডিভাইসে সেভ থাকে; cloud সংযোগ নেই।'
                      : 'Saved on this device only; cloud is not configured.')),
            ]);
          }),
    );
  }

  Widget _note(String text) => Text(text,
      style: TextStyle(
          fontSize: 12,
          height: 1.6,
          color: Theme.of(context).colorScheme.onSurfaceVariant));
}

class _HomeworkHero extends StatelessWidget {
  const _HomeworkHero(
      {required this.bn, required this.title, required this.subtitle});
  final bool bn;
  final String title, subtitle;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [AppColors.indigoDeep, AppColors.indigo]),
          borderRadius: BorderRadius.circular(26)),
      child: Row(children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(bn ? 'আমার অনুশীলনের খাতা' : 'MY LITTLE PRACTICE BOOK',
              style: const TextStyle(
                  color: AppColors.marigold,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .7)),
          const SizedBox(height: 10),
          Text(title,
              style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.2)),
          const SizedBox(height: 10),
          Text(subtitle,
              style: const TextStyle(
                  color: Color(0xFFDBDFFF), fontSize: 12, height: 1.5)),
        ])),
        const SizedBox(width: 8),
        const ClayIcon('books', size: 62),
      ]));
}
