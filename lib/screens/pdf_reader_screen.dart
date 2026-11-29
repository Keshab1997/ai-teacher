import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/pdf_import_service.dart';
import '../services/entitlement_service.dart';
import '../services/teacher_services.dart';
import '../widgets/clay_icon.dart';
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
    return Scaffold(
      appBar: AppBar(title: Text(services.strings.pdfTitle)),
      body: SafeArea(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
            Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      FilledButton.icon(
                          onPressed: _busy || _sending
                              ? null
                              : () => unawaited(_pick()),
                          icon: const Icon(Icons.upload_file_rounded),
                          label: Text(services.strings.pickPdf)),
                      if (_busy)
                        const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: LinearProgressIndicator()),
                      if (pdf != null) ...<Widget>[
                        const SizedBox(height: 16),
                        Text(pdf.fileName,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 16)),
                        const SizedBox(height: 6),
                        Text(
                            bn
                                ? '${pdf.pageCount} পাতা · PDF-এর ক্রম অনুযায়ী নম্বর'
                                : '${pdf.pageCount} pages · Numbered by PDF order',
                            style: TextStyle(
                                color: colors.onSurfaceVariant, fontSize: 12)),
                        const SizedBox(height: 6),
                        Text(
                            bn
                                ? 'একটি পাতা বেছে নিচের বাটন চাপো। শুধু সেই পাতাই AI-কে পাঠানো হবে।'
                                : 'Select one page, then use the button below. Only that page goes to the AI.',
                            style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 12,
                                height: 1.5)),
                      ],
                      if (_error != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(_error!,
                                style: TextStyle(
                                    color: colors.error, fontSize: 12))),
                    ])),
            Expanded(
                child: pdf == null
                    ? Center(
                        child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const ClayIcon('pdf', size: 86),
                                  const SizedBox(height: 20),
                                  Text(
                                      bn
                                          ? 'বই দাও। পাতা বেছে শেখো।'
                                          : 'Your book. One page at a time.',
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge
                                          ?.copyWith(
                                              fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 10),
                                  Text(
                                      bn
                                          ? 'লেখা বা scanned PDF · সর্বোচ্চ ৩০ MB / ৫০০ পাতা'
                                          : 'Text or scanned PDFs · Up to 30 MB / 500 pages',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          color: colors.onSurfaceVariant,
                                          height: 1.5)),
                                ])))
                    : ListenableBuilder(
                        listenable: services.entitlement,
                        builder: (context, _) => ListView.separated(
                              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                              itemCount: pdf.pages.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final page = pdf.pages[index];
                                final selected = _selected == index;
                                final locked =
                                    !services.entitlement.hasAiAccess &&
                                        page.pageNumber >
                                            PdfReaderScreen.kFreePages;
                                return Semantics(
                                    selected: selected,
                                    child: Card(
                                        color: selected
                                            ? colors.primaryContainer
                                            : colors.surface,
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(18),
                                            side: BorderSide(
                                                color: selected
                                                    ? colors.primary
                                                    : colors.outlineVariant
                                                        .withValues(
                                                            alpha: 0.5))),
                                        child: ListTile(
                                          key: ValueKey<String>(
                                              'pdf-page-${page.pageNumber}'),
                                          onTap: _sending || _busy
                                              ? null
                                              : () => setState(
                                                  () => _selected = index),
                                          leading: CircleAvatar(
                                              backgroundColor: selected
                                                  ? colors.primary
                                                  : colors
                                                      .surfaceContainerHighest,
                                              child: Text('${page.pageNumber}',
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: selected
                                                          ? colors.onPrimary
                                                          : colors.onSurface))),
                                          title: Text(
                                              '${bn ? 'পাতা' : 'Page'} ${page.pageNumber}',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w700)),
                                          subtitle: Text(
                                              page.hasText
                                                  ? page.text.trim().replaceAll(
                                                      RegExp(r'\s+'), ' ')
                                                  : (bn
                                                      ? 'Scanned / ছবির পাতা — ছবি হিসেবে পাঠানো হবে'
                                                      : 'Scanned / image page — will send a page image'),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontSize: 12, height: 1.4)),
                                          trailing: Icon(
                                              locked
                                                  ? Icons.lock_outline
                                                  : selected
                                                      ? Icons
                                                          .check_circle_rounded
                                                      : Icons
                                                          .radio_button_unchecked,
                                              color: selected
                                                  ? colors.primary
                                                  : colors.onSurfaceVariant),
                                        )));
                              },
                            ))),
            if (pdf != null)
              Container(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  decoration: BoxDecoration(
                      border: Border(
                          top: BorderSide(color: colors.outlineVariant))),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: _asImage,
                            onChanged: _sending || _busy
                                ? null
                                : (value) =>
                                    setState(() => _asImage = value ?? false),
                            title: Text(
                                bn
                                    ? 'চিত্র / অঙ্ক আছে—পাতার ছবি পাঠাও'
                                    : 'Diagrams / maths? Send the page as an image',
                                style: const TextStyle(fontSize: 12))),
                        FilledButton.icon(
                            key: const ValueKey<String>('pdf-study-selected'),
                            onPressed: _selected == null || _busy || _sending
                                ? null
                                : () => unawaited(_study()),
                            icon: _sending
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : const Icon(Icons.auto_awesome_rounded),
                            label: Text(_sending
                                ? (bn ? 'পাতা তৈরি হচ্ছে…' : 'Preparing page…')
                                : _selected == null
                                    ? (bn
                                        ? 'আগে একটি পাতা বেছে নাও'
                                        : 'Choose a page first')
                                    : (bn
                                        ? 'পাতা ${pdf.pages[_selected!].pageNumber} বুঝিয়ে দাও'
                                        : 'Explain page ${pdf.pages[_selected!].pageNumber}'))),
                      ])),
          ])),
    );
  }
}
