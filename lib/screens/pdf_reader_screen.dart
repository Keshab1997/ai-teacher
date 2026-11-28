import 'dart:async';

import 'package:flutter/material.dart';

import '../services/pdf_import_service.dart';
import '../services/entitlement_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/premium_gate.dart';
import 'explain_screen.dart';

/// Import a PDF and study it page by page. The first [kFreePages] pages are
/// open to everyone; the rest unlock with premium.
class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({super.key, this.subject = ''});

  final String subject;

  static const int kFreePages = 3;

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  ImportedPdf? _pdf;
  bool _busy = false;
  String? _error;

  Future<void> _pick() async {
    final services = TeacherScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pdf = await services.pdf.pickAndExtract();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _pdf = pdf;
      });
      if (pdf != null && !services.entitlement.hasAiAccess) {
        // Free tier still sees every page's text, but AI is metered per page.
        setState(() {});
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$error';
      });
    }
  }

  Future<void> _studyPage(PdfPageText page) async {
    final services = TeacherScope.of(context);
    final bool premium = services.entitlement.hasAiAccess;
    if (!premium && page.pageNumber > PdfReaderScreen.kFreePages) {
      await openPremium(context);
      return;
    }
    if (!page.hasText) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(services.strings.noTextOnPage)),
      );
      return;
    }
    final bool allowed =
        await services.entitlement.consume(MeteredFeature.scan);
    if (!mounted) return;
    if (!allowed) {
      await showUpgradeSheet(context);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => ExplainScreen(
          subject: widget.subject,
          pageText: page.text,
          pageNumber: page.pageNumber,
          title: '${_pdf?.fileName ?? 'PDF'} · p${page.pageNumber}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final strings = services.strings;
    final pdf = _pdf;

    return Scaffold(
      appBar: AppBar(title: Text(strings.pdfTitle)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_busy)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                FilledButton.icon(
                  onPressed: () => unawaited(_pick()),
                  icon: const Icon(Icons.upload_file_rounded),
                  label: Text(strings.pickPdf),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _error!,
                    style:
                        const TextStyle(color: AppColors.coral, fontSize: 12),
                  ),
                ),
              if (pdf != null) ...<Widget>[
                const SizedBox(height: 14),
                Text(
                  '${pdf.fileName} · ${pdf.pageCount} pages',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppColors.inkSoft,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListenableBuilder(
                    listenable: services.entitlement,
                    builder: (BuildContext context, Widget? _) {
                      final bool premium = services.entitlement.hasAiAccess;
                      return ListView.separated(
                        itemCount: pdf.pages.length,
                        separatorBuilder: (BuildContext _, int __) =>
                            const SizedBox(height: 8),
                        itemBuilder: (BuildContext context, int index) {
                          final page = pdf.pages[index];
                          final bool locked = !premium &&
                              page.pageNumber > PdfReaderScreen.kFreePages;
                          return _PageTile(
                            page: page,
                            locked: locked,
                            pageLabel: strings.pageOf,
                            onTap: () => unawaited(_studyPage(page)),
                          );
                        },
                      );
                    },
                  ),
                ),
              ] else
                const Expanded(
                  child: Center(
                    child: Text(
                      'PDF → text → page-wise AI study',
                      style: TextStyle(color: AppColors.inkSoft),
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

class _PageTile extends StatelessWidget {
  const _PageTile({
    required this.page,
    required this.locked,
    required this.pageLabel,
    required this.onTap,
  });

  final PdfPageText page;
  final bool locked;
  final String pageLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.indigo.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${page.pageNumber}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.indigo,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  page.hasText
                      ? page.text.trim().replaceAll(RegExp(r'\s+'), ' ')
                      : '—',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, height: 1.4),
                ),
              ),
              const SizedBox(width: 8),
              if (locked)
                const PremiumLockBadge()
              else
                const Icon(Icons.chevron_right_rounded,
                    color: AppColors.inkSoft),
            ],
          ),
        ),
      ),
    );
  }
}
