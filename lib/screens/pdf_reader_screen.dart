import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/pdf_import_service.dart';
import '../services/entitlement_service.dart';
import '../services/teacher_services.dart';
import '../widgets/clay_icon.dart';
import '../theme/app_theme.dart';
import '../widgets/premium_gate.dart';
import 'explain_screen.dart';

/// Import and select locally. Only the explicit bottom button starts AI study.
class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({super.key, this.subject = ''});
  final String subject;
  static const int kFreePages = 3;
  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  ImportedPdf? _pdf;
  int? _selected;
  bool _busy = false;
  bool _sending = false;
  bool _asImage = false;
  String? _error;

  Future<void> _pick() async {
    if (_busy || _sending) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pdf = await TeacherScope.of(context).pdf.pickAndExtract();
      if (!mounted) return;
      if (pdf != null) {
        setState(() {
          _pdf = pdf;
          _selected = null;
          _asImage = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = TeacherScope.of(context).isBangla
            ? 'PDF খোলা যায়নি। ৩০ MB ও ৫০০ পাতার মধ্যে, password ছাড়া PDF দিয়ে চেষ্টা করো।'
            : 'Could not open PDF. Try an unlocked PDF up to 30 MB and 500 pages.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _study() async {
    final pdf = _pdf;
    final index = _selected;
    if (pdf == null || index == null || _sending || _busy) return;
    final services = TeacherScope.of(context);
    if (!services.remoteConfig.aiEnabled) {
      await showAiPausedSheet(context);
      return;
    }
    final page = pdf.pages[index];
    if (!services.entitlement.hasAiAccess &&
        page.pageNumber > PdfReaderScreen.kFreePages) {
      await openPremium(context);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      // The full file stays on-device. The renderer returns one page only.
      final Uint8List? image = _asImage || !page.hasText
          ? await services.pdf.renderPage(pdf, page.pageNumber)
          : null;
      if (!mounted) return;
      if (!services.remoteConfig.aiEnabled) {
        await showAiPausedSheet(context);
        return;
      }
      final allowed = await services.entitlement.consume(MeteredFeature.scan);
      if (!mounted) return;
      if (!allowed) {
        await showUpgradeSheet(context);
        return;
      }
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
          builder: (_) => ExplainScreen(
                subject: widget.subject,
                pageText: image == null ? page.text : null,
                imageBytes: image,
                pageNumber: page.pageNumber,
                title: '${pdf.fileName} · p${page.pageNumber}',
              )));
    } catch (_) {
      if (mounted) {
        setState(() => _error = services.isBangla
            ? 'এই পাতাটি পাঠানো যায়নি। আবার চেষ্টা করো, অথবা পাতার ছবি তুলে দাও।'
            : 'Could not prepare this page. Retry, or upload a photo of the page.');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final bn = services.isBangla;
    final colors = Theme.of(context).colorScheme;
    final pdf = _pdf;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: Text(bn ? 'আমার বইয়ের ঘর' : 'My book corner'),
        actions: const [
          Padding(
              padding: EdgeInsets.only(right: 20),
              child: ClayIcon('books', size: 34))
        ],
      ),
      body: SafeArea(
          child: Column(children: [
        Expanded(
            child: ListenableBuilder(
          listenable: services.entitlement,
          builder: (context, _) => ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            itemCount: (pdf?.pages.length ?? 0) + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _BookHero(bn: bn),
                      const SizedBox(height: 18),
                      Wrap(spacing: 16, runSpacing: 10, children: [
                        _StepLabel(
                            number: '1',
                            label: bn ? 'বই দাও' : 'Add book',
                            active: pdf == null),
                        _StepLabel(
                            number: '2',
                            label: bn ? 'পাতা বাছো' : 'Pick page',
                            active: pdf != null && _selected == null),
                        _StepLabel(
                            number: '3',
                            label: bn ? 'শিখতে শুরু' : 'Let’s learn',
                            active: _selected != null),
                      ]),
                      const SizedBox(height: 20),
                      Material(
                        color:
                            dark ? colors.surfaceContainerHigh : Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(children: [
                              const ClayIcon('pdf', size: 48),
                              const SizedBox(width: 10),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text(
                                        pdf?.fileName ??
                                            (bn
                                                ? 'তোমার বইটি নিয়ে এসো'
                                                : 'Bring your favourite book'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 14)),
                                    const SizedBox(height: 4),
                                    Text(
                                        pdf == null
                                            ? (bn
                                                ? 'PDF · সর্বোচ্চ ৩০ MB / ৫০০ পাতা'
                                                : 'PDF · Up to 30 MB / 500 pages')
                                            : (bn
                                                ? '${pdf.pageCount} পাতা · PDF-এর ক্রম অনুযায়ী'
                                                : '${pdf.pageCount} pages · In PDF order'),
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: colors.onSurfaceVariant)),
                                  ])),
                              const SizedBox(width: 6),
                              IconButton.filledTonal(
                                  tooltip: services.strings.pickPdf,
                                  onPressed: _busy || _sending
                                      ? null
                                      : () => unawaited(_pick()),
                                  icon: Icon(pdf == null
                                      ? Icons.add_rounded
                                      : Icons.swap_horiz_rounded)),
                            ])),
                      ),
                      if (_busy)
                        const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: LinearProgressIndicator()),
                      if (_error != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(_error!,
                                style: TextStyle(color: colors.error))),
                      const SizedBox(height: 22),
                      Row(children: [
                        Expanded(
                            child: Text(
                                pdf == null
                                    ? (bn
                                        ? 'ছোট্ট তিন ধাপে শেখা'
                                        : 'A little reading, a lot of discovery')
                                    : (bn
                                        ? 'আজ কোন পাতাটি পড়বে?'
                                        : 'What shall we explore today?'),
                                style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800))),
                        if (pdf != null)
                          _Pill(
                              label: bn ? 'একটি পাতা বাছো' : 'Pick one page',
                              color: AppColors.plum),
                      ]),
                      const SizedBox(height: 8),
                      Text(
                          bn
                              ? 'বাটন চাপলে শুধু বাছা পাতাটিই AI-কে পাঠানো হবে।'
                              : 'Only your chosen page is shared when you tap Explain.',
                          style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: colors.onSurfaceVariant)),
                      const SizedBox(height: 16),
                      if (pdf == null) ...[
                        _WelcomeNote(
                            icon: Icons.upload_file_rounded,
                            title: bn
                                ? 'লেখা বা scanned PDF'
                                : 'Text or scanned PDFs',
                            detail: bn
                                ? 'দুই ধরনের বই থেকেই শেখা যাবে।'
                                : 'Typed pages or photographed books — both welcome.',
                            color: AppColors.plum),
                        const SizedBox(height: 10),
                        _WelcomeNote(
                            icon: Icons.auto_awesome_rounded,
                            title: bn
                                ? 'তোমার মতো করে শেখো'
                                : 'Learn at your own pace',
                            detail: bn
                                ? 'একবারে একটি পাতা, সহজ ব্যাখ্যা আর প্রশ্নোত্তর।'
                                : 'One page, a simple explanation, and all your questions.',
                            color: AppColors.mint),
                      ],
                    ]);
              }
              final page = pdf!.pages[index - 1];
              final selected = _selected == index - 1;
              final locked = !services.entitlement.hasAiAccess &&
                  page.pageNumber > PdfReaderScreen.kFreePages;
              final accent = [
                AppColors.plum,
                AppColors.mint,
                AppColors.coral,
                AppColors.marigold
              ][(index - 1) % 4];
              return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Semantics(
                    selected: selected,
                    child: Material(
                      color: selected
                          ? (dark
                              ? colors.primaryContainer
                              : const Color(0xFFEEEDFF))
                          : (dark ? colors.surfaceContainerHigh : Colors.white),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                          side: BorderSide(
                              color: selected
                                  ? colors.primary
                                  : accent.withValues(alpha: .22),
                              width: selected ? 1.8 : 1)),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: ValueKey<String>('pdf-page-${page.pageNumber}'),
                        onTap: _busy || _sending
                            ? null
                            : () => setState(() => _selected = index - 1),
                        child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(children: [
                              _PaperNumber(
                                  number: page.pageNumber,
                                  color: selected ? colors.primary : accent),
                              const SizedBox(width: 14),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Row(children: [
                                      Text(
                                          '${bn ? 'পাতা' : 'Page'} ${page.pageNumber}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 15)),
                                      if (locked) ...[
                                        const SizedBox(width: 8),
                                        const Icon(
                                            Icons.workspace_premium_rounded,
                                            size: 16,
                                            color: AppColors.plum)
                                      ],
                                    ]),
                                    const SizedBox(height: 5),
                                    Text(
                                        page.hasText
                                            ? page.text
                                                .trim()
                                                .replaceAll(RegExp(r'\s+'), ' ')
                                            : (bn
                                                ? 'ছবির পাতা · ছবি হিসেবেই পড়ব'
                                                : 'Scanned page · ready to read as an image'),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 12,
                                            height: 1.45,
                                            color: colors.onSurfaceVariant)),
                                    if (selected)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(top: 7),
                                          child: Text(
                                              bn
                                                  ? 'এই পাতাটি পড়ব'
                                                  : 'Ready for our lesson',
                                              style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: colors.primary))),
                                  ])),
                              const SizedBox(width: 8),
                              Icon(
                                  selected
                                      ? Icons.check_circle_rounded
                                      : locked
                                          ? Icons.lock_outline_rounded
                                          : Icons
                                              .radio_button_unchecked_rounded,
                                  color: selected
                                      ? colors.primary
                                      : colors.outline,
                                  size: 23),
                            ])),
                      ),
                    ),
                  ));
            },
          ),
        )),
        if (pdf != null)
          Material(
            elevation: 12,
            shadowColor: AppColors.indigo.withValues(alpha: .12),
            color: dark ? colors.surfaceContainer : colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Icon(Icons.shield_outlined,
                            size: 14, color: colors.primary),
                        const SizedBox(width: 6),
                        Expanded(
                            child: Text(
                                bn
                                    ? 'পুরো বই নয়, শুধু তোমার বাছা পাতাটি'
                                    : 'One selected page. Never the whole book.',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: colors.onSurfaceVariant))),
                      ]),
                      const SizedBox(height: 8),
                      Row(children: [
                        Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                                color: AppColors.marigold.withValues(alpha: .2),
                                borderRadius: BorderRadius.circular(10)),
                            child: const Icon(Icons.draw_outlined,
                                size: 18, color: AppColors.inkSoft)),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Text(
                                bn
                                    ? 'চিত্র / অঙ্ক আছে? ছবি পাঠাও'
                                    : 'Diagrams or maths? Send as image',
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600))),
                        Switch.adaptive(
                            value: _asImage,
                            onChanged: _busy || _sending
                                ? null
                                : (v) => setState(() => _asImage = v)),
                      ]),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        key: const ValueKey<String>('pdf-study-selected'),
                        onPressed: _selected == null || _busy || _sending
                            ? null
                            : () => unawaited(_study()),
                        icon: _sending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.auto_awesome_rounded),
                        label: Text(_sending
                            ? (bn ? 'পাতা তৈরি হচ্ছে…' : 'Preparing page…')
                            : _selected == null
                                ? (bn
                                    ? 'আগে একটি পাতা বেছে নাও'
                                    : 'Choose a page first')
                                : (bn
                                    ? 'পাতা ${pdf.pages[_selected!].pageNumber} বুঝিয়ে দাও'
                                    : 'Explain page ${pdf.pages[_selected!].pageNumber}')),
                      ),
                    ])),
          ),
      ])),
    );
  }
}

class _BookHero extends StatelessWidget {
  const _BookHero({required this.bn});
  final bool bn;
  @override
  Widget build(BuildContext context) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(
                colors: [AppColors.indigoDeep, AppColors.indigo],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight)),
        child: Row(children: [
          Expanded(
              flex: 6,
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 0, 22),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Pill(
                            label: bn
                                ? 'তোমার ছোট্ট পাঠশালা'
                                : 'YOUR LITTLE STUDY NOOK',
                            color: AppColors.marigold,
                            onDark: true),
                        const SizedBox(height: 12),
                        Text(
                            bn
                                ? 'বইয়ের পাতায়,\nনতুন আবিষ্কার!'
                                : 'Big discoveries.\nOne page at a time.',
                            style: const TextStyle(
                                fontSize: 23,
                                height: 1.18,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: -.6)),
                        const SizedBox(height: 10),
                        Text(
                            bn
                                ? 'বই তোমার, বোঝানোর দায়িত্ব আমার।'
                                : 'Your book. A little help from Deepa.',
                            style: const TextStyle(
                                fontSize: 11,
                                height: 1.5,
                                color: Color(0xFFDBDFFF))),
                      ]))),
          Expanded(
              flex: 4,
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 16, 12, 16),
                  child: Transform.rotate(
                      angle: .06,
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Image.asset('assets/madam/study_desk.jpg',
                              height: 148,
                              fit: BoxFit.cover,
                              alignment: Alignment.centerRight))))),
        ]),
      );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color, this.onDark = false});
  final String label;
  final Color color;
  final bool onDark;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
            color: color.withValues(alpha: onDark ? .95 : .13),
            borderRadius: BorderRadius.circular(8)),
        child: Text(label,
            style: TextStyle(
                fontSize: 8,
                letterSpacing: .3,
                fontWeight: FontWeight.w800,
                color: onDark ? AppColors.indigoDeep : color)),
      );
}

class _StepLabel extends StatelessWidget {
  const _StepLabel(
      {required this.number, required this.label, required this.active});
  final String number;
  final String label;
  final bool active;
  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: active
                    ? AppColors.indigo
                    : AppColors.plum.withValues(alpha: .13),
                shape: BoxShape.circle),
            child: Text(number,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: active
                        ? Colors.white
                        : Theme.of(context).colorScheme.onSurfaceVariant))),
        const SizedBox(width: 5),
        Text(label,
            style: TextStyle(
                fontSize: 10,
                fontWeight: active ? FontWeight.w800 : FontWeight.w500)),
      ]);
}

class _PaperNumber extends StatelessWidget {
  const _PaperNumber({required this.number, required this.color});
  final int number;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        width: 48,
        height: 62,
        decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: .3))),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('$number',
              style: TextStyle(
                  fontSize: 21, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 5),
          Container(width: 24, height: 3, color: color.withValues(alpha: .3)),
          const SizedBox(height: 3),
          Container(width: 16, height: 3, color: color.withValues(alpha: .2)),
        ]),
      );
}

class _WelcomeNote extends StatelessWidget {
  const _WelcomeNote(
      {required this.icon,
      required this.title,
      required this.detail,
      required this.color});
  final IconData icon;
  final String title;
  final String detail;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .09),
            borderRadius: BorderRadius.circular(20)),
        child: Row(children: [
          Icon(icon, color: color),
          const SizedBox(width: 14),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(detail, style: const TextStyle(fontSize: 12, height: 1.4))
              ]))
        ]),
      );
}
