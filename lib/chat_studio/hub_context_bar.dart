import 'package:smart_core/smart_core.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'hub_chat_controller.dart';
import '../services/subject_catalog.dart';

/// The one slim row between the app bar and the conversation: what Madam is
/// talking about (the subject), which book pages are in play, and the two
/// tools a student reaches for (quiz, settings). It replaces the two
/// developer bars that used to sit here — stream mode, context window,
/// token counts — all of which now live behind the settings button, where
/// they belong until someone asks for them.
class HubContextBar extends StatelessWidget {
  const HubContextBar({
    super.key,
    required this.controller,
    required this.isBangla,
    required this.onOpenOptions,
    required this.onOpenVault,
    required this.onPickSubject,
    required this.onStartQuiz,
    this.subjectKey,
    this.vaultKey,
    this.quizKey,
    this.optionsKey,
  });

  final HubChatStudioController controller;
  final bool isBangla;
  final VoidCallback onOpenOptions;
  final VoidCallback onOpenVault;
  final VoidCallback onPickSubject;
  final VoidCallback onStartQuiz;
  final Key? subjectKey;
  final Key? vaultKey;
  final Key? quizKey;
  final Key? optionsKey;

  @override
  Widget build(BuildContext context) {
    final ctrl = controller;
    final bn = isBangla;
    final scheme = Theme.of(context).colorScheme;
    String n(int v) => bn ? BanglaDigits.toBangla(v) : '$v';

    final subject = ctrl.activeSubject.trim();
    final subjectLabel =
        subject.isEmpty ? null : SubjectCatalog.label(subject, bn);
    final pages = ctrl.docPages;
    final selected = pages.where((p) => p.selected).length;
    final notice = ctrl.notice;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Pills scroll if the phone is narrow or the text is large; the
        // settings button stays pinned on the right so it is always reachable.
        Row(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 4, 6, 2),
                child: Row(
                  children: <Widget>[
                    _ContextPill(
                      key: subjectKey,
                      icon: Icons.auto_stories_rounded,
                      label: subjectLabel ??
                          (bn ? 'বিষয় বাছো' : 'Pick a subject'),
                      filled: subjectLabel != null,
                      onTap: onPickSubject,
                    ),
                    const SizedBox(width: 6),
                    _ContextPill(
                      key: vaultKey,
                      icon: Icons.menu_book_rounded,
                      label: pages.isEmpty
                          ? (bn ? 'বই/নোট যোগ করো' : 'Add book or notes')
                          : (bn
                              ? 'বই · ${n(selected)}/${n(pages.length)} পাতা'
                              : 'Book · $selected/${pages.length} pages'),
                      filled: pages.isNotEmpty,
                      onTap: onOpenVault,
                    ),
                    const SizedBox(width: 10),
                    _ContextPill(
                      key: quizKey,
                      icon: Icons.sports_esports_rounded,
                      label: bn ? 'কুইজ খেলো' : 'Play quiz',
                      accent: true,
                      onTap: ctrl.sending ? null : onStartQuiz,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: IconButton(
                key: optionsKey,
                visualDensity: VisualDensity.compact,
                tooltip: bn ? 'সেটিংস' : 'Settings',
                icon: Icon(Icons.tune_rounded,
                    size: 20, color: scheme.onSurfaceVariant),
                onPressed: onOpenOptions,
              ),
            ),
          ],
        ),
        if (notice != null && notice.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 2),
            child: Text(
              notice,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.primary,
              ),
            ),
          ),
      ],
    );
  }
}

class _ContextPill extends StatelessWidget {
  const _ContextPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
    this.accent = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool filled;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = accent
        ? AppColors.indigo
        : (filled ? scheme.primary : scheme.onSurfaceVariant);
    return Material(
      color: (accent || filled)
          ? color.withValues(alpha: accent ? 0.14 : 0.1)
          : scheme.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: (accent || filled)
                  ? color.withValues(alpha: 0.45)
                  : scheme.outlineVariant,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight:
                      accent || filled ? FontWeight.w700 : FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
