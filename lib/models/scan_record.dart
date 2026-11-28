/// A saved page the student studied — local-first, synced to Supabase when a
/// session exists.
class ScanRecord {
  const ScanRecord({
    required this.id,
    required this.title,
    required this.subject,
    required this.source,
    required this.extractedText,
    required this.explanation,
    required this.createdAtIso,
    this.pageNumber,
  });

  final String id;
  final String title;
  final String subject;

  /// `scan` for a camera page, `pdf` for an imported document page.
  final String source;
  final String extractedText;
  final String explanation;
  final String createdAtIso;
  final int? pageNumber;

  factory ScanRecord.fromJson(Map<String, dynamic> json) {
    return ScanRecord(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      subject: json['subject'] as String? ?? '',
      source: json['source'] as String? ?? 'scan',
      extractedText: json['extracted_text'] as String? ?? '',
      explanation: json['explanation'] as String? ?? '',
      createdAtIso: json['created_at'] as String? ?? '',
      pageNumber: (json['page_number'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'subject': subject,
        'source': source,
        'extracted_text': extractedText,
        'explanation': explanation,
        'created_at': createdAtIso,
        'page_number': pageNumber,
      };

  DateTime get createdAt =>
      DateTime.tryParse(createdAtIso) ?? DateTime.fromMillisecondsSinceEpoch(0);
}
