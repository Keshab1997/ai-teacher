import 'dart:typed_data';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:bangla_kit/bangla_kit.dart';

import 'hub_diagram_models.dart';
import 'hub_quiz_models.dart';

/// Categories for persistent Long-Term AI Memories (matching `ai_key_hub`).
enum HubMemoryCategory {
  profile('profile', 'Profile', 'প্রোফাইল'),
  rule('rule', 'Rule', 'নিয়ম'),
  project('project', 'Topic', 'অধ্যায়'),
  preference('preference', 'Preference', 'পছন্দ'),
  general('general', 'General', 'সাধারণ'),
  // Saved by the app itself (explanations, quiz results), never by hand.
  activity('activity', 'Activity', 'কার্যকলাপ');

  const HubMemoryCategory(this.wireValue, this.labelEn, this.labelBn);
  final String wireValue;
  final String labelEn;
  final String labelBn;

  String label(bool bn) => bn ? labelBn : labelEn;

  static HubMemoryCategory fromWire(String? value) {
    for (final item in values) {
      if (item.wireValue == value) return item;
    }
    return HubMemoryCategory.general;
  }
}

/// One persistent user study memory injected selectively via Unicode BM25.
/// [auto] marks entries the app wrote itself (an explanation that finished, a
/// quiz result) — they are kept to the newest few dozen and always travel in
/// the "recent activity" block, while hand-written pins stay BM25-selected.
class HubMemoryItem {
  const HubMemoryItem({
    required this.id,
    required this.content,
    this.category = HubMemoryCategory.general,
    this.enabled = true,
    required this.createdAt,
    required this.updatedAt,
    this.auto = false,
    this.subject = '',
  });

  final String id;
  final String content;
  final HubMemoryCategory category;
  final bool enabled;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool auto;
  final String subject;

  HubMemoryItem copyWith({
    String? content,
    HubMemoryCategory? category,
    bool? enabled,
    DateTime? updatedAt,
  }) {
    return HubMemoryItem(
      id: id,
      content: content ?? this.content,
      category: category ?? this.category,
      enabled: enabled ?? this.enabled,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      auto: auto,
      subject: subject,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'content': content,
        'category': category.wireValue,
        'enabled': enabled,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        if (auto) 'auto': true,
        if (subject.trim().isNotEmpty) 'subject': subject,
      };

  factory HubMemoryItem.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return HubMemoryItem(
      id: json['id'] as String? ?? 'mem-${now.microsecondsSinceEpoch}',
      content: json['content'] as String? ?? '',
      category: HubMemoryCategory.fromWire(json['category'] as String?),
      enabled: json['enabled'] != false,
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ?? now,
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? '') ?? now,
      auto: json['auto'] == true,
      subject: json['subject'] as String? ?? '',
    );
  }
}

/// Message sender role in a chat session.
enum HubTurnRole {
  user('user'),
  assistant('assistant'),
  error('error');

  const HubTurnRole(this.wireValue);
  final String wireValue;

  static HubTurnRole fromWire(String? v) {
    for (final r in values) {
      if (r.wireValue == v) return r;
    }
    return HubTurnRole.user;
  }
}

/// Telemetry & token-saving metadata attached to an assistant reply.
class HubTurnMeta {
  const HubTurnMeta({
    this.provider,
    this.model,
    this.latencyMs,
    this.ttftMs,
    this.preflightMs,
    this.promptTokens,
    this.completionTokens,
    this.attempts,
    this.streaming = false,
    this.aborted = false,
    this.cached = false,
    this.hedged = false,
    this.savedTokens = 0,
    this.savingsLabel,
  });

  final String? provider;
  final String? model;
  final int? latencyMs;
  final int? ttftMs;
  final int? preflightMs;
  final int? promptTokens;
  final int? completionTokens;
  final int? attempts;
  final bool streaming;
  final bool aborted;
  final bool cached;
  final bool hedged;
  final int savedTokens;
  final String? savingsLabel;

  HubTurnMeta copyWith({
    String? provider,
    String? model,
    int? latencyMs,
    int? ttftMs,
    int? preflightMs,
    int? promptTokens,
    int? completionTokens,
    int? attempts,
    bool? streaming,
    bool? aborted,
    bool? cached,
    bool? hedged,
    int? savedTokens,
    String? savingsLabel,
  }) {
    return HubTurnMeta(
      provider: provider ?? this.provider,
      model: model ?? this.model,
      latencyMs: latencyMs ?? this.latencyMs,
      ttftMs: ttftMs ?? this.ttftMs,
      preflightMs: preflightMs ?? this.preflightMs,
      promptTokens: promptTokens ?? this.promptTokens,
      completionTokens: completionTokens ?? this.completionTokens,
      attempts: attempts ?? this.attempts,
      streaming: streaming ?? this.streaming,
      aborted: aborted ?? this.aborted,
      cached: cached ?? this.cached,
      hedged: hedged ?? this.hedged,
      savedTokens: savedTokens ?? this.savedTokens,
      savingsLabel: savingsLabel ?? this.savingsLabel,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (provider != null) 'provider': provider,
        if (model != null) 'model': model,
        if (latencyMs != null) 'latency_ms': latencyMs,
        if (ttftMs != null) 'ttft_ms': ttftMs,
        if (preflightMs != null) 'preflight_ms': preflightMs,
        if (promptTokens != null) 'prompt_tokens': promptTokens,
        if (completionTokens != null) 'completion_tokens': completionTokens,
        if (attempts != null) 'attempts': attempts,
        if (aborted) 'aborted': true,
        if (cached) 'cached': true,
        if (hedged) 'hedged': true,
        if (savedTokens > 0) 'saved_tokens': savedTokens,
        if (savingsLabel != null) 'savings_label': savingsLabel,
      };

  factory HubTurnMeta.fromJson(Map<String, dynamic> json) {
    return HubTurnMeta(
      provider: json['provider'] as String?,
      model: json['model'] as String?,
      latencyMs: (json['latency_ms'] as num?)?.toInt(),
      ttftMs: (json['ttft_ms'] as num?)?.toInt(),
      preflightMs: (json['preflight_ms'] as num?)?.toInt(),
      promptTokens: (json['prompt_tokens'] as num?)?.toInt(),
      completionTokens: (json['completion_tokens'] as num?)?.toInt(),
      attempts: (json['attempts'] as num?)?.toInt(),
      aborted: json['aborted'] == true,
      cached: json['cached'] == true,
      hedged: json['hedged'] == true,
      savedTokens: (json['saved_tokens'] as num?)?.toInt() ?? 0,
      savingsLabel: json['savings_label'] as String?,
    );
  }
}

/// One message bubble in a conversation.
///
/// [quiz] is set on the assistant turn that opens an interactive MCQ game
/// (`HubQuizState`); the bubble then renders a tappable card instead of
/// asking the student to type "2". [apiText] carries the quiz's live summary
/// so later model calls see "answered 3/5, missed Q2" in a few tokens.
/// [replies] are turn-specific tappable answers (e.g. the subjects Madam
/// offers when she asks "which subject shall we play?"); they persist with
/// the turn but only render under the newest one.
class HubChatTurn {
  const HubChatTurn({
    required this.id,
    required this.role,
    required this.content,
    this.apiText,
    this.badge,
    this.imagePreviewBytes,
    required this.createdAt,
    this.meta,
    this.quiz,
    this.replies = const <HubQuickReply>[],
    this.diagram,
  });

  final String id;
  final HubTurnRole role;
  final String content;
  final String? apiText;
  final String? badge;
  final Uint8List? imagePreviewBytes;
  final DateTime createdAt;
  final HubTurnMeta? meta;
  final HubQuizState? quiz;
  final List<HubQuickReply> replies;

  /// The picture Madam drew with this answer, if any.
  final HubDiagram? diagram;

  HubChatTurn copyWith({
    String? content,
    String? apiText,
    String? badge,
    HubTurnMeta? meta,
    HubQuizState? quiz,
    List<HubQuickReply>? replies,
    HubDiagram? diagram,
    bool clearDiagram = false,
  }) {
    return HubChatTurn(
      id: id,
      role: role,
      content: content ?? this.content,
      apiText: apiText ?? this.apiText,
      badge: badge ?? this.badge,
      imagePreviewBytes: imagePreviewBytes,
      createdAt: createdAt,
      meta: meta ?? this.meta,
      quiz: quiz ?? this.quiz,
      replies: replies ?? this.replies,
      diagram: clearDiagram ? null : (diagram ?? this.diagram),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'role': role.wireValue,
        'content': content,
        if (apiText != null) 'api_text': apiText,
        if (badge != null) 'badge': badge,
        'created_at': createdAt.toIso8601String(),
        if (meta != null) 'meta': meta!.toJson(),
        if (quiz != null) 'quiz': quiz!.toJson(),
        if (diagram != null) 'diagram': diagram!.toJson(),
        if (replies.isNotEmpty)
          'replies': replies
              .map((r) =>
                  <String, dynamic>{'label': r.label, 'prompt': r.prompt})
              .toList(),
      };

  factory HubChatTurn.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return HubChatTurn(
      id: json['id'] as String? ?? 'turn-${now.microsecondsSinceEpoch}',
      role: HubTurnRole.fromWire(json['role'] as String?),
      content: json['content'] as String? ?? '',
      apiText: json['api_text'] as String?,
      badge: json['badge'] as String?,
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ?? now,
      meta: json['meta'] is Map<String, dynamic>
          ? HubTurnMeta.fromJson(json['meta'] as Map<String, dynamic>)
          : null,
      quiz: json['quiz'] is Map<String, dynamic>
          ? HubQuizState.fromJson(
              Map<String, dynamic>.from(json['quiz'] as Map))
          : null,
      diagram: json['diagram'] is Map<String, dynamic>
          ? HubDiagram.fromJson(
              Map<String, dynamic>.from(json['diagram'] as Map))
          : null,
      replies: (json['replies'] is List ? json['replies'] as List : const [])
          .whereType<Map<Object?, Object?>>()
          .map((r) => HubQuickReply(
                label: '${r['label'] ?? ''}',
                prompt: '${r['prompt'] ?? ''}',
              ))
          .where((r) => r.label.trim().isNotEmpty && r.prompt.trim().isNotEmpty)
          .toList(),
    );
  }
}

/// One tappable suggestion shown under a bubble (label on the chip, the
/// sentence it sends).
class HubQuickReply {
  const HubQuickReply({required this.label, required this.prompt});
  final String label;
  final String prompt;
}

/// A saved chat conversation in the History Sidebar/Drawer.
class HubChatSession {
  const HubChatSession({
    required this.id,
    required this.title,
    this.pinned = false,
    this.subject = '',
    this.messages = const <HubChatTurn>[],
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final bool pinned;
  final String subject;
  final List<HubChatTurn> messages;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get messageCount => messages.length;

  HubChatSession copyWith({
    String? title,
    bool? pinned,
    String? subject,
    List<HubChatTurn>? messages,
    DateTime? updatedAt,
  }) {
    return HubChatSession(
      id: id,
      title: title ?? this.title,
      pinned: pinned ?? this.pinned,
      subject: subject ?? this.subject,
      messages: messages ?? this.messages,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'pinned': pinned,
        'subject': subject,
        'messages': messages.map((m) => m.toJson()).toList(),
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory HubChatSession.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    final rawMsgs = json['messages'] as List<dynamic>? ?? const <dynamic>[];
    return HubChatSession(
      id: json['id'] as String? ?? 'sess-${now.microsecondsSinceEpoch}',
      title: json['title'] as String? ?? 'New Chat',
      pinned: json['pinned'] == true,
      subject: json['subject'] as String? ?? '',
      messages: rawMsgs
          .whereType<Map<String, dynamic>>()
          .map(HubChatTurn.fromJson)
          .toList(),
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ?? now,
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? '') ?? now,
    );
  }
}

/// How the Local Document Vault packs extracted text into a prompt.
enum HubDocContextMode {
  smartFocus('Smart Focus (RAG)', 'স্মার্ট ফোকাস (RAG)'),
  selectedPages('Selected Pages', 'নির্বাচিত পাতা'),
  fullDigest('Full Digest', 'পুরো সারসংক্ষেপ');

  const HubDocContextMode(this.labelEn, this.labelBn);
  final String labelEn;
  final String labelBn;

  String label(bool bn) => bn ? labelBn : labelEn;
}

/// One locally extracted page inside the Multi-Page Document Vault.
class HubDocPageItem {
  const HubDocPageItem({
    required this.id,
    required this.sourceName,
    required this.pageNumber,
    required this.label,
    required this.text,
    required this.tokens,
    required this.wordCount,
    this.selected = true,
  });

  final String id;
  final String sourceName;
  final int pageNumber;
  final String label;
  final String text;
  final int tokens;
  final int wordCount;
  final bool selected;

  HubDocPageItem copyWith({
    String? text,
    int? tokens,
    int? wordCount,
    bool? selected,
  }) {
    return HubDocPageItem(
      id: id,
      sourceName: sourceName,
      pageNumber: pageNumber,
      label: label,
      text: text ?? this.text,
      tokens: tokens ?? this.tokens,
      wordCount: wordCount ?? this.wordCount,
      selected: selected ?? this.selected,
    );
  }
}

class HubDocContextPacket {
  const HubDocContextPacket({
    required this.mode,
    required this.contextBlock,
    required this.usedTokens,
    required this.fullDocTokens,
    required this.visionBaselineTokens,
    required this.includedPageNumbers,
    required this.totalSelectedPages,
    required this.savingsPercent,
    required this.summaryBadge,
  });

  final HubDocContextMode mode;
  final String contextBlock;
  final int usedTokens;
  final int fullDocTokens;
  final int visionBaselineTokens;
  final List<int> includedPageNumbers;
  final int totalSelectedPages;
  final int savingsPercent;
  final String summaryBadge;
}

class HubDocStudyPreset {
  const HubDocStudyPreset({
    required this.labelEn,
    required this.labelBn,
    required this.promptEn,
    required this.promptBn,
    required this.mode,
  });

  final String labelEn;
  final String labelBn;
  final String promptEn;
  final String promptBn;
  final HubDocContextMode mode;

  String label(bool bn) => bn ? labelBn : labelEn;
  String prompt(bool bn) => bn ? promptBn : promptEn;
}

class HubAttachedImage {
  const HubAttachedImage({
    required this.bytes,
    required this.name,
    this.mimeType = 'image/jpeg',
  });

  final Uint8List bytes;
  final String name;
  final String mimeType;
}

/// A textbook page the chat was opened on: a PDF book page (its extracted
/// text, or the rendered page image when the PDF has no text layer) or a
/// photo of a scanned page. The page rides along with every turn until the
/// student detaches it, so Madam answers from the page itself instead of
/// general knowledge — the same screen as any other Deepa chat, with the
/// page as its source.
class HubSourcePage {
  const HubSourcePage({
    this.pageText,
    this.imageBytes,
    this.pageNumber,
    this.title = '',
    this.shelfBookId,
    this.shelfScanImageId,
  });

  /// Text extracted from the page, when there is a text layer.
  final String? pageText;

  /// The page as a picture (scans, and PDF pages without a text layer).
  final Uint8List? imageBytes;
  final int? pageNumber;

  /// "Book name · Page 12", the scan's own title, or the student's note.
  final String title;
  final String? shelfBookId;
  final String? shelfScanImageId;

  String get trimmedPageText => pageText?.trim() ?? '';
  bool get hasText => trimmedPageText.isNotEmpty;
  bool get hasImage => imageBytes != null && imageBytes!.isNotEmpty;
  String get trimmedTitle => title.trim();

  /// What the page is called in the header and in chat history.
  String displayTitle(bool bn) {
    final explicit = trimmedTitle;
    if (explicit.isNotEmpty) return explicit;
    if (pageNumber != null) {
      return bn
          ? 'পৃষ্ঠা ${BanglaDigits.toBangla(pageNumber!)}'
          : 'Page $pageNumber';
    }
    return bn ? 'বইয়ের পাতা' : 'Textbook page';
  }
}

class HubLiveSaverPreview {
  const HubLiveSaverPreview({
    required this.historySavedTokens,
    required this.compactedTurns,
    required this.memorySavedTokens,
    required this.selectedMemories,
    required this.totalActiveMemories,
  });

  final int historySavedTokens;
  final int compactedTurns;
  final int memorySavedTokens;
  final int selectedMemories;
  final int totalActiveMemories;

  int get totalSavedTokens => historySavedTokens + memorySavedTokens;
}

extension HubTierLabel on AiModelTier {
  String studioLabel(bool bn) => switch (this) {
        AiModelTier.fast => bn ? 'ফাস্ট' : 'Fast',
        AiModelTier.balanced => bn ? 'ব্যালেন্সড' : 'Balanced',
        AiModelTier.smart => bn ? 'স্মার্ট' : 'Smart',
      };
}
