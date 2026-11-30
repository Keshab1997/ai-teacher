import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Opens a local source-page peek modal sheet so students can inspect and zoom
/// their scanned textbook photo or pick a paragraph from extracted page text
/// without leaving the active chat or rendering `MemoryImage` inline by default.
Future<String?> showSourcePagePeekSheet({
  required BuildContext context,
  required bool isBangla,
  required String subject,
  String? title,
  int? pageNumber,
  Uint8List? imageBytes,
  String? pageText,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => _SourcePagePeekSheet(
      isBangla: isBangla,
      subject: subject,
      title: title,
      pageNumber: pageNumber,
      imageBytes: imageBytes,
      pageText: pageText,
    ),
  );
}

class _SourcePagePeekSheet extends StatefulWidget {
  const _SourcePagePeekSheet({
    required this.isBangla,
    required this.subject,
    this.title,
    this.pageNumber,
    this.imageBytes,
    this.pageText,
  });

  final bool isBangla;
  final String subject;
  final String? title;
  final int? pageNumber;
  final Uint8List? imageBytes;
  final String? pageText;

  @override
  State<_SourcePagePeekSheet> createState() => _SourcePagePeekSheetState();
}

class _SourcePagePeekSheetState extends State<_SourcePagePeekSheet> {
  late bool _showImage = widget.imageBytes != null;

  List<String> _splitPassages(String raw) {
    final blocks = raw
        .split(RegExp(r'\n+'))
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .toList();
    return blocks;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final bn = widget.isBangla;
    final hasImage = widget.imageBytes != null && widget.imageBytes!.isNotEmpty;
    final cleanText = widget.pageText?.trim() ?? '';
    final hasText = cleanText.isNotEmpty;
    final passages = hasText ? _splitPassages(cleanText) : const <String>[];

    final headerTitle = widget.title?.trim().isNotEmpty == true
        ? widget.title!.trim()
        : '${bn ? 'পাঠ্যপাতা' : 'Source page'}${widget.pageNumber != null ? ' · ${widget.pageNumber}' : ''}';

    return FractionallySizedBox(
      heightFactor: 0.86,
      child: Container(
        key: const ValueKey<String>('source-page-peek-sheet'),
        decoration: BoxDecoration(
          color: dark ? AppColors.darkSurface : AppColors.paper,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(
            color: dark ? AppColors.darkBorder : AppColors.borderWarm,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 10, 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.menu_book_rounded,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          headerTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          bn
                              ? 'দুই আঙুলে জুম করো বা যেকোনো লাইন বেছে প্রশ্ন করো'
                              : 'Pinch to zoom or tap any line to ask Deepa Madam',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('close-source-page-peek'),
                    tooltip: bn ? 'বন্ধ করো' : 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            if (hasImage && hasText)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: SegmentedButton<bool>(
                  segments: <ButtonSegment<bool>>[
                    ButtonSegment<bool>(
                      value: true,
                      icon: const Icon(Icons.image_outlined, size: 17),
                      label: Text(bn ? 'পাতার ছবি' : 'Page photo'),
                    ),
                    ButtonSegment<bool>(
                      value: false,
                      icon: const Icon(Icons.notes_rounded, size: 17),
                      label: Text(bn ? 'পাতার লেখা' : 'Extracted text'),
                    ),
                  ],
                  selected: <bool>{_showImage},
                  onSelectionChanged: (Set<bool> next) {
                    if (next.isNotEmpty) {
                      setState(() => _showImage = next.first);
                    }
                  },
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: (hasImage && (_showImage || !hasText))
                  ? Container(
                      margin: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InteractiveViewer(
                        minScale: 1.0,
                        maxScale: 4.5,
                        child: Center(
                          child: Image.memory(
                            widget.imageBytes!,
                            fit: BoxFit.contain,
                            errorBuilder: (BuildContext context, Object _,
                                StackTrace? __) {
                              return Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  bn
                                      ? 'ছবির প্রিভিউ দেখানো যাচ্ছে না।'
                                      : 'Page image preview unavailable.',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    )
                  : hasText
                      ? ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                          itemCount: passages.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (BuildContext context, int index) {
                            final line = passages[index];
                            return Container(
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                12,
                                12,
                                10,
                              ),
                              decoration: BoxDecoration(
                                color: dark
                                    ? AppColors.darkElevated
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: dark
                                      ? AppColors.darkBorder
                                      : AppColors.borderWarm,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  SelectableText(
                                    line,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      height: 1.5,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton.icon(
                                      key: ValueKey<String>(
                                        'ask-page-line-$index',
                                      ),
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        textStyle: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      onPressed: () {
                                        final prompt = bn
                                            ? 'এই অংশটি সহজ করে বুঝিয়ে দাও: "$line"'
                                            : 'Please explain this part simply: "$line"';
                                        Navigator.of(context).pop(prompt);
                                      },
                                      icon: const Icon(
                                        Icons.chat_bubble_outline_rounded,
                                        size: 15,
                                      ),
                                      label: Text(
                                        bn
                                            ? 'এই অংশটা বোঝাও'
                                            : 'Ask about this',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        )
                      : Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              bn
                                  ? 'এই পাতার কোনো লেখা পাওয়া যায়নি।'
                                  : 'No extracted page text available.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
