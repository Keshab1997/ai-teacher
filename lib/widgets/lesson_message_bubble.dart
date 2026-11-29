import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';

import '../services/teacher_services.dart';
import 'lesson_rich_text.dart';

/// Keeps chat actions while rendering the lesson instead of raw Markdown/TeX.
class LessonMessageBubble extends StatelessWidget {
  const LessonMessageBubble({
    super.key,
    required this.message,
    required this.strings,
    this.onSpeak,
    this.onRetry,
    this.legalController,
    this.legalStrings,
    this.promptText,
  });

  final AiChatMessage message;
  final AiChatStrings strings;
  final ValueChanged<String>? onSpeak;
  final VoidCallback? onRetry;
  final LegalConsentController? legalController;
  final LegalStrings? legalStrings;
  final String? promptText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final user = message.role == AiMessageRole.user;
    final scope = context.dependOnInheritedWidgetOfExactType<TeacherScope>();
    final resolvedLegalController =
        legalController ?? scope?.services.legalController;
    final resolvedLegalStrings = legalStrings ??
        ((scope?.services.isBangla ?? false)
            ? const LegalStrings.bn()
            : const LegalStrings());
    final background = user
        ? scheme.primaryContainer
        : message.isError
            ? scheme.errorContainer
            : scheme.surfaceContainerHigh;
    final foreground = user
        ? scheme.onPrimaryContainer
        : message.isError
            ? scheme.onErrorContainer
            : scheme.onSurface;
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: const EdgeInsets.fromLTRB(15, 13, 15, 8),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (message.fromCache)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    strings.cachedBadgeLabel,
                    style: TextStyle(color: foreground, fontSize: 10),
                  ),
                ),
              LessonRichText(
                message.text,
                style: TextStyle(color: foreground, fontSize: 15),
              ),
              if (!user)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: strings.copyTooltip,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.copy_rounded,
                        size: 16,
                        color: foreground,
                      ),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: message.text),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(strings.copiedToast)),
                          );
                        }
                      },
                    ),
                    if (!message.isError && onSpeak != null)
                      IconButton(
                        tooltip: strings.speakTooltip,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.volume_up_outlined,
                          size: 17,
                          color: foreground,
                        ),
                        onPressed: () => onSpeak!(message.text),
                      ),
                    if (!message.isError && resolvedLegalController != null)
                      AiReportFlagButton(
                        controller: resolvedLegalController,
                        responseText: message.text,
                        promptText: promptText,
                        strings: resolvedLegalStrings,
                      ),
                    if (message.isError && onRetry != null)
                      TextButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: Text(strings.retryLabel),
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
