import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smart_state_views_kit/smart_state_views_kit.dart';

import '../services/entitlement_service.dart';
import '../services/pdf_import_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/clay_icon.dart';
import '../widgets/madam_art.dart';
import '../widgets/premium_gate.dart';
import '../widgets/study_surfaces.dart';
import 'explain_screen.dart';

/// Import and select locally in Warm Study Studio style.
/// Only the explicit bottom button starts AI study.
class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({
    super.key,
    this.subject = '',
    this.initialBookId,
  });

  final String subject;
  final String? initialBookId;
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

  int get _step => _pdf == null ? 0 : (_selected == null ? 1 : 2);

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
        setState(
          () => _error = TeacherScope.of(context).isBangla
              ? 'PDF খোলা যায়নি। ৩০ MB ও ৫০০ পাতার মধ্যে, password ছাড়া PDF দিয়ে চেষ্টা করো।'
              : 'Could not open PDF. Try an unlocked PDF up to 30 MB and 500 pages.',
        );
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
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ExplainScreen(
            subject: widget.subject,
            pageText: image == null ? page.text : null,
            imageBytes: image,
            pageNumber: page.pageNumber,
            title: '${pdf.fileName} · p${page.pageNumber}',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = services.isBangla
              ? 'এই পাতাটি পাঠানো যায়নি। আবার চেষ্টা করো, অথবা পাতার ছবি তুলে দাও।'
              : 'Could not prepare this page. Retry, or upload a photo of the page.',
        );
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
    final selectedPage =
        pdf != null && _selected != null ? pdf.pages[_selected!] : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(bn ? 'আমার বইয়ের ঘর' : 'My book corner'),
        actions: const <Widget>[
          Padding(
            padding: EdgeInsets.only(right: 18),
            child: ClayIcon('books', size: 32),
          ),
        ],
      ),
      body: StudyPageBackground(
        child: SafeArea(
          top: false,
          child: Column(
            children: <Widget>[
              Expanded(
                child: ListenableBuilder(
                  listenable: services.entitlement,
                  builder: (context, _) => ListView.builder(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
                    itemCount: (pdf?.pages.length ?? 0) + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (pdf == null) ...<Widget>[
                              StudyHeroBanner(
                                badge: bn
                                    ? 'তোমার ছোট্ট পাঠশালা'
                                    : 'YOUR LITTLE STUDY NOOK',
                                badgeIcon: Icons.menu_book_rounded,
                                title: bn
                                    ? 'দীপা সরকারের বইয়ের কোণ'
                                    : 'Every book becomes easier here',
                                subtitle: bn
                                    ? 'বই বা নোটের PDF আনো, একটি পাতা বাছো — দীপা সহজ করে বোঝাবেন।'
                                    : 'Open a textbook PDF, tap one page, and study it calmly with Deepa.',
                                padding:
                                    const EdgeInsets.fromLTRB(18, 16, 14, 16),
                                trailing: const MadamImage(
                                  pose: MadamPose.hero,
                                  width: 74,
                                  height: 106,
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            _StudioStepStrip(step: _step, bn: bn),
                            const SizedBox(height: 14),
                            StudySurfaceCard(
                              accentColor: AppColors.indigo,
                              padding:
                                  const EdgeInsets.fromLTRB(18, 12, 12, 12),
                              child: Row(
                                children: <Widget>[
                                  const ClayIcon('pdf', size: 42),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          pdf?.fileName ??
                                              (bn
                                                  ? 'তোমার বইটি নিয়ে এসো'
                                                  : 'Bring your favourite book'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          pdf == null
                                              ? (bn
                                                  ? 'PDF · ৩০ MB / ৫০০ পাতা পর্যন্ত'
                                                  : 'PDF · Up to 30 MB / 500 pages')
                                              : (bn
                                                  ? '${pdf.pageCount} পাতা · PDF-এর ক্রম অনুযায়ী'
                                                  : '${pdf.pageCount} pages · In PDF order'),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton.filledTonal(
                                    tooltip: services.strings.pickPdf,
                                    onPressed: _busy || _sending
                                        ? null
                                        : () => unawaited(_pick()),
                                    icon: Icon(
                                      pdf == null
                                          ? Icons.add_rounded
                                          : Icons.swap_horiz_rounded,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_busy)
                              const Padding(
                                padding: EdgeInsets.only(top: 12),
                                child: LinearProgressIndicator(),
                              ),
                            if (_error != null) ...<Widget>[
                              const SizedBox(height: 12),
                              StudySurfaceCard(
                                accentColor: colors.error,
                                backgroundColor: colors.errorContainer
                                    .withValues(alpha: 0.72),
                                padding:
                                    const EdgeInsets.fromLTRB(18, 12, 14, 12),
                                child: Row(
                                  children: <Widget>[
                                    Icon(
                                      Icons.error_outline_rounded,
                                      size: 18,
                                      color: colors.onErrorContainer,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _error!,
                                        style: TextStyle(
                                          color: colors.onErrorContainer,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            StudySectionHeader(
                              title: pdf == null
                                  ? (bn
                                      ? 'ছোট্ট তিন ধাপে শেখা'
                                      : 'A little reading, a lot of discovery')
                                  : (bn
                                      ? 'আজ কোন পাতাটি পড়বে?'
                                      : 'What shall we explore today?'),
                              subtitle: bn
                                  ? 'বাটন চাপলে শুধু বাছা পাতাটিই AI-কে পাঠানো হবে।'
                                  : 'Only your chosen page is shared when you tap Explain.',
                              icon: Icons.auto_stories_rounded,
                              accentColor: AppColors.indigo,
                              trailing: selectedPage != null
                                  ? StudyStatPill(
                                      label: bn ? 'বাছাই' : 'Picked',
                                      value: bn
                                          ? 'পাতা ${selectedPage.pageNumber}'
                                          : 'Page ${selectedPage.pageNumber}',
                                      icon: Icons.check_circle_rounded,
                                      color: AppColors.indigo,
                                    )
                                  : null,
                            ),
                            const SizedBox(height: 12),
                            if (pdf == null) ...<Widget>[
                              StudySurfaceCard(
                                padding: const EdgeInsets.all(6),
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxHeight: 350),
                                  child: SmartEmptyStateView(
                                    icon: Icons.picture_as_pdf_rounded,
                                    title: bn
                                        ? 'কোনো বই এখনো খোলা হয়নি'
                                        : 'No textbook PDF opened yet',
                                    subtitle: bn
                                        ? 'বই বা নোটের PDF আনলে প্রতিটা পাতা আলাদা কার্ডে সাজানো থাকবে।'
                                        : 'Import a textbook or notes PDF — every page appears as a neat study card.',
                                    actionLabel:
                                        bn ? 'PDF বেছে নাও' : 'Import PDF book',
                                    actionIcon: Icons.upload_file_rounded,
                                    onAction: _busy || _sending
                                        ? null
                                        : () => unawaited(_pick()),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 18,
                                    ),
                                    strings: bn
                                        ? const StateViewStrings.bn()
                                        : const StateViewStrings.en(),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              _WelcomeNote(
                                icon: Icons.upload_file_rounded,
                                title: bn
                                    ? 'লেখা বা scanned PDF'
                                    : 'Text or scanned PDFs',
                                detail: bn
                                    ? 'দুই ধরনের বই থেকেই শেখা যাবে।'
                                    : 'Typed pages or photographed books — both welcome.',
                                color: AppColors.plum,
                              ),
                              const SizedBox(height: 10),
                              _WelcomeNote(
                                icon: Icons.auto_awesome_rounded,
                                title: bn
                                    ? 'তোমার মতো করে শেখো'
                                    : 'Learn at your own pace',
                                detail: bn
                                    ? 'একবারে একটি পাতা, সহজ ব্যাখ্যা আর প্রশ্নোত্তর।'
                                    : 'One page, a simple explanation, and all your questions.',
                                color: AppColors.mint,
                              ),
                            ],
                          ],
                        );
                      }

                      final page = pdf!.pages[index - 1];
                      final selected = _selected == index - 1;
                      final locked = !services.entitlement.hasAiAccess &&
                          page.pageNumber > PdfReaderScreen.kFreePages;
                      final accent = <Color>[
                        AppColors.plum,
                        AppColors.mint,
                        AppColors.coral,
                        AppColors.marigoldDeep,
                      ][(index - 1) % 4];

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _PdfPageCard(
                          page: page,
                          selected: selected,
                          locked: locked,
                          accent: accent,
                          bn: bn,
                          onTap: _busy || _sending
                              ? null
                              : () => setState(() => _selected = index - 1),
                        ),
                      );
                    },
                  ),
                ),
              ),
              if (pdf != null)
                Container(
                  decoration: BoxDecoration(
                    color: dark ? AppColors.darkSurface : AppColors.paper,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                    border: Border(
                      top: BorderSide(
                        color:
                            dark ? AppColors.darkBorder : AppColors.borderWarm,
                      ),
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: AppColors.indigo
                            .withValues(alpha: dark ? 0.24 : 0.10),
                        blurRadius: 18,
                        offset: const Offset(0, -4),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.shield_outlined,
                            size: 14,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              bn
                                  ? 'পুরো বই নয়, শুধু তোমার বাছা পাতাটি'
                                  : 'One selected page. Never the whole book.',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: dark
                              ? AppColors.darkElevated
                              : AppColors.paperTint,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: dark
                                ? AppColors.darkBorder
                                : AppColors.borderWarm,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            const StudyIconBadge(
                              icon: Icons.draw_outlined,
                              color: AppColors.marigoldDeep,
                              size: 32,
                              iconSize: 17,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                bn
                                    ? 'চিত্র / অঙ্ক আছে? ছবি পাঠাও'
                                    : 'Diagrams or maths? Send as image',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Switch.adaptive(
                              value: _asImage,
                              onChanged: _busy || _sending
                                  ? null
                                  : (bool value) =>
                                      setState(() => _asImage = value),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        key: const ValueKey<String>('pdf-study-selected'),
                        onPressed: _selected != null && !_busy && !_sending
                            ? () => unawaited(_study())
                            : null,
                        icon: _sending
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.auto_awesome_rounded),
                        label: Text(
                          selectedPage == null
                              ? (bn
                                  ? 'আগে একটি পাতা বাছো'
                                  : 'Choose a page above')
                              : (bn
                                  ? 'পাতা ${selectedPage.pageNumber} পড়ো'
                                  : 'Study page ${selectedPage.pageNumber}'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudioStepStrip extends StatelessWidget {
  const _StudioStepStrip({required this.step, required this.bn});
  final int step;
  final bool bn;

  @override
  Widget build(BuildContext context) {
    final labels = bn
        ? const <String>['১. বই দাও', '২. পাতা বাছো', '৩. শিখতে শুরু']
        : const <String>['1. Add book', '2. Pick page', '3. Let’s learn'];
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: List<Widget>.generate(labels.length, (int i) {
        final active = i <= step;
        final current = i == step;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: current
                ? scheme.primary
                : (active
                    ? scheme.primary.withValues(alpha: isDark ? 0.24 : 0.12)
                    : (isDark ? AppColors.darkElevated : AppColors.paper)),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active
                  ? scheme.primary.withValues(alpha: current ? 1 : 0.35)
                  : (isDark ? AppColors.darkBorder : AppColors.borderWarm),
            ),
          ),
          child: Text(
            labels[i],
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: current ? FontWeight.w800 : FontWeight.w600,
              color: current
                  ? scheme.onPrimary
                  : (active ? scheme.primary : scheme.onSurfaceVariant),
            ),
          ),
        );
      }),
    );
  }
}

class _WelcomeNote extends StatelessWidget {
  const _WelcomeNote({
    required this.icon,
    required this.title,
    required this.detail,
    required this.color,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return StudySurfaceCard(
      accentColor: color,
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          StudyIconBadge(icon: icon, color: color, size: 40, iconSize: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PdfPageCard extends StatelessWidget {
  const _PdfPageCard({
    required this.page,
    required this.selected,
    required this.locked,
    required this.accent,
    required this.bn,
    this.onTap,
  });

  final PdfPageText page;
  final bool selected;
  final bool locked;
  final Color accent;
  final bool bn;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final badgeColor = selected ? colors.primary : accent;
    final excerpt = page.hasText
        ? page.text.trim().replaceAll(RegExp(r'\s+'), ' ')
        : (bn
            ? 'ছবির পাতা · ছবি হিসেবেই পড়ব'
            : 'Scanned page · ready to read as an image');

    return Semantics(
      selected: selected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected ? colors.primary : Colors.transparent,
            width: 2,
          ),
          boxShadow: selected
              ? <BoxShadow>[
                  BoxShadow(
                    color: colors.primary.withValues(alpha: 0.16),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: StudySurfaceCard(
          key: ValueKey<String>('pdf-page-${page.pageNumber}'),
          onTap: onTap,
          accentColor: selected ? colors.primary : accent,
          backgroundColor: selected
              ? (dark
                  ? colors.primaryContainer.withValues(alpha: 0.55)
                  : const Color(0xFFEEEDFF))
              : (dark ? AppColors.darkSurface : AppColors.paper),
          borderRadius: 20,
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  StudyIconBadge(
                    icon: page.hasText
                        ? Icons.description_outlined
                        : Icons.image_outlined,
                    color: badgeColor,
                    size: 40,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                '${bn ? 'পাতা' : 'Page'} ${page.pageNumber}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  color: selected
                                      ? colors.primary
                                      : colors.onSurface,
                                ),
                              ),
                            ),
                            if (locked) ...<Widget>[
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.workspace_premium_rounded,
                                size: 16,
                                color: AppColors.plum,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          selected
                              ? (bn ? 'এই পাতাটি পড়ব' : 'Ready for our lesson')
                              : (page.hasText
                                  ? (bn ? 'টেক্সট পাতা' : 'Text page')
                                  : (bn ? 'ছবির পাতা' : 'Scanned page')),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected
                                ? colors.primary
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (selected)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.check_circle_rounded,
                            size: 15,
                            color: colors.onPrimary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            bn ? 'বাছাই' : 'Picked',
                            style: TextStyle(
                              color: colors.onPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Icon(
                      locked
                          ? Icons.lock_outline_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: colors.outline,
                      size: 22,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: dark
                      ? AppColors.darkElevated.withValues(alpha: 0.72)
                      : AppColors.paperTint,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (dark ? AppColors.darkBorder : AppColors.borderWarm)
                        .withValues(alpha: 0.8),
                  ),
                ),
                child: Text(
                  excerpt,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
