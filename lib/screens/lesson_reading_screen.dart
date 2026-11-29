import 'package:flutter/material.dart';

import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/lesson_rich_text.dart';

/// A read-only local snapshot. No AI calls, metering or persistence here.
class LessonReadingScreen extends StatefulWidget {
  const LessonReadingScreen(
      {super.key,
      required this.messages,
      required this.subject,
      this.topic = '',
      this.owner});
  final List<Map<String, String>> messages;
  final String subject;
  final String topic;
  final String? owner;
  @override
  State<LessonReadingScreen> createState() => _LessonReadingScreenState();
}

class _LessonReadingScreenState extends State<LessonReadingScreen> {
  double _fontSize = 17;
  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final bn = services.isBangla;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: dark ? colors.surface : const Color(0xFFECE3D4),
      appBar: AppBar(title: Text(bn ? 'পড়ার প্রিভিউ' : 'Reading preview')),
      bottomNavigationBar: SafeArea(
          top: false,
          child: Material(
            color: colors.surface,
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                child: Row(children: [
                  const Icon(Icons.menu_book_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(bn ? 'তোমার পাঠের বই' : 'Your lesson book',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700))),
                  IconButton(
                      key: const ValueKey('reading-smaller'),
                      tooltip: bn ? 'ছোট লেখা' : 'Smaller text',
                      onPressed: _fontSize <= 14
                          ? null
                          : () => setState(() => _fontSize--),
                      icon: const Icon(Icons.text_decrease_rounded)),
                  Text('${_fontSize.toInt()}',
                      style: const TextStyle(fontSize: 12)),
                  IconButton(
                      key: const ValueKey('reading-larger'),
                      tooltip: bn ? 'বড় লেখা' : 'Larger text',
                      onPressed: _fontSize >= 24
                          ? null
                          : () => setState(() => _fontSize++),
                      icon: const Icon(Icons.text_increase_rounded)),
                ])),
          )),
      body: ListenableBuilder(
          listenable: services.supabase ?? services.preferences,
          builder: (context, _) {
            if (services.supabase?.userId != widget.owner) {
              return Center(
                  child: Text(bn
                      ? 'অ্যাকাউন্ট বদলেছে। পাঠটি আবার খোলো।'
                      : 'Account changed. Please reopen the lesson.'));
            }
            return SelectionArea(
                child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 30),
              itemCount: widget.messages.length + 1,
              itemBuilder: (context, index) => Center(
                  child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: index == 0
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 22),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Icon(Icons.auto_stories_rounded,
                                    color: colors.primary, size: 18),
                                const SizedBox(width: 8),
                                Text(
                                    bn
                                        ? 'দীপা ম্যাডামের সঙ্গে শেখা'
                                        : 'LEARN WITH DEEPA',
                                    style: TextStyle(
                                        fontSize: 10,
                                        letterSpacing: 1.1,
                                        fontWeight: FontWeight.w800,
                                        color: colors.primary))
                              ]),
                              const SizedBox(height: 12),
                              Text(widget.subject,
                                  style: const TextStyle(
                                      fontSize: 30,
                                      height: 1.2,
                                      fontWeight: FontWeight.w800)),
                              if (widget.topic.isNotEmpty)
                                Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(widget.topic,
                                        style: TextStyle(
                                            fontSize: 16,
                                            height: 1.4,
                                            color: colors.onSurfaceVariant))),
                              const SizedBox(height: 12),
                              Text(
                                  bn
                                      ? 'শুধু পড়ার কপি · নতুন AI request বা automatic save নয়'
                                      : 'Read-only snapshot · No new AI request or automatic save',
                                  style: TextStyle(
                                      fontSize: 10,
                                      height: 1.5,
                                      color: colors.onSurfaceVariant)),
                            ]))
                    : _paper(
                        context, widget.messages[index - 1], index, bn, dark),
              )),
            ));
          }),
    );
  }

  Widget _paper(BuildContext context, Map<String, String> message, int index,
      bool bn, bool dark) {
    final user = message['role'] == 'user';
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
      decoration: BoxDecoration(
          color: dark ? colors.surfaceContainer : AppColors.paper,
          borderRadius: BorderRadius.circular(4),
          border: Border(
              left: BorderSide(
                  width: 3,
                  color: user
                      ? AppColors.plum.withValues(alpha: .5)
                      : AppColors.marigold)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: .05),
                blurRadius: 12,
                offset: const Offset(0, 4))
          ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Text(
                  user
                      ? (bn ? 'তোমার প্রশ্ন' : 'YOUR QUESTION')
                      : (bn ? 'বোঝা যাক' : 'LET’S UNDERSTAND'),
                  style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w800,
                      color: colors.primary))),
          Text(index.toString().padLeft(2, '0'),
              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant))
        ]),
        const SizedBox(height: 14),
        LessonRichText(message['text'] ?? '',
            style: TextStyle(
                fontSize: _fontSize, height: 1.8, color: colors.onSurface)),
        const SizedBox(height: 18),
        Divider(color: colors.outlineVariant.withValues(alpha: .6)),
        Text(
            user
                ? (bn
                    ? 'ভালো প্রশ্ন থেকেই শেখা শুরু'
                    : 'Every discovery begins with a question')
                : 'DEEPA · AI TEACHER',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 9,
                letterSpacing: .8,
                color: colors.onSurfaceVariant)),
      ]),
    );
  }
}
