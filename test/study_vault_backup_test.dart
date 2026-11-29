import 'dart:convert';

import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/homework_store.dart';
import 'package:ai_teacher/services/local_study_database.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/study_memory_store.dart';
import 'package:ai_teacher/services/study_vault_backup.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:flutter/material.dart';
import 'package:local_vault_backup/local_vault_backup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'homework_test.dart' show authSession, mcqTask;
import 'saved_lessons_test.dart' show lesson;
import 'study_memory_test.dart' as mem_fixture show memory;

SupabaseSessionService cloudSession() => SupabaseSessionService(
    supabaseUrl: 'https://example.supabase.co', anonKey: 'public');

StudyVaultBackup vault({
  required AppPreferences preferences,
  required ScanStore scans,
  required HomeworkStore homework,
  required StudyMemoryStore memory,
}) =>
    StudyVaultBackup(
      preferences: preferences,
      scans: scans,
      homework: homework,
      memory: memory,
    );

void main() {
  test('encrypted round-trip restores preferences and all study stores',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = LocalStudyDatabase(prefs: prefs);
    final client = MockClient((_) async => http.Response('', 204));
    final preferences = await AppPreferences.load();
    await preferences.setThemeMode(ThemeMode.dark);
    await preferences.setBangla(false);
    final scans = ScanStore(database: db, client: client);
    final homework = HomeworkStore(database: db, client: client);
    final memory = StudyMemoryStore(database: db, client: client);
    addTearDown(scans.dispose);
    addTearDown(homework.dispose);
    addTearDown(memory.dispose);
    final task = mcqTask();
    await scans.add(lesson(id: 'scan-1'));
    await homework.add(task);
    await memory.add(mem_fixture.memory(id: 'mem-1'));

    final engine = vault(
            preferences: preferences,
            scans: scans,
            homework: homework,
            memory: memory)
        .buildEngine();
    expect(engine.schemaVersion, 2);
    final backupJson = await engine.createBackupJson(password: 'hunter2');
    // Payload is encrypted: record contents must not appear in cleartext.
    expect(backupJson, isNot(contains('scan-1')));
    expect(backupJson, isNot(contains('Plants need light.')));

    // Restore into a fresh device: separate database + in-memory preferences.
    final db2 = LocalStudyDatabase();
    final prefs2 = AppPreferences.inMemory();
    final scans2 = ScanStore(database: db2, client: client);
    final homework2 = HomeworkStore(database: db2, client: client);
    final memory2 = StudyMemoryStore(database: db2, client: client);
    addTearDown(scans2.dispose);
    addTearDown(homework2.dispose);
    addTearDown(memory2.dispose);
    final engine2 = vault(
            preferences: prefs2,
            scans: scans2,
            homework: homework2,
            memory: memory2)
        .buildEngine();

    final result =
        await engine2.restoreBackupJson(backupJson, password: 'hunter2');
    expect(result.wasMigrated, isFalse);
    expect(prefs2.themeMode, ThemeMode.dark);
    expect(prefs2.isBangla, isFalse);
    expect(scans2.records.single.id, 'scan-1');
    expect(homework2.records.single.id, task.id);
    expect(memory2.records.single.id, 'mem-1');
    expect(memory2.records.single.content, 'Plants need sunlight.');

    // Wrong password must fail without touching storage.
    await expectLater(
      engine2.restoreBackupJson(backupJson, password: 'wrong'),
      throwsA(isA<VaultException>()),
    );
    expect(scans2.records.single.id, 'scan-1');
  });

  test('v1 preference-only backup migrates and restores cleanly', () async {
    final legacyPrefs = AppPreferences.inMemory();
    await legacyPrefs.setThemeMode(ThemeMode.light);
    await legacyPrefs.setBangla(true);
    // Preferences-only engine stays on schema v1.
    final legacyEngine = legacyPrefs.createVaultEngine();
    expect(legacyEngine.schemaVersion, 1);
    final backupJson = await legacyEngine.createBackupJson(password: 'pw');
    expect(legacyEngine.inspectBackupJson(backupJson).schemaVersion, 1);

    final prefs2 = AppPreferences.inMemory();
    final db2 = LocalStudyDatabase();
    final client = MockClient((_) async => http.Response('', 204));
    final scans2 = ScanStore(database: db2, client: client);
    final homework2 = HomeworkStore(database: db2, client: client);
    final memory2 = StudyMemoryStore(database: db2, client: client);
    addTearDown(scans2.dispose);
    addTearDown(homework2.dispose);
    addTearDown(memory2.dispose);
    final engine2 = vault(
            preferences: prefs2,
            scans: scans2,
            homework: homework2,
            memory: memory2)
        .buildEngine();

    final result = await engine2.restoreBackupJson(backupJson, password: 'pw');
    expect(result.wasMigrated, isTrue);
    expect(result.migratedFromVersion, 1);
    expect(result.migratedToVersion, 2);
    expect(prefs2.themeMode, ThemeMode.light);
    expect(prefs2.isBangla, isTrue);
    expect(scans2.records, isEmpty);
    expect(homework2.records, isEmpty);
    expect(memory2.records, isEmpty);
  });

  test('owner isolation: user-a export restores only into user-b scope',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = LocalStudyDatabase(prefs: prefs);
    final client = MockClient((_) async => http.Response('', 204));
    final sessionA = cloudSession()..adoptSession(authSession('user-a'));
    final sessionB = cloudSession()..adoptSession(authSession('user-b'));
    addTearDown(sessionA.dispose);
    addTearDown(sessionB.dispose);

    final scansA = ScanStore(database: db, client: client)
      ..bindSession(sessionA);
    final memoryA = StudyMemoryStore(database: db, client: client)
      ..bindSession(sessionA);
    final homeworkA = HomeworkStore(database: db, client: client)
      ..bindSession(sessionA);
    addTearDown(scansA.dispose);
    addTearDown(memoryA.dispose);
    addTearDown(homeworkA.dispose);
    await scansA.add(lesson(id: 'a-scan'));
    await memoryA.add(mem_fixture.memory(id: 'a-mem'));
    await scansA.sync();
    await memoryA.sync();

    final backupJson = await vault(
            preferences: AppPreferences.inMemory(),
            scans: scansA,
            homework: homeworkA,
            memory: memoryA)
        .buildEngine()
        .createBackupJson(password: 'pw');

    final scansB = ScanStore(database: db, client: client)
      ..bindSession(sessionB);
    final memoryB = StudyMemoryStore(database: db, client: client)
      ..bindSession(sessionB);
    final homeworkB = HomeworkStore(database: db, client: client)
      ..bindSession(sessionB);
    addTearDown(scansB.dispose);
    addTearDown(memoryB.dispose);
    addTearDown(homeworkB.dispose);
    await vault(
            preferences: AppPreferences.inMemory(),
            scans: scansB,
            homework: homeworkB,
            memory: memoryB)
        .buildEngine()
        .restoreBackupJson(backupJson, password: 'pw');

    // Records landed in user-b's own scope...
    expect(scansB.records.map((r) => r.id), contains('a-scan'));
    expect(memoryB.records.map((r) => r.id), contains('a-mem'));
    // ...and user-a's stored envelope is untouched (no leak, no deletion).
    final rawA = prefs.getString('local_first_v1:study_pages:account:user-a');
    expect(rawA, isNotNull);
    final envelopeA = jsonDecode(rawA!) as Map;
    expect(
        (envelopeA['records'] as List).map((r) => r['id']), contains('a-scan'));
    expect(scansA.records.single.id, 'a-scan');
    expect(prefs.getString('local_first_v1:study_pages:account:user-b'),
        isNotNull);
  });

  test('export omits outbox internals and session tokens', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = LocalStudyDatabase(prefs: prefs);
    // Failing client keeps the record in the pending outbox.
    final client = MockClient((_) async => http.Response('', 503));
    final session = cloudSession()..adoptSession(authSession('user-a'));
    addTearDown(session.dispose);
    final scans = ScanStore(database: db, client: client)..bindSession(session);
    addTearDown(scans.dispose);
    await scans.add(lesson(id: 'pending-1'));
    expect(scans.hasPending, isTrue);
    final exported = jsonEncode(await scans.exportRecords());
    expect(exported, contains('pending-1'));
    expect(exported, isNot(contains('seq')));
    expect(exported, isNot(contains('outbox')));
    expect(exported, isNot(contains('test-token')));
  });

  test('restore while signed out in a cloud store fails cleanly', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = LocalStudyDatabase(prefs: prefs);
    final client = MockClient((_) async => http.Response('', 204));

    // Build a valid v2 backup from a device-mode store.
    final sourceDb = LocalStudyDatabase();
    final sourceScans = ScanStore(database: sourceDb, client: client);
    addTearDown(sourceScans.dispose);
    await sourceScans.add(lesson(id: 'dev-scan'));
    final backupJson = await vault(
      preferences: AppPreferences.inMemory(),
      scans: sourceScans,
      homework: HomeworkStore(database: sourceDb, client: client),
      memory: StudyMemoryStore(database: sourceDb, client: client),
    ).buildEngine().createBackupJson(password: 'pw');

    // Cloud-configured but signed out: import must fail before mutating.
    final session = cloudSession(); // configured, no adoptSession
    addTearDown(session.dispose);
    final scans = ScanStore(database: db, client: client)..bindSession(session);
    final homework = HomeworkStore(database: db, client: client)
      ..bindSession(session);
    final memory = StudyMemoryStore(database: db, client: client)
      ..bindSession(session);
    addTearDown(scans.dispose);
    addTearDown(homework.dispose);
    addTearDown(memory.dispose);
    final targetPrefs = AppPreferences.inMemory();
    await targetPrefs.setThemeMode(ThemeMode.dark);

    final engine = vault(
            preferences: targetPrefs,
            scans: scans,
            homework: homework,
            memory: memory)
        .buildEngine();
    await expectLater(
      engine.restoreBackupJson(backupJson, password: 'pw'),
      throwsA(isA<StateError>()),
    );
    expect(scans.records, isEmpty);
    expect(homework.records, isEmpty);
    expect(memory.records, isEmpty);
    expect(targetPrefs.themeMode, ThemeMode.dark); // preferences untouched too
    expect(prefs.getString('local_first_v1:study_pages:account:signed_out'),
        isNull);
  });

  test('corrupt backup item fails atomically without mutating records',
      () async {
    final db = LocalStudyDatabase();
    final client = MockClient((_) async => http.Response('', 204));
    final scans = ScanStore(database: db, client: client);
    addTearDown(scans.dispose);
    await scans.add(lesson(id: 'keep-me'));
    // Missing id -> validation error before any mutation.
    await expectLater(
      scans.importRecords(<Map<String, dynamic>>[
        lesson(id: 'new-one').toJson(),
        <String, dynamic>{'title': 'no id here'},
      ]),
      throwsA(isA<FormatException>()),
    );
    expect(scans.records.map((r) => r.id), <String>['keep-me']);
  });
}
