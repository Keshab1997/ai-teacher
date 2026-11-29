import '../models/study_memory.dart';
import 'local_first_store.dart';

class StudyMemoryStore extends LocalFirstStore<StudyMemory> {
  StudyMemoryStore({super.prefs, super.database, super.seeded, super.client})
      : super(
            table: 'study_memories',
            legacyKey: 'ai_teacher_memory_v1',
            decode: StudyMemory.fromJson,
            encode: (r) => r.toJson(),
            legacyAccountCache: true);

  /// Local relevance selection bounds AI context cost, not stored history.
  /// Records remain inspectable in the notebook even when not selected.
  String contextFor(String query, {String subject = '', int budget = 16000}) {
    final terms = query
        .toLowerCase()
        .split(RegExp(r'[\s.,!?।]+'))
        .where((s) => s.length > 2)
        .toSet();
    int score(StudyMemory r) {
      final text = '${r.subject} ${r.title} ${r.content}'.toLowerCase();
      return terms.where(text.contains).length +
          (subject.isNotEmpty && r.subject == subject ? 4 : 0);
    }

    final lower = query.toLowerCase();
    final indiaNow =
        DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final explicitDate =
        RegExp(r'\b\d{4}-\d{2}-\d{2}\b').firstMatch(query)?.group(0);
    final relativeDay = lower.contains('yesterday') || lower.contains('গতকাল')
        ? indiaNow.subtract(const Duration(days: 1))
        : lower.contains('today') || lower.contains('আজকে')
            ? indiaNow
            : null;
    final day = explicitDate ?? relativeDay?.toIso8601String().substring(0, 10);
    final ranked = records.where((r) {
      if (subject.isNotEmpty && r.subject != subject) return false;
      if (day == null) return true;
      final date = DateTime.tryParse(r.createdAtIso)
          ?.toUtc()
          .add(const Duration(hours: 5, minutes: 30))
          .toIso8601String()
          .substring(0, 10);
      return date == day;
    }).toList()
      ..sort((a, b) {
        final rank = score(b).compareTo(score(a));
        return rank == 0 ? b.createdAtIso.compareTo(a.createdAtIso) : rank;
      });
    final parts = <String>[];
    int size = 0;
    for (final r in ranked) {
      if (parts.length == 12 || size >= budget) break;
      final text = r.evidence;
      final available = budget - size;
      parts.add(text.length > available
          ? '${text.substring(0, available)} [excerpt truncated]'
          : text);
      size += parts.last.length;
    }
    final result = parts.join('\n\n');
    return result.length > budget ? result.substring(0, budget) : result;
  }

  /// Compact, token-bounded continuity summary of the student's latest lessons
  /// and homework attempts in [subject], used when the student enables
  /// "Include previous study context" in classroom chat.
  String recentContinuitySummary({
    String subject = '',
    int maxItems = 4,
    int maxChars = 900,
  }) {
    final normalizedSubject = subject.trim().toLowerCase();
    final matching = records.where((r) {
      if (normalizedSubject.isEmpty) return true;
      return r.subject.trim().toLowerCase() == normalizedSubject;
    }).toList()
      ..sort((a, b) => b.createdAtIso.compareTo(a.createdAtIso));

    final chosen = matching.isNotEmpty ? matching : records.toList()
      ..sort((a, b) => b.createdAtIso.compareTo(a.createdAtIso));
    if (chosen.isEmpty) return '';

    final lines = <String>[];
    var totalLen = 0;
    for (final item in chosen.take(maxItems)) {
      final snippet = item.content.replaceAll(RegExp(r'\s+'), ' ').trim();
      final clipped =
          snippet.length > 180 ? '${snippet.substring(0, 180)}…' : snippet;
      final entry =
          '- [${item.kind == 'homework' ? 'Homework' : 'Lesson'} · ${item.subject}] ${item.title}: $clipped';
      if (totalLen + entry.length > maxChars) break;
      lines.add(entry);
      totalLen += entry.length + 1;
    }
    return lines.join('\n');
  }

  Future<void> capture(StudyMemory record) async {
    final owner = ownerIdentity;
    try {
      await add(record);
    } catch (_) {
      if (owner == ownerIdentity) reportLocalFailure();
    }
  }
}
