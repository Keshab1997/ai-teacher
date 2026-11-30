import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';

import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../utils/chat_ux_helpers.dart';
import 'lesson_rich_text.dart';

/// Keeps chat actions while rendering the lesson in Warm Study Studio style,
/// with clean TTS speech formatting, Play/Stop voice toggle, and 1-tap
/// contextual follow-up chips on the latest assistant reply.
class LessonMessageBubble extends StatelessWidget {
  const LessonMessageBubble({
    super.key,
    required this.message,
    required this.strings,
    this.onSpeak,
    this.onStopSpeak,
    this.isSpeaking = false,
    this.onRetry,
    this.legalController,
    this.legalStrings,
    this.promptText,
    this.followUpPrompts = const <String>[],
    this.onSelectFollowUp,
  });

  final AiChatMessage message;
  final AiChatStrings strings;
  final ValueChanged<String>? onSpeak;
  final VoidCallback? onStopSpeak;
  final bool isSpeaking;
  final VoidCallback? onRetry;
  final LegalConsentController? legalController;
  final LegalStrings? legalStrings;
  final String? promptText;
  final List<String> followUpPrompts;
  final ValueChanged<String>? onSelectFollowUp;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final user = message.role == AiMessageRole.user;
    final scope = context.dependOnInheritedWidgetOfExactType<TeacherScope>();
    final bn = scope?.services.isBangla ?? false;
    final resolvedLegalController =
        legalController ?? scope?.services.legalController;
    final resolvedLegalStrings =
        legalStrings ?? (bn ? const LegalStrings.bn() : const LegalStrings());

    final Color foreground = user
        ? Colors.white
        : message.isError
            ? scheme.onErrorContainer
            : scheme.onSurface;

    final BorderRadius radius = user
        ? const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
            bottomLeft: Radius.circular(20),
            bottomRight: Radius.circular(6),
          )
        : const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
            bottomLeft: Radius.circular(6),
            bottomRight: Radius.circular(20),
          );

    final BoxDecoration decoration = user
        ? BoxDecoration(
            gradient: const LinearGradient(
              colors: <Color>[AppColors.indigo, Color(0xFF453CA8)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: radius,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: AppColors.indigoDeep.withValues(alpha: 0.2),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          )
        : message.isError
            ? BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: radius,
                border: Border.all(
                  color: scheme.error.withValues(alpha: 0.35),
                ),
              )
            : BoxDecoration(
                color: isDark ? AppColors.darkElevated : AppColors.paper,
                borderRadius: radius,
                border: Border.all(
                  color: isDark ? AppColors.darkBorder : AppColors.borderWarm,
                  width: 1.15,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: isDark
                        ? Colors.black.withValues(alpha: 0.22)
                        : AppColors.ink.withValues(alpha: 0.045),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              );

    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(
          crossAxisAlignment:
              user ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              margin: const EdgeInsets.symmetric(vertical: 5),
              padding: const EdgeInsets.fromLTRB(15, 12, 15, 7),
              decoration: decoration,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (message.fromCache)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.mint.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          strings.cachedBadgeLabel,
                          style: TextStyle(
                            color: user ? Colors.white : AppColors.mint,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  LessonRichText(
                    message.text,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 15,
                      height: 1.48,
                    ),
                  ),
                  if (!user)
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 2,
                      children: <Widget>[
                        IconButton(
                          tooltip: strings.copyTooltip,
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.copy_rounded,
                            size: 16,
                            color: scheme.onSurfaceVariant,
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
                            key: ValueKey<String>(
                              'bubble-speak-${message.id}',
                            ),
                            tooltip: isSpeaking
                                ? (bn ? 'পড়া বন্ধ করো' : 'Stop reading')
                                : strings.speakTooltip,
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              isSpeaking
                                  ? Icons.stop_circle_rounded
                                  : Icons.volume_up_rounded,
                              size: 18,
                              color:
                                  isSpeaking ? AppColors.coral : scheme.primary,
                            ),
                            onPressed: () {
                              if (isSpeaking && onStopSpeak != null) {
                                onStopSpeak!();
                              } else {
                                final clean = ChatUxHelpers.cleanForSpeech(
                                  message.text,
                                );
                                onSpeak!(
                                  clean.isEmpty ? message.text : clean,
                                );
                              }
                            },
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
            if (!user &&
                !message.isError &&
                followUpPrompts.isNotEmpty &&
                onSelectFollowUp != null)
              Padding(
                key: const ValueKey<String>('latest-reply-followups'),
                padding: const EdgeInsets.only(top: 2, bottom: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: followUpPrompts
                      .map(
                        (String prompt) => ActionChip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(
                            Icons.auto_awesome_rounded,
                            size: 13.5,
                            color: scheme.primary,
                          ),
                          label: Text(prompt),
                          labelStyle: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.primary,
                          ),
                          backgroundColor:
                              scheme.primary.withValues(alpha: 0.07),
                          side: BorderSide(
                            color: scheme.primary.withValues(alpha: 0.22),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                          onPressed: () => onSelectFollowUp!(prompt),
                        ),
                      )
                      .toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
