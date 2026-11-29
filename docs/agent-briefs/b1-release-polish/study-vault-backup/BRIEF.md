# study-vault-backup — Worker B

**Repository:** `Keshab1997/ai-teacher`
**Goal:** Upgrade Settings → **Backup & Restore** (`local_vault_backup`) from preferences-only to a complete, owner-safe encrypted JSON backup & restore of local Hive study data (`scans`, `homework`, `memory`) plus UI preferences (`themeMode`, `isBangla`).

**Acceptance:**

1. `LocalFirstStore<T>` (`lib/services/local_first_store.dart`):
   - Add clean, safe snapshot export/import helpers for the **currently active scope only** (never reading or touching another account's Hive keys):
     - `Future<List<Map<String, dynamic>>> exportRecords()` awaits `localReady` and returns deep-copied `encode(record)` maps for current `_records`. Never include JWTs, pending outbox internals, or other owners' envelopes.
     - `Future<int> importRecords(Iterable<Map<String, dynamic>> rawItems)` rejects if `_accountPaused` (throws `StateError`) or if `isCloud && _owner == null` (signed-out cloud build cannot attribute records to an owner — throw a clear `StateError` so the UI tells the user to sign in first). Valid items decoded via `decode` are merged by `id` (updating matching IDs or inserting new ones at the top, persisting to `_db` first and enqueueing upsert operations via the existing local-first durability path when cloud-configured), returning the count of imported records and calling `_notify()`. Invalid/corrupt item maps must fail validation atomically before mutating `_records`.
2. `StudyVaultBackup` (`lib/services/study_vault_backup.dart`) & `AppPreferences` (`lib/services/app_preferences.dart`):
   - Keep `AppPreferences.createVaultEngine()` working for preferences-only callers, and create `StudyVaultBackup` in `lib/services/study_vault_backup.dart` that builds a `VaultBackupEngine` (`appId: AppConfig.packageId`, `schemaVersion: 2`, with backward-compatible v1 import migration so old v1 preference backups still restore cleanly!).
   - Exported payload includes preferences (`app_theme_mode`, `app_is_bangla`), metadata (`exported_at_utc`, `scope_kind`: `'account'` or `'device'`), and `scans`, `homework`, `study_memories` record arrays from `TeacherServices`.
   - Import validates structure before mutating state, restores preferences, and imports `scans`, `homework`, and `study_memories` into the current scope.
3. `SettingsScreen` (`lib/screens/settings_screen.dart`):
   - Wire `_openVaultSheet` to use `StudyVaultBackup.createEngine(TeacherScope.of(context))` instead of preferences-only backup.
   - If cloud is configured but no user/guest session is active (`supabase != null && supabase.isConfigured && supabase.userId == null`), show a clear EN/বাংলা notice or guard before restoring study records so records are never written into `account:signed_out`.
   - Update the Backup & Restore subtitle and add a concise EN/বাংলা helper note inside the sheet clarifying that the password-encrypted JSON includes saved lessons, homework, Deepa memory and app preferences for the current account/device, and that exported backup files are user-managed (not erased by in-app account deletion).
4. `test/study_vault_backup_test.dart`:
   - Test round-trip encrypted export + restore of `AppPreferences`, `ScanStore`, `HomeworkStore`, and `StudyMemoryStore` using `VaultBackupEngine`.
   - Test v1 legacy preference-only backup compatibility.
   - Test owner isolation: exporting as `user-a` and restoring into `user-b` imports into `user-b`'s scope without leaking or deleting `user-a`'s local Hive envelope; restoring while signed out in a cloud-configured store fails cleanly without corrupting storage.

**Interface / exclusions:**
- Do NOT edit `pubspec.yaml`, `pubspec.lock`, `lib/main.dart`, `lib/services/teacher_services.dart`, or `lib/services/local_study_database.dart`.
- Keep `preflight.py` 100% clean (no orphan files, unused params, unused imports, or `print`).

**Branch:** Create and push branch `agent/B/study-vault-backup` starting from exact `base_sha` `5e4609f4fce1e6c11a1e53049a4d237af6544340` (`origin/main`) — never push `main`.
**Scope and gate:** See [task.json](task.json). Edit ONLY its `allowed` paths. Run `python3 tool/preflight.py` (must report `0 issue(s)`). Do not run `flutter build`, `gradlew`, or dispatch CI.
**Deliver:** One commit with `task.json`'s exact commit message, `git push origin HEAD:refs/heads/agent/B/study-vault-backup`, then reply with the `AGENT B PUSHED` block.
**Skill method:** none
**Report:** worker chat
