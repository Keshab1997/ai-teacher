import 'package:local_vault_backup/local_vault_backup.dart';

import '../app_config.dart';
import 'app_preferences.dart';
import 'homework_store.dart';
import 'scan_store.dart';
import 'study_memory_store.dart';
import 'teacher_services.dart';

/// Schema v2 vault backup: UI preferences plus the owner-scoped local Hive
/// study records (`scans`, `homework`, `study_memories`) in one
/// password-encrypted JSON. v1 preference-only backups still restore through
/// the registered migration step.
class StudyVaultBackup {
  StudyVaultBackup({
    required this.preferences,
    required this.scans,
    required this.homework,
    required this.memory,
  });

  /// Builds the full study-vault engine for the app's [TeacherServices].
  static VaultBackupEngine createEngine(TeacherServices services) {
    return StudyVaultBackup(
      preferences: services.preferences,
      scans: services.scans,
      homework: services.homework,
      memory: services.memory,
    ).createEngine();
  }

  static const int schemaVersion = 2;

  static const String kMetadata = 'metadata';
  static const String kScans = 'scans';
  static const String kHomework = 'homework';
  static const String kMemories = 'study_memories';

  final AppPreferences preferences;
  final ScanStore scans;
  final HomeworkStore homework;
  final StudyMemoryStore memory;

  /// A cloud-configured build without an active session must never write
  /// records into the shared `account:signed_out` scope.
  bool get _cloudSignedOut => scans.isCloud && scans.ownerIdentity == null;

  VaultBackupEngine createEngine() {
    return VaultBackupEngine(
      appId: AppConfig.packageId,
      schemaVersion: schemaVersion,
      adapter: CallbackVaultAdapter(
        onExport: exportData,
        onImport: importData,
        onSummary: buildSummary,
      ),
      migrator: VaultMigrator(steps: <int, VaultMigrationStep>{
        1: _migrateV1ToV2,
      }),
    );
  }

  Future<Map<String, dynamic>> exportData() async {
    return <String, dynamic>{
      ...await preferences.exportVaultData(),
      kMetadata: <String, dynamic>{
        'exported_at_utc': DateTime.now().toUtc().toIso8601String(),
        'scope_kind': scans.isCloud ? 'account' : 'device',
      },
      kScans: await scans.exportRecords(),
      kHomework: await homework.exportRecords(),
      kMemories: await memory.exportRecords(),
    };
  }

  Future<Map<String, Object?>> buildSummary(
      Map<String, dynamic> exportedData) async {
    return <String, Object?>{
      'scans': _count(exportedData, kScans),
      'homework': _count(exportedData, kHomework),
      'study_memories': _count(exportedData, kMemories),
    };
  }

  static int _count(Map<String, dynamic> data, String key) =>
      (data[key] as List?)?.length ?? 0;

  /// Validates the whole payload structure before mutating anything, then
  /// restores preferences and merges records into the current scope only.
  Future<void> importData(Map<String, dynamic> payload) async {
    if (_cloudSignedOut) {
      throw StateError('Sign-in required');
    }
    final scansRaw = _records(payload, kScans);
    final homeworkRaw = _records(payload, kHomework);
    final memoriesRaw = _records(payload, kMemories);
    await preferences.importVaultData(payload);
    await scans.importRecords(scansRaw);
    await homework.importRecords(homeworkRaw);
    await memory.importRecords(memoriesRaw);
  }

  static List<Map<String, dynamic>> _records(
      Map<String, dynamic> payload, String key) {
    final raw = payload[key];
    if (raw == null) return const <Map<String, dynamic>>[];
    if (raw is! List) {
      throw FormatException('Backup field "$key" must be an array.');
    }
    final out = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is! Map) {
        throw FormatException('Backup field "$key" has a non-object entry.');
      }
      out.add(Map<String, dynamic>.from(item));
    }
    return out;
  }

  /// v1 backups held preferences only; give them empty record arrays and
  /// metadata so the v2 import path restores them cleanly.
  static Map<String, dynamic> _migrateV1ToV2(Map<String, dynamic> payload) {
    return <String, dynamic>{
      ...payload,
      kMetadata: payload[kMetadata] is Map
          ? payload[kMetadata]
          : <String, dynamic>{
              'exported_at_utc': '',
              'scope_kind': 'device',
            },
      kScans: payload[kScans] ?? const <dynamic>[],
      kHomework: payload[kHomework] ?? const <dynamic>[],
      kMemories: payload[kMemories] ?? const <dynamic>[],
    };
  }
}
