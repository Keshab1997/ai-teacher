import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smart_state_views_kit/smart_state_views_kit.dart';

import '../services/entitlement_service.dart';
import '../services/pdf_import_service.dart';
import '../services/study_shelf_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/clay_icon.dart';
import '../widgets/madam_art.dart';
import '../widgets/premium_gate.dart';
import '../widgets/study_surfaces.dart';
import 'explain_screen.dart';

enum _PageFilter { all, unstudied, studied }

/// Import, save locally on the student's Bookshelf, track `Studied ✓` pages,
/// and select one page at a time in Warm Study Studio style.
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
  int? _selectedPageNumber;
  bool _busy = false;
  bool _sending = false;
  bool _asImage = false;
  bool _attemptedInitialBook = false;
  String? _error;
  _PageFilter _filter = _PageFilter.all;

  int get _step => _pdf == null ? 0 : (_selectedPageNumber == null ? 1 : 2);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_attemptedInitialBook &&
        widget.initialBookId != null &&
        _pdf == null) {
      _attemptedInitialBook = true;
      unawaited(_openInitialBook(widget.initialBookId!));
    }
  }

  Future<void> _openInitialBook(String bookId) async {
    final services = TeacherScope.of(context);
    final entry = services.shelf.findBook(bookId);
    if (entry == null) return;
    await _reopenSavedBook(entry);
  }

  Future<void> _reopenSavedBook(SavedBookEntry entry) async {
    if (_busy || _sending) return;
    final services = TeacherScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final reopened = await services.shelf.reopenBook(entry, services.pdf);
      if (!mounted) return;
      final lastPage = entry.lastStudiedPage;
      final hasLastPage = lastPage != null &&
          reopened.pages.any((PdfPageText p) => p.pageNumber == lastPage);
      setState(() {
        _pdf = reopened.copyWith(shelfBookId: entry.id);
        _selectedPageNumber = hasLastPage ? lastPage : null;
        _asImage = false;
        _filter = _PageFilter.all;
      });
    } on PdfImportException catch (error) {
      if (mounted) {
        setState(() {
          _error = services.isBangla
              ? 'সেভ করা বইটি খোলা যায়নি। অনুগ্রহ করে PDF-টি আরেকবার বেছে নাও।'
              : error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = services.isBangla
              ? 'সেভ করা বইটি খোলা যায়নি। অনুগ্রহ করে PDF-টি আরেকবার বেছে নাও।'
              : 'Could not reopen that saved PDF. Please import it once again.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pick() async {
    if (_busy || _sending) return;
    final services = TeacherScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picked = await services.pdf.pickAndExtract();
      if (!mounted) return;
      if (picked != null) {
        final saved = await services.shelf.saveBook(
          picked,
          subject: widget.subject,
        );
        if (!mounted) return;
        setState(() {
          _pdf = picked.copyWith(shelfBookId: saved.id);
          _selectedPageNumber = null;
          _asImage = false;
          _filter = _PageFilter.all;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = services.isBangla
              ? 'PDF খোলা যায়নি। password ছাড়া ও ২,৫০০ পাতার মধ্যে যেকোনো সাইজের বইয়ের PDF দিয়ে চেষ্টা করো।'
              : 'Could not open PDF. Try an unlocked textbook PDF up to 2,500 pages.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _returnToBookshelf() {
    if (_busy || _sending) return;
    setState(() {
      _pdf = null;
      _selectedPageNumber = null;
      _asImage = false;
      _filter = _PageFilter.all;
      _error = null;
    });
  }

  PdfPageText? _resolveSelectedPage(ImportedPdf? pdf) {
    final target = _selectedPageNumber;
    if (pdf == null || target == null) return null;
    for (final page in pdf.pages) {
      if (page.pageNumber == target) return page;
    }
    return null;
  }

  Future<void> _study() async {
    final pdf = _pdf;
    final page = _resolveSelectedPage(pdf);
    if (pdf == null || page == null || _sending || _busy) return;
    final services = TeacherScope.of(context);
    if (!services.remoteConfig.aiEnabled) {
      await showAiPausedSheet(context);
      return;
    }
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
            shelfBookId: pdf.shelfBookId,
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
    final dark = Theme.of(context).brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        services.entitlement,
        services.shelf,
      ]),
      builder: (context, _) {
        final pdf = _pdf;
        final savedBooks = services.shelf.books;
        final activeBook = services.shelf.findBook(pdf?.shelfBookId);
        final selectedPage = _resolveSelectedPage(pdf);
        final studiedCount = activeBook?.studiedPages.length ?? 0;
        final totalPages = pdf?.pageCount ?? 0;
        final progressFraction =
            totalPages <= 0 ? 0.0 : (studiedCount / totalPages).clamp(0.0, 1.0);

        final List<PdfPageText> visiblePages = pdf == null
            ? const <PdfPageText>[]
            : pdf.pages.where((PdfPageText page) {
                final isStudied =
                    activeBook?.isPageStudied(page.pageNumber) ?? false;
                return switch (_filter) {
                  _PageFilter.all => true,
                  _PageFilter.unstudied => !isStudied,
                  _PageFilter.studied => isStudied,
                };
              }).toList();

        return Scaffold(
          appBar: AppBar(
            title: Text(bn ? 'আমার বইয়ের ঘর' : 'My book corner'),
            actions: <Widget>[
              if (pdf != null)
                IconButton(
                  key: const ValueKey<String>('pdf-switch-book'),
                  tooltip: bn ? 'বইয়ের তাকে ফিরো' : 'Switch book / bookshelf',
                  onPressed: _busy || _sending ? null : _returnToBookshelf,
                  icon: const Icon(Icons.collections_bookmark_outlined),
                ),
              const Padding(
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
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
                      itemCount: visiblePages.length +
                          1 +
                          (pdf != null && visiblePages.isEmpty ? 1 : 0),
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
                                      ? 'যেকোনো সাইজের বইয়ের PDF আনো, একটি পাতা বাছো — দীপা সহজ করে বোঝাবেন।'
                                      : 'Open full textbook PDFs, tap one page, and study calmly with Deepa.',
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    16,
                                    14,
                                    16,
                                  ),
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
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  12,
                                  12,
                                  12,
                                ),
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
                                                    ? 'যেকোনো সাইজের বইয়ের PDF · ২,৫০০ পাতা পর্যন্ত'
                                                    : 'Full textbook PDFs supported · up to 2,500 pages')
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
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    12,
                                    14,
                                    12,
                                  ),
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
                              if (pdf == null &&
                                  savedBooks.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 18),
                                Column(
                                  key: const ValueKey<String>(
                                    'pdf-saved-bookshelf',
                                  ),
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    StudySectionHeader(
                                      title: bn
                                          ? 'আমার সেভ করা বই'
                                          : 'My saved bookshelf',
                                      subtitle: bn
                                          ? 'আবার ফাইল না খুঁজে এক ট্যাপেই পড়া শুরু করো'
                                          : 'Reopen any textbook in one tap with progress saved',
                                      icon: Icons.collections_bookmark_rounded,
                                      accentColor: AppColors.indigo,
                                    ),
                                    const SizedBox(height: 10),
                                    ...savedBooks.map((SavedBookEntry book) {
                                      return Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 10),
                                        child: _SavedBookCard(
                                          book: book,
                                          bn: bn,
                                          busy: _busy || _sending,
                                          onOpen: () => unawaited(
                                            _reopenSavedBook(book),
                                          ),
                                          onRemove: () => unawaited(
                                            services.shelf.removeBook(book.id),
                                          ),
                                        ),
                                      );
                                    }),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 16),
                              if (pdf != null) ...<Widget>[
                                _BookProgressCard(
                                  studiedCount: studiedCount,
                                  totalPages: totalPages,
                                  progress: progressFraction,
                                  filter: _filter,
                                  bn: bn,
                                  onFilterChanged: (_PageFilter next) =>
                                      setState(() => _filter = next),
                                ),
                                const SizedBox(height: 16),
                              ],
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
                                if (savedBooks.isEmpty) ...<Widget>[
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
                                            ? 'যেকোনো সাইজের বই বা নোটের PDF আনো — প্রতিটা পাতা আলাদা কার্ডে সাজানো থাকবে।'
                                            : 'Import full textbook or notes PDFs — every page appears as a neat study card.',
                                        actionLabel: bn
                                            ? 'PDF বেছে নাও'
                                            : 'Import PDF book',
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
                                ],
                                _WelcomeNote(
                                  icon: Icons.upload_file_rounded,
                                  title: bn
                                      ? 'যেকোনো সাইজের বই ও scanned PDF'
                                      : 'Full textbooks & scanned PDFs',
                                  detail: bn
                                      ? 'বড় পাঠ্যবই হোক বা ছবি তোলা PDF — দুটোই দ্রুত খুলবে।'
                                      : 'Large school textbooks or photographed books — both open smoothly.',
                                  color: AppColors.plum,
                                ),
                                const SizedBox(height: 10),
                                _WelcomeNote(
                                  icon: Icons.auto_awesome_rounded,
                                  title: bn
                                      ? 'তোমার মতো করে শেখো'
                                      : 'Learn at your own pace',
                                  detail: bn
                                      ? 'একবারে একটি পাতা, সহজ ব্যাখ্যা আর পড়া হয়েছে ✓ চিহ্ন।'
                                      : 'One page, a simple explanation, and Studied ✓ checkmarks.',
                                  color: AppColors.mint,
                                ),
                              ],
                            ],
                          );
                        }

                        if (pdf != null && visiblePages.isEmpty) {
                          return StudySurfaceCard(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              children: <Widget>[
                                Icon(
                                  Icons.filter_list_off_rounded,
                                  size: 32,
                                  color: colors.onSurfaceVariant,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _filter == _PageFilter.studied
                                      ? (bn
                                          ? 'এখনো কোনো পাতা পড়া হয়েছে ✓ হিসেবে চিহ্নিত হয়নি।'
                                          : 'No pages marked Studied ✓ yet.')
                                      : (bn
                                          ? 'দারুণ! সব পাতা পড়া হয়ে গেছে ✓'
                                          : 'Awesome! All pages are marked Studied ✓'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                FilledButton.tonal(
                                  onPressed: () => setState(
                                    () => _filter = _PageFilter.all,
                                  ),
                                  child: Text(
                                    bn ? 'সব পাতা দেখাও' : 'Show all pages',
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        final page = visiblePages[index - 1];
                        final selected = _selectedPageNumber == page.pageNumber;
                        final studied =
                            activeBook?.isPageStudied(page.pageNumber) ?? false;
                        final topic = activeBook?.pageTopics[page.pageNumber];
                        final locked = !services.entitlement.hasAiAccess &&
                            page.pageNumber > PdfReaderScreen.kFreePages;
                        final accent = <Color>[
                          AppColors.plum,
                          AppColors.mint,
                          AppColors.coral,
                          AppColors.marigoldDeep,
                        ][(page.pageNumber - 1) % 4];
                        final shelfBookId = pdf?.shelfBookId;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _PdfPageCard(
                            page: page,
                            selected: selected,
                            studied: studied,
                            topic: topic,
                            locked: locked,
                            accent: accent,
                            bn: bn,
                            onTap: _busy || _sending
                                ? null
                                : () => setState(
                                      () =>
                                          _selectedPageNumber = page.pageNumber,
                                    ),
                            onToggleStudied:
                                shelfBookId != null && !_busy && !_sending
                                    ? () => unawaited(
                                          services.shelf.toggleBookPageStudied(
                                            shelfBookId,
                                            page.pageNumber,
                                          ),
                                        )
                                    : null,
                          ),
                        );
                      },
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
                            color: dark
                                ? AppColors.darkBorder
                                : AppColors.borderWarm,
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
                            onPressed:
                                selectedPage != null && !_busy && !_sending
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
      },
    );
  }
}

class _SavedBookCard extends StatelessWidget {
  const _SavedBookCard({
    required this.book,
    required this.bn,
    required this.busy,
    required this.onOpen,
    required this.onRemove,
  });

  final SavedBookEntry book;
  final bool bn;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final resumePage = book.lastStudiedPage ?? 1;
    final studiedCount = book.studiedPages.length;

    return StudySurfaceCard(
      key: ValueKey<String>('shelf-book-${book.id}'),
      accentColor: AppColors.indigo,
      onTap: busy ? null : onOpen,
      padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const ClayIcon('pdf', size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      book.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      bn
                          ? '$studiedCount / ${book.pageCount} পাতা পড়া হয়েছে'
                          : '$studiedCount / ${book.pageCount} pages studied',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey<String>('shelf-remove-book-${book.id}'),
                tooltip: bn ? 'বই সরাও' : 'Remove book',
                onPressed: busy ? null : onRemove,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: book.progressFraction,
              minHeight: 7,
              backgroundColor:
                  dark ? AppColors.darkElevated : AppColors.paperTint,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.mint),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              FilledButton.tonalIcon(
                onPressed: busy ? null : onOpen,
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(
                  bn
                      ? 'পাতা $resumePage থেকে শুরু করো'
                      : 'Resume p.$resumePage',
                ),
              ),
              if (book.subject.isNotEmpty)
                SubjectAccentBadge(
                  subject: book.subject,
                  compact: true,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BookProgressCard extends StatelessWidget {
  const _BookProgressCard({
    required this.studiedCount,
    required this.totalPages,
    required this.progress,
    required this.filter,
    required this.bn,
    required this.onFilterChanged,
  });

  final int studiedCount;
  final int totalPages;
  final double progress;
  final _PageFilter filter;
  final bool bn;
  final ValueChanged<_PageFilter> onFilterChanged;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final percent = (progress * 100).round();

    return StudySurfaceCard(
      accentColor: AppColors.mint,
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const StudyIconBadge(
                icon: Icons.task_alt_rounded,
                color: AppColors.mint,
                size: 36,
                iconSize: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  bn
                      ? '$studiedCount / $totalPages পাতা পড়া হয়েছে'
                      : '$studiedCount / $totalPages pages studied',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.mint.withValues(alpha: dark ? 0.24 : 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$percent%',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.mint,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor:
                  dark ? AppColors.darkElevated : AppColors.paperTint,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.mint),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              ChoiceChip(
                key: const ValueKey<String>('pdf-filter-all'),
                label: Text(bn ? 'সব পাতা' : 'All'),
                selected: filter == _PageFilter.all,
                onSelected: (_) => onFilterChanged(_PageFilter.all),
              ),
              ChoiceChip(
                key: const ValueKey<String>('pdf-filter-unstudied'),
                label: Text(bn ? 'বাকি পাতা' : 'Remaining'),
                selected: filter == _PageFilter.unstudied,
                onSelected: (_) => onFilterChanged(_PageFilter.unstudied),
              ),
              ChoiceChip(
                key: const ValueKey<String>('pdf-filter-studied'),
                label: Text(bn ? 'পড়া হয়েছে ✓' : 'Studied ✓'),
                selected: filter == _PageFilter.studied,
                onSelected: (_) => onFilterChanged(_PageFilter.studied),
              ),
            ],
          ),
        ],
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
    required this.studied,
    required this.locked,
    required this.accent,
    required this.bn,
    this.topic,
    this.onTap,
    this.onToggleStudied,
  });

  final PdfPageText page;
  final bool selected;
  final bool studied;
  final String? topic;
  final bool locked;
  final Color accent;
  final bool bn;
  final VoidCallback? onTap;
  final VoidCallback? onToggleStudied;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final badgeColor =
        selected ? colors.primary : (studied ? AppColors.mint : accent);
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
          accentColor:
              selected ? colors.primary : (studied ? AppColors.mint : accent),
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
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Material(
                    color: studied
                        ? AppColors.mint.withValues(alpha: dark ? 0.24 : 0.14)
                        : (dark ? AppColors.darkElevated : AppColors.paperTint),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: studied
                            ? AppColors.mint.withValues(alpha: 0.55)
                            : (dark
                                ? AppColors.darkBorder
                                : AppColors.borderWarm),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey<String>(
                        'pdf-mark-page-${page.pageNumber}',
                      ),
                      onTap: onToggleStudied,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              studied
                                  ? Icons.check_circle_rounded
                                  : Icons.check_circle_outline_rounded,
                              size: 15,
                              color: studied
                                  ? AppColors.mint
                                  : colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              studied
                                  ? (bn ? 'পড়া হয়েছে ✓' : 'Studied ✓')
                                  : (bn ? 'পড়া হয়েছে?' : 'Mark studied'),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: studied
                                    ? AppColors.mint
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (topic != null && topic!.trim().isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(
                          alpha: dark ? 0.22 : 0.10,
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.label_outline_rounded,
                            size: 13,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              topic!.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: colors.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
