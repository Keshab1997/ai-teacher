import 'dart:math';
import '../models/scan_record.dart';
import 'local_first_store.dart';

class ScanStore extends LocalFirstStore<ScanRecord> {
  ScanStore({super.prefs, super.database, super.seeded, super.client})
      : super(
            table: 'study_pages',
            legacyKey: 'ai_teacher_scans_v1',
            decode: ScanRecord.fromJson,
            encode: (r) => r.toJson());
  static String newId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
